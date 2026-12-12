"""Alpha 1.3: investigación por niveles e identidad económica por raza. Solo BD desechable."""
import unittest
import uuid
from decimal import Decimal
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker
from combat import Force,resolve_battle,tech_levels,_prepare


def empire(slug,race,token):
    with psycopg.connect(URL) as c:
        u=c.execute("INSERT INTO nova.universes(slug,name) VALUES(%s,%s) RETURNING id",(slug,slug)).fetchone()[0]
        c.execute("SELECT nova.seed_universe(%s)",(u,))
        c.execute("UPDATE nova.races SET enabled=true WHERE id=%s",(race,))
        c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
    status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":race,"name":"Niveles "+race})
    assert status==200,data
    return data["empire"]["empire_id"],data["empire"]["planet_id"]


def finish_events(eid):
    with psycopg.connect(URL) as c:
        c.execute("UPDATE nova.economy SET calculated_at=least(calculated_at,now()-interval '2 hours') WHERE planet_id IN (SELECT id FROM nova.planets WHERE owner_id=%s)",(eid,))
        c.execute("UPDATE nova.events SET due_at=now()-interval '1 hour' WHERE empire_id=%s AND completed_at IS NULL",(eid,))
    Worker(lambda:psycopg.connect(URL,row_factory=dict_row)).once()


class ResearchLevelTests(unittest.TestCase):
    def test_levels_cost_effect_and_limits(self):
        eid,pid=empire("ci-levels","aster","alice")
        path=f"/v1/empires/{eid}/commands"
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.buildings VALUES(%s,'laboratorio',1) ON CONFLICT DO NOTHING",(pid,))
            c.execute("UPDATE nova.buildings SET level=1 WHERE planet_id=%s AND building_id='laboratorio'",(pid,))
            c.execute("UPDATE nova.economy SET metal=90000,crystal=90000,hydrogen=90000,calculated_at=now() WHERE planet_id=%s",(pid,))
        res=lambda tech:request("POST",path,"alice",{"requestId":str(uuid.uuid4()),"kind":"research","planetId":str(pid),"techId":tech})
        levels=[]
        for expected in (1,2,3):
            if expected==3:
                # El nivel 3 exige laboratorio 1+(3-1)//2=2.
                status,data=res("energia"); self.assertEqual(status,409,data)
                with psycopg.connect(URL) as c:
                    c.execute("UPDATE nova.buildings SET level=2 WHERE planet_id=%s AND building_id='laboratorio'",(pid,))
            status,data=res("energia"); self.assertEqual(status,200,data)
            job=data["research"]; levels.append(job)
            self.assertEqual(job["targetLevel"],expected)
            finish_events(eid)
        # Coste ×2 y duración ×1,5 por nivel.
        self.assertEqual([int(j["cost"]["metal"]) for j in levels],[350,700,1400])
        self.assertLess(levels[0]["durationSeconds"],levels[1]["durationSeconds"])
        self.assertLess(levels[1]["durationSeconds"],levels[2]["durationSeconds"])
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT level FROM nova.research WHERE empire_id=%s AND tech_id='energia'",(eid,)).fetchone()[0],3)
            self.assertEqual(c.execute("SELECT nova.tech_level(%s,'energia')",(eid,)).fetchone()[0],3)
            self.assertEqual(c.execute("SELECT lab FROM nova.research_cost('energia',5)").fetchone()[0],3)
            self.assertIsNone(c.execute("SELECT * FROM nova.research_cost('espionaje',2)").fetchone())
        # Energía nivel 3: +35 % en las centrales.
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.buildings VALUES(%s,'solar',2) ON CONFLICT (planet_id,building_id) DO UPDATE SET level=2",(pid,))
            gen=c.execute("SELECT energy_generated FROM nova.project_economy(%s,now())",(pid,)).fetchone()[0]
        self.assertEqual(Decimal(gen),Decimal("270"))   # 100·2·1,35
        # Espionaje tiene un solo nivel: la segunda petición es «ya investigada».
        status,data=res("espionaje"); self.assertEqual(status,200,data); finish_events(eid)
        status,data=res("espionaje"); self.assertEqual(status,409,data)
        # La API expone los niveles y el catálogo, los máximos y efectos.
        status,data=request("GET",f"/v1/empires/{eid}/state","alice")
        self.assertEqual(data["empire"]["research"]["energia"],3)
        status,cat=request("GET","/v1/catalog","alice")
        energia=next(t for t in cat["technologies"] if t["tech_id"]=="energia")
        self.assertEqual((energia["max_level"],float(energia["factor"])),(12,2.0))
        self.assertIn("+25 %",energia["effect"])
        self.assertEqual(len(cat["raceEconomy"]),4)

    def test_fleet_speed_scales_with_levels(self):
        eid,pid=empire("ci-speed","aster","alice")
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.research VALUES(%s,'impulsos',3),(%s,'hiperespacio',2),(%s,'propulsion',4)",(eid,eid,eid))
            defs=[r[0] for r in c.execute("SELECT pg_get_functiondef(p.oid) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='nova' AND p.proname IN ('queue_transport','queue_attack_mode','queue_spy','queue_colonization','queue_recycle')").fetchall()]
            for d in defs:
                self.assertIn("nova.tech_level(p_empire,'impulsos')",d)
                self.assertNotRegex(d,r"nova\.research[^;]*\blevel=1\b")
            # 1 + impulsos(.25+.10·3) + hiperespacio(.50+.15·2) + propulsión(.05·3) = 2,50
            speed=c.execute("""SELECT 1+CASE WHEN nova.tech_level(%s,'impulsos')>0 THEN .25+.10*nova.tech_level(%s,'impulsos') ELSE 0 END
              +.05*greatest(0,nova.tech_level(%s,'propulsion')-1)+CASE WHEN nova.tech_level(%s,'hiperespacio')>0 THEN .50+.15*nova.tech_level(%s,'hiperespacio') ELSE 0 END""",(eid,)*5).fetchone()[0]
        self.assertEqual(Decimal(speed),Decimal("2.50"))

    def test_combat_uses_levels(self):
        self.assertEqual(tech_levels(frozenset({"armamento"})),{"armamento":1})
        self.assertEqual(tech_levels({"armamento":3,"escudos":0}),{"armamento":3})
        for bad in ({"armamento":-1},{"nada":1},{"armamento":"2"},["armamento"]):
            with self.assertRaises(ValueError): tech_levels(bad)
        # Nivel 1 en diccionario = conjunto antiguo (ruleset combat-v1 sin cambios).
        old=resolve_battle(Force({"caza":30},"aster",frozenset({"armamento","escudos","blindaje"})),Force({"fragata":12},"aster"))
        new=resolve_battle(Force({"caza":30},"aster",{"armamento":1,"escudos":1,"blindaje":1}),Force({"fragata":12},"aster"))
        self.assertEqual(old,new)
        g=_prepare(Force({"fragata":1},"aster",{"armamento":5,"blindaje":5,"escudos":5}),True)["fragata"]
        self.assertEqual((g["attack"],g["hull"],g["shield"]),(110*150*100,160*150*100,50*160*100))
        # Más niveles ganan una batalla igualada.
        even=resolve_battle(Force({"caza":40},"aster",{"armamento":1}),Force({"caza":40},"aster",{"armamento":1}))
        better=resolve_battle(Force({"caza":40},"aster",{"armamento":6}),Force({"caza":40},"aster",{"armamento":1}))
        self.assertGreater(sum(better["attacker"]["survivors"].values()),sum(even["attacker"]["survivors"].values()))

    def test_battle_snapshot_carries_levels(self):
        with psycopg.connect(URL) as c:
            d=c.execute("SELECT pg_get_functiondef('nova.prepare_attack(uuid,uuid)'::regprocedure)").fetchone()[0]
        self.assertIn("jsonb_object_agg(tech_id,level)",d)
        from battle_worker import _tech
        self.assertEqual(_tech(["armamento"]),frozenset({"armamento"}))
        self.assertEqual(_tech({"armamento":4}),{"armamento":4})


