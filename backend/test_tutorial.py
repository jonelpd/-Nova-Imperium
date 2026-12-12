"""Alpha 1.7: tutorial de la primera hora. Solo BD desechable."""
import unittest
import uuid
import psycopg
from test_onboarding import URL,request


def empire(slug,race="aster",token="alice"):
    slug=slug+"-"+uuid.uuid4().hex[:6]
    with psycopg.connect(URL) as c:
        u=c.execute("INSERT INTO nova.universes(slug,name) VALUES(%s,%s) RETURNING id",(slug,slug)).fetchone()[0]
        c.execute("SELECT nova.seed_universe(%s)",(u,))
        c.execute("UPDATE nova.races SET enabled=true WHERE id=%s",(race,))
        c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
    status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":race,"name":"Tut "+race+slug})
    assert status==200,data
    return data["empire"]["empire_id"],data["empire"]["planet_id"]


def claim(eid,step,token="alice"):
    return request("POST",f"/v1/empires/{eid}/commands",token,{"requestId":str(uuid.uuid4()),"kind":"tutorial_claim","step":step})


def stock(pid):
    with psycopg.connect(URL) as c:
        return c.execute("SELECT floor(metal)::bigint,floor(crystal)::bigint,floor(hydrogen)::bigint FROM nova.economy WHERE planet_id=%s",(pid,)).fetchone()


def tutorial(eid,token="alice"):
    status,data=request("GET",f"/v1/empires/{eid}/state",token)
    assert status==200,data
    return data["empire"]["tutorial"]


def set_building(pid,b,level):
    with psycopg.connect(URL) as c:
        c.execute("INSERT INTO nova.buildings VALUES(%s,%s,%s) ON CONFLICT (planet_id,building_id) DO UPDATE SET level=EXCLUDED.level",(pid,b,level))


def set_research(eid,t,level):
    with psycopg.connect(URL) as c:
        c.execute("INSERT INTO nova.research VALUES(%s,%s,%s) ON CONFLICT (empire_id,tech_id) DO UPDATE SET level=EXCLUDED.level",(eid,t,level))


def set_units(pid,u,q):
    with psycopg.connect(URL) as c:
        c.execute("INSERT INTO nova.inventory VALUES(%s,%s,%s) ON CONFLICT (planet_id,unit_id) DO UPDATE SET quantity=EXCLUDED.quantity",(pid,u,q))


class TutorialTests(unittest.TestCase):
    def test_state_and_order(self):
        eid,pid=empire("ci-tut-a")
        t=tutorial(eid)
        self.assertEqual(t["claimed"],[]); self.assertEqual(len(t["steps"]),12)
        self.assertTrue(t["steps"][0]["done"]); self.assertFalse(t["steps"][1]["done"])
        self.assertEqual(t["steps"][1],{"step":2,"goal":"building","target":"metal","level":2,"reward":{"metal":300,"cristal":150,"hidrogeno":0},"done":False})
        self.assertEqual(claim(eid,2)[0],409)                                   # en orden
        before=stock(pid)
        status,data=claim(eid,1); self.assertEqual(status,200,data)
        self.assertEqual(data["tutorial"]["reward"],{"metal":500,"cristal":250,"hidrogeno":0})
        after=stock(pid)
        self.assertGreaterEqual(after[0]-before[0],500); self.assertGreaterEqual(after[1]-before[1],250)
        status,data=claim(eid,1); self.assertEqual(status,409); self.assertIn("cobrada",data["error"])
        status,data=claim(eid,2); self.assertEqual(status,409); self.assertIn("sin cumplir",data["error"])
        set_building(pid,"metal",2)
        self.assertEqual(claim(eid,2)[0],200)
        self.assertEqual(tutorial(eid)["claimed"],[1,2])

    def test_validation_and_ownership(self):
        eid,_=empire("ci-tut-b")
        for body in ({"kind":"tutorial_claim","requestId":str(uuid.uuid4()),"step":0},{"kind":"tutorial_claim","requestId":str(uuid.uuid4()),"step":13},
                     {"kind":"tutorial_claim","requestId":"x","step":1},{"kind":"tutorial_claim","requestId":str(uuid.uuid4()),"step":"1"},
                     {"kind":"tutorial_claim","requestId":str(uuid.uuid4()),"step":1,"extra":1}):
            self.assertEqual(request("POST",f"/v1/empires/{eid}/commands","alice",body)[0],400,body)
        self.assertEqual(claim(eid,1,token="bob")[0],404)                        # otro jugador no puede cobrar

    def test_full_first_hour(self):
        eid,pid=empire("ci-tut-c","veyrathi")
        self.assertEqual(claim(eid,1)[0],200)
        for b in ("metal","solar","cristal","hidrogeno"): set_building(pid,b,2)
        for step in (2,3,4,5): self.assertEqual(claim(eid,step)[0],200,step)
        set_building(pid,"laboratorio",1); self.assertEqual(claim(eid,6)[0],200)
        set_research(eid,"energia",1); self.assertEqual(claim(eid,7)[0],200)
        set_research(eid,"armamento",1); self.assertEqual(claim(eid,8)[0],200)
        set_building(pid,"astillero",1); self.assertEqual(claim(eid,9)[0],200)
        with psycopg.connect(URL) as c:
            light,defence=(c.execute("SELECT unit_id FROM nova.unit_catalog WHERE race_id='veyrathi' AND role=%s",(r,)).fetchone()[0] for r in ("ligera","defensa_ataque"))
        self.assertEqual(claim(eid,10)[0],409)
        set_units(pid,light,3); self.assertEqual(claim(eid,10)[0],200)
        set_units(pid,defence,1); self.assertEqual(claim(eid,11)[0],200)
        self.assertEqual(claim(eid,12)[0],409)
        set_research(eid,"propulsion",1)
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.economy SET hydrogen=20000,calculated_at=now() WHERE planet_id=%s",(pid,))
        status,data=request("POST",f"/v1/empires/{eid}/commands","alice",{"requestId":str(uuid.uuid4()),"kind":"expedition","planetId":str(pid),"galaxy":1,"system":5,"fleet":{light:2},"explore":1})
        self.assertEqual(status,200,data)
        status,data=claim(eid,12); self.assertEqual(status,200,data)
        t=tutorial(eid); self.assertEqual(t["claimed"],list(range(1,13)))
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.tutorial_claims WHERE empire_id=%s",(eid,)).fetchone()[0],12)

    def test_reward_respects_storage(self):
        eid,pid=empire("ci-tut-d","kharzul")
        with psycopg.connect(URL) as c:
            cap=c.execute("SELECT storage_capacity FROM nova.project_economy(%s,now())",(pid,)).fetchone()[0]
            c.execute("UPDATE nova.economy SET metal=%s,crystal=%s,calculated_at=now() WHERE planet_id=%s",(cap,cap-100,pid))
        status,data=claim(eid,1); self.assertEqual(status,200,data)
        self.assertTrue(data["tutorial"]["capped"])
        self.assertEqual(data["tutorial"]["reward"]["metal"],0); self.assertLessEqual(data["tutorial"]["reward"]["cristal"],100)


if __name__=="__main__":
    unittest.main()
