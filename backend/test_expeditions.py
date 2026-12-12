"""Alpha 1.5: expediciones al espacio profundo. Solo BD desechable."""
import unittest
import uuid
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker


def empire(slug,race,token):
    with psycopg.connect(URL) as c:
        u=c.execute("INSERT INTO nova.universes(slug,name) VALUES(%s,%s) RETURNING id",(slug,slug)).fetchone()[0]
        c.execute("SELECT nova.seed_universe(%s)",(u,))
        c.execute("UPDATE nova.races SET enabled=true WHERE id=%s",(race,))
        c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
    status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":race,"name":"Exp "+race+slug})
    assert status==200,data
    eid,pid=data["empire"]["empire_id"],data["empire"]["planet_id"]
    with psycopg.connect(URL) as c:
        c.execute("INSERT INTO nova.research VALUES(%s,'propulsion',3) ON CONFLICT (empire_id,tech_id) DO UPDATE SET level=3",(eid,))
        c.execute("UPDATE nova.economy SET metal=50000,crystal=50000,hydrogen=50000,calculated_at=now() WHERE planet_id=%s",(pid,))
    return eid,pid


def stock(pid,units):
    with psycopg.connect(URL) as c:
        for u,q in units.items():
            c.execute("INSERT INTO nova.inventory VALUES(%s,%s,%s) ON CONFLICT (planet_id,unit_id) DO UPDATE SET quantity=EXCLUDED.quantity",(pid,u,q))


def run_events(eid,roll=None):
    """Adelanta los eventos pendientes y los procesa con el worker (con una tirada fija si se indica)."""
    with psycopg.connect(URL) as c:
        c.execute("UPDATE nova.economy SET calculated_at=least(calculated_at,now()-interval '2 hours') WHERE planet_id IN (SELECT id FROM nova.planets WHERE owner_id=%s)",(eid,))
        c.execute("UPDATE nova.events SET due_at=now()-interval '1 hour' WHERE empire_id=%s AND completed_at IS NULL",(eid,))
    if roll is None: Worker(lambda:psycopg.connect(URL,row_factory=dict_row)).once()
    else: worker_with_roll(roll)


def worker_with_roll(roll):
    def factory():
        conn=psycopg.connect(URL,row_factory=dict_row)
        conn.execute("SELECT set_config('nova.expedition_roll',%s,false)",(str(roll),))
        return conn
    Worker(factory).once()


def roll_for(race,explore,outcome):
    with psycopg.connect(URL) as c:
        for i in range(1000):
            r=(i+.5)/1000
            if c.execute("SELECT nova.expedition_outcome(%s,%s,%s)",(race,explore,r)).fetchone()[0]==outcome: return r
    raise AssertionError(outcome)


def reports(eid,kind):
    with psycopg.connect(URL) as c:
        return [r[0] for r in c.execute("SELECT payload FROM nova.reports WHERE empire_id=%s AND payload->>'kind'=%s ORDER BY id",(eid,kind)).fetchall()]


def inv(pid,unit):
    with psycopg.connect(URL) as c:
        r=c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id=%s",(pid,unit)).fetchone()
        return r[0] if r else 0


def send(eid,pid,fleet,explore=1,token="alice",galaxy=1,system=5):
    return request("POST",f"/v1/empires/{eid}/commands",token,{"requestId":str(uuid.uuid4()),"kind":"expedition","planetId":str(pid),"galaxy":galaxy,"system":system,"fleet":fleet,"explore":explore})