class RaceEconomyTests(unittest.TestCase):
    def test_each_race_has_its_own_economy(self):
        rates={}
        for race in ("aster","veyrathi","kharzul","nexari"):
            token="alice" if race in ("aster","kharzul") else "bob"
            eid,pid=empire("ci-eco-"+race,race,token)
            with psycopg.connect(URL) as c:
                for b in ("metal","cristal","hidrogeno"):
                    c.execute("INSERT INTO nova.buildings VALUES(%s,%s,5) ON CONFLICT (planet_id,building_id) DO UPDATE SET level=5",(pid,b))
                c.execute("INSERT INTO nova.buildings VALUES(%s,'solar',20) ON CONFLICT (planet_id,building_id) DO UPDATE SET level=20",(pid,))
                r=c.execute("SELECT metal_per_hour,crystal_per_hour,hydrogen_per_hour,efficiency FROM nova.project_economy(%s,now())",(pid,)).fetchone()
            self.assertEqual(Decimal(r[3]),1)
            rates[race]=tuple(Decimal(x) for x in r[:3])
        self.assertEqual(rates["aster"],(Decimal("660.000000"),Decimal("440.000000"),Decimal("220.000000")))
        self.assertGreater(rates["veyrathi"][1],rates["aster"][1])      # cristal Veyrathi
        self.assertGreater(rates["kharzul"][0],rates["aster"][0])       # metal Khar'Zul
        self.assertGreater(rates["kharzul"][2],rates["aster"][2])       # hidrógeno Khar'Zul
        self.assertLess(rates["veyrathi"][0],rates["kharzul"][0])
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.race_economy").fetchone()[0],4)


if __name__=="__main__":
    unittest.main(verbosity=2)
