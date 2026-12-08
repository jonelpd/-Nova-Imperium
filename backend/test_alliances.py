"""Alliance lifecycle, permission and concurrency checks on disposable DB."""
import os
import unittest
import uuid
import concurrent.futures
import psycopg
from test_onboarding import URL,request
from unittest.mock import patch

class AllianceTests(unittest.TestCase):
    def test_alliances(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-alliance','CI Alliance') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        ids={}
        for token in ("alice","bob","load-1","load-2"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Alliance "+token})
            self.assertEqual(status,200,data)
            ids[token]=data["empire"]["empire_id"]
        def order(kind,**kwargs):
            return {"kind":"alliance_"+kind,"requestId":str(uuid.uuid4()),**kwargs}
        def send(token,b,owner=None):
            return request("POST",f"/v1/empires/{ids[owner or token]}/commands",token,b)
        def own(token):
            status,data=request("GET",f"/v1/empires/{ids[token]}/alliance",token)
            self.assertEqual(status,200,data)
            return data
        create=order("create",name="Nova Union",tag="NOVA")
        with patch.dict(os.environ,{"NOVA_ALLIANCE_ENABLED":"0"}):
            self.assertEqual(send("alice",create)[0],403)
        with patch.dict(os.environ,{"NOVA_ALLIANCE_ENABLED":"1"}):
            self.assertEqual(send("bob",create,"alice")[0],404)
            self.assertEqual(send("alice",{**create,"tag":"bad"})[0],400)
            result=send("alice",create)
            self.assertEqual(result[0],200,result)
            self.assertEqual(send("alice",create),result)
            aid=result[1]["alliance"]["allianceId"]
            self.assertEqual(send("bob",order("create",name="nova union",tag="OTHER"))[0],409)
            self.assertEqual(send("alice",order("leave"))[0],409)
            self.assertEqual(request("GET",f"/v1/empires/{ids['alice']}/alliance","bob")[0],404)
            route=f"/v1/universes/{u}/alliances"
            self.assertEqual(request("GET",route,"load-3")[0],404)
            self.assertEqual(request("GET",route,"bob")[1]["alliances"][0]["memberCount"],1)
            apply=order("apply",allianceId=aid)
            self.assertEqual(send("bob",apply)[0],200)
            self.assertEqual(own("bob")["application"]["allianceId"],aid)
            self.assertEqual(send("bob",order("apply",allianceId=aid))[0],409)
            self.assertEqual(len(own("alice")["alliance"]["applications"]),1)
            accept=order("accept",empireId=ids["bob"])
            self.assertEqual(send("load-1",accept)[0],409)
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                results=list(pool.map(lambda _:send("alice",accept),range(2)))
            self.assertTrue(any(r[0]==200 for r in results),results)
            success=next(r for r in results if r[0]==200)
            self.assertEqual(send("alice",accept),success)
            self.assertEqual(own("bob")["alliance"]["role"],"member")
            self.assertIsNone(own("bob")["application"])
            self.assertEqual(send("load-1",order("apply",allianceId=aid))[0],200)
            self.assertEqual(own("bob")["alliance"]["applications"],[])
            self.assertEqual(send("bob",order("accept",empireId=ids["load-1"]))[0],403)
            self.assertEqual(send("alice",order("promote",empireId=ids["bob"]))[0],200)
            self.assertEqual(own("bob")["alliance"]["role"],"officer")
            self.assertEqual(send("bob",order("accept",empireId=ids["load-1"]))[0],200)
            self.assertEqual(send("bob",order("kick",empireId=ids["load-1"]))[0],403)
            self.assertEqual(send("load-2",order("apply",allianceId=aid))[0],200)
            self.assertEqual(send("load-2",order("withdraw"))[0],200)
            self.assertEqual(send("load-2",order("apply",allianceId=aid))[0],200)
            self.assertEqual(send("bob",order("reject",empireId=ids["load-2"]))[0],200)
            self.assertIsNone(own("load-2")["application"])
            self.assertEqual(send("alice",order("disband"))[0],409)
            self.assertEqual(send("alice",order("demote",empireId=ids["bob"]))[0],200)
            self.assertEqual(send("alice",order("transfer",empireId=ids["bob"]))[0],200)
            self.assertEqual(own("bob")["alliance"]["role"],"leader")
            self.assertEqual(own("alice")["alliance"]["role"],"member")
            self.assertEqual(send("bob",order("kick",empireId=ids["load-1"]))[0],200)
            self.assertIsNone(own("load-1")["alliance"])
        with patch.dict(os.environ,{"NOVA_ALLIANCE_ENABLED":"0"}):
            self.assertEqual(send("alice",order("leave"))[0],200)
            self.assertEqual(send("bob",order("disband"))[0],200)
        self.assertEqual(request("GET",route,"alice")[1]["alliances"],[])
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.alliance_members WHERE universe_id=%s",(u,)).fetchone()[0],0)
            c.execute("SET LOCAL ROLE nova_onboarding")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT * FROM nova.alliance_applications")
            c.rollback()

if __name__=="__main__":
    unittest.main(verbosity=2)
