"""Reconnaissance: disposable PostgreSQL, no public deployment."""
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker

class SpyTests(unittest.TestCase):
    def test_spy(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-spy','CI spy') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires=[]
        for token in ("alice","bob"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Spy "+token})
            self.assertEqual(status,200,data)
            empires.append(data["empire"])
        aa,bb=empires; aid=aa["empire_id"]; pid=aa["planet_id"]; target=bb["planet_id"]
        path=f"/v1/empires/{aid}/commands"
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.inventory VALUES(%s,'sonda',10),(%s,'torreta',7)",(pid,target))
            c.execute("UPDATE nova.economy SET metal=12345,crystal=2345,hydrogen=789 WHERE planet_id=%s",(target,))
            g,s=c.execute("SELECT galaxy,system_no FROM nova.planets WHERE id=%s",(target,)).fetchone()
        body={"kind":"spy","requestId":str(uuid.uuid4()),"planetId":str(pid),"targetId":str(target),"quantity":5}
        self.assertEqual(request("POST",path,"alice",body)[0],409)
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.research VALUES(%s,'espionaje',1),(%s,'propulsion',1)",(aid,aid))
        self.assertEqual(request("POST",path,"bob",body)[0],404)
        self.assertEqual(request("POST",path,"alice",{**body,"quantity":True})[0],400)
        self.assertEqual(request("POST",path,"alice",{**body,"quantity":11})[0],409)
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            responses=list(pool.map(lambda _:request("POST",path,"alice",body),range(4)))
        self.assertTrue(all(x==responses[0] for x in responses),responses)
        self.assertEqual(responses[0][0],200,responses)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='sonda'",(pid,)).fetchone()[0],5)
            event=c.execute("SELECT id FROM nova.events WHERE empire_id=%s AND kind='spy_arrival'",(aid,)).fetchone()[0]
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            c.execute("SELECT set_config('nova.account_id',%s,true)",("00000000-0000-4000-8000-000000000101",))
            with self.assertRaises(psycopg.errors.RaiseException):
                c.execute("SELECT nova.observe_spy_target(%s,%s,%s)",(aid,event,body["requestId"]))
            c.rollback()
        def finish():
            with psycopg.connect(URL) as c:
                c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='spy_arrival' THEN interval '2 seconds' ELSE interval '1 second' END WHERE empire_id=%s AND completed_at IS NULL",(aid,))
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                list(pool.map(lambda _:Worker(factory).once(),range(2)))
        def latest():
            with psycopg.connect(URL) as c:
                return c.execute("SELECT payload FROM nova.reports WHERE empire_id=%s AND payload->>'kind'='spy_arrival' ORDER BY id DESC LIMIT 1",(aid,)).fetchone()[0]
        finish()
        intel=latest()
        self.assertTrue(intel["protected"])
        self.assertNotIn("resources",intel)
        self.assertNotIn("stationedUnits",intel)
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 hour' WHERE id=%s",(bb["empire_id"],))
        for count,detail in ((1,"basic"),(2,"resources"),(5,"military")):
            new={**body,"quantity":count,"requestId":str(uuid.uuid4())}
            result=request("POST",path,"alice",new)
            self.assertEqual(result[0],200,result)
            finish()
            intel=latest()
            self.assertEqual(intel["detail"],detail)
            self.assertEqual(intel["empireName"],"Spy bob")
            self.assertEqual("resources" in intel,count>=2)
            self.assertEqual("stationedUnits" in intel,count>=5)
            if count>=2:
                self.assertEqual(intel["resources"],{"metal":12300,"cristal":2300,"hidrogeno":700})
            if count>=5:
                self.assertEqual(intel["stationedUnits"],{"torreta":"7"})
            self.assertNotIn("account_id",intel)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='sonda'",(pid,)).fetchone()[0],10)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.reports WHERE empire_id=%s",(aid,)).fetchone()[0],8)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.explored_systems WHERE empire_id=%s",(aid,)).fetchone()[0],1)
        status,data=request("GET",f"/v1/empires/{aid}/state","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(data["empire"]["spy_missions"],[])
        self.assertEqual(data["empire"]["explored_count"],1)
        self.assertEqual(request("GET",f"/v1/empires/{aid}/state","bob")[0],404)
        for token,expected in (("alice",True),("bob",False)):
            status,data=request("GET",f"/v1/universes/{u}/sectors/{g}/{s}",token)
            self.assertEqual(status,200,data)
            self.assertEqual(next(p for p in data["planets"] if p["planetId"]==str(target))["explored"],expected)
if __name__=="__main__":
    unittest.main(verbosity=2)
