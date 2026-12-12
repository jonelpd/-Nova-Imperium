"""Alpha 1.8: lunas, sensor phalanx y salto cuántico. Solo BD desechable."""
import unittest
import uuid
import psycopg
from psycopg.types.json import Jsonb
from test_onboarding import URL,request


def universe(slug):
    slug=slug+"-"+uuid.uuid4().hex[:6]
    with psycopg.connect(URL) as c:
        u=c.execute("INSERT INTO nova.universes(slug,name) VALUES(%s,%s) RETURNING id",(slug,slug)).fetchone()[0]
        c.execute("SELECT nova.seed_universe(%s)",(u,))
        c.execute("UPDATE nova.races SET enabled=true WHERE id IN ('aster','veyrathi')")
        c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
    return u


def found(u,token,race="aster"):
    status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":race,"name":"Luna "+token+uuid.uuid4().hex[:4]})
    assert status==200,data
    return data["empire"]["empire_id"],data["empire"]["planet_id"]


def own_planet(u,eid,galaxy=None,system=None):
    with psycopg.connect(URL) as c:
        q="SELECT id FROM nova.planets WHERE universe_id=%s AND owner_id IS NULL"
        args=[u]
        if galaxy: q+=" AND galaxy=%s AND system_no=%s"; args+=[galaxy,system]
        pid=c.execute(q+" ORDER BY id LIMIT 1",args).fetchone()[0]
        c.execute("UPDATE nova.planets SET owner_id=%s WHERE id=%s",(eid,pid))
        c.execute("INSERT INTO nova.economy(planet_id,metal,crystal,hydrogen) VALUES(%s,0,0,0)",(pid,))
    return pid


def give(pid,m=500000,c_=500000,h=500000):
    with psycopg.connect(URL) as c:
        c.execute("UPDATE nova.economy SET metal=%s,crystal=%s,hydrogen=%s,calculated_at=now() WHERE planet_id=%s",(m,c_,h,pid))


def make_moon(u,pid,**levels):
    with psycopg.connect(URL) as c:
        c.execute("INSERT INTO nova.moons(planet_id,universe_id,size_km) VALUES(%s,%s,5000)",(pid,u))
        for k,v in levels.items():
            c.execute(f"UPDATE nova.moons SET {k}_level=%s WHERE planet_id=%s",(v,pid))


def cmd(eid,body,token="alice"):
    return request("POST",f"/v1/empires/{eid}/commands",token,{"requestId":str(uuid.uuid4()),**body})


def state(eid,token="alice"):
    status,data=request("GET",f"/v1/empires/{eid}/state",token)
    assert status==200,data
    return data["empire"]


def battle(u,attacker,target,losses,roll):
    """Simula el informe del atacante tal como lo registra la resolución de un ataque."""
    with psycopg.connect(URL) as c:
        c.execute("SELECT set_config('nova.moon_roll',%s,true)",(str(roll),))
        return c.execute("INSERT INTO nova.reports(universe_id,empire_id,payload) VALUES(%s,%s,%s) RETURNING payload",
            (u,attacker,Jsonb({"kind":"battle","side":"attacker","outcome":"attacker","targetId":str(target),"attacker":{"losses":losses},"defender":{"losses":{}}}))).fetchone()[0]


