"""Disposable PostgreSQL integration tests; no live service or auth provider."""
import concurrent.futures
import unittest
import uuid
from decimal import Decimal
import psycopg
from test_onboarding import URL,request
from worker import Worker,discover

class WorkerTests(unittest.TestCase):
    def test_autonomous_processing(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-worker','CI Worker') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires=[]
        for i in range(4):
            token=f"load-{i}"
            status,body=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":f"Worker {i}"})
            self.assertEqual(status,200,body)
            e=body["empire"]; empires.append(e)
            status,body=request("POST",f"/v1/empires/{e['empire_id']}/commands",token,{"requestId":str(uuid.uuid4()),"kind":"build","planetId":str(e["planet_id"]),"buildingId":"metal"})
            self.assertEqual(status,200,body)
        ids=[uuid.UUID(e["empire_id"]) for e in empires]
        pids=[e["planet_id"] for e in empires]
        # Two valid expired jobs, a corrupt job (rollback and retry), one future job.
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.economy SET metal=1000,crystal=1000,hydrogen=1000,calculated_at=now()-interval '3 hours' WHERE planet_id=ANY(%s)",(pids[:3],))
            c.execute("UPDATE nova.events SET due_at=now()-interval '1 hour' WHERE empire_id=ANY(%s)",(ids[:3],))
            c.execute("UPDATE nova.events SET payload=jsonb_set(payload,'{targetLevel}','9') WHERE empire_id=%s",(ids[2],))
            c.execute("UPDATE nova.events SET due_at=now()+interval '1 day' WHERE empire_id=%s",(ids[3],))
        # Test login is owner only in CI; role switches enforce production privilege paths.
        from psycopg.rows import dict_row
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with factory() as c:
            rows=discover(c,[],64)
            self.assertTrue(set(ids[:3]).issubset({r["empire_id"] for r in rows}))
            self.assertNotIn(ids[3],{r["empire_id"] for r in rows})
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT metal FROM nova.economy")
        w=Worker(factory)
        # Simulate API holding the same empire lock. Worker must not wait or duplicate.
        with psycopg.connect(URL) as c:
            c.execute("SELECT pg_advisory_xact_lock(hashtextextended('nova-mutate:'||%s::text,0))",(str(ids[0]),))
            stats=w.once()
            self.assertGreaterEqual(stats["busy"],1)
            self.assertGreaterEqual(stats["failed"],1)
        # Restart and race two workers without any GET state requests.
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _:Worker(factory).once(),range(2)))
        with psycopg.connect(URL) as c:
            levels=[c.execute("SELECT level FROM nova.buildings WHERE planet_id=%s AND building_id='metal'",(p,)).fetchone()[0] for p in pids]
            self.assertEqual(levels,[2,2,1,1])
            completed=c.execute("SELECT count(*) FROM nova.events WHERE empire_id=ANY(%s) AND completed_at IS NOT NULL",(ids,)).fetchone()[0]
            self.assertEqual(completed,2)
            self.assertEqual(c.execute("SELECT metal FROM nova.economy WHERE planet_id=%s",(pids[2],)).fetchone()[0],Decimal(1000))
            c.execute("UPDATE nova.events SET payload=jsonb_set(payload,'{targetLevel}','2') WHERE empire_id=%s",(ids[2],))
        Worker(factory).once()
        Worker(factory).once()
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE empire_id=ANY(%s) AND completed_at IS NOT NULL",(ids,)).fetchone()[0],3)
            self.assertEqual(c.execute("SELECT level FROM nova.buildings WHERE planet_id=%s AND building_id='metal'",(pids[2],)).fetchone()[0],2)

if __name__=="__main__":
    unittest.main(verbosity=2)
