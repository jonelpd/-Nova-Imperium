"""Colonization races and server sector lookup, disposable database only."""
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker,process

class ColonyTests(unittest.TestCase):
    def test_colony_race(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-colony','CI colony') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires=[]
        for token in ("alice","bob"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Colonist "+token})
            self.assertEqual(status,200,data)
            empires.append(data["empire"])
        aa,bb=empires
        with psycopg.connect(URL) as c:
            target,g,s=c.execute("SELECT id,galaxy,system_no FROM nova.planets WHERE universe_id=%s AND owner_id IS NULL AND planet_type<>'Gaseoso' ORDER BY id LIMIT 1",(u,)).fetchone()
            gas=c.execute("SELECT id FROM nova.planets WHERE universe_id=%s AND planet_type='Gaseoso' LIMIT 1",(u,)).fetchone()[0]
            for e in empires:
                c.execute("INSERT INTO nova.research VALUES(%s,'propulsion',1)",(e["empire_id"],))
                c.execute("INSERT INTO nova.inventory VALUES(%s,'arca',1)",(e["planet_id"],))
        status,data=request("GET",f"/v1/universes/{u}/sectors/{g}/{s}","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(next(p for p in data["planets"] if p["planetId"]==str(target))["status"],"free")
        def body(e,t):
            return {"kind":"colonize","requestId":str(uuid.uuid4()),"planetId":str(e["planet_id"]),"targetId":str(t)}
        def send(token,e,b):
            return request("POST",f"/v1/empires/{e['empire_id']}/commands",token,b)
        self.assertEqual(send("alice",aa,body(aa,gas))[0],409)
        self.assertEqual(send("alice",aa,body(aa,bb["planet_id"]))[0],409)
        self.assertEqual(send("bob",aa,body(aa,target))[0],404)
        ab,bbod=body(aa,target),body(bb,target)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            result=list(pool.map(lambda _:send("alice",aa,ab),range(4)))
        self.assertTrue(all(x==result[0] for x in result),result)
        self.assertEqual(result[0][0],200,result)
        self.assertEqual(send("bob",bb,bbod)[0],200)
        self.assertEqual(result[0][1]["colonization"]["fuel"],150)
        # Controlled clock fixture: Alice scheduled earlier; attempt Bob first.
        with psycopg.connect(URL) as c:
            for e,delta in ((aa,2),(bb,1)):
                c.execute("UPDATE nova.colonizations SET arrive_at=now()-make_interval(hours=>%s),return_at=now()-interval '30 minutes' WHERE empire_id=%s",(delta,e["empire_id"]))
                c.execute("UPDATE nova.events SET due_at=CASE WHEN kind='colonize_arrival' THEN now()-make_interval(hours=>%s) ELSE now()-interval '30 minutes' END WHERE empire_id=%s",(delta,e["empire_id"]))
                self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='arca'",(e["planet_id"],)).fetchone()[0],0)
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with self.assertRaises(psycopg.errors.SerializationFailure):
            with factory() as c:
                process(c,uuid.UUID(bb["empire_id"]),uuid.UUID("00000000-0000-4000-8000-000000000102"))
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _:Worker(factory).once(),range(2)))
        Worker(factory).once()
        with psycopg.connect(URL) as c:
            self.assertEqual(str(c.execute("SELECT owner_id FROM nova.planets WHERE id=%s",(target,)).fetchone()[0]),aa["empire_id"])
            self.assertEqual(c.execute("SELECT metal,crystal,hydrogen FROM nova.economy WHERE planet_id=%s",(target,)).fetchone(),(500,250,100))
            self.assertEqual(c.execute("SELECT count(*) FROM nova.buildings WHERE planet_id=%s",(target,)).fetchone()[0],4)
            self.assertEqual(c.execute("SELECT phase FROM nova.colonizations WHERE empire_id=%s",(aa["empire_id"],)).fetchone()[0],"colonized")
            self.assertEqual(c.execute("SELECT phase FROM nova.colonizations WHERE empire_id=%s",(bb["empire_id"],)).fetchone()[0],"returned")
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='arca'",(aa["planet_id"],)).fetchone()[0],0)
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='arca'",(bb["planet_id"],)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.reports WHERE empire_id IN (%s,%s)",(aa["empire_id"],bb["empire_id"])).fetchone()[0],3)
        self.assertEqual(send("alice",aa,ab),result[0])
        status,data=request("GET",f"/v1/empires/{aa['empire_id']}/state","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(len(data["empire"]["planets"]),2)
        self.assertEqual(data["empire"]["colonizations"],[])
        status,data=request("GET",f"/v1/universes/{u}/sectors/{g}/{s}","bob")
        self.assertEqual(next(p for p in data["planets"] if p["planetId"]==str(target))["status"],"occupied")
if __name__=="__main__":
    unittest.main(verbosity=2)
