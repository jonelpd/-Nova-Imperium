"""Alpha 2.0: mensajería entre jugadores. Solo BD desechable."""
import io
import json
import os
import unittest
import uuid
import psycopg
from test_onboarding import URL,app,request


def get(path,query,token):
    env={"REQUEST_METHOD":"GET","PATH_INFO":path,"QUERY_STRING":query,"wsgi.input":io.BytesIO(b""),"CONTENT_LENGTH":"0","HTTP_AUTHORIZATION":"Bearer "+token}
    result=[]
    raw=b"".join(app(env,lambda status,headers:result.append(int(status.split()[0]))))
    return result[0],json.loads(raw) if raw else None


def world(slug):
    slug=slug+"-"+uuid.uuid4().hex[:6]
    with psycopg.connect(URL) as c:
        u=c.execute("INSERT INTO nova.universes(slug,name) VALUES(%s,%s) RETURNING id",(slug,slug)).fetchone()[0]
        c.execute("SELECT nova.seed_universe(%s)",(u,))
        c.execute("UPDATE nova.races SET enabled=true WHERE id IN ('aster','veyrathi')")
        c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
    names={}
    for token,race in (("alice","aster"),("bob","veyrathi")):
        name=("Orion " if token=="alice" else "Lyra ")+uuid.uuid4().hex[:5]
        status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":race,"name":name})
        assert status==200,data
        names[token]=(data["empire"]["empire_id"],name)
    return u,names


def send(eid,to,subject="Hola",body="Saludos, vecino.",token="alice",rid=None,**extra):
    payload={"requestId":rid or str(uuid.uuid4()),"kind":"message_send","subject":subject,"body":body,**extra}
    if to is not None: payload["to"]=to
    return request("POST",f"/v1/empires/{eid}/commands",token,payload)


def cmd(eid,token,**body):
    return request("POST",f"/v1/empires/{eid}/commands",token,{"requestId":str(uuid.uuid4()),**body})


def box(eid,token,folder="inbox",before=None):
    q="folder="+folder+("&before="+before if before else "")
    status,data=get(f"/v1/empires/{eid}/messages",q,token)
    assert status==200,data
    return data["messages"]


