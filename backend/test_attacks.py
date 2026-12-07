"""PvP integration, only disposable database; API flag explicitly enabled here."""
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

class BattleTests(unittest.TestCase):
    def test_pvp(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-pvp','CI PvP') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires=[]
        for token in ("alice","bob"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Battle "+token})
            self.assertEqual(status,200,data)
            empires.append(data["empire"])
        aa,bb=empires; aid=aa["empire_id"]; bid=bb["empire_id"]; origin=aa["planet_id"]; target=bb["planet_id"]
        path=f"/v1/empires/{aid}/commands"
        body={"kind":"attack","requestId":str(uuid.uuid4()),"planetId":str(origin),"targetId":str(target),"fleet":{"fragata":10}}
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.inventory VALUES(%s,'fragata',10),(%s,'torreta',1)",(origin,target))
            c.execute("INSERT INTO nova.research VALUES(%s,'armamento',1),(%s,'propulsion',1)",(aid,aid))
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"0"}):
            self.assertEqual(request("POST",path,"alice",body)[0],403)
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1"}):
            self.assertEqual(request("POST",path,"alice",body)[0],409)
            with psycopg.connect(URL) as c:
                c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 day' WHERE id IN (%s,%s)",(aid,bid))
            self.assertEqual(request("POST",path,"bob",body)[0],404)
            self.assertEqual(request("POST",path,"alice",{**body,"fleet":{"torreta":1}})[0],400)
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                results=list(pool.map(lambda _:request("POST",path,"alice",body),range(4)))
            self.assertTrue(all(x==results[0] for x in results),results)
            self.assertEqual(results[0][0],200,results)
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT nova.prepare_attack(%s,%s)",(aid,body["requestId"]))
            c.rollback()
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='fragata'",(origin,)).fetchone()[0],0)
            c.execute("UPDATE nova.attacks SET arrive_at=now()-interval '2 seconds',return_at=now()-interval '1 second' WHERE empire_id=%s",(aid,))
            c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='attack_arrival' THEN interval '2 seconds' ELSE interval '1 second' END WHERE empire_id=%s",(aid,))
        self.assertEqual(request("GET",f"/v1/empires/{bid}/state","bob")[0],409)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            completed=list(pool.map(lambda _:process_due(factory),range(2)))
        self.assertEqual(sum(completed),1)
        Worker(factory).once()
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='torreta'",(target,)).fetchone()[0],0)
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='fragata'",(origin,)).fetchone()[0],10)
            self.assertEqual(c.execute("SELECT phase FROM nova.attacks WHERE empire_id=%s",(aid,)).fetchone()[0],"done")
            self.assertEqual(c.execute("SELECT count(*) FROM nova.reports WHERE empire_id IN (%s,%s)",(aid,bid)).fetchone()[0],2)
        self.assertEqual(process_due(factory),0)
        for token,e in (("alice",aa),("bob",bb)):
            status,data=request("GET",f"/v1/empires/{e['empire_id']}/state",token)
            self.assertEqual(status,200,data)
            self.assertEqual(data["empire"]["reports"][0]["payload"]["outcome"],"attacker")
        self.assertEqual(request("GET",f"/v1/empires/{aid}/state","bob")[0],404)
        # Protection may change during transit. Close admissions and still drain.
        new={**body,"requestId":str(uuid.uuid4()),"fleet":{"fragata":1}}
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1"}):
            self.assertEqual(request("POST",path,"alice",new)[0],200)
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.empires SET protection_until=now()+interval '1 day' WHERE id=%s",(bid,))
            c.execute("UPDATE nova.attacks SET arrive_at=now()-interval '2 seconds',return_at=now()-interval '1 second' WHERE empire_id=%s AND mission_id=%s",(aid,new["requestId"]))
            c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='attack_arrival' THEN interval '2 seconds' ELSE interval '1 second' END WHERE empire_id=%s AND request_id=%s",(aid,new["requestId"]))
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"0"}):
            Worker(factory).once()
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT phase FROM nova.attacks WHERE empire_id=%s AND mission_id=%s",(aid,new["requestId"])).fetchone()[0],"done")
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='fragata'",(origin,)).fetchone()[0],10)
            self.assertEqual(c.execute("SELECT payload->>'outcome' FROM nova.reports WHERE empire_id=%s ORDER BY id DESC LIMIT 1",(aid,)).fetchone()[0],"cancelled")

if __name__=="__main__":
    unittest.main(verbosity=2)
