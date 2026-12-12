"""Nova Imperium onboarding API, deployment candidate; no production service yet.
Run behind HTTPS, bounded workers and gateway rate limits. Never use DB owner credentials.
"""
import json
import logging
import os
import re
import uuid
from urllib.request import Request, urlopen
from urllib.error import HTTPError, URLError
from urllib.parse import urlparse, parse_qs
import psycopg
from psycopg.rows import dict_row
from race_catalog import CAT as RACE_CAT,ROLES as RACE_ROLES,MILITARY as RACE_MILITARY
# Identificadores de naves y defensas de todas las razas; el servidor comprueba que sean de la raza del imperio.
UNIT_IDS=tuple(u[0] for units in RACE_CAT.values() for u in units)
# Naves que pueden formar parte de una flota militar: los 10 escalones militares y la nave de carga de cada raza.
FLEET_IDS=frozenset(u[0] for units in RACE_CAT.values() for role,u in zip(RACE_ROLES,units) if role in RACE_MILITARY or role=="carga")
from psycopg.types.json import Jsonb

log = logging.getLogger(__name__)

class ApiError(Exception):
    def __init__(self, status, message):
        self.status, self.message = status, message

def verify_token(token):
    """Ask configured Auth provider for the user, never trust decoded client claims."""
    base = os.environ.get("SUPABASE_URL", "").rstrip("/")
    key = os.environ.get("SUPABASE_PUBLISHABLE_KEY", "")
    parsed = urlparse(base)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password or parsed.path or parsed.query or parsed.fragment or not key.startswith("sb_publishable_"):
        raise ApiError(503, "Autenticación no configurada")
    req = Request(base + "/auth/v1/user", headers={"apikey": key, "Authorization": "Bearer " + token, "Accept": "application/json"})
    try:
        with urlopen(req, timeout=5) as response:
            user = json.loads(response.read(65536))
        if user.get("is_anonymous") or not user.get("email_confirmed_at"):
            raise ApiError(403, "Se requiere una cuenta de correo verificada")
        return uuid.UUID(user["id"])
    except HTTPError as exc:
        if exc.code in (400,401,403,404):
            raise ApiError(401, "Sesión inválida") from None
        raise ApiError(503, "Autenticación temporalmente no disponible") from None
    except (URLError, TimeoutError, ValueError, KeyError, TypeError):
        raise ApiError(503, "Autenticación temporalmente no disponible") from None

def enforce_alpha_access(account):
    """Fail closed on Northflank until explicit authorized player UUIDs exist.
    NOVA_PUBLIC_ACCESS=1 opens the game to any verified account (verify_token already
    rejects anonymous and unconfirmed users)."""
    if os.environ.get("NOVA_PUBLIC_ACCESS") == "1":
        return
    raw = os.environ.get("NOVA_ALPHA_ALLOWED_USERS")
    if raw is None and not os.environ.get("NF_PROJECT_ID"):
        return
    try:
        allowed = {uuid.UUID(value.strip()) for value in (raw or "").split(",") if value.strip()}
    except ValueError:
        raise ApiError(503, "Lista Alpha no configurada") from None
    if not allowed or account not in allowed:
        raise ApiError(403, "Acceso reservado a jugadores Alpha autorizados")

def db_connect():
    return psycopg.connect(os.environ["DATABASE_URL"], row_factory=dict_row, connect_timeout=5,
                          options="-c statement_timeout=5000 -c lock_timeout=3000")

def unique_json_pairs(pairs):
    out={}
    for key,value in pairs:
        if key in out:
            raise ValueError("Duplicate JSON key")
        out[key]=value
    return out

def reject_json_constant(value):
    raise ValueError("Non-finite JSON number")

def read_json(env):
    if env.get("CONTENT_TYPE", "").split(";")[0].strip().lower() != "application/json":
        raise ApiError(415, "Se requiere JSON")
    try:
        size = int(env.get("CONTENT_LENGTH") or "0")
        if not 0 < size <= 4096:
            raise ApiError(413, "Tamaño de solicitud inválido")
        raw=env["wsgi.input"].read(size)
        if len(raw)!=size:
            raise ValueError("Truncated JSON")
        value = json.loads(raw.decode("utf-8"), object_pairs_hook=unique_json_pairs, parse_constant=reject_json_constant)
        if not isinstance(value, dict):
            raise ValueError()
        return value
    except (ValueError, UnicodeError, RecursionError):
        raise ApiError(400, "JSON inválido") from None

def validate_found(body):
    if set(body) != {"universeId","raceId","name"}:
        raise ApiError(400, "Parámetros inválidos")
    universe, race, name = body["universeId"], body["raceId"], body["name"]
    if type(universe) is not int or not 1 <= universe <= 9223372036854775807:
        raise ApiError(400, "Universo inválido")
    if not isinstance(race,str) or not re.fullmatch(r"[a-z][a-z0-9_]{1,31}",race):
        raise ApiError(400, "Raza inválida")
    if not isinstance(name,str):
        raise ApiError(400, "Nombre inválido")
    name = name.strip()
    if not 3 <= len(name) <= 40 or any(ord(x)<32 or 127<=ord(x)<=159 or 0xD800<=ord(x)<=0xDFFF for x in name):
        raise ApiError(400, "Nombre inválido")
    return universe, race, name


def own_empires(conn, account):
    return conn.execute("""SELECT e.id AS empire_id,e.name,e.race_id,e.universe_id,p.id AS planet_id,
    p.galaxy,p.system_no,p.orbit,e.protection_until
    FROM nova.empires e JOIN nova.planets p ON p.universe_id=e.universe_id AND p.owner_id=e.id AND p.homeworld
    WHERE e.account_id=%s AND NOT e.npc ORDER BY e.universe_id LIMIT 100""",(account,)).fetchall()

