"""Restricted colony capture: disposable DB only."""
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

class ConquestTests(unittest.TestCase):
    def test_capture(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-conquest','CI Conquest') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires=[]
        for token in ("alice","bob"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Conquer "+token})
            self.assertEqual(status,200,data)
            empires.append(data["empire"])
        aa,bb=empires; aid=aa["empire_id"]; bid=bb["empire_id"]; origin=aa["planet_id"]
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 day' WHERE id IN (%s,%s)",(aid,bid))
            c.execute("INSERT INTO nova.inventory VALUES(%s,'fragata',10)",(origin,))
            c.execute("INSERT INTO nova.research VALUES(%s,'armamento',1),(%s,'propulsion',1)",(aid,aid))
            targets=[x[0] for x in c.execute("SELECT id FROM nova.planets WHERE universe_id=%s AND owner_id IS NULL AND planet_type<>'Gaseoso' ORDER BY id LIMIT 2",(u,)).fetchall()]
            for pid in targets:
                c.execute("UPDATE nova.planets SET owner_id=%s WHERE id=%s",(bid,pid))
                c.execute("INSERT INTO nova.economy(planet_id,metal,crystal,hydrogen) VALUES(%s,2000,300,100)",(pid,))
                c.execute("INSERT INTO nova.buildings VALUES(%s,'metal',1),(%s,'solar',0)",(pid,pid))
        busy,free=targets
        path=f"/v1/empires/{aid}/commands"
        def order(target):
            return {"kind":"conquer","requestId":str(uuid.uuid4()),"planetId":str(origin),"targetId":str(target),"fleet":{"fragata":1}}
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1","NOVA_CONQUEST_ENABLED":"0"}):
            self.assertEqual(request("POST",path,"alice",order(free))[0],403)
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1","NOVA_CONQUEST_ENABLED":"1"}):
            self.assertEqual(request("POST",path,"alice",order(bb["planet_id"]))[0],409)
            self.assertEqual(request("POST",path,"alice",{**order(free),"fleet":{"caza":1}})[0],409)
            self.assertEqual(request("POST",path,"bob",order(free))[0],404)
            build={"kind":"build","requestId":str(uuid.uuid4()),"planetId":str(busy),"buildingId":"metal"}
            status,data=request("POST",f"/v1/empires/{bid}/commands","bob",build)
            self.assertEqual(status,200,data)
            for pid,expected in ((busy,"pending_operations"),(free,"captured")):
                body=order(pid)
                result=request("POST",path,"alice",body)
                self.assertEqual(result[0],200,result)
                self.assertEqual(request("POST",path,"alice",body),result)
                self.assertEqual(request("POST",path,"alice",{**body,"kind":"attack"})[0],409)
                with psycopg.connect(URL) as c:
                    c.execute("UPDATE nova.economy SET calculated_at=now()-interval '3 minutes' WHERE planet_id=%s",(pid,))
                    c.execute("UPDATE nova.attacks SET arrive_at=now()-interval '2 minutes',return_at=now()-interval '1 minute' WHERE empire_id=%s AND mission_id=%s",(aid,body["requestId"]))
                    c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='attack_arrival' THEN interval '2 minutes' ELSE interval '1 minute' END WHERE empire_id=%s AND request_id=%s",(aid,body["requestId"]))
                    if pid==busy:
                        c.execute("UPDATE nova.events SET due_at=now()+interval '1 day' WHERE empire_id=%s AND request_id=%s",(bid,build["requestId"]))
                with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                    self.assertEqual(sum(pool.map(lambda _:process_due(factory),range(2))),1)
                Worker(factory).once()
                with psycopg.connect(URL) as c:
                    owner=c.execute("SELECT owner_id FROM nova.planets WHERE id=%s",(pid,)).fetchone()[0]
                    self.assertEqual(str(owner),aid if expected=="captured" else bid)
                    report=c.execute("SELECT payload FROM nova.reports WHERE empire_id=%s AND payload->>'missionId'=%s",(aid,body["requestId"])).fetchone()[0]
                    self.assertEqual(report["conquest"],expected)
                    self.assertEqual(report["loot"],{"metal":0,"cristal":0,"hidrogeno":0})
                    self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='fragata'",(origin,)).fetchone()[0],10)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT metal,crystal,hydrogen FROM nova.economy WHERE planet_id=%s",(free,)).fetchone(),(2000,300,100))
            self.assertEqual(c.execute("SELECT level FROM nova.buildings WHERE planet_id=%s AND building_id='metal'",(free,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE empire_id=%s AND request_id=%s AND completed_at IS NULL",(bid,build["requestId"])).fetchone()[0],1)
        for token,e,owns in (("alice",aa,True),("bob",bb,False)):
            status,data=request("GET",f"/v1/empires/{e['empire_id']}/state",token)
            self.assertEqual(status,200,data)
            self.assertEqual(str(free) in {p["planetId"] for p in data["empire"]["planets"]},owns)
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT nova.capture_quiet_colony(%s,%s)",(aid,body["requestId"]))
            c.rollback()

if __name__=="__main__":
    unittest.main(verbosity=2)
