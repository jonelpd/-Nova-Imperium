"""Pure combat tests and optional database/catalog parity check."""
import json
import os
import random
import unittest
from pathlib import Path
from combat import Force,resolve_battle,CATALOG,RACE_SHIELD,MAX_ROUNDS,MAX_PER_CLASS

class CombatTests(unittest.TestCase):
    def test_empty_defense(self):
        r=resolve_battle(Force({"caza":3},"aster"),Force({},"aster"))
        self.assertEqual(r["outcome"],"attacker")
        self.assertEqual(r["attacker"]["survivors"],{"caza":3})
        self.assertEqual(r["rounds"],[])

    def test_mutual_volley(self):
        # 40 attack cannot initially pierce 10 shields + 40 hull;
        # equal fighters both fire, eventually both are destroyed.
        r=resolve_battle(Force({"caza":1},"aster"),Force({"caza":1},"aster"))
        self.assertEqual(r["outcome"],"mutual_destruction")
        self.assertEqual(len(r["rounds"]),2)
        self.assertEqual(r["attacker"]["losses"],{"caza":1})
        self.assertEqual(r["defender"]["losses"],{"caza":1})

    def test_shields_and_technology(self):
        a=Force({"carguero":1},"aster")
        d=Force({"generador-escudo":1},"veyrathi")
        r=resolve_battle(a,d)
        self.assertEqual(r["outcome"],"draw")
        self.assertEqual(len(r["rounds"]),1)
        self.assertEqual(r["defender"]["losses"],{})
        base=resolve_battle(Force({"caza":10},"aster"),Force({"fragata":10},"aster"))
        upgraded=resolve_battle(Force({"caza":10},"aster",frozenset({"armamento"})),Force({"fragata":10},"aster"))
        self.assertEqual(upgraded["rounds"][0]["attackerFireTicks"]*100,base["rounds"][0]["attackerFireTicks"]*110)
        # 115% racial shield vs 95%; test with a 10 damage shield threshold.
        from combat import _prepare
        self.assertEqual(_prepare(Force({"fragata":1},"veyrathi",frozenset({"escudos"})),False)["fragata"]["shield"],690000)
        self.assertEqual(_prepare(Force({"fragata":1},"kharzul"),False)["fragata"]["shield"],475000)
        self.assertEqual(_prepare(Force({"fragata":1},"aster",frozenset({"blindaje"})),False)["fragata"]["hull"],1760000)

    def test_validation(self):
        for units in ({},{"torreta":1},{"caza":True},{"caza":-1},{"caza":MAX_PER_CLASS+1},{"unknown":1},{"caza":1.5}):
            with self.assertRaises(ValueError):
                resolve_battle(Force(units,"aster"),Force({},"aster"))
        for race,tech in (("bad",frozenset()),("aster",frozenset({"invented"}))):
            with self.assertRaises(ValueError):
                resolve_battle(Force({"caza":1},race,tech),Force({},"aster"))

    def test_invariants(self):
        rng=random.Random(920)
        ships=[k for k,v in CATALOG.items() if v[0]=="ship"]
        for _ in range(1000):
            a={k:rng.randint(0,300) for k in ships}
            a["caza"]+=1
            d={k:rng.randint(0,300) for k in CATALOG}
            ar,dr=rng.choice(list(RACE_SHIELD)),rng.choice(list(RACE_SHIELD))
            result=resolve_battle(Force(a,ar),Force(d,dr))
            reversed_result=resolve_battle(Force(dict(reversed(list(a.items()))),ar),Force(dict(reversed(list(d.items()))),dr))
            self.assertEqual(result,reversed_result)
            self.assertLessEqual(len(result["rounds"]),MAX_ROUNDS)
            for original,side in ((a,"attacker"),(d,"defender")):
                survivors,losses=result[side]["survivors"],result[side]["losses"]
                for k,v in original.items():
                    self.assertEqual(survivors.get(k,0)+losses.get(k,0),v)
                    self.assertGreaterEqual(survivors.get(k,0),0)
                    self.assertGreaterEqual(losses.get(k,0),0)
        huge=resolve_battle(Force({"fragata":MAX_PER_CLASS},"aster"),Force({"torreta":MAX_PER_CLASS},"veyrathi"))
        self.assertLessEqual(len(huge["rounds"]),MAX_ROUNDS)

    def test_race_catalog(self):
        catalog=json.loads(Path(__file__).with_name("races-draft.json").read_text())
        self.assertEqual(RACE_SHIELD,{r["id"]:round(r["modifiers"]["shield"]*100) for r in catalog["races"]})

    @unittest.skipUnless(os.environ.get("DATABASE_URL"),"Disposable PostgreSQL required for parity")
    def test_database_catalog(self):
        import psycopg
        with psycopg.connect(os.environ["DATABASE_URL"]) as c:
            rows=c.execute("SELECT unit_id,category,attack,hull,shield FROM nova.unit_catalog").fetchall()
        self.assertEqual(CATALOG,{row[0]:tuple(row[1:]) for row in rows})

if __name__=="__main__":
    unittest.main(verbosity=2)
