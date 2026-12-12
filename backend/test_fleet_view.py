"""Vista de flotas: coordenadas en misiones propias y flotas hostiles entrantes. Solo base de datos desechable."""
import os
import unittest
import uuid
import psycopg
from psycopg.rows import dict_row
from battle_worker import process_due
from test_onboarding import URL,request
from unittest.mock import patch

class FleetViewTests(unittest.TestCase):
    def test_coordinates_and_incoming(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-fleet-view','CI flotas') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires={}
        for token in ("load-71","load-72"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Vista "+token})
            self.assertEqual(status,200,data)
            empires[token]=data["empire"]
        a,d=empires["load-71"],empires["load-72"]
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.inventory VALUES(%s,'fragata',7),(%s,'caza',3)",(a["planet_id"],a["planet_id"]))
            c.execute("INSERT INTO nova.research VALUES(%s,'armamento',1),(%s,'propulsion',1)",(a["empire_id"],a["empire_id"]))
            c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 day' WHERE id IN (%s,%s)",(a["empire_id"],d["empire_id"]))
            tgt=c.execute("SELECT galaxy,system_no,orbit FROM nova.planets WHERE id=%s",(d["planet_id"],)).fetchone()
            org=c.execute("SELECT galaxy,system_no,orbit FROM nova.planets WHERE id=%s",(a["planet_id"],)).fetchone()
        body={"kind":"attack","requestId":str(uuid.uuid4()),"planetId":str(a["planet_id"]),"targetId":str(d["planet_id"]),"fleet":{"fragata":7,"caza":3}}
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1"}):
            status,data=request("POST",f"/v1/empires/{a['empire_id']}/commands","load-71",body)
            self.assertEqual(status,200,data)
        status,mine=request("GET",f"/v1/empires/{a['empire_id']}/state","load-71")
        self.assertEqual(status,200,mine)
        m=mine["empire"]["attacks"][0]
        self.assertEqual((m["target"]["galaxy"],m["target"]["system"],m["target"]["orbit"]),tuple(tgt))
        self.assertEqual((m["origin"]["galaxy"],m["origin"]["system"],m["origin"]["orbit"]),tuple(org))
        self.assertEqual(mine["empire"]["incoming"],[])
        status,theirs=request("GET",f"/v1/empires/{d['empire_id']}/state","load-72")
        self.assertEqual(status,200,theirs)
        inc=theirs["empire"]["incoming"]
        self.assertEqual(len(inc),1)
        self.assertEqual(inc[0]["ships"],10)
        self.assertEqual(inc[0]["target_id"],str(d["planet_id"]))
        self.assertEqual((inc[0]["origin"]["galaxy"],inc[0]["origin"]["system"],inc[0]["origin"]["orbit"]),tuple(org))
        # Sin identidad del atacante, composición ni identificadores de misión ajenos.
        self.assertEqual(set(inc[0]),{"arrive_at","target_id","origin","target","ships","conquest"})
        # Resolver la batalla para no dejar ataques pendientes a otras pruebas.
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.economy SET calculated_at=now()-interval '10 seconds' WHERE planet_id=%s",(d["planet_id"],))
            c.execute("UPDATE nova.attacks SET arrive_at=now()-interval '2 seconds',return_at=now()-interval '1 second' WHERE empire_id=%s",(a["empire_id"],))
            c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='attack_arrival' THEN interval '2 seconds' ELSE interval '1 second' END WHERE empire_id=%s AND kind LIKE 'attack%%'",(a["empire_id"],))
        self.assertEqual(process_due(lambda:psycopg.connect(URL,row_factory=dict_row)),1)

if __name__=="__main__":
    unittest.main(verbosity=2)
