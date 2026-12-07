"""Transport: disposable PostgreSQL and simulated identity only."""
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker

class TransportTests(unittest.TestCase):
    def test_transport(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-transport','CI transport') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        def found(token,name):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":name})
            self.assertEqual(status,200,data)
            return data["empire"]
        e=found("alice","Transport Aster"); other=found("bob","Transport Bob")
        eid=e["empire_id"]; pid=e["planet_id"]
        with psycopg.connect(URL) as c:
            dst=c.execute("SELECT id FROM nova.planets WHERE universe_id=%s AND owner_id IS NULL AND planet_type='Terrestre' ORDER BY id LIMIT 1",(u,)).fetchone()[0]
            c.execute("UPDATE nova.planets SET owner_id=%s WHERE id=%s",(eid,dst))
            c.execute("INSERT INTO nova.economy(planet_id,metal,crystal,hydrogen) VALUES(%s,99950,0,0)",(dst,))
            c.execute("INSERT INTO nova.inventory VALUES(%s,'carguero',2)",(pid,))
            c.execute("INSERT INTO nova.research VALUES(%s,'propulsion',1)",(eid,))
        path=f"/v1/empires/{eid}/commands"
        body={"kind":"transport","requestId":str(uuid.uuid4()),"planetId":str(pid),"targetId":str(dst),"quantity":1,"cargo":{"metal":200,"cristal":100,"hidrogeno":0}}
        self.assertEqual(request("POST",path,"bob",body)[0],404)
        self.assertEqual(request("POST",path,"alice",{**body,"targetId":str(other["planet_id"])})[0],404)
        self.assertEqual(request("POST",path,"alice",{**body,"cargo":{"metal":1001,"cristal":0,"hidrogeno":0}})[0],400)
        self.assertEqual(request("POST",path,"alice",{**body,"quantity":3})[0],409)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            result=list(pool.map(lambda _:request("POST",path,"alice",body),range(4)))
        self.assertTrue(all(x==result[0] for x in result),result)
        self.assertEqual(result[0][0],200,result)
        job=result[0][1]["transport"]; mid=job["missionId"]
        self.assertGreaterEqual(job["fuel"],5)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='carguero'",(pid,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE empire_id=%s",(eid,)).fetchone()[0],2)
            # Controlled fixture: both legs overdue and origin full; overflow must be held.
            c.execute("UPDATE nova.economy SET calculated_at=now()-interval '3 hours' WHERE planet_id IN (%s,%s)",(pid,dst))
            c.execute("UPDATE nova.economy SET metal=100000 WHERE planet_id=%s",(pid,))
            c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='transport_arrival' THEN interval '2 hours' ELSE interval '1 hour' END WHERE empire_id=%s",(eid,))
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _:Worker(factory).once(),range(2)))
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT phase,metal,crystal FROM nova.transports WHERE empire_id=%s",(eid,)).fetchone(),("holding",150,0))
            self.assertEqual(c.execute("SELECT metal,crystal FROM nova.economy WHERE planet_id=%s",(dst,)).fetchone(),(100000,100))
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='carguero'",(pid,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.reports WHERE empire_id=%s",(eid,)).fetchone()[0],2)
            c.execute("UPDATE nova.economy SET metal=90000,calculated_at=now() WHERE planet_id=%s",(pid,))
        unload={"kind":"unload","requestId":str(uuid.uuid4()),"missionId":mid}
        result=request("POST",path,"alice",unload)
        self.assertEqual(result[0],200,result)
        self.assertEqual(result[1]["transport"]["phase"],"done")
        self.assertEqual(request("POST",path,"alice",unload),result)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='carguero'",(pid,)).fetchone()[0],2)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.reports WHERE empire_id=%s",(eid,)).fetchone()[0],2)
        status,data=request("GET",f"/v1/empires/{eid}/state","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(data["empire"]["transports"],[])
        self.assertEqual(len(data["empire"]["reports"]),2)
        self.assertEqual(request("GET",f"/v1/empires/{eid}/state","bob")[0],404)
if __name__=="__main__":
    unittest.main(verbosity=2)