def empire_state(conn, account, empire_id):
    if not conn.execute('SELECT id FROM nova.empires WHERE id=%s AND account_id=%s AND NOT npc',(empire_id,account)).fetchone():
        raise ApiError(404,'Imperio no encontrado')
    cutoff=conn.execute('SELECT nova.sync_construction(%s) AS cutoff',(empire_id,)).fetchone()['cutoff']
    # The lock and cutoff remain in effect for the entire snapshot transaction.
    row=conn.execute("""SELECT e.id AS empire_id,e.name,e.race_id,e.universe_id,
      e.protection_until,%s::timestamptz AS server_time,
      COALESCE((SELECT jsonb_agg((to_jsonb(m) - 'empire_id' - 'universe_id' - 'defender_id') || jsonb_build_object('origin_id',m.origin_id::text,'target_id',m.target_id::text,'origin',(SELECT jsonb_build_object('galaxy',op.galaxy,'system',op.system_no,'orbit',op.orbit) FROM nova.planets op WHERE op.id=m.origin_id),'target',(SELECT jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit) FROM nova.planets tp WHERE tp.id=m.target_id)) ORDER BY m.arrive_at,m.mission_id) FROM nova.attacks m WHERE m.empire_id=e.id AND m.phase<>'done'),'[]'::jsonb) AS attacks,
      COALESCE((SELECT jsonb_agg(to_jsonb(m) - 'empire_id' - 'universe_id' || jsonb_build_object('origin_id',m.origin_id::text,'target_id',m.target_id::text,'origin',(SELECT jsonb_build_object('galaxy',op.galaxy,'system',op.system_no,'orbit',op.orbit) FROM nova.planets op WHERE op.id=m.origin_id),'target',(SELECT jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit) FROM nova.planets tp WHERE tp.id=m.target_id)) ORDER BY m.arrive_at,m.mission_id) FROM nova.spy_missions m WHERE m.empire_id=e.id AND m.phase<>'done'),'[]'::jsonb) AS spy_missions,
      -- Flotas hostiles en camino (como en OGame): sin identidad del atacante ni composición, solo coordenadas, hora y número de naves.
      COALESCE((SELECT jsonb_agg(jsonb_build_object('arrive_at',m.arrive_at,'target_id',m.target_id::text,'origin',(SELECT jsonb_build_object('galaxy',op.galaxy,'system',op.system_no,'orbit',op.orbit) FROM nova.planets op WHERE op.id=m.origin_id),'target',(SELECT jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit) FROM nova.planets tp WHERE tp.id=m.target_id),
        'ships',(SELECT COALESCE(sum(f.value::bigint),0) FROM jsonb_each_text(m.fleet) f),'conquest',m.conquest) ORDER BY m.arrive_at,m.target_id)
        FROM nova.attacks m WHERE m.defender_id=e.id AND m.phase='outbound'),'[]'::jsonb) AS incoming,
      (SELECT count(*) FROM nova.explored_systems x WHERE x.empire_id=e.id) AS explored_count,
      COALESCE((SELECT jsonb_agg(to_jsonb(c) - 'empire_id' - 'universe_id' || jsonb_build_object('origin_id',c.origin_id::text,'target_id',c.target_id::text,'origin',(SELECT jsonb_build_object('galaxy',op.galaxy,'system',op.system_no,'orbit',op.orbit) FROM nova.planets op WHERE op.id=c.origin_id),'target',(SELECT jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit) FROM nova.planets tp WHERE tp.id=c.target_id)) ORDER BY c.arrive_at,c.mission_id) FROM nova.colonizations c WHERE c.empire_id=e.id AND c.phase IN ('outbound','returning')),'[]'::jsonb) AS colonizations,
      COALESCE((SELECT jsonb_agg(to_jsonb(t) - 'empire_id' - 'universe_id' || jsonb_build_object('origin_id',t.origin_id::text,'target_id',t.target_id::text,'origin',(SELECT jsonb_build_object('galaxy',op.galaxy,'system',op.system_no,'orbit',op.orbit) FROM nova.planets op WHERE op.id=t.origin_id),'target',(SELECT jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit) FROM nova.planets tp WHERE tp.id=t.target_id)) ORDER BY t.arrive_at,t.mission_id) FROM nova.transports t WHERE t.empire_id=e.id AND t.phase<>'done'),'[]'::jsonb) AS transports,
      COALESCE((SELECT jsonb_agg(to_jsonb(r) - 'empire_id' - 'universe_id' || jsonb_build_object('origin_id',r.origin_id::text,'target_id',r.target_id::text,'origin',(SELECT jsonb_build_object('galaxy',op.galaxy,'system',op.system_no,'orbit',op.orbit) FROM nova.planets op WHERE op.id=r.origin_id),'target',(SELECT jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit) FROM nova.planets tp WHERE tp.id=r.target_id)) ORDER BY r.arrive_at,r.mission_id) FROM nova.recycles r WHERE r.empire_id=e.id AND r.phase<>'done'),'[]'::jsonb) AS recycles,
      -- Expediciones activas: el resultado (outcome) solo existe cuando la flota ya ha explorado.
      COALESCE((SELECT jsonb_agg(jsonb_build_object('mission_id',x.mission_id,'origin_id',x.origin_id::text,'explore',x.explore,'fleet',x.fleet,'sent',x.sent,
        'arrive_at',x.arrive_at,'explore_until',x.explore_until,'return_at',x.return_at,'outcome',x.outcome,'phase',x.phase,'fuel',x.fuel,'travel_seconds',x.travel_seconds,
        'cargo',jsonb_build_object('metal',x.metal,'cristal',x.crystal,'hidrogeno',x.hydrogen),
        'origin',(SELECT jsonb_build_object('galaxy',op.galaxy,'system',op.system_no,'orbit',op.orbit) FROM nova.planets op WHERE op.id=x.origin_id),
        'target',jsonb_build_object('galaxy',x.galaxy,'system',x.system_no,'orbit',16)) ORDER BY x.explore_until,x.mission_id)
        FROM nova.expeditions x WHERE x.empire_id=e.id AND x.phase IN ('outbound','returning')),'[]'::jsonb) AS expeditions,
      nova.expedition_slots(e.id) AS expedition_slots,
      nova.tutorial_status(e.id) AS tutorial,
      nova.moon_status(e.id) AS moons,
      nova.message_summary(e.id) AS messages,
      COALESCE((SELECT jsonb_agg(q ORDER BY q.id DESC) FROM (SELECT id,created_at,payload FROM nova.reports WHERE empire_id=e.id ORDER BY id DESC LIMIT 100) q),'[]'::jsonb) AS reports,
      COALESCE((SELECT jsonb_object_agg(r.tech_id,r.level) FROM nova.research r WHERE r.empire_id=e.id),'{}'::jsonb) AS research,
      (SELECT ev.payload FROM nova.events ev WHERE ev.empire_id=e.id AND ev.kind='research' AND ev.completed_at IS NULL) AS research_job,
      COALESCE((SELECT jsonb_agg(jsonb_build_object(
        'planetId',p.id::text,'galaxy',p.galaxy,'system',p.system_no,'orbit',p.orbit,
        'type',p.planet_type,'homeworld',p.homeworld,
        'resources',jsonb_build_object('metal',a.metal::text,'cristal',a.crystal::text,'hidrogeno',a.hydrogen::text),
        'calculatedAt',a.calculated_at,
        'productionPerHour',jsonb_build_object('metal',a.metal_per_hour::text,'cristal',a.crystal_per_hour::text,'hidrogeno',a.hydrogen_per_hour::text),
        'energy',jsonb_build_object('generated',a.energy_generated::text,'demand',a.energy_demand::text,'efficiency',a.efficiency::text),
        'storageCapacity',a.storage_capacity::text,
        'inventory',COALESCE((SELECT jsonb_object_agg(i.unit_id,i.quantity::text) FROM nova.inventory i WHERE i.planet_id=p.id),'{}'::jsonb),
        'manufacturing',(SELECT ev.payload FROM nova.events ev WHERE ev.empire_id=e.id AND ev.kind='manufacture' AND ev.completed_at IS NULL AND ev.payload->>'planetId'=p.id::text),
        'construction',(SELECT ev.payload FROM nova.events ev WHERE ev.empire_id=e.id AND ev.kind='build' AND ev.completed_at IS NULL AND ev.payload->>'planetId'=p.id::text),
        'buildings',COALESCE((SELECT jsonb_object_agg(b.building_id,b.level) FROM nova.buildings b WHERE b.planet_id=p.id),'{}'::jsonb)
      ) ORDER BY p.id) FROM nova.planets p CROSS JOIN LATERAL nova.project_economy(p.id,%s) a
       WHERE p.universe_id=e.universe_id AND p.owner_id=e.id),'[]'::jsonb) AS planets
      FROM nova.empires e WHERE e.id=%s AND e.account_id=%s AND NOT e.npc""",(cutoff,cutoff,empire_id,account)).fetchone()
    if not row:
        raise ApiError(404,"Imperio no encontrado")
    return {"empire":row,"economyMode":"server-projected"}

