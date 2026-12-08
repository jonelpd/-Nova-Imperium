"""Diplomacy integration, isolated PostgreSQL only."""
import os
import unittest
import uuid
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from battle_worker import process_due
from worker import Worker
from unittest.mock import patch

class DiplomacyTests(unittest.TestCase):
    def test_diplomacy(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-diplomacy','CI Diplomacy') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        es={}
        for token in ("alice","bob","load-1"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Diplomat "+token})
            self.assertEqual(status,200,data)
            es[token]=data["empire"]
        def send(token,kind,**kwargs):
            return request("POST",f"/v1/empires/{es[token]['empire_id']}/commands",token,{"kind":kind,"requestId":str(uuid.uuid4()),**kwargs})
        with psycopg.connect(URL) as c:
            c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 day' WHERE universe_id=%s",(u,))
            for e in es.values():
                c.execute("INSERT INTO nova.inventory VALUES(%s,'caza',2)",(e["planet_id"],))
                c.execute("INSERT INTO nova.research VALUES(%s,'armamento',1),(%s,'propulsion',1)",(e["empire_id"],e["empire_id"]))
        with patch.dict(os.environ,{"NOVA_ALLIANCE_ENABLED":"1","NOVA_DIPLOMACY_ENABLED":"1","NOVA_PVP_ENABLED":"1"}):
            result=send("alice","alliance_create",name="Alpha Union",tag="ALFA")
            self.assertEqual(result[0],200,result)
            aa=result[1]["alliance"]["allianceId"]
            result=send("bob","alliance_create",name="Beta Union",tag="BETA")
            self.assertEqual(result[0],200,result)
            bb=result[1]["alliance"]["allianceId"]
            self.assertEqual(send("load-1","alliance_apply",allianceId=aa)[0],200)
            self.assertEqual(send("alice","alliance_accept",empireId=es["load-1"]["empire_id"])[0],200)
            def attack(token,target):
                return send(token,"attack",planetId=str(es[token]["planet_id"]),targetId=str(es[target]["planet_id"]),fleet={"caza":1})
            self.assertEqual(attack("alice","load-1")[0],409)
            self.assertEqual(send("load-1","diplomacy_war",allianceId=bb)[0],403)
            # Launch at neutral, then sign a pact before arrival.
            result=attack("alice","bob")
            self.assertEqual(result[0],200,result)
            mid=result[1]["attack"]["missionId"]
            self.assertEqual(send("alice","diplomacy_propose_pact",allianceId=bb)[0],200)
            self.assertEqual(send("alice","diplomacy_accept",allianceId=bb)[0],409)
            self.assertEqual(send("bob","diplomacy_accept",allianceId=aa)[0],200)
            self.assertEqual(attack("bob","alice")[0],409)
            self.assertEqual(send("alice","diplomacy_war",allianceId=bb)[0],409)
            self.assertEqual(send("alice","diplomacy_end_pact",allianceId=bb)[0],409)
            with psycopg.connect(URL) as c:
                c.execute("UPDATE nova.attacks SET arrive_at=now()-interval '2 seconds',return_at=now()-interval '1 second' WHERE mission_id=%s",(mid,))
                c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='attack_arrival' THEN interval '2 seconds' ELSE interval '1 second' END WHERE request_id=%s",(mid,))
            self.assertEqual(send("load-1","alliance_leave")[0],409)
            self.assertEqual(process_due(factory),1)
            Worker(factory).once()
            with psycopg.connect(URL) as c:
                self.assertEqual(c.execute("SELECT payload->>'reason' FROM nova.reports WHERE empire_id=%s ORDER BY id DESC LIMIT 1",(es["alice"]["empire_id"],)).fetchone()[0],"diplomatic_protection")
                self.assertEqual(c.execute("SELECT quantity FROM nova.inventory WHERE planet_id=%s AND unit_id='caza'",(es["alice"]["planet_id"],)).fetchone()[0],2)
                c.execute("UPDATE nova.diplomatic_relations SET changed_at=now()-interval '25 hours' WHERE universe_id=%s",(u,))
            self.assertEqual(send("bob","diplomacy_end_pact",allianceId=aa)[0],200)
            self.assertEqual(send("alice","diplomacy_war",allianceId=bb)[0],200)
            self.assertEqual(send("bob","diplomacy_propose_peace",allianceId=aa)[0],200)
            self.assertEqual(send("alice","diplomacy_accept",allianceId=bb)[0],200)
            self.assertEqual(attack("alice","bob")[0],409)
            status,data=request("GET",f"/v1/empires/{es['alice']['empire_id']}/diplomacy","alice")
            self.assertEqual(status,200,data)
            self.assertEqual(data["relations"][0]["state"],"pact")
            self.assertEqual(request("GET",f"/v1/empires/{es['alice']['empire_id']}/diplomacy","bob")[0],404)
        with factory() as c:
            c.execute("UPDATE nova.ranking_meta SET snapshot_at=now()-interval '6 minutes' WHERE universe_id=%s",(u,))
            c.execute("SET LOCAL ROLE nova_npc_worker")
            self.assertTrue(c.execute("SELECT nova.refresh_ranking(%s) AS ok",(u,)).fetchone()["ok"])
        status,data=request("GET",f"/v1/universes/{u}/alliance-ranking","alice")
        self.assertEqual(status,200,data)
        self.assertEqual([x["tag"] for x in data["entries"]],["ALFA","BETA"])
        self.assertEqual([x["members"] for x in data["entries"]],[2,1])
        self.assertEqual([x["score"] for x in data["entries"]],["2422","1211"])
        with factory() as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT * FROM nova.diplomatic_relations")
            c.rollback()

if __name__=="__main__":
    unittest.main(verbosity=2)
