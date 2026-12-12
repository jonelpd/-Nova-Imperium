"""Campos de escombros y recicladores. Solo base de datos desechable; PvP habilitado explícitamente."""
import os
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker
from battle_worker import process_due
from unittest.mock import patch

def warp(c,table,empire,mission,arrival_kind):
    c.execute(f"UPDATE nova.{table} SET arrive_at=now()-interval '2 seconds',return_at=now()-interval '1 second' WHERE empire_id=%s AND mission_id=%s",(empire,mission))
    c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind=%s THEN interval '2 seconds' ELSE interval '1 second' END WHERE empire_id=%s AND request_id=%s",(arrival_kind,empire,mission))

class DebrisTests(unittest.TestCase):
    def test_battle_debris_and_recycling(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-debris','CI escombros') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        e={}
        for token in ("load-81","load-82"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Chatarra "+token})
            self.assertEqual(status,200,data); e[token]=data["empire"]
        a,d=e["load-81"],e["load-82"]; aid,did=a["empire_id"],d["empire_id"]; origin,target=a["planet_id"],d["planet_id"]
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.inventory VALUES(%s,'fragata',20),(%s,'reciclador',3),(%s,'caza',5),(%s,'torreta',2)",(origin,origin,target,target))
            c.execute("INSERT INTO nova.research VALUES(%s,'armamento',1),(%s,'propulsion',1)",(aid,aid))
            c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 day' WHERE id IN (%s,%s)",(aid,did))
            coords=c.execute("SELECT galaxy,system_no,orbit FROM nova.planets WHERE id=%s",(target,)).fetchone()
        # Sin escombros todavía: no se admite la misión.
        rec={"kind":"recycle","requestId":str(uuid.uuid4()),"planetId":str(origin),"targetId":str(target),"quantity":2}
        status,data=request("POST",f"/v1/empires/{aid}/commands","load-81",rec)
        self.assertEqual(status,409,data)
        # Batalla: 20 fragatas contra 5 cazas y 2 torretas.
        atk={"kind":"attack","requestId":str(uuid.uuid4()),"planetId":str(origin),"targetId":str(target),"fleet":{"fragata":20}}
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1"}):
            self.assertEqual(request("POST",f"/v1/empires/{aid}/commands","load-81",atk)[0],200)
        with psycopg.connect(URL) as c:
            warp(c,"attacks",aid,atk["requestId"],"attack_arrival")
        self.assertEqual(process_due(factory),1)
        with psycopg.connect(URL,row_factory=dict_row) as c:
            rep=c.execute("SELECT payload FROM nova.reports WHERE empire_id=%s AND payload->>'kind'='battle' ORDER BY id DESC LIMIT 1",(aid,)).fetchone()["payload"]
            cat={r["unit_id"]:r for r in c.execute("SELECT unit_id,metal,crystal,category FROM nova.unit_catalog").fetchall()}
            exp_m=exp_c=0
            for side in ("attacker","defender"):
                for unit,n in rep[side]["losses"].items():
                    if cat[unit]["category"]=="ship":
                        exp_m+=cat[unit]["metal"]*n*3//10; exp_c+=cat[unit]["crystal"]*n*3//10
            self.assertGreater(exp_m,0)
            self.assertEqual(rep["debris"],{"metal":exp_m,"cristal":exp_c})
            field=c.execute("SELECT metal,crystal FROM nova.debris_fields WHERE universe_id=%s AND galaxy=%s AND system_no=%s AND orbit=%s",(u,*coords)).fetchone()
            self.assertEqual((field["metal"],field["crystal"]),(exp_m,exp_c))
            # Las torretas destruidas no generan escombros.
            self.assertIn("torreta",rep["defender"]["losses"])
            drep=c.execute("SELECT payload FROM nova.reports WHERE empire_id=%s AND payload->>'kind'='battle' ORDER BY id DESC LIMIT 1",(did,)).fetchone()["payload"]
            self.assertEqual(drep["debris"],rep["debris"])
        # Los escombros son visibles en el sector para cualquier jugador.
        status,sector=request("GET",f"/v1/universes/{u}/sectors/{coords[0]}/{coords[1]}","load-82")
        self.assertEqual(status,200,sector)
        self.assertEqual(sector["debris"],[{"orbit":coords[2],"metal":str(exp_m),"cristal":str(exp_c)}])
        # Nadie puede vaciar escombros llamando directamente a la función de recogida.
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding"); c.execute("SELECT set_config('nova.account_id',%s,true)",(str(uuid.UUID(int=10000+81)),))
            with self.assertRaises(psycopg.errors.RaiseException):
                c.execute("SELECT * FROM nova.collect_debris(%s,%s,now())",(aid,uuid.uuid4()))
            c.rollback()
        # Misión de reciclaje idempotente y concurrente.
        path=f"/v1/empires/{aid}/commands"
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            results=list(pool.map(lambda _:request("POST",path,"load-81",rec),range(4)))
        self.assertTrue(all(x==results[0] for x in results),results)
        self.assertEqual(results[0][0],200,results)
        self.assertEqual(request("POST",path,"load-81",{**rec,"quantity":3})[0],409)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='reciclador'",(origin,)).fetchone()[0],1)
            warp(c,"recycles",aid,rec["requestId"],"recycle_arrival")
            # El viaje real dura segundos; en la prueba se adelanta el reloj y la economía se ancla antes del regreso.
            c.execute("UPDATE nova.economy SET calculated_at=now()-interval '3 seconds' WHERE planet_id=%s",(origin,))
            before=c.execute("SELECT metal,crystal FROM nova.economy WHERE planet_id=%s",(origin,)).fetchone()
        Worker(factory).once()
        cap=2*2000
        took_m=min(exp_m,cap//2); took_c=min(exp_c,cap-took_m); took_m=min(exp_m,cap-took_c)
        with psycopg.connect(URL,row_factory=dict_row) as c:
            r=c.execute("SELECT phase,metal,crystal FROM nova.recycles WHERE empire_id=%s AND mission_id=%s",(aid,rec["requestId"])).fetchone()
            self.assertEqual(r["phase"],"done")
            arr=c.execute("SELECT payload FROM nova.reports WHERE empire_id=%s AND payload->>'kind'='recycle_arrival'",(aid,)).fetchone()["payload"]
            self.assertEqual(arr["collected"],{"metal":took_m,"cristal":took_c})
            left=c.execute("SELECT metal,crystal FROM nova.debris_fields WHERE universe_id=%s AND galaxy=%s AND system_no=%s AND orbit=%s",(u,*coords)).fetchone()
            if exp_m+exp_c==took_m+took_c: self.assertIsNone(left)
            else: self.assertEqual((left["metal"],left["crystal"]),(exp_m-took_m,exp_c-took_c))
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='reciclador'",(origin,)).fetchone()["quantity"],3)
            after=c.execute("SELECT metal,crystal FROM nova.economy WHERE planet_id=%s",(origin,)).fetchone()
            self.assertGreaterEqual(after["metal"]-before[0],took_m)
            self.assertGreaterEqual(after["crystal"]-before[1],took_c)
        status,state=request("GET",f"/v1/empires/{aid}/state","load-81")
        self.assertEqual(status,200,state)
        self.assertEqual(state["empire"]["recycles"],[])

if __name__=="__main__":
    unittest.main(verbosity=2)
