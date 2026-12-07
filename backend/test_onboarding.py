"""Run exclusively against disposable CI database after schema and role setup."""
import concurrent.futures
from decimal import Decimal
import io
import json
import os
import unittest
import uuid
import psycopg
from psycopg.rows import dict_row
from api import make_app, ApiError

URL=os.environ["DATABASE_URL"]
A=uuid.UUID("00000000-0000-4000-8000-000000000101")
B=uuid.UUID("00000000-0000-4000-8000-000000000102")
def connect():
    c=psycopg.connect(URL,row_factory=dict_row)
    c.execute("SET ROLE nova_onboarding")
    return c
def auth(token):
    if token=="alice": return A
    if token=="bob": return B
    if token.startswith("load-") and token[5:].isdigit() and 0<=int(token[5:])<100:
        return uuid.UUID(int=10000+int(token[5:]))
    raise ApiError(401,"Invalid")
app=make_app(auth,connect)
def request(method,path,token="alice",body=None):
    raw=json.dumps(body).encode() if body is not None else b""
    env={"REQUEST_METHOD":method,"PATH_INFO":path,"wsgi.input":io.BytesIO(raw),"CONTENT_LENGTH":str(len(raw)),"CONTENT_TYPE":"application/json"}
    if token: env["HTTP_AUTHORIZATION"]="Bearer "+token
    result=[]
    response=b"".join(app(env,lambda status,headers:result.append(int(status.split()[0]))))
    return result[0],json.loads(response) if response else None

class TestOnboarding(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with psycopg.connect(URL) as c:
            cls.u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-online','CI online') RETURNING id").fetchone()[0]
            cls.last=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-last','CI last') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(cls.u,))
            c.execute("INSERT INTO nova.planets(universe_id,galaxy,system_no,orbit,planet_type) VALUES(%s,1,1,1,'Terrestre')",(cls.last,))
            c.execute("UPDATE nova.universes SET state='open' WHERE id IN (%s,%s)",(cls.u,cls.last))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
    def test_api_and_concurrency(self):
        def found(token,name,u=None,race="aster"):
            return request("POST","/v1/empires",token,{"universeId":u or self.u,"raceId":race,"name":name})
        self.assertEqual(request("GET","/v1/me/empires",None)[0],401)
        self.assertEqual(request("GET","/v1/me/empires","forged")[0],401)
        self.assertEqual(found("alice","Alice",race="nexari")[0],409)
        self.assertEqual(request("POST","/v1/empires","alice",{"universeId":self.u,"raceId":"aster","name":"Alice","accountId":str(B)})[0],400)
        with concurrent.futures.ThreadPoolExecutor(max_workers=8) as pool:
            jobs=[pool.submit(found,"alice","Alice") for _ in range(4)]+[pool.submit(found,"bob","Bob") for _ in range(4)]
            results=[j.result(timeout=20) for j in jobs]
        self.assertTrue(all(x[0]==200 for x in results),results)
        alice=[x[1]["empire"] for x in results[:4]]
        bob=[x[1]["empire"] for x in results[4:]]
        self.assertEqual(len({x["empire_id"] for x in alice}),1)
        self.assertEqual(len({x["planet_id"] for x in alice}),1)
        self.assertEqual(len({x["empire_id"] for x in bob}),1)
        self.assertNotEqual(alice[0]["planet_id"],bob[0]["planet_id"])
        self.assertEqual(request("GET","/v1/me/empires","alice")[1]["empires"][0]["empire_id"],alice[0]["empire_id"])
        self.assertEqual(len(request("GET","/v1/me/empires","alice")[1]["empires"]),1)
        self.assertEqual(found("alice","Renamed")[0],409)
        aid=alice[0]["empire_id"]; bid=bob[0]["empire_id"]
        code,state=request("GET",f"/v1/empires/{aid}/state","alice")
        self.assertEqual(code,200)
        self.assertEqual(state["economyMode"],"server-projected")
        self.assertEqual(len(state["empire"]["planets"]),1)
        self.assertGreaterEqual(Decimal(state["empire"]["planets"][0]["resources"]["metal"]),Decimal("5000"))
        self.assertEqual(Decimal(state["empire"]["planets"][0]["productionPerHour"]["metal"]),Decimal("132"))
        self.assertEqual(state["empire"]["planets"][0]["buildings"]["solar"],1)
        self.assertEqual(request("GET",f"/v1/empires/{bid}/state","alice")[0],404)
        self.assertEqual(request("GET",f"/v1/empires/{aid}/state","bob")[0],404)
        with connect() as c:
            self.assertEqual(c.execute("SELECT count(*) AS n FROM nova.empires").fetchone()["n"],0)
            c.execute("SELECT set_config('nova.account_id',%s,true)",(str(A),))
            self.assertEqual(c.execute("SELECT count(*) AS n FROM nova.empires").fetchone()["n"],1)
            self.assertEqual(c.execute("SELECT count(*) AS n FROM nova.economy").fetchone()["n"],1)
            self.assertEqual(c.execute("SELECT count(*) AS n FROM nova.buildings").fetchone()["n"],4)
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            jobs=[pool.submit(found,"alice","Last Alice",self.last),pool.submit(found,"bob","Last Bob",self.last)]
            last=[j.result(timeout=20) for j in jobs]
        self.assertEqual(sorted(x[0] for x in last),[200,409],last)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.empires WHERE universe_id=%s",(self.u,)).fetchone()[0],2)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.empires WHERE universe_id=%s",(self.last,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.economy a JOIN nova.planets p ON a.planet_id=p.id WHERE p.universe_id=%s",(self.u,)).fetchone()[0],2)
        with self.assertRaises(psycopg.errors.InsufficientPrivilege):
            with connect() as c:
                c.execute("UPDATE nova.economy SET metal=99999999")
        with psycopg.connect(URL) as c:
            c.execute("CREATE ROLE ci_browser NOLOGIN")
            c.execute("SET ROLE ci_browser")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT * FROM nova.empires")

    def test_batch_100(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-load','CI load') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        def found(i):
            return request("POST","/v1/empires",f"load-{i}",{"universeId":u,"raceId":"aster","name":f"Load Empire {i}"})
        with concurrent.futures.ThreadPoolExecutor(max_workers=16) as pool:
            result=list(pool.map(found,range(100)))
        self.assertTrue(all(x[0]==200 for x in result),[x for x in result if x[0]!=200])
        self.assertEqual(len({x[1]["empire"]["planet_id"] for x in result}),100)
        self.assertEqual(len({x[1]["empire"]["empire_id"] for x in result}),100)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.empires WHERE universe_id=%s",(u,)).fetchone()[0],100)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.economy a JOIN nova.planets p ON p.id=a.planet_id WHERE p.universe_id=%s",(u,)).fetchone()[0],100)
        print("100 distinct empires and homeworlds; max 16 worker threads; mock auth.")

if __name__=="__main__":
    unittest.main(verbosity=2)
