"""NPC bootstrap, shared command rules, scheduling and access separation."""
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from npc_worker import process_npcs

class NPCTests(unittest.TestCase):
    def test_autonomous_empires(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-npc','CI NPC') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
            self.assertEqual(c.execute("SELECT nova.seed_npcs(%s)",(u,)).fetchone()[0],4)
            self.assertEqual(c.execute("SELECT nova.seed_npcs(%s)",(u,)).fetchone()[0],0)
            rows=c.execute("SELECT e.id,p.id,n.profile FROM nova.empires e JOIN nova.planets p ON p.owner_id=e.id AND p.homeworld JOIN nova.npc_schedule n ON n.empire_id=e.id WHERE e.universe_id=%s AND e.npc AND e.account_id IS NULL",(u,)).fetchall()
            self.assertEqual(len(rows),4)
            self.assertEqual(len({p for _,p,_ in rows}),4)
            self.assertEqual(len({profile for _,_,profile in rows}),4)
            self.assertEqual(c.execute("SELECT sum(a.metal) FROM nova.economy a JOIN nova.planets p ON p.id=a.planet_id WHERE p.universe_id=%s",(u,)).fetchone()[0],20000)
        eid,pid,_=rows[0]
        self.assertEqual(request("GET",f"/v1/empires/{eid}/state","alice")[0],404)
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            c.execute("SELECT set_config('nova.npc_id',%s,true)",(str(eid),))
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT nova.npc_step(%s,true)",(eid,))
            c.rollback()
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            c.execute("SELECT set_config('nova.npc_id',%s,true)",(str(eid),))
            with self.assertRaises(psycopg.errors.RaiseException):
                c.execute("SELECT nova.queue_construction(%s,%s,%s,'metal')",(eid,uuid.uuid4(),pid))
            c.rollback()
        # Disabled planning issues no commands.
        self.assertEqual(process_npcs(factory,False),4)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE universe_id=%s",(u,)).fetchone()[0],0)
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE universe_id=%s",(u,))
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            list(pool.map(lambda _:process_npcs(factory,True),range(2)))
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE universe_id=%s",(u,)).fetchone()[0],4)
            for e,p,_ in rows:
                payload=c.execute("SELECT result FROM nova.commands WHERE empire_id=%s",(e,)).fetchone()[0]
                self.assertEqual(payload["buildingId"],"solar")
                self.assertEqual(payload["cost"],{"metal":"388","cristal":"156"})
                self.assertEqual(c.execute("SELECT level FROM nova.buildings WHERE planet_id=%s AND building_id='solar'",(p,)).fetchone()[0],1)
            c.execute("UPDATE nova.events SET due_at=clock_timestamp() WHERE universe_id=%s AND completed_at IS NULL",(u,))
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE universe_id=%s",(u,))
        # Existing orders finish even when planning is disabled.
        process_npcs(factory,False)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE universe_id=%s AND completed_at IS NOT NULL",(u,)).fetchone()[0],4)
            for e,p,_ in rows:
                self.assertEqual(c.execute("SELECT level FROM nova.buildings WHERE planet_id=%s AND building_id='solar'",(p,)).fetchone()[0],2)
            # Controlled fixture: grant prerequisites and stable resources to exercise
            # actual research/manufacturing branches in one scheduler decision.
            c.execute("UPDATE nova.npc_schedule SET next_at=now()+interval '1 day' WHERE universe_id=%s",(u,))
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE empire_id=%s",(eid,))
            c.execute("UPDATE nova.buildings SET level=2 WHERE planet_id=%s",(pid,))
            c.execute("INSERT INTO nova.buildings VALUES(%s,'laboratorio',1),(%s,'astillero',1)",(pid,pid))
            c.execute("UPDATE nova.economy SET metal=5000,crystal=2500,hydrogen=1000 WHERE planet_id=%s",(pid,))
        process_npcs(factory,True)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT kind FROM nova.commands WHERE empire_id=%s ORDER BY created_at DESC LIMIT 1",(eid,)).fetchone()[0],"research")
            c.execute("UPDATE nova.events SET due_at=clock_timestamp() WHERE empire_id=%s AND completed_at IS NULL",(eid,))
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE empire_id=%s",(eid,))
        process_npcs(factory,False)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.research WHERE empire_id=%s",(eid,)).fetchone()[0],1)
            c.execute("INSERT INTO nova.research VALUES(%s,'energia',1),(%s,'propulsion',1),(%s,'armamento',1) ON CONFLICT DO NOTHING",(eid,eid,eid))
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE empire_id=%s",(eid,))
        process_npcs(factory,True)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT kind FROM nova.commands WHERE empire_id=%s ORDER BY created_at DESC LIMIT 1",(eid,)).fetchone()[0],"manufacture")
            c.execute("UPDATE nova.events SET due_at=clock_timestamp() WHERE empire_id=%s AND completed_at IS NULL",(eid,))
            c.execute("UPDATE nova.npc_schedule SET next_at=now() WHERE empire_id=%s",(eid,))
        process_npcs(factory,False)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id=nova.race_unit(%s,'defensa_ataque')",(pid,eid)).fetchone()[0],1)

if __name__=="__main__":
    unittest.main(verbosity=2)
