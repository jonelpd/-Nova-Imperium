"""Isolated API and research/worker integration."""
import unittest
import uuid
from decimal import Decimal
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from worker import Worker

class ResearchTests(unittest.TestCase):
    def test_research(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-research','CI Research') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        status,data=request("POST","/v1/empires","alice",{"universeId":u,"raceId":"aster","name":"Research Aster"})
        self.assertEqual(status,200,data)
        e=data["empire"]; eid=e["empire_id"]; pid=e["planet_id"]
        path=f"/v1/empires/{eid}/commands"
        body={"requestId":str(uuid.uuid4()),"kind":"research","planetId":str(pid),"techId":"energia"}
        self.assertEqual(request("POST",path,"alice",body)[0],409)
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.buildings VALUES(%s,'laboratorio',3)",(pid,))
        self.assertEqual(request("POST",path,"alice",{**body,"techId":"hiperespacio"})[0],409)
        self.assertEqual(request("POST",path,"bob",body)[0],404)
        status,data=request("POST",path,"alice",body)
        self.assertEqual(status,200,data)
        self.assertEqual(request("POST",path,"alice",body),(status,data))
        self.assertEqual(request("POST",path,"alice",{**body,"requestId":str(uuid.uuid4())})[0],409)
        self.assertEqual(request("POST",path,"alice",{"requestId":str(uuid.uuid4()),"kind":"build","planetId":str(pid),"buildingId":"metal"})[0],409)
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.economy SET metal=1000,crystal=1000,hydrogen=1000,calculated_at=now()-interval '3 hours' WHERE planet_id=%s",(pid,))
            c.execute("UPDATE nova.events SET due_at=now()-interval '1 hour' WHERE empire_id=%s",(eid,))
            c.execute("UPDATE nova.buildings SET level=4 WHERE planet_id=%s AND building_id='metal'",(pid,))
        Worker(lambda:psycopg.connect(URL,row_factory=dict_row)).once()
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT level FROM nova.research WHERE empire_id=%s AND tech_id='energia'",(eid,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE empire_id=%s",(eid,)).fetchone()[0],1)
        status,data=request("GET",f"/v1/empires/{eid}/state","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(data["empire"]["research"]["energia"],1)
        p=data["empire"]["planets"][0]
        self.assertEqual(Decimal(p["energy"]["generated"]),125)
        self.assertTrue(Decimal(2408)<=Decimal(p["resources"]["metal"])<Decimal(2411),p)
        # Alpha 1.3: una tecnología investigada puede subir de nivel (coste ×2, nivel objetivo 2).
        status,data=request("POST",path,"alice",{**body,"requestId":str(uuid.uuid4())})
        self.assertEqual(status,200,data)
        self.assertEqual(data["research"]["targetLevel"],2)
        self.assertEqual(data["research"]["cost"],{"metal":"700","cristal":"500","hidrogeno":"0"})
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.tech_catalog").fetchone()[0],11)
if __name__=="__main__":
    unittest.main(verbosity=2)