class MessageTests(unittest.TestCase):
    def test_send_read_reply_delete(self):
        _,n=world("ci-msg-a"); (a,an),(b,bn)=n["alice"],n["bob"]
        rid=str(uuid.uuid4())
        status,data=send(a,bn.upper(),"Tratado","Línea 1\r\nLínea 2  ",rid=rid)          # nombre sin distinguir mayúsculas
        self.assertEqual(status,200,data)
        again=send(a,bn,"Tratado","Línea 1\r\nLínea 2  ",rid=rid); self.assertEqual(again,(200,data))   # idempotente
        inbox=box(b,"bob"); self.assertEqual(len(inbox),1)
        m=inbox[0]; self.assertEqual((m["from"],m["to"],m["subject"],m["body"],m["read"]),(an,bn,"Tratado","Línea 1\nLínea 2",False))
        status,data=request("GET",f"/v1/empires/{b}/state","bob"); self.assertEqual(data["empire"]["messages"]["unread"],1)
        self.assertEqual(data["empire"]["messages"]["latest"]["from"],an)
        self.assertEqual(cmd(b,"bob",kind="message_read",ids=[m["id"]])[0],200)
        self.assertTrue(box(b,"bob")[0]["read"])
        self.assertEqual(request("GET",f"/v1/empires/{b}/state","bob")[1]["empire"]["messages"]["unread"],0)
        self.assertEqual(len(box(a,"alice","sent")),1); self.assertEqual(box(a,"alice"),[])
        # El remitente no puede marcar como leído su propio envío ni leer el buzón ajeno.
        self.assertEqual(cmd(a,"alice",kind="message_read",ids=[m["id"]])[1]["message_read"]["read"],0)
        self.assertEqual(get(f"/v1/empires/{b}/messages","folder=inbox","alice")[0],404)
        # Cada lado borra su copia.
        self.assertEqual(cmd(b,"bob",kind="message_delete",id=m["id"])[0],200); self.assertEqual(box(b,"bob"),[])
        self.assertEqual(len(box(a,"alice","sent")),1)
        self.assertEqual(cmd(a,"alice",kind="message_delete",id=m["id"])[0],200)
        with psycopg.connect(URL) as c:
            self.assertEqual(c.execute("SELECT count(*) FROM nova.messages WHERE id=%s",(int(m["id"]),)).fetchone()[0],0)
        self.assertEqual(cmd(a,"alice",kind="message_delete",id=m["id"])[0],404)

    def test_validation_and_limits(self):
        _,n=world("ci-msg-b"); (a,an),(b,bn)=n["alice"],n["bob"]
        self.assertEqual(send(a,"Nadie Existe")[0],404)
        self.assertEqual(send(a,an)[0],404)                                    # a uno mismo no
        for bad in ({"subject":""},{"subject":"x"*81},{"body":""},{"body":"x"*2001},{"subject":"a\x07b"},{"body":"a\x00b"}):
            args={"subject":"Hola","body":"Texto",**bad}
            self.assertEqual(send(a,bn,args["subject"],args["body"])[0],400,bad)
        self.assertEqual(send(a,bn,extra=1)[0],400)
        self.assertEqual(send(a,None,channel="alliance")[0],403)               # alianzas desactivadas en la API
        self.assertEqual(get(f"/v1/empires/{a}/messages","folder=spam",'alice')[0],400)
        self.assertEqual(get(f"/v1/empires/{a}/messages","folder=inbox&folder=sent",'alice')[0],400)
        # 10 por minuto
        for i in range(10): self.assertEqual(send(a,bn,f"Spam {i}")[0],200)
        status,data=send(a,bn,"Uno más"); self.assertEqual(status,429); self.assertIn("demasiados",data["error"])
        # Paginación del buzón (30 por página)
        def age():
            with psycopg.connect(URL) as c:
                c.execute("UPDATE nova.messages SET created_at=created_at-interval '2 minutes' WHERE sender_id=%s",(a,))
        for batch in (10,10,5):
            age()
            for i in range(batch): self.assertEqual(send(a,bn,f"Lote {batch} {i}")[0],200)
        first=box(b,"bob"); self.assertEqual(len(first),30)
        rest=box(b,"bob",before=first[-1]["id"]); self.assertEqual(len(rest),5)

    def test_block(self):
        _,n=world("ci-msg-c"); (a,an),(b,bn)=n["alice"],n["bob"]
        send(a,bn,"Antes"); self.assertEqual(len(box(b,"bob")),1)
        status,data=cmd(b,"bob",kind="message_block",name=an,blocked=True); self.assertEqual(status,200,data)
        self.assertEqual(box(b,"bob"),[])                                       # lo anterior también se oculta
        status,_=send(a,bn,"Después"); self.assertEqual(status,200)             # el remitente no sabe que está bloqueado
        self.assertEqual(box(b,"bob"),[]); self.assertEqual(request("GET",f"/v1/empires/{b}/state","bob")[1]["empire"]["messages"]["unread"],0)
        self.assertEqual(request("GET",f"/v1/empires/{b}/state","bob")[1]["empire"]["messages"]["blocked"],[an])
        self.assertEqual(len(box(a,"alice","sent")),2)
        self.assertEqual(cmd(b,"bob",kind="message_block",name=an,blocked=False)[0],200)
        send(a,bn,"Reconciliación"); self.assertEqual([m["subject"] for m in box(b,"bob")],["Reconciliación"])

    def test_alliance_channel(self):
        _,n=world("ci-msg-d"); (a,an),(b,bn)=n["alice"],n["bob"]
        os.environ["NOVA_ALLIANCE_ENABLED"]="1"
        try:
            self.assertEqual(send(a,None,channel="alliance")[0],409)             # sin alianza
            with psycopg.connect(URL) as c:
                u=c.execute("SELECT universe_id FROM nova.empires WHERE id=%s",(a,)).fetchone()[0]
                al=c.execute("INSERT INTO nova.alliances(universe_id,name,tag) VALUES(%s,%s,%s) RETURNING id",(u,"Liga "+uuid.uuid4().hex[:4],"L"+uuid.uuid4().hex[:3].upper())).fetchone()[0]
                c.execute("INSERT INTO nova.alliance_members(universe_id,alliance_id,empire_id,role) VALUES(%s,%s,%s,'leader'),(%s,%s,%s,'member')",(u,al,a,u,al,b))
            self.assertEqual(send(a,None,"Reunión","Atacamos al amanecer",channel="alliance")[0],200)
            self.assertEqual([m["subject"] for m in box(b,"bob","alliance")],["Reunión"])
            self.assertEqual(box(b,"bob"),[])                                       # no entra en el buzón privado
        finally:
            os.environ.pop("NOVA_ALLIANCE_ENABLED",None)


if __name__=="__main__":
    unittest.main()
