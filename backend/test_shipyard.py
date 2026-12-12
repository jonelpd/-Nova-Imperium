"""Isolated manufacturing API, inventory and autonomous completion tests."""
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker

class ShipyardTests(unittest.TestCase):
    def test_manufacture(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-yard','CI Yard') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        status,data=request("POST","/v1/empires","alice",{"universeId":u,"raceId":"aster","name":"Shipyard Aster"})
        self.assertEqual(status,200,data)
        e=data["empire"]; eid=e["empire_id"]; pid=e["planet_id"]
        path=f"/v1/empires/{eid}/commands"
        body={"requestId":str(uuid.uuid4()),"kind":"manufacture","planetId":str(pid),"unitId":"carguero","quantity":2}
        self.assertEqual(request("POST",path,"alice",body)[0],409)
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.buildings VALUES(%s,'astillero',2)",(pid,))
        self.assertEqual(request("POST",path,"alice",body)[0],409)
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.research VALUES(%s,'propulsion',1),(%s,'armamento',1)",(eid,eid))
        self.assertEqual(request("POST",path,"bob",body)[0],404)
        for q in (0,-1,101,True,1.5):
            self.assertEqual(request("POST",path,"alice",{**body,"quantity":q})[0],400)
        self.assertEqual(request("POST",path,"alice",{**body,"quantity":100})[0],409)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            result=list(pool.map(lambda _:request("POST",path,"alice",body),range(4)))
        self.assertTrue(all(x==result[0] for x in result),result)
        self.assertEqual(result[0][0],200,result)
        job=result[0][1]["manufacturing"]
        self.assertEqual(job["cost"],{"metal":"800","cristal":"400","hidrogeno":"200"})
        self.assertEqual(job["durationSeconds"],32)
        self.assertEqual(request("POST",path,"alice",{**body,"quantity":1})[0],409)
        self.assertEqual(request("POST",path,"alice",{**body,"requestId":str(uuid.uuid4())})[0],409)
        status,data=request("GET",f"/v1/empires/{eid}/state","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(data["empire"]["planets"][0]["inventory"],{})
        self.assertEqual(data["empire"]["planets"][0]["manufacturing"]["quantity"],2)
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.events SET due_at=now()-interval '1 second' WHERE empire_id=%s",(eid,))
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _:Worker(factory).once(),range(2)))
        status,data=request("GET",f"/v1/empires/{eid}/state","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(data["empire"]["planets"][0]["inventory"],{"carguero":"2"})
        self.assertIsNone(data["empire"]["planets"][0]["manufacturing"])
        # Second batch of same unit exercises inventory update; defense uses same queue.
        for unit,q in (("carguero",1),("torreta",2)):
            new={**body,"requestId":str(uuid.uuid4()),"unitId":unit,"quantity":q}
            self.assertEqual(request("POST",path,"alice",new)[0],200)
            with psycopg.connect(URL) as c:
                c.execute("UPDATE nova.events SET due_at=now()-interval '1 second' WHERE empire_id=%s AND completed_at IS NULL",(eid,))
            Worker(factory).once()
        with psycopg.connect(URL) as c:
            self.assertEqual(dict(c.execute("SELECT unit_id,quantity FROM nova.inventory WHERE planet_id=%s",(pid,)).fetchall()),{"carguero":3,"torreta":2})
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE empire_id=%s",(eid,)).fetchone()[0],3)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.unit_catalog").fetchone()[0],88)
        with psycopg.connect(URL,row_factory=dict_row) as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            c.execute("SELECT set_config('nova.account_id',%s,true)",("00000000-0000-4000-8000-000000000102",))
            self.assertEqual(c.execute("SELECT count(*) AS n FROM nova.inventory WHERE planet_id=%s",(pid,)).fetchone()["n"],0)
if __name__=="__main__":
    unittest.main(verbosity=2)
