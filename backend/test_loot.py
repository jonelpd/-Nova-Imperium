"""Loot integration: isolated DB, test identity, no public deployment."""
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

class LootTests(unittest.TestCase):
    def test_loot_allocation(self):
        with psycopg.connect(URL) as c:
            for args,expected in (((1000,1000,1000,1000),(334,333,333)),((1000,0,20,2000),(0,20,980)),((1000,10,20,30),(10,20,30)),((0,100,100,100),(0,0,0))):
                self.assertEqual(c.execute("SELECT * FROM nova.allocate_loot(%s,%s,%s,%s)",args).fetchone(),expected)

    def test_loot_round_trip(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-loot','CI Loot') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires=[]
        for token in ("alice","bob"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Loot "+token})
            self.assertEqual(status,200,data)
            empires.append(data["empire"])
        aa,bb=empires; aid=aa["empire_id"]; bid=bb["empire_id"]; origin=aa["planet_id"]; target=bb["planet_id"]
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 day' WHERE id IN (%s,%s)",(aid,bid))
            c.execute("INSERT INTO nova.inventory VALUES(%s,'fragata',10),(%s,'carguero',1)",(origin,origin))
            c.execute("INSERT INTO nova.research VALUES(%s,'armamento',1),(%s,'propulsion',1)",(aid,aid))
            c.execute("UPDATE nova.buildings SET level=0 WHERE planet_id IN (%s,%s) AND building_id='solar'",(origin,target))
            c.execute("UPDATE nova.economy SET metal=2000,crystal=2000,hydrogen=2000 WHERE planet_id=%s",(target,))
        path=f"/v1/empires/{aid}/commands"
        body={"kind":"attack","requestId":str(uuid.uuid4()),"planetId":str(origin),"targetId":str(target),"fleet":{"fragata":10,"carguero":1}}
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1"}):
            result=request("POST",path,"alice",body)
            self.assertEqual(result[0],200,result)
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.economy SET metal=100000,crystal=0,hydrogen=0,calculated_at=now()-interval '3 minutes' WHERE planet_id=%s",(origin,))
            c.execute("UPDATE nova.economy SET calculated_at=now()-interval '3 minutes' WHERE planet_id=%s",(target,))
            c.execute("UPDATE nova.attacks SET arrive_at=now()-interval '2 minutes',return_at=now()-interval '1 minute' WHERE empire_id=%s",(aid,))
            c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='attack_arrival' THEN interval '2 minutes' ELSE interval '1 minute' END WHERE empire_id=%s",(aid,))
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sum(pool.map(lambda _:process_due(factory),range(2))),1)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT metal,crystal,hydrogen FROM nova.economy WHERE planet_id=%s",(target,)).fetchone(),(1666,1667,1667))
            self.assertEqual(c.execute("SELECT phase,loot_metal,loot_crystal,loot_hydrogen FROM nova.attacks WHERE empire_id=%s",(aid,)).fetchone(),("returning",334,333,333))
        Worker(factory).once()
        Worker(factory).once()
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT phase,loot_metal,loot_crystal,loot_hydrogen FROM nova.attacks WHERE empire_id=%s",(aid,)).fetchone(),("holding",334,0,0))
            self.assertEqual(c.execute("SELECT metal,crystal,hydrogen FROM nova.economy WHERE planet_id=%s",(origin,)).fetchone(),(100000,333,333))
            self.assertEqual(c.execute("SELECT sum(quantity) FROM nova.inventory WHERE planet_id=%s",(origin,)).fetchone()[0],0)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.reports WHERE empire_id=%s",(aid,)).fetchone()[0],2)
            c.execute("UPDATE nova.economy SET metal=99000,calculated_at=now() WHERE planet_id=%s",(origin,))
        unload={"kind":"unload_loot","requestId":str(uuid.uuid4()),"missionId":body["requestId"]}
        self.assertEqual(request("POST",path,"bob",unload)[0],404)
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"0"}):
            with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
                results=list(pool.map(lambda _:request("POST",path,"alice",unload),range(4)))
        self.assertTrue(all(x==results[0] for x in results),results)
        self.assertEqual(results[0][0],200,results)
        self.assertEqual(results[0][1]["loot"]["phase"],"done")
        self.assertEqual(results[0][1]["loot"]["delivered"],{"metal":334,"cristal":0,"hidrogeno":0})
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT metal,crystal,hydrogen FROM nova.economy WHERE planet_id=%s",(origin,)).fetchone(),(99334,333,333))
            self.assertEqual(c.execute("SELECT phase,loot_metal,loot_crystal,loot_hydrogen FROM nova.attacks WHERE empire_id=%s",(aid,)).fetchone(),("done",0,0,0))
            self.assertEqual(c.execute("SELECT sum(quantity) FROM nova.inventory WHERE planet_id=%s",(origin,)).fetchone()[0],11)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE empire_id=%s",(aid,)).fetchone()[0],2)
        self.assertEqual(process_due(factory),0)
        self.assertEqual(request("POST",path,"alice",{**unload,"requestId":str(uuid.uuid4())})[0],409)
        status,data=request("GET",f"/v1/empires/{bid}/state","bob")
        self.assertEqual(status,200,data)
        self.assertEqual(data["empire"]["reports"][0]["payload"]["loot"],{"metal":334,"cristal":333,"hidrogeno":333})

if __name__=="__main__":
    unittest.main(verbosity=2)
