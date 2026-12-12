"""Run exclusively against disposable CI database after schema and role setup."""
import concurrent.futures
from decimal import Decimal
import io
import json
import os
import unittest
from unittest.mock import patch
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

class TestAlphaAccess(unittest.TestCase):
    def test_alpha_gate_before_db(self):
        def no_db():
            self.fail("Denied request reached the database")
        denied_app=make_app(auth,no_db)
        def call(token):
            result=[]
            env={"REQUEST_METHOD":"GET","PATH_INFO":"/v1/me/empires",
                 "HTTP_AUTHORIZATION":"Bearer "+token}
            b"".join(denied_app(env,lambda status,headers:result.append(int(status.split()[0]))))
            return result[0]
        with patch.dict(os.environ,{"NOVA_ALPHA_ALLOWED_USERS":str(A)}):
            self.assertEqual(call("bob"),403)
            self.assertEqual(call("forged"),401)
        with patch.dict(os.environ,{"NOVA_ALPHA_ALLOWED_USERS":""}):
            self.assertEqual(call("alice"),403)
        with patch.dict(os.environ,{"NOVA_PUBLIC_ACCESS":"1","NOVA_ALPHA_ALLOWED_USERS":""}):
            reached=[]
            def fake_db():
                reached.append(1); raise RuntimeError("stop")
            open_app=make_app(auth,fake_db)
            def call_open(token):
                r=[];env={"REQUEST_METHOD":"GET","PATH_INFO":"/v1/me/empires","HTTP_AUTHORIZATION":"Bearer "+token}
                b"".join(open_app(env,lambda status,headers:r.append(int(status.split()[0]))));return r[0]
            self.assertNotIn(call_open("bob"),(401,403)); self.assertEqual(reached,[1])   # registro público: cualquier cuenta verificada pasa
            self.assertEqual(call_open("forged"),401); self.assertEqual(reached,[1])      # la sesión sigue siendo obligatoria
        with patch.dict(os.environ,{"NOVA_PUBLIC_ACCESS":"yes","NOVA_ALPHA_ALLOWED_USERS":""}):
            self.assertEqual(call("bob"),403)                           # solo el valor exacto "1" abre
        with patch.dict(os.environ,{"NOVA_ALPHA_ALLOWED_USERS":"not-a-uuid"}):
            self.assertEqual(call("alice"),503)
        with patch.dict(os.environ,{"NF_PROJECT_ID":"default"}):
            os.environ.pop("NOVA_ALPHA_ALLOWED_USERS",None)
            self.assertEqual(call("alice"),403)

class TestOnboarding(unittest.TestCase):
    def test_alpha_gate_accepts_listed_user(self):
        with patch.dict(os.environ,{"NOVA_ALPHA_ALLOWED_USERS":str(A)}):
            self.assertEqual(request("GET","/v1/me/empires","alice")[0],200)
            self.assertEqual(request("GET","/v1/me/empires","bob")[0],403)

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
        with connect() as c:
            self.assertEqual(c.execute("UPDATE nova.economy SET metal=99999999").rowcount,0)
        with psycopg.connect(URL) as c:
            c.execute("CREATE ROLE ci_browser NOLOGIN")
            c.execute("SET ROLE ci_browser")
            with self.assertRaises(psycopg.errors.InsufficientPrivilege):
                c.execute("SELECT * FROM nova.empires")

    def test_construction(self):
        def found(token,name):
            return request("POST","/v1/empires",token,{"universeId":u,"raceId":"aster","name":name})[1]["empire"]
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-build','CI build') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        alice=found("alice","Builder Alice"); bob=found("bob","Builder Bob")
        aid=alice["empire_id"]; pid=alice["planet_id"]
        path=f"/v1/empires/{aid}/commands"
        body={"requestId":str(uuid.uuid4()),"kind":"build","planetId":str(pid),"buildingId":"metal"}
        self.assertEqual(request("POST",path,"bob",body)[0],404)
        self.assertEqual(request("POST",path,"alice",{**body,"planetId":str(bob["planet_id"])})[0],404)
        self.assertEqual(request("POST",path,"alice",{**body,"cost":0})[0],400)
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            responses=list(pool.map(lambda _:request("POST",path,"alice",body),range(4)))
        self.assertTrue(all(x==responses[0] for x in responses),responses)
        self.assertEqual(responses[0][0],200)
        self.assertEqual(responses[0][1]["construction"]["cost"],{"metal":"465","cristal":"186"})
        self.assertEqual(request("POST",path,"alice",{**body,"buildingId":"solar"})[0],409)
        self.assertEqual(request("POST",path,"alice",{**body,"requestId":str(uuid.uuid4())})[0],409)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE empire_id=%s",(aid,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE empire_id=%s",(aid,)).fetchone()[0],1)
            self.assertEqual(c.execute("SELECT level FROM nova.buildings WHERE planet_id=%s AND building_id='metal'",(pid,)).fetchone()[0],1)
            balance=c.execute("SELECT metal FROM nova.economy WHERE planet_id=%s",(pid,)).fetchone()[0]
            self.assertTrue(Decimal("4535")<=balance<Decimal("4540"),balance)
            # Simulate two hours before completion and one hour after, no client-controlled time.
            c.execute("UPDATE nova.economy SET metal=1000,crystal=1000,hydrogen=1000,calculated_at=now()-interval '3 hours' WHERE planet_id=%s",(pid,))
            c.execute("UPDATE nova.events SET due_at=now()-interval '1 hour' WHERE empire_id=%s",(aid,))
        state=request("GET",f"/v1/empires/{aid}/state","alice")
        self.assertEqual(state[0],200,state)
        p=state[1]["empire"]["planets"][0]
        self.assertEqual(p["buildings"]["metal"],2)
        self.assertIsNone(p["construction"])
        self.assertTrue(Decimal("1528")<=Decimal(p["resources"]["metal"])<Decimal("1530"),p)
        self.assertEqual(request("GET",f"/v1/empires/{aid}/state","alice")[1]["empire"]["planets"][0]["buildings"]["metal"],2)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.events WHERE empire_id=%s AND completed_at IS NOT NULL",(aid,)).fetchone()[0],1)
            c.execute("UPDATE nova.economy SET metal=0,crystal=0,calculated_at=now() WHERE planet_id=%s",(pid,))
        self.assertEqual(request("POST",path,"alice",{**body,"requestId":str(uuid.uuid4()),"buildingId":"laboratorio"})[0],409)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.commands WHERE empire_id=%s",(aid,)).fetchone()[0],1)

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
