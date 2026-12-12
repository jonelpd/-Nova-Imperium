"""NPC expansion and ranking, isolated database only."""
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from npc_worker import process_npcs
from worker import Worker

class ExpansionRankingTests(unittest.TestCase):
    def test_expansion_and_ranking(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-expansion','CI Expansion') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
            self.assertEqual(c.execute("SELECT nova.seed_npcs(%s)",(u,)).fetchone()[0],4)
            e,p=c.execute("SELECT e.id,p.id FROM nova.empires e JOIN nova.planets p ON p.owner_id=e.id AND p.homeworld WHERE e.universe_id=%s AND e.npc AND e.race_id='kharzul'",(u,)).fetchone()
            c.execute("UPDATE nova.npc_schedule SET next_at=now()+interval '1 day' WHERE universe_id=%s",(u,))
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE empire_id=%s",(e,))
            c.execute("INSERT INTO nova.research VALUES(%s,'propulsion',1)",(e,))
            c.execute("INSERT INTO nova.inventory VALUES(%s,'espora-colonial',1)",(p,))  # colonizadora Khar'Zul
            c.execute("UPDATE nova.buildings SET level=0 WHERE planet_id=%s AND building_id='solar'",(p,))
        status,human=request("POST","/v1/empires","alice",{"universeId":u,"raceId":"aster","name":"Human rank"})
        self.assertEqual(status,200,human)
        route=f"/v1/universes/{u}/ranking"
        status,data=request("GET",route,"alice")
        self.assertEqual(status,200,data)
        self.assertFalse(data["ready"])
        def refresh():
            with factory() as c:
                c.execute("SET LOCAL ROLE nova_npc_worker")
                return c.execute("SELECT nova.refresh_ranking(%s) AS ok",(u,)).fetchone()["ok"]
        self.assertTrue(refresh())
        self.assertFalse(refresh())
        status,before=request("GET",route,"alice")
        self.assertEqual(status,200,before)
        self.assertEqual(before["empireCount"],5)
        self.assertTrue(before["ready"])
        entry=next(x for x in before["entries"] if x["raceId"]=="kharzul")
        self.assertTrue(entry["npc"])
        # 500 planet + 300 building levels + 150 research + 16 ark.
        self.assertEqual(entry["score"],"961")  # incluye la Espora colonial (colonizadora Khar'Zul)
        self.assertEqual(set(entry),{"position","name","raceId","npc","score"})
        self.assertEqual(next(x for x in before["entries"] if x["name"]=="Human rank")["score"],"900")
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _:process_npcs(factory,True),range(2)))
        with psycopg.connect(URL) as c:
            m=c.execute("SELECT mission_id,target_id FROM nova.colonizations WHERE empire_id=%s",(e,)).fetchone()
            self.assertIsNotNone(m)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE empire_id=%s",(e,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='espora-colonial'",(p,)).fetchone()[0],0)
            self.assertEqual(c.execute("SELECT hydrogen FROM nova.economy WHERE planet_id=%s",(p,)).fetchone()[0],850)
            c.execute("UPDATE nova.ranking_meta SET snapshot_at=now()-interval '6 minutes' WHERE universe_id=%s",(u,))
        self.assertTrue(refresh())
        _,during=request("GET",route,"alice")
        self.assertEqual(next(x for x in during["entries"] if x["raceId"]=="kharzul")["score"],entry["score"])
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='colonize_arrival' THEN interval '2 seconds' ELSE interval '1 second' END WHERE empire_id=%s",(e,))
            c.execute("UPDATE nova.colonizations SET arrive_at=now()-interval '2 seconds',return_at=now()-interval '1 second' WHERE empire_id=%s",(e,))
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE empire_id=%s",(e,))
        process_npcs(factory,False)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT owner_id FROM nova.planets WHERE id=%s",(m[1],)).fetchone()[0],e)
            self.assertEqual(c.execute("SELECT metal,crystal,hydrogen FROM nova.economy WHERE planet_id=%s",(m[1],)).fetchone(),(500,250,100))
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE empire_id=%s AND completed_at IS NOT NULL",(e,)).fetchone()[0],2)
            c.execute("UPDATE nova.ranking_meta SET snapshot_at=now()-interval '6 minutes' WHERE universe_id=%s",(u,))
        self.assertTrue(refresh())
        _,after=request("GET",route,"alice")
        self.assertEqual(next(x for x in after["entries"] if x["raceId"]=="kharzul")["score"],"1850")
        self.assertEqual([x["position"] for x in after["entries"]],list(range(1,6)))
        self.assertEqual([int(x["score"]) for x in after["entries"]],sorted((int(x["score"]) for x in after["entries"]),reverse=True))
        self.assertEqual(request("GET",f"/v1/empires/{e}/state","alice")[0],404)
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT nova.refresh_ranking(%s)",(u,))
            c.rollback()
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT nova.npc_colonization_is_first(%s,%s)",(e,m[0]))
            c.rollback()
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.universes SET state='closed' WHERE id=%s",(u,))
        self.assertEqual(request("GET",route,"alice")[0],404)

if __name__=="__main__":
    unittest.main(verbosity=2)
