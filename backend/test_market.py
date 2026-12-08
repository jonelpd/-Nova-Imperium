"""Barter marketplace tests, disposable PostgreSQL only."""
import os
import unittest
import uuid
import concurrent.futures
import psycopg
from psycopg.rows import dict_row
from test_onboarding import URL,request
from unittest.mock import patch

class MarketTests(unittest.TestCase):
    def test_market(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-market','CI Market') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        empires=[]
        for token in ("alice","bob","load-1"):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":"Trader "+token})
            self.assertEqual(status,200,data)
            empires.append(data["empire"])
        aa,bb,cc=empires
        with psycopg.connect(URL) as c:
            for e in empires:
                c.execute("UPDATE nova.buildings SET level=0 WHERE planet_id=%s AND building_id='solar'",(e["planet_id"],))
        def balance(e):
            with psycopg.connect(URL) as c:
                return c.execute("SELECT metal,crystal,hydrogen FROM nova.economy WHERE planet_id=%s",(e["planet_id"],)).fetchone()
        def send(e,token,b):
            return request("POST",f"/v1/empires/{e['empire_id']}/commands",token,b)
        def create(n=500,w=250):
            return {"kind":"market_create","requestId":str(uuid.uuid4()),"giveResource":"metal","giveAmount":n,"wantResource":"cristal","wantAmount":w}
        def action(kind,oid):
            return {"kind":kind,"requestId":str(uuid.uuid4()),"offerId":oid}
        route=f"/v1/universes/{u}/market"
        body=create()
        with patch.dict(os.environ,{"NOVA_MARKET_ENABLED":"0"}):
            self.assertEqual(send(aa,"alice",body)[0],403)
        with patch.dict(os.environ,{"NOVA_MARKET_ENABLED":"1"}):
            self.assertEqual(send(aa,"bob",body)[0],404)
            self.assertEqual(send(aa,"alice",{**body,"giveAmount":True})[0],400)
            self.assertEqual(send(aa,"alice",create(100000))[0],409)
            result=send(aa,"alice",body)
            self.assertEqual(result[0],200,result)
            self.assertEqual(send(aa,"alice",body),result)
            oid=result[1]["market"]["offerId"]
            self.assertEqual(balance(aa),(4500,2500,1000))
            status,data=request("GET",route,"bob")
            self.assertEqual(status,200,data)
            self.assertEqual(len(data["offers"]),1)
            self.assertFalse(data["offers"][0]["own"])
            self.assertEqual(request("GET",route,"load-2")[0],404)
            self.assertEqual(request("GET",route,"alice")[1]["offers"][0]["own"],True)
            self.assertEqual(send(aa,"alice",action("market_accept",oid))[0],404)
            self.assertEqual(send(bb,"bob",action("market_cancel",oid))[0],404)
            # If seller cannot receive payment, both balance changes roll back.
            with psycopg.connect(URL) as c:
                c.execute("UPDATE nova.economy SET crystal=100000 WHERE planet_id=%s",(aa["planet_id"],))
            self.assertEqual(send(bb,"bob",action("market_accept",oid))[0],409)
            self.assertEqual(balance(bb),(5000,2500,1000))
            with psycopg.connect(URL) as c:
                c.execute("UPDATE nova.economy SET crystal=2500 WHERE planet_id=%s",(aa["planet_id"],))
            orders=[(bb,"bob",action("market_accept",oid)),(cc,"load-1",action("market_accept",oid))]
            with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
                results=list(pool.map(lambda x:send(*x),orders))
            self.assertEqual(sum(r[0]==200 for r in results),1,results)
            winner=results.index(next(r for r in results if r[0]==200))
            self.assertEqual(send(*orders[winner]),results[winner])
            self.assertEqual(balance(aa),(4500,2750,1000))
            self.assertEqual(balance(orders[winner][0]),(5500,2250,1000))
            self.assertEqual(balance(orders[1-winner][0]),(5000,2500,1000))
            self.assertEqual(request("GET",route,"alice")[1]["offers"],[])
            result=send(aa,"alice",create(100,50))
            self.assertEqual(result[0],200,result)
            cancel=action("market_cancel",result[1]["market"]["offerId"])
            self.assertEqual(balance(aa),(4400,2750,1000))
        with patch.dict(os.environ,{"NOVA_MARKET_ENABLED":"0"}):
            result=send(aa,"alice",cancel)
            self.assertEqual(result[0],200,result)
            self.assertEqual(send(aa,"alice",cancel),result)
        self.assertEqual(balance(aa),(4500,2750,1000))
        with psycopg.connect(URL,row_factory=dict_row) as c:
            self.assertEqual(c.execute("SELECT count(*) AS n FROM nova.reports WHERE universe_id=%s",(u,)).fetchone()["n"],2)
            c.execute("SET LOCAL ROLE nova_onboarding")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT * FROM nova.market_offers")
            c.rollback()

if __name__=="__main__":
    unittest.main(verbosity=2)