def transport_command(conn,empire_id,body):
    kind=body.get("kind")
    try:
        if not isinstance(body.get("requestId"),str):
            raise ValueError()
        rid=uuid.UUID(body["requestId"])
        if kind=="unload":
            if set(body)!={"kind","requestId","missionId"} or not isinstance(body["missionId"],str):
                raise ValueError()
            query="SELECT nova.retry_transport(%s,%s,%s) AS result"
            params=(empire_id,rid,uuid.UUID(body["missionId"]))
        else:
            if set(body)!={"kind","requestId","planetId","targetId","quantity","cargo"}:
                raise ValueError()
            def planet(value):
                if not isinstance(value,str) or not re.fullmatch(r"[1-9][0-9]{0,18}",value) or int(value)>9223372036854775807:
                    raise ValueError()
                return int(value)
            origin,target=planet(body["planetId"]),planet(body["targetId"])
            q=body["quantity"]; cargo=body["cargo"]
            if type(q) is not int or not 1<=q<=1000 or not isinstance(cargo,dict) or set(cargo)!={"metal","cristal","hidrogeno"}:
                raise ValueError()
            m,c,h=(cargo[k] for k in ("metal","cristal","hidrogeno"))
            if any(type(x) is not int or not 0<=x<=1000000 for x in (m,c,h)) or not 1<=m+c+h<=q*1000 or origin==target:
                raise ValueError()
            query="SELECT nova.queue_transport(%s,%s,%s,%s,%s,%s,%s,%s) AS result"
            params=(empire_id,rid,origin,target,q,m,c,h)
    except (ValueError,TypeError,KeyError):
        raise ApiError(400,"Orden de transporte inválida") from None
    try:
        result=conn.execute(query,params).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Planet not found","Mission not found"):
            raise ApiError(404,"Imperio, planeta o misión no encontrado") from None
        if msg in ("Request conflict","Universe not open","Transport prerequisites","Fleet limit","Insufficient ships","Insufficient resources","Mission not holding"):
            raise ApiError(409,{"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Transport prerequisites":"Propulsión requerida","Fleet limit":"Límite de flotas","Insufficient ships":"Naves insuficientes","Insufficient resources":"Recursos o combustible insuficientes","Mission not holding":"Misión no está en órbita"}[msg]) from None
        raise
    return 200,{"transport":result}