class ExpeditionTests(unittest.TestCase):
    def test_validation_slots_and_fuel(self):
        eid,pid=empire("ci-exp-a","aster","alice")
        stock(pid,{"caza":10,"carguero":5})
        self.assertEqual(send(eid,pid,{"caza":11})[0],409)              # naves insuficientes
        self.assertEqual(send(eid,pid,{"arca":1})[0],400)               # papel no permitido
        self.assertEqual(send(eid,pid,{"caza":1},explore=4)[0],400)
        self.assertEqual(send(eid,pid,{"caza":1},system=1001)[0],400)
        status,data=send(eid,pid,{"caza":4,"carguero":2},explore=2)
        self.assertEqual(status,200,data)
        job=data["expedition"]
        self.assertEqual(job["explore"],2); self.assertGreater(job["fuel"],0)
        self.assertEqual((inv(pid,"caza"),inv(pid,"carguero")),(6,3))
        # Propulsión 3 -> 2 huecos; el tercero se rechaza.
        self.assertEqual(send(eid,pid,{"caza":1})[0],200)
        status,data=send(eid,pid,{"caza":1}); self.assertEqual(status,409,data); self.assertIn("expediciones",data["error"])
        status,state=request("GET",f"/v1/empires/{eid}/state","alice")
        self.assertEqual(len(state["empire"]["expeditions"]),2)
        self.assertEqual(state["empire"]["expedition_slots"],2)
        exp=state["empire"]["expeditions"][0]
        self.assertEqual(exp["target"],{"galaxy":1,"system":5,"orbit":16})
        self.assertIsNone(exp["outcome"])                                  # el resultado no se conoce hasta el final

    def test_resources_come_home(self):
        eid,pid=empire("ci-exp-b","aster","alice")
        stock(pid,{"caza":10,"carguero":5})
        self.assertEqual(send(eid,pid,{"caza":5,"carguero":5})[0],200)
        run_events(eid,roll_for("aster",1,"resources"))
        rep=reports(eid,"expedition")[-1]
        self.assertEqual(rep["outcome"],"resources")
        got=sum(int(v) for v in rep["resources"].values()); self.assertGreater(got,0); self.assertLessEqual(got,5000)
        with psycopg.connect(URL) as c:
            before=c.execute("SELECT metal+crystal+hydrogen FROM nova.project_economy(%s,now())",(pid,)).fetchone()[0]
        run_events(eid)
        back=reports(eid,"expedition_return")[-1]
        self.assertEqual(sum(int(v) for v in back["delivered"].values())+sum(int(v) for v in back["lostCargo"].values()),got)
        self.assertEqual((inv(pid,"caza"),inv(pid,"carguero")),(10,5))

    def test_derelict_ships_join_the_fleet(self):
        eid,pid=empire("ci-exp-c","kharzul","alice")
        stock(pid,{"enjambre":20})
        self.assertEqual(send(eid,pid,{"enjambre":20})[0],200)
        run_events(eid,roll_for("kharzul",1,"ships"))
        rep=reports(eid,"expedition")[-1]
        self.assertEqual(rep["outcome"],"ships"); self.assertTrue(rep["found"])
        run_events(eid)
        total=sum(inv(pid,u) for u in rep["fleet"])
        self.assertEqual(total,sum(rep["fleet"].values()))
        self.assertGreater(total,20)

    def test_pirates_fight_with_replayable_report(self):
        eid,pid=empire("ci-exp-d","aster","alice")
        stock(pid,{"fragata":30,"carguero":4})
        self.assertEqual(send(eid,pid,{"fragata":30,"carguero":4})[0],200)
        run_events(eid,roll_for("aster",1,"pirates"))
        rep=reports(eid,"expedition")[-1]
        self.assertEqual(rep["outcome"],"pirates")
        b=rep["battle"]
        self.assertIn(b["outcome"],("attacker","defender","draw","mutual_destruction"))
        self.assertTrue(1<=len(b["rounds"])<=6)
        self.assertNotEqual(rep["enemy"]["race"],"aster")
        for side in ("attacker","defender"):
            self.assertIn("survivors",b[side]); self.assertIn("losses",b[side])
        # Supervivientes + bajas = flota inicial (formato que reproduce el portal).
        for u,q in {"fragata":30,"carguero":4}.items():
            self.assertEqual(int(b["attacker"]["survivors"].get(u,0))+int(b["attacker"]["losses"].get(u,0)),q)

    def test_black_hole_only_on_long_explorations(self):
        with psycopg.connect(URL) as c:
            outs={c.execute("SELECT nova.expedition_outcome('aster',1,%s)",((i+.5)/2000,)).fetchone()[0] for i in range(2000)}
            self.assertNotIn("blackhole",outs)
            self.assertEqual(len(outs),8)
            outs3={c.execute("SELECT nova.expedition_outcome('aster',3,%s)",((i+.5)/2000,)).fetchone()[0] for i in range(2000)}
            self.assertIn("blackhole",outs3)
        eid,pid=empire("ci-exp-e","nexari","bob")
        stock(pid,{"interceptor":5})
        self.assertEqual(send(eid,pid,{"interceptor":5},explore=3,token="bob")[0],200)
        run_events(eid,roll_for("nexari",3,"blackhole"))
        rep=reports(eid,"expedition")[-1]
        self.assertEqual((rep["outcome"],rep["fleet"],rep["returnAt"]),("blackhole",{},None))
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT phase FROM nova.expeditions WHERE empire_id=%s",(eid,)).fetchone()[0],"lost")
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE empire_id=%s AND kind='expedition_return'",(eid,)).fetchone()[0],0)
        self.assertEqual(inv(pid,"interceptor"),0)

    def test_delay_and_early_change_return_time(self):
        eid,pid=empire("ci-exp-f","veyrathi","bob")
        stock(pid,{"lanza-luz":4})
        self.assertEqual(send(eid,pid,{"lanza-luz":2},token="bob")[0],200)
        self.assertEqual(send(eid,pid,{"lanza-luz":2},token="bob")[0],200)
        with psycopg.connect(URL) as c:
            m1,m2=[r[0] for r in c.execute("SELECT mission_id FROM nova.expeditions WHERE empire_id=%s ORDER BY arrive_at,mission_id",(eid,)).fetchall()]
            c.execute("UPDATE nova.events SET due_at=now()+interval '1 day' WHERE empire_id=%s AND request_id=%s",(eid,m2))
            c.execute("UPDATE nova.economy SET calculated_at=now()-interval '3 hours' WHERE planet_id=%s",(pid,))
        # Resuelve la primera con «retraso» y la segunda con «regreso anticipado».
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.events SET due_at=now()-interval '1 hour' WHERE empire_id=%s AND request_id=%s",(eid,m1))
        worker_with_roll(roll_for("veyrathi",1,"delay"))
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.events SET due_at=now()-interval '1 hour' WHERE empire_id=%s AND request_id=%s AND kind='expedition_event'",(eid,m2))
        worker_with_roll(roll_for("veyrathi",1,"early"))
        with psycopg.connect(URL) as c:
            rows={r[0]:(float(r[1]),r[2]) for r in c.execute("""SELECT x.outcome,extract(epoch FROM x.return_at-ev.completed_at),x.travel_seconds FROM nova.expeditions x
              JOIN nova.events ev ON ev.empire_id=x.empire_id AND ev.request_id=x.mission_id AND ev.kind='expedition_event' WHERE x.empire_id=%s""",(eid,)).fetchall()}
        self.assertGreater(rows["delay"][0],rows["delay"][1]*1.5)
        self.assertLessEqual(rows["early"][0],rows["early"][1]*.5+1)


if __name__=="__main__":
    unittest.main(verbosity=2)