class MoonTests(unittest.TestCase):
    def test_moon_is_born_from_big_battles(self):
        u=universe("ci-moon-born"); att,_=found(u,"alice"); dfn,dpid=found(u,"bob")
        # Poca chatarra y mala suerte: sin luna, pero se informa de la probabilidad.
        p=battle(u,att,dpid,{"caza":10},99)
        self.assertNotIn("moon",p); self.assertIn("moonChance",p)
        self.assertEqual(state(dfn,"bob")["moons"],[])
        # Gran batalla y tirada favorable: nace la luna, del dueño del planeta.
        p=battle(u,att,dpid,{"fragata":1000},0)
        self.assertTrue(p["moon"]["created"]); self.assertEqual(p["moonChance"],20)
        moons=state(dfn,"bob")["moons"]
        self.assertEqual(len(moons),1); self.assertEqual(moons[0]["planetId"],str(dpid)); self.assertEqual(moons[0]["base"],0)
        self.assertTrue(2000<=moons[0]["sizeKm"]<=9000)
        self.assertTrue(any(r["payload"]["kind"]=="moon" for r in state(dfn,"bob")["reports"]))
        # Nunca dos lunas en el mismo planeta.
        p=battle(u,att,dpid,{"fragata":1000},0); self.assertNotIn("moon",p)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.moons WHERE planet_id=%s",(dpid,)).fetchone()[0],1)
        # La vista de galaxia muestra la luna a todos.
        with psycopg.connect(URL) as c:
            g,s=c.execute("SELECT galaxy,system_no FROM nova.planets WHERE id=%s",(dpid,)).fetchone()
        status,data=request("GET",f"/v1/universes/{u}/sectors/{g}/{s}","alice")
        self.assertEqual(status,200,data)
        self.assertGreater(next(x for x in data["planets"] if x["planetId"]==str(dpid))["moonKm"],0)

    def test_facilities(self):
        u=universe("ci-moon-build"); eid,pid=found(u,"alice"); make_moon(u,pid); give(pid)
        m=state(eid)["moons"][0]
        self.assertEqual(m["next"]["base"],{"metal":4000,"cristal":8000,"hidrogeno":2000,"seconds":90})
        self.assertEqual(cmd(eid,{"kind":"moon_build","planetId":str(pid),"facility":"phalanx"})[0],409)   # requiere base
        rid=str(uuid.uuid4()); body={"kind":"moon_build","requestId":rid,"planetId":str(pid),"facility":"base"}
        status,data=request("POST",f"/v1/empires/{eid}/commands","alice",body); self.assertEqual(status,200,data)
        self.assertEqual(data["moon_build"]["targetLevel"],1)
        again=request("POST",f"/v1/empires/{eid}/commands","alice",body); self.assertEqual(again,(200,data))      # idempotente
        status,data=cmd(eid,{"kind":"moon_build","planetId":str(pid),"facility":"base"}); self.assertEqual(status,409); self.assertIn("en curso",data["error"])
        self.assertEqual(state(eid)["moons"][0]["upgrade"],"base")
        with psycopg.connect(URL) as c: c.execute("UPDATE nova.moons SET upgrade_due=now()-interval '1 second' WHERE planet_id=%s",(pid,))
        m=state(eid)["moons"][0]; self.assertEqual((m["base"],m["upgrade"]),(1,None))
        self.assertEqual(cmd(eid,{"kind":"moon_build","planetId":str(pid),"facility":"phalanx"})[0],200)
        self.assertEqual(cmd(eid,{"kind":"moon_build","planetId":str(pid),"facility":"gate"})[0],409)       # ocupada
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.moons SET upgrade_due=now()-interval '1 second' WHERE planet_id=%s",(pid,))
            self.assertEqual(c.execute("SELECT base_level,phalanx_level FROM nova.moons WHERE planet_id=%s",(pid,)).fetchone(),(1,0))
        self.assertEqual(cmd(eid,{"kind":"moon_build","planetId":str(pid),"facility":"gate"})[0],409)        # base 2 requerida
        m=state(eid)["moons"][0]; self.assertEqual((m["base"],m["phalanx"],m["phalanxRange"]),(1,1,0))
        give(pid,10,10,10)
        status,data=cmd(eid,{"kind":"moon_build","planetId":str(pid),"facility":"base"}); self.assertEqual(status,409); self.assertIn("insuficientes",data["error"])
        # Validación y propiedad.
        for bad in ({"kind":"moon_build","planetId":str(pid),"facility":"castillo"},{"kind":"moon_build","planetId":"0","facility":"base"},
                    {"kind":"phalanx","planetId":str(pid),"galaxy":9,"system":1},{"kind":"moon_jump","planetId":str(pid),"targetId":str(pid),"fleet":{"caza":1}}):
            self.assertEqual(cmd(eid,bad)[0],400,bad)
        bob,bpid=found(u,"bob")
        self.assertEqual(cmd(bob,{"kind":"moon_build","planetId":str(pid),"facility":"base"},"bob")[0],404)
        self.assertEqual(cmd(eid,{"kind":"moon_build","planetId":str(bpid),"facility":"base"})[0],404)

    def test_phalanx(self):
        u=universe("ci-moon-phalanx"); eid,pid=found(u,"alice"); bob,bpid=found(u,"bob")
        with psycopg.connect(URL) as c:
            g,s=c.execute("SELECT galaxy,system_no FROM nova.planets WHERE id=%s",(bpid,)).fetchone()
        near=s+2 if s<=998 else s-2
        spy=own_planet(u,eid,g,near); make_moon(u,spy,base=1,phalanx=1); give(spy)
        # Bob mueve un transporte entre sus planetas de ese sistema.
        dst=own_planet(u,bob,g,s)
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.inventory VALUES(%s,'carguero',3) ON CONFLICT (planet_id,unit_id) DO UPDATE SET quantity=3",(bpid,))
            c.execute("INSERT INTO nova.research VALUES(%s,'propulsion',1) ON CONFLICT DO NOTHING",(bob,))
        status,data=cmd(bob,{"kind":"transport","planetId":str(bpid),"targetId":str(dst),"quantity":1,"cargo":{"metal":100,"cristal":0,"hidrogeno":0}},"bob")
        self.assertEqual(status,200,data)
        # Nivel 1: alcance 0 sistemas → fuera de rango.
        status,data=cmd(eid,{"kind":"phalanx","planetId":str(spy),"galaxy":g,"system":s}); self.assertEqual(status,409); self.assertIn("alcance",data["error"])
        with psycopg.connect(URL) as c: c.execute("UPDATE nova.moons SET phalanx_level=2 WHERE planet_id=%s",(spy,))   # alcance 3
        status,data=cmd(eid,{"kind":"phalanx","planetId":str(spy),"galaxy":g,"system":s}); self.assertEqual(status,200,data)
        mv=data["phalanx"]["movements"]
        self.assertEqual(len(mv),1); self.assertEqual(mv[0]["kind"],"transport"); self.assertEqual(mv[0]["phase"],"outbound"); self.assertEqual(mv[0]["target"]["system"],s)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT floor(hydrogen) FROM nova.economy WHERE planet_id=%s",(spy,)).fetchone()[0]<=499000,True)
        self.assertTrue(any(r["payload"]["kind"]=="phalanx" for r in state(eid)["reports"]))
        # Otra galaxia: fuera de alcance.
        self.assertEqual(cmd(eid,{"kind":"phalanx","planetId":str(spy),"galaxy":g%5+1,"system":s})[0],409)

    def test_quantum_jump(self):
        u=universe("ci-moon-jump"); eid,a=found(u,"alice"); b=own_planet(u,eid)
        make_moon(u,a,base=2,gate=1); make_moon(u,b,base=2)
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.inventory VALUES(%s,'caza',10) ON CONFLICT (planet_id,unit_id) DO UPDATE SET quantity=10",(a,))
            defence=c.execute("SELECT unit_id FROM nova.unit_catalog WHERE category<>'ship' LIMIT 1").fetchone()[0]
        jump={"kind":"moon_jump","planetId":str(a),"targetId":str(b),"fleet":{"caza":4}}
        status,data=cmd(eid,jump); self.assertEqual(status,409); self.assertIn("Ambas",data["error"])
        with psycopg.connect(URL) as c: c.execute("UPDATE nova.moons SET gate_level=1 WHERE planet_id=%s",(b,))
        self.assertEqual(cmd(eid,{**jump,"fleet":{"caza":40}})[0],409)                                  # naves insuficientes
        self.assertIn(cmd(eid,{**jump,"fleet":{defence:1}})[0],(400,409))                              # defensas no saltan
        status,data=cmd(eid,jump); self.assertEqual(status,200,data); self.assertEqual(data["moon_jump"]["ships"],4)
        with psycopg.connect(URL) as c:
            q=lambda p:c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='caza'",(p,)).fetchone()[0]
            self.assertEqual((q(a),q(b)),(6,4))
        status,data=cmd(eid,jump); self.assertEqual(status,409); self.assertIn("recargando",data["error"])
        self.assertTrue(all(m["gateReadyAt"] for m in state(eid)["moons"]))


if __name__=="__main__":
    unittest.main()