def recycle_command(conn,empire_id,body):
    kind=body.get("kind")
    try:
        if not isinstance(body.get("requestId"),str):
            raise ValueError()
        rid=uuid.UUID(body["requestId"])
        if kind=="unload_recycle":
            if set(body)!={"kind","requestId","missionId"} or not isinstance(body["missionId"],str):
                raise ValueError()
            query="SELECT nova.retry_recycle(%s,%s,%s) AS result"
            params=(empire_id,rid,uuid.UUID(body["missionId"]))
        else:
            if set(body)!={"kind","requestId","planetId","targetId","quantity"}:
                raise ValueError()
            def planet(value):
                if not isinstance(value,str) or not re.fullmatch(r"[1-9][0-9]{0,18}",value) or int(value)>9223372036854775807:
                    raise ValueError()
                return int(value)
            origin,target=planet(body["planetId"]),planet(body["targetId"])
            q=body["quantity"]
            if type(q) is not int or not 1<=q<=1000 or origin==target:
                raise ValueError()
            query="SELECT nova.queue_recycle(%s,%s,%s,%s,%s) AS result"
            params=(empire_id,rid,origin,target,q)
    except (ValueError,TypeError,KeyError):
        raise ApiError(400,"Orden de reciclaje inválida") from None
    try:
        result=conn.execute(query,params).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Planet not found","Mission not found"):
            raise ApiError(404,"Imperio, planeta o misión no encontrado") from None
        errors={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Recycle prerequisites":"Propulsión requerida","No debris":"No hay escombros en esas coordenadas","Fleet limit":"Límite de flotas","Insufficient ships":"Recicladores insuficientes","Insufficient resources":"Combustible insuficiente","Mission not holding":"Misión no está en órbita"}
        if msg in errors:
            raise ApiError(409,errors[msg]) from None
        raise
    return 200,{"recycle":result}

def expedition_command(conn,empire_id,body):
    try:
        if set(body)!={"kind","requestId","planetId","galaxy","system","fleet","explore"} or not isinstance(body["requestId"],str):
            raise ValueError()
        rid=uuid.UUID(body["requestId"])
        if not isinstance(body["planetId"],str) or not re.fullmatch(r"[1-9][0-9]{0,18}",body["planetId"]) or int(body["planetId"])>9223372036854775807:
            raise ValueError()
        g,sy,ex,fleet=body["galaxy"],body["system"],body["explore"],body["fleet"]
        if type(g) is not int or type(sy) is not int or type(ex) is not int or not 1<=g<=99 or not 1<=sy<=1000 or not 1<=ex<=3:
            raise ValueError()
        if not isinstance(fleet,dict) or not fleet or len(fleet)>40 or any(k not in UNIT_IDS or type(v) is not int or not 1<=v<=1000 for k,v in fleet.items()):
            raise ValueError()
    except (ValueError,TypeError,KeyError):
        raise ApiError(400,"Orden de expedición inválida") from None
    try:
        result=conn.execute("SELECT nova.queue_expedition(%s,%s,%s,%s,%s,%s,%s) AS result",(empire_id,rid,int(body["planetId"]),g,sy,Jsonb(fleet),ex)).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Planet not found"):
            raise ApiError(404,"Imperio o planeta no encontrado") from None
        if msg=="Invalid expedition":
            raise ApiError(400,"Orden de expedición inválida") from None
        errors={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Expedition prerequisites":"Propulsión requerida",
                "Expedition limit":"Límite de expediciones simultáneas (investiga Propulsión para más)","Insufficient ships":"Naves insuficientes","Insufficient resources":"Combustible insuficiente"}
        if msg in errors:
            raise ApiError(409,errors[msg]) from None
        raise
    return 200,{"expedition":result}

PLANET_ID=re.compile(r"[1-9][0-9]{0,18}")

def planet_id(v):
    if not isinstance(v,str) or not PLANET_ID.fullmatch(v) or int(v)>9223372036854775807:
        raise ValueError()
    return int(v)

def moon_command(conn,empire_id,body):
    kind=body.get("kind")
    try:
        if not isinstance(body.get("requestId"),str): raise ValueError()
        rid=uuid.UUID(body["requestId"])
        if kind=="moon_build":
            if set(body)!={"kind","requestId","planetId","facility"} or body["facility"] not in ("base","phalanx","gate"): raise ValueError()
            sql,args="SELECT nova.queue_moon_build(%s,%s,%s,%s) AS result",(empire_id,rid,planet_id(body["planetId"]),body["facility"])
        elif kind=="phalanx":
            g,sy=body.get("galaxy"),body.get("system")
            if set(body)!={"kind","requestId","planetId","galaxy","system"} or type(g) is not int or type(sy) is not int or not 1<=g<=5 or not 1<=sy<=1000: raise ValueError()
            sql,args="SELECT nova.phalanx_scan(%s,%s,%s,%s,%s) AS result",(empire_id,rid,planet_id(body["planetId"]),g,sy)
        else:
            fleet=body.get("fleet")
            if set(body)!={"kind","requestId","planetId","targetId","fleet"}: raise ValueError()
            if not isinstance(fleet,dict) or not fleet or len(fleet)>40 or any(k not in UNIT_IDS or type(v) is not int or not 1<=v<=100000 for k,v in fleet.items()): raise ValueError()
            a,b=planet_id(body["planetId"]),planet_id(body["targetId"])
            if a==b: raise ValueError()
            sql,args="SELECT nova.moon_jump(%s,%s,%s,%s,%s) AS result",(empire_id,rid,a,b,Jsonb(fleet))
    except (ValueError,TypeError,KeyError):
        raise ApiError(400,"Orden lunar inválida") from None
    try:
        result=conn.execute(sql,args).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Moon not found","Planet not found"):
            raise ApiError(404,"Imperio o luna no encontrados") from None
        if msg=="Invalid moon order":
            raise ApiError(400,"Orden lunar inválida") from None
        errors={"Request conflict":"Identificador de orden en uso","Moon busy":"La luna ya tiene una mejora en curso","Maximum level":"Nivel máximo alcanzado",
                "Moon base required":"Necesitas una base lunar de más nivel","Insufficient resources":"Recursos insuficientes en el planeta",
                "Phalanx required":"Construye primero el sensor phalanx","Phalanx range":"Sistema fuera del alcance del phalanx",
                "Gate required":"Ambas lunas necesitan salto cuántico","Gate charging":"El salto cuántico se está recargando","Insufficient units":"Naves insuficientes"}
        if msg in errors:
            raise ApiError(409,errors[msg]) from None
        raise
    return 200,{kind:result}

def message_command(conn,empire_id,body):
    kind=body.get("kind")
    try:
        if not isinstance(body.get("requestId"),str): raise ValueError()
        rid=uuid.UUID(body["requestId"])
        if kind=="message_send":
            if not set(body)<= {"kind","requestId","to","channel","subject","body"} or not {"subject","body"}<=set(body): raise ValueError()
            subject,text=body["subject"],body["body"]
            if not isinstance(subject,str) or not isinstance(text,str) or not 1<=len(subject)<=80 or not 1<=len(text)<=2000 or "\x00" in subject+text+str(body.get("to","")): raise ValueError()
            if body.get("channel")=="alliance" and "to" not in body:
                if os.environ.get("NOVA_ALLIANCE_ENABLED")!="1": raise ApiError(403,"Las alianzas no están activas")
                to=None
            elif "channel" not in body and isinstance(body.get("to"),str) and 3<=len(body["to"].strip())<=40:
                to=body["to"]
            else: raise ValueError()
            sql,args="SELECT nova.send_message(%s,%s,%s,%s,%s) AS result",(empire_id,rid,to,subject,text)
        elif kind=="message_read":
            ids=body.get("ids")
            if set(body)!={"kind","requestId","ids"} or not isinstance(ids,list) or not 1<=len(ids)<=100 or any(not isinstance(i,str) or not PLANET_ID.fullmatch(i) for i in ids): raise ValueError()
            sql,args="SELECT nova.mark_messages_read(%s,%s) AS result",(empire_id,[int(i) for i in ids])
        elif kind=="message_delete":
            if set(body)!={"kind","requestId","id"} or not isinstance(body["id"],str) or not PLANET_ID.fullmatch(body["id"]): raise ValueError()
            sql,args="SELECT nova.delete_message(%s,%s) AS result",(empire_id,int(body["id"]))
        else:
            name,blocked=body.get("name"),body.get("blocked")
            if set(body)!={"kind","requestId","name","blocked"} or not isinstance(name,str) or "\x00" in name or not 3<=len(name.strip())<=40 or type(blocked) is not bool: raise ValueError()
            sql,args="SELECT nova.block_sender(%s,%s,%s) AS result",(empire_id,name,blocked)
    except (ValueError,TypeError,KeyError,OverflowError):
        raise ApiError(400,"Mensaje inválido") from None
    try:
        result=conn.execute(sql,args).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg=="Empire not found": raise ApiError(404,"Imperio no encontrado") from None
        if msg=="Invalid message": raise ApiError(400,"Mensaje inválido") from None
        errors={"Recipient not found":(404,"No existe ningún imperio con ese nombre en este universo"),"Message not found":(404,"Mensaje no encontrado"),
                "Message rate":(429,"Estás enviando demasiados mensajes. Espera un poco."),"No alliance":(409,"No perteneces a ninguna alianza")}
        if msg in errors: raise ApiError(*errors[msg]) from None
        raise
    return 200,{kind:result}

def tutorial_command(conn,empire_id,body):
    try:
        if set(body)!={"kind","requestId","step"} or not isinstance(body["requestId"],str) or type(body["step"]) is not int or not 1<=body["step"]<=12:
            raise ValueError()
        uuid.UUID(body["requestId"])
    except (ValueError,TypeError,KeyError):
        raise ApiError(400,"Misión de tutorial inválida") from None
    try:
        result=conn.execute("SELECT nova.claim_tutorial(%s,%s) AS result",(empire_id,body["step"])).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Planet not found"):
            raise ApiError(404,"Imperio no encontrado") from None
        errors={"Tutorial claimed":"Recompensa ya cobrada","Tutorial order":"Completa antes la misión anterior","Tutorial pending":"Objetivo de la misión sin cumplir"}
        if msg in errors:
            raise ApiError(409,errors[msg]) from None
        raise
    return 200,{"tutorial":result}

def colonization_command(conn,empire_id,body):
    try:
        if set(body)!={"kind","requestId","planetId","targetId"} or not isinstance(body["requestId"],str):
            raise ValueError()
        rid=uuid.UUID(body["requestId"])
        def planet(value):
            if not isinstance(value,str) or not re.fullmatch(r"[1-9][0-9]{0,18}",value) or int(value)>9223372036854775807:
                raise ValueError()
            return int(value)
        origin,target=planet(body["planetId"]),planet(body["targetId"])
        if origin==target: raise ValueError()
    except (ValueError,TypeError):
        raise ApiError(400,"Orden de colonización inválida") from None
    try:
        result=conn.execute("SELECT nova.queue_colonization(%s,%s,%s,%s) AS result",(empire_id,rid,origin,target)).fetchone()["result"]
    except psycopg.errors.SerializationFailure:
        raise ApiError(409,"Planeta en disputa; reintenta la orden") from None
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Planet not found"):
            raise ApiError(404,"Imperio o planeta no encontrado") from None
        messages={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Target unavailable":"Planeta no disponible","Colonization prerequisites":"Propulsión requerida","Fleet limit":"Límite de expediciones","Insufficient ships":"Arcas insuficientes","Insufficient resources":"Combustible insuficiente","Colonization already pending":"Expedición ya en curso"}
        if msg in messages: raise ApiError(409,messages[msg]) from None
        raise
    return 200,{"colonization":result}

def spy_command(conn,empire_id,body):
    try:
        if set(body)!={"kind","requestId","planetId","targetId","quantity"} or not isinstance(body["requestId"],str):
            raise ValueError()
        rid=uuid.UUID(body["requestId"])
        def planet(value):
            if not isinstance(value,str) or not re.fullmatch(r"[1-9][0-9]{0,18}",value) or int(value)>9223372036854775807:
                raise ValueError()
            return int(value)
        origin,target=planet(body["planetId"]),planet(body["targetId"])
        q=body["quantity"]
        if origin==target or type(q) is not int or not 1<=q<=100:
            raise ValueError()
    except (ValueError,TypeError):
        raise ApiError(400,"Orden de reconocimiento inválida") from None
    try:
        result=conn.execute("SELECT nova.queue_spy(%s,%s,%s,%s,%s) AS result",(empire_id,rid,origin,target,q)).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Planet not found"):
            raise ApiError(404,"Imperio o planeta no encontrado") from None
        messages={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Spy prerequisites":"Tecnología de espionaje o propulsión requerida","Fleet limit":"Límite de expediciones","Insufficient ships":"Sondas insuficientes","Insufficient resources":"Combustible insuficiente"}
        if msg in messages: raise ApiError(409,messages[msg]) from None
        raise
    return 200,{"spy":result}

def attack_command(conn,empire_id,body):
    conquest=body.get("kind")=="conquer"
    if conquest and os.environ.get("NOVA_CONQUEST_ENABLED")!="1":
        raise ApiError(403,"Conquista desactivada")
    if os.environ.get("NOVA_PVP_ENABLED")!="1":
        raise ApiError(403,"Operaciones militares desactivadas")
    try:
        if set(body)!={"kind","requestId","planetId","targetId","fleet"} or not isinstance(body["requestId"],str):
            raise ValueError()
        rid=uuid.UUID(body["requestId"])
        def planet(v):
            if not isinstance(v,str) or not re.fullmatch(r"[1-9][0-9]{0,18}",v) or int(v)>9223372036854775807:
                raise ValueError()
            return int(v)
        origin,target=planet(body["planetId"]),planet(body["targetId"])
        fleet=body["fleet"]
        if origin==target or not isinstance(fleet,dict) or not fleet or any(not isinstance(k,str) or k not in FLEET_IDS for k in fleet) or any(type(v) is not int or not 1<=v<=1000 for v in fleet.values()) or sum(fleet.values())>1000:
            raise ValueError()
    except (ValueError,TypeError):
        raise ApiError(400,"Orden militar inválida") from None
    try:
        result=conn.execute("SELECT nova.queue_attack_mode(%s,%s,%s,%s,%s,%s) AS result",(empire_id,rid,origin,target,Jsonb(fleet),conquest)).fetchone()["result"]
    except psycopg.errors.SerializationFailure:
        raise ApiError(409,"Operación en resolución; reintenta") from None
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Planet not found"):
            raise ApiError(404,"Imperio o planeta no encontrado") from None
        messages={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Target unavailable":"Objetivo no disponible","Empire protected":"Protección inicial activa","Attack prerequisites":"Tecnología militar requerida","Fleet limit":"Límite de flotas militares","Insufficient ships":"Naves insuficientes","Insufficient resources":"Combustible insuficiente","Invalid fleet":"Flota inválida","Conquest requires frigate":"Se requiere una nave pesada","Homeworld protected":"Planeta natal no conquistable","Diplomatic protection":"Protección diplomática activa"}
        if msg in messages: raise ApiError(409,messages[msg]) from None
        raise
    return 200,{"attack":result}

def unload_loot_command(conn,empire_id,body):
    try:
        if set(body)!={"kind","requestId","missionId"} or not isinstance(body["requestId"],str) or not isinstance(body["missionId"],str):
            raise ValueError()
        rid,mid=uuid.UUID(body["requestId"]),uuid.UUID(body["missionId"])
    except (ValueError,TypeError):
        raise ApiError(400,"Orden de descarga inválida") from None
    try:
        result=conn.execute("SELECT nova.retry_loot(%s,%s,%s) AS result",(empire_id,rid,mid)).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Mission not found"):
            raise ApiError(404,"Imperio o misión no encontrado") from None
        if msg in ("Request conflict","Mission not holding"):
            raise ApiError(409,"Orden en conflicto o flota no está en órbita") from None
        raise
    return 200,{"loot":result}

def market_command(conn,empire_id,body):
    kind=body.get("kind")
    if kind!="market_cancel" and os.environ.get("NOVA_MARKET_ENABLED")!="1":
        raise ApiError(403,"Mercado desactivado")
    try:
        if not isinstance(body.get("requestId"),str): raise ValueError()
        rid=uuid.UUID(body["requestId"])
        if kind=="market_create":
            if set(body)!={"kind","requestId","giveResource","giveAmount","wantResource","wantAmount"}: raise ValueError()
            g,w=body["giveResource"],body["wantResource"]
            gn,wn=body["giveAmount"],body["wantAmount"]
            if g not in ("metal","cristal","hidrogeno") or w not in ("metal","cristal","hidrogeno") or g==w or any(type(n) is not int or not 1<=n<=100000 for n in (gn,wn)): raise ValueError()
            query="SELECT nova.create_market_offer(%s,%s,%s,%s,%s,%s) AS result"
            params=(empire_id,rid,g,gn,w,wn)
        else:
            if set(body)!={"kind","requestId","offerId"} or not isinstance(body["offerId"],str): raise ValueError()
            query="SELECT nova.accept_market_offer(%s,%s,%s) AS result" if kind=="market_accept" else "SELECT nova.cancel_market_offer(%s,%s,%s) AS result"
            params=(empire_id,rid,uuid.UUID(body["offerId"]))
    except (ValueError,TypeError):
        raise ApiError(400,"Oferta inválida") from None
    try:
        result=conn.execute(query,params).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Offer not found"):
            raise ApiError(404,"Imperio u oferta no encontrado") from None
        messages={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Offer limit":"Límite de ofertas","Offer closed":"Oferta cerrada","Offer unavailable":"Oferta no disponible","Insufficient resources":"Recursos insuficientes","Market storage full":"Almacén sin espacio","Invalid offer":"Oferta inválida"}
        if msg in messages: raise ApiError(409,messages[msg]) from None
        raise
    return 200,{"market":result}

ALLIANCE_KINDS={
    "alliance_create":{"name","tag"}, "alliance_apply":{"allianceId"},
    "alliance_withdraw":set(), "alliance_accept":{"empireId"},
    "alliance_reject":{"empireId"}, "alliance_kick":{"empireId"},
    "alliance_promote":{"empireId"}, "alliance_demote":{"empireId"},
    "alliance_transfer":{"empireId"}, "alliance_leave":set(),
    "alliance_disband":set()
}
def alliance_command(conn,empire_id,body):
    kind=body["kind"]
    if kind not in ("alliance_leave","alliance_withdraw","alliance_disband") and os.environ.get("NOVA_ALLIANCE_ENABLED")!="1":
        raise ApiError(403,"Alianzas desactivadas")
    try:
        fields=ALLIANCE_KINDS[kind]
        if set(body)!=fields|{"kind","requestId"} or not isinstance(body["requestId"],str): raise ValueError()
        rid=uuid.UUID(body["requestId"])
        data={k:body[k] for k in fields}
        for key in ("allianceId","empireId"):
            if key in data:
                if not isinstance(data[key],str): raise ValueError()
                data[key]=str(uuid.UUID(data[key]))
        if kind=="alliance_create":
            name,tag=data["name"],data["tag"]
            if not isinstance(name,str) or not 3<=len(name)<=40 or name!=name.strip() or any(ord(x)<32 or 127<=ord(x)<=159 or 0xD800<=ord(x)<=0xDFFF for x in name) or not isinstance(tag,str) or not re.fullmatch(r"[A-Z0-9]{2,6}",tag):
                raise ValueError()
    except (ValueError,TypeError):
        raise ApiError(400,"Orden de alianza inválida") from None
    try:
        result=conn.execute("SELECT nova.alliance_command(%s,%s,%s,%s) AS result",(empire_id,rid,kind,Jsonb(data))).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Alliance not found","Application not found","Member not found"):
            raise ApiError(404,"Imperio, alianza, miembro o solicitud no encontrado") from None
        if msg=="Alliance permission denied": raise ApiError(403,"Permisos de alianza insuficientes") from None
        messages={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Invalid alliance order":"Orden inválida","Already member":"Ya pertenece a una alianza","Alliance name in use":"Nombre o etiqueta en uso","Application pending":"Solicitud pendiente","Application limit":"Límite de solicitudes","Not a member":"No pertenece a una alianza","Alliance full":"Alianza completa","Invalid member role":"Rango inválido","Transfer leadership first":"Transfiere el liderazgo primero","Alliance not empty":"La alianza debe quedar vacía"}
        if msg in messages: raise ApiError(409,messages[msg]) from None
        raise
    return 200,{"alliance":result}

DIPLOMACY_KINDS=("diplomacy_propose_pact","diplomacy_propose_peace","diplomacy_accept","diplomacy_reject","diplomacy_withdraw","diplomacy_war","diplomacy_end_pact")
def diplomacy_command(conn,empire_id,body):
    if os.environ.get("NOVA_DIPLOMACY_ENABLED")!="1":
        raise ApiError(403,"Diplomacia desactivada")
    try:
        if set(body)!={"kind","requestId","allianceId"} or not isinstance(body["requestId"],str) or not isinstance(body["allianceId"],str): raise ValueError()
        rid,other=uuid.UUID(body["requestId"]),uuid.UUID(body["allianceId"])
    except (ValueError,TypeError):
        raise ApiError(400,"Orden diplomática inválida") from None
    try:
        result=conn.execute("SELECT nova.diplomacy_command(%s,%s,%s,%s) AS result",(empire_id,rid,body["kind"],other)).fetchone()["result"]
    except psycopg.errors.RaiseException as exc:
        msg=exc.diag.message_primary
        if msg in ("Empire not found","Alliance not found"): raise ApiError(404,"Imperio o alianza no encontrado") from None
        if msg=="Alliance permission denied": raise ApiError(403,"Solo el líder puede gestionar tratados") from None
        messages={"Request conflict":"Identificador de orden en uso","Universe not open":"Universo cerrado","Invalid diplomatic transition":"Transición diplomática no permitida","Invalid diplomatic order":"Orden inválida","Pact still active":"Pacto vigente","Diplomatic limit":"Límite de relaciones"}
        if msg in messages: raise ApiError(409,messages[msg]) from None
        raise
    return 200,{"diplomacy":result}

def route(env, account, conn):
    method,path=env["REQUEST_METHOD"],env["PATH_INFO"]
    if method=="GET" and path=="/v1/universes":
        return 200,{"universes":conn.execute("SELECT id,slug,name FROM nova.universes WHERE state='open' ORDER BY id LIMIT 100").fetchall()}
    if method=="GET" and path=="/v1/features":
        return 200,{"pvp":os.environ.get("NOVA_PVP_ENABLED")=="1","conquest":os.environ.get("NOVA_PVP_ENABLED")=="1" and os.environ.get("NOVA_CONQUEST_ENABLED")=="1","market":os.environ.get("NOVA_MARKET_ENABLED")=="1","alliance":os.environ.get("NOVA_ALLIANCE_ENABLED")=="1","diplomacy":os.environ.get("NOVA_DIPLOMACY_ENABLED")=="1"}
    if method=="GET" and path=="/v1/catalog":
        return 200,{"technologies":conn.execute("SELECT tech_id,lab,metal,crystal,hydrogen,seconds,prerequisites,max_level,factor::float8 AS factor,time_factor::float8 AS time_factor,effect FROM nova.tech_catalog ORDER BY tech_id").fetchall(),"raceEconomy":conn.execute("SELECT race_id,metal::float8 AS metal,crystal::float8 AS crystal,hydrogen::float8 AS hydrogen,energy::float8 AS energy,demand::float8 AS demand FROM nova.race_economy ORDER BY race_id").fetchall(),"units":conn.execute("SELECT unit_id,category,yard,metal,crystal,hydrogen,seconds,prerequisites,race_id,role,cargo,name,attack,hull,shield,max_per_empire,max_per_planet FROM nova.unit_catalog ORDER BY race_id,unit_id").fetchall()}
    if method=="GET" and path=="/v1/races":
        return 200,{"races":conn.execute("SELECT id,name FROM nova.races WHERE enabled ORDER BY id").fetchall()}
    ar=re.fullmatch(r"/v1/universes/([1-9][0-9]{0,18})/alliance-ranking",path)
    if method=="GET" and ar:
        u=int(ar.group(1))
        if u>9223372036854775807: raise ApiError(404,"Universo no disponible")
        result=conn.execute("SELECT nova.read_alliance_ranking(%s) AS result",(u,)).fetchone()["result"]
        if result is None: raise ApiError(404,"Universo no disponible")
        return 200,result
    dip=re.fullmatch(r"/v1/empires/([0-9a-fA-F-]{36})/diplomacy",path)
    if method=="GET" and dip:
        try: eid=uuid.UUID(dip.group(1))
        except ValueError: raise ApiError(404,"Imperio no encontrado") from None
        try:
            result=conn.execute("SELECT nova.read_diplomacy(%s) AS result",(eid,)).fetchone()["result"]
        except psycopg.errors.RaiseException as exc:
            if exc.diag.message_primary=="Empire not found": raise ApiError(404,"Imperio no encontrado") from None
            raise
        return 200,result
    alliances=re.fullmatch(r"/v1/universes/([1-9][0-9]{0,18})/alliances",path)
    if method=="GET" and alliances:
        u=int(alliances.group(1))
        if u>9223372036854775807: raise ApiError(404,"Universo no disponible")
        result=conn.execute("SELECT nova.read_alliances(%s) AS result",(u,)).fetchone()["result"]
        if result is None: raise ApiError(404,"Alianzas no disponibles")
        return 200,result
    inbox=re.fullmatch(r"/v1/empires/([0-9a-fA-F-]{36})/messages",path)
    if method=="GET" and inbox:
        try: eid=uuid.UUID(inbox.group(1))
        except ValueError: raise ApiError(404,"Imperio no encontrado") from None
        try: q=parse_qs(env.get("QUERY_STRING",""),keep_blank_values=True,max_num_fields=4)
        except ValueError: raise ApiError(400,"Consulta inválida") from None
        if any(len(v)!=1 for v in q.values()): raise ApiError(400,"Consulta inválida")
        folder=(q.get("folder") or ["inbox"])[0]; before=(q.get("before") or [None])[0]
        if folder not in ("inbox","sent","alliance") or set(q)-{"folder","before"} or (before is not None and not PLANET_ID.fullmatch(before)):
            raise ApiError(400,"Consulta inválida")
        try:
            result=conn.execute("SELECT nova.read_messages(%s,%s,%s,30) AS result",(eid,folder,int(before) if before else None)).fetchone()["result"]
        except psycopg.errors.RaiseException as exc:
            if exc.diag.message_primary=="Empire not found": raise ApiError(404,"Imperio no encontrado") from None
            raise
        return 200,result
    own_alliance=re.fullmatch(r"/v1/empires/([0-9a-fA-F-]{36})/alliance",path)
    if method=="GET" and own_alliance:
        try: eid=uuid.UUID(own_alliance.group(1))
        except ValueError: raise ApiError(404,"Imperio no encontrado") from None
        try:
            result=conn.execute("SELECT nova.read_own_alliance(%s) AS result",(eid,)).fetchone()["result"]
        except psycopg.errors.RaiseException as exc:
            if exc.diag.message_primary=="Empire not found": raise ApiError(404,"Imperio no encontrado") from None
            raise
        return 200,result
    market=re.fullmatch(r"/v1/universes/([1-9][0-9]{0,18})/market",path)
    if method=="GET" and market:
        u=int(market.group(1))
        if u>9223372036854775807: raise ApiError(404,"Universo no disponible")
        result=conn.execute("SELECT nova.read_market(%s) AS result",(u,)).fetchone()["result"]
        if result is None: raise ApiError(404,"Mercado no disponible")
        return 200,result
    ranking=re.fullmatch(r"/v1/universes/([1-9][0-9]{0,18})/ranking",path)
    if method=="GET" and ranking:
        u=int(ranking.group(1))
        if u>9223372036854775807: raise ApiError(404,"Universo no disponible")
        result=conn.execute("SELECT nova.read_ranking(%s) AS result",(u,)).fetchone()["result"]
        if result is None: raise ApiError(404,"Universo no disponible")
        return 200,result
    sector=re.fullmatch(r"/v1/universes/([1-9][0-9]{0,18})/sectors/([1-5])/([1-9][0-9]{0,3})",path)
    if method=="GET" and sector:
        u,g,s=map(int,sector.groups())
        if u>9223372036854775807 or s>1000: raise ApiError(404,"Sector no encontrado")
        if not conn.execute("SELECT id FROM nova.universes WHERE id=%s AND state='open'",(u,)).fetchone(): raise ApiError(404,"Universo no disponible")
        planets=conn.execute("""SELECT p.id::text AS "planetId",p.orbit,p.planet_type AS type,
          CASE WHEN p.owner_id IS NULL THEN 'free' WHEN e.account_id=%s THEN 'own' ELSE 'occupied' END AS status,
          EXISTS(SELECT 1 FROM nova.explored_systems x WHERE x.universe_id=p.universe_id AND x.galaxy=p.galaxy AND x.system_no=p.system_no) AS explored,
          (SELECT m.size_km FROM nova.moons m WHERE m.planet_id=p.id) AS "moonKm"
          FROM nova.planets p LEFT JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id
          WHERE p.universe_id=%s AND p.galaxy=%s AND p.system_no=%s ORDER BY p.orbit""",(account,u,g,s)).fetchall()
        debris=conn.execute("""SELECT orbit,metal::text AS metal,crystal::text AS cristal FROM nova.debris_fields
          WHERE universe_id=%s AND galaxy=%s AND system_no=%s AND metal+crystal>0 ORDER BY orbit""",(u,g,s)).fetchall()
        return 200,{"planets":planets,"debris":debris}
    if method=="GET" and path=="/v1/me/empires":
        return 200,{"empires":own_empires(conn,account)}
    match=re.fullmatch(r"/v1/empires/([0-9a-fA-F-]{36})/state",path)
    if method=="GET" and match:
        try:
            empire_id=uuid.UUID(match.group(1))
        except ValueError:
            raise ApiError(404,"Imperio no encontrado") from None
        return 200,empire_state(conn,account,empire_id)
    command_match=re.fullmatch(r"/v1/empires/([0-9a-fA-F-]{36})/commands",path)
    if method=="POST" and command_match:
        try:
            empire_id=uuid.UUID(command_match.group(1))
        except ValueError:
            raise ApiError(404,"Imperio no encontrado") from None
        body=read_json(env)
        kind=body.get("kind")
        if kind in DIPLOMACY_KINDS:
            return diplomacy_command(conn,empire_id,body)
        if isinstance(kind,str) and kind in ALLIANCE_KINDS:
            return alliance_command(conn,empire_id,body)
        if kind in ("market_create","market_accept","market_cancel"):
            return market_command(conn,empire_id,body)
        if kind=="unload_loot":
            return unload_loot_command(conn,empire_id,body)
        if kind in ("attack","conquer"):
            return attack_command(conn,empire_id,body)
        if kind=="spy":
            return spy_command(conn,empire_id,body)
        if kind=="colonize":
            return colonization_command(conn,empire_id,body)
        if kind in ("transport","unload"):
            return transport_command(conn,empire_id,body)
        if kind in ("recycle","unload_recycle"):
            return recycle_command(conn,empire_id,body)
        if kind=="expedition":
            return expedition_command(conn,empire_id,body)
        if kind=="tutorial_claim":
            return tutorial_command(conn,empire_id,body)
        if kind in ("moon_build","phalanx","moon_jump"):
            return moon_command(conn,empire_id,body)
        if kind in ("message_send","message_read","message_delete","message_block"):
            return message_command(conn,empire_id,body)
        field="buildingId" if kind=="build" else "techId" if kind=="research" else "unitId" if kind=="manufacture" else None
        expected={"requestId","kind","planetId",field}
        if kind=="manufacture": expected.add("quantity")
        if not field or set(body)!=expected:
            raise ApiError(400,"Orden inválida")
        try:
            if not isinstance(body["requestId"],str) or not isinstance(body["planetId"],str) or not re.fullmatch(r"[1-9][0-9]{0,18}",body["planetId"]):
                raise ValueError()
            request_id=uuid.UUID(body["requestId"])
            planet_id=int(body["planetId"])
            allowed=("metal","cristal","hidrogeno","solar","laboratorio","astillero") if kind=="build" else ("propulsion","energia","ingenieria","impulsos","hiperespacio","espionaje","armamento","escudos","blindaje","ia","terraformacion") if kind=="research" else UNIT_IDS
            if kind=="manufacture" and (type(body["quantity"]) is not int or not 1<=body["quantity"]<=100):
                raise ValueError()
            if planet_id>9223372036854775807 or not isinstance(body[field],str) or body[field] not in allowed:
                raise ValueError()
        except (ValueError,TypeError):
            raise ApiError(400,"Orden inválida") from None
        try:
            query="SELECT nova.queue_construction(%s,%s,%s,%s) AS result" if kind=="build" else "SELECT nova.queue_research(%s,%s,%s,%s) AS result"
            params=(empire_id,request_id,planet_id,body[field])
            if kind=="manufacture":
                query="SELECT nova.queue_manufacture(%s,%s,%s,%s,%s) AS result"
                params+= (body["quantity"],)
            result=conn.execute(query,params).fetchone()["result"]
        except psycopg.errors.RaiseException as exc:
            msg=exc.diag.message_primary
            if msg in ("Empire not found","Planet not found"):
                raise ApiError(404,"Imperio o planeta no encontrado") from None
            if msg in ("Request conflict","Construction busy","Maximum level","Insufficient resources","Universe not open","Research busy","Research prerequisites","Research completed","Manufacture busy","Manufacture prerequisites","Unit limit"):
                raise ApiError(409,{"Request conflict":"Identificador de orden en uso","Construction busy":"Construcción en curso","Maximum level":"Nivel máximo","Insufficient resources":"Recursos insuficientes","Universe not open":"Universo cerrado","Research busy":"Investigación o cola ocupada","Research prerequisites":"Requisitos tecnológicos pendientes","Research completed":"Tecnología ya investigada","Manufacture busy":"Astillero ocupado","Manufacture prerequisites":"Requisitos de fabricación pendientes","Unit limit":"Límite de unidades alcanzado (insignia única por imperio, escudo mayor uno por planeta)"}[msg]) from None
            raise
        return 200,{"construction" if kind=="build" else "research" if kind=="research" else "manufacturing":result}
    if method=="POST" and path=="/v1/empires":
        universe,race,name=validate_found(read_json(env))
        existing=conn.execute("SELECT id FROM nova.universes WHERE id=%s AND state='open'",(universe,)).fetchone()
        if not existing:
            raise ApiError(409,"Universo no disponible")
        try:
            result=conn.execute("SELECT * FROM nova.found_empire(%s,%s,%s,%s)",(account,universe,race,name)).fetchone()
        except psycopg.errors.UniqueViolation:
            raise ApiError(409,"Nombre o imperio ya existente") from None
        except psycopg.errors.RaiseException as exc:
            if exc.diag.message_primary in ("Empire already exists","Race not enabled","Universe not accepting new empires","No starting planet currently available"):
                raise ApiError(409,"Fundación no disponible: "+{"Empire already exists":"imperio ya existente","Race not enabled":"raza no habilitada","Universe not accepting new empires":"universo cerrado","No starting planet currently available":"sin planeta libre; vuelve a intentarlo"}[exc.diag.message_primary]) from None
            raise
        return 200,{"empire":result}
    raise ApiError(404,"Ruta no disponible")

def make_app(auth=verify_token, connect=db_connect):
    # Test-only dependency injection occurs in Python, never from request data.
    def app(env,start_response):
        origin=env.get("HTTP_ORIGIN")
        allowed=os.environ.get("NOVA_ALLOWED_ORIGIN","")
        headers=[("Content-Type","application/json; charset=utf-8"),("Cache-Control","no-store"),("X-Content-Type-Options","nosniff"),("Vary","Origin")]
        if origin and allowed and origin==allowed:
            headers.extend([("Access-Control-Allow-Origin",allowed),("Access-Control-Allow-Headers","Authorization, Content-Type"),("Access-Control-Allow-Methods","GET, POST, OPTIONS")])
        try:
            if origin and origin!=allowed:
                raise ApiError(403,"Origen no permitido")
            if env["REQUEST_METHOD"]=="OPTIONS":
                status,payload=204,None
            elif env["REQUEST_METHOD"]=="GET" and env["PATH_INFO"]=="/health":
                status,payload=200,{"service":"nova-onboarding","version":"1.0.6"}
            else:
                token=env.get("HTTP_AUTHORIZATION","")
                if not token.startswith("Bearer ") or not 1<=len(token[7:])<=8192 or any(c.isspace() for c in token[7:]):
                    raise ApiError(401,"Inicia sesión")
                account=auth(token[7:])
                enforce_alpha_access(account)
                with connect() as conn:
                    # Transaction-local identity, derived only from verified authentication.
                    conn.execute("SELECT set_config('nova.account_id',%s,true)",(str(account),))
                    status,payload=route(env,account,conn)
        except ApiError as exc:
            status,payload=exc.status,{"error":exc.message}
        except psycopg.errors.SerializationFailure:
            status,payload=409,{"error":"Evento en resolución; reintenta"}
        except (psycopg.Error,KeyError):
            log.error("Onboarding request failed")
            status,payload=503,{"error":"Servicio temporalmente no disponible"}
        except Exception:
            log.error("Unexpected onboarding error")
            status,payload=500,{"error":"Error interno"}
        reason={200:"OK",204:"No Content",400:"Bad Request",401:"Unauthorized",403:"Forbidden",404:"Not Found",409:"Conflict",413:"Payload Too Large",415:"Unsupported Media Type",429:"Too Many Requests",500:"Internal Server Error",503:"Service Unavailable"}[status]
        body=b"" if payload is None else json.dumps(payload,default=str,ensure_ascii=False).encode("utf-8")
        headers.append(("Content-Length",str(len(body))))
        start_response(str(status)+" "+reason,headers)
        return [body]
    return app

application=make_app()
