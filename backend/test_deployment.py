"""Deployment smoke using real restricted login roles in disposable CI only."""
import os
import psycopg
from psycopg.rows import dict_row
from api import make_app
from worker import Worker
from test_onboarding import auth
import io,json
def api_conn():
    return psycopg.connect(os.environ["NOVA_CI_API_URL"],row_factory=dict_row)
def worker_conn():
    return psycopg.connect(os.environ["NOVA_CI_WORKER_URL"],row_factory=dict_row)
def call(method,path,body=None):
    raw=json.dumps(body).encode() if body is not None else b""
    result=[]
    app=make_app(auth,api_conn)
    env={"REQUEST_METHOD":method,"PATH_INFO":path,"HTTP_AUTHORIZATION":"Bearer alice","wsgi.input":io.BytesIO(raw),"CONTENT_LENGTH":str(len(raw)),"CONTENT_TYPE":"application/json"}
    data=b"".join(app(env,lambda status,headers:result.append(int(status.split()[0]))))
    assert result==[200],(result,data)
    return json.loads(data)
with psycopg.connect(os.environ["DATABASE_URL"]) as c:
    u=c.execute("SELECT id FROM nova.universes WHERE slug='alpha-privada'").fetchone()[0]
    assert c.execute("SELECT count(*) FROM nova.planets WHERE universe_id=%s",(u,)).fetchone()[0]==50356
    c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
    c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
with api_conn() as c:
    assert c.execute("SELECT current_user").fetchone()["current_user"]=="nova_api"
    assert not c.execute("SELECT pg_has_role(current_user,'nova_battle_worker','MEMBER') AS allowed").fetchone()["allowed"]
    assert c.execute("SELECT count(*) AS n FROM nova.empires").fetchone()["n"]==0
result=call("POST","/v1/empires",{"universeId":u,"raceId":"aster","name":"Deployment smoke"})["empire"]
state=call("GET","/v1/empires/"+result["empire_id"]+"/state")
assert len(state["empire"]["planets"])==1
with worker_conn() as c:
    assert c.execute("SELECT current_user").fetchone()["current_user"]=="nova_worker"
    assert not c.execute("SELECT has_schema_privilege(current_user,'nova','USAGE') AS direct").fetchone()["direct"]
assert Worker(worker_conn).once()["failed"]==0
print("Restricted runtime login smoke passed")
