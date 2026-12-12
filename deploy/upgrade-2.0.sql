-- Nova Imperium · actualización de la base privada a Alpha 2.0 (generado por deploy/build-upgrade-2.0.py; no editar a mano).
-- Ejecutar UNA vez, como administrador, con: psql -X -v ON_ERROR_STOP=1 --single-transaction -d nova_imperium -f deploy/upgrade-2.0.sql
-- Si cualquier comprobación falla, la transacción se revierte entera y la base queda como estaba.
DO $$
BEGIN
 IF current_database() <> 'nova_imperium' OR current_setting('server_version_num')::int < 160000 THEN RAISE EXCEPTION 'Wrong database/version'; END IF;
 IF to_regclass('nova.moons') IS NULL OR to_regclass('nova.tutorial_claims') IS NULL THEN RAISE EXCEPTION 'Falta Alpha 1.8: aplicar antes upgrade-1.8.sql'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nova_onboarding') OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nova_api') THEN RAISE EXCEPTION 'Faltan los roles de servicio'; END IF;
 IF to_regclass('nova.messages') IS NOT NULL OR to_regclass('nova.message_blocks') IS NOT NULL OR to_regproc('nova.send_message') IS NOT NULL
 THEN RAISE EXCEPTION 'Actualización ya aplicada total o parcialmente: revisar a mano, no repetir'; END IF;
END $$;
CREATE TEMP TABLE nova_upgrade_before ON COMMIT DROP AS
 SELECT (SELECT count(*) FROM nova.planets) planets,(SELECT count(*) FROM nova.empires) empires,
        (SELECT string_agg(slug||'='||state,',' ORDER BY slug) FROM nova.universes) universes,
        (SELECT string_agg(id||'='||enabled,',' ORDER BY id) FROM nova.races) races;

-- ===== backend/messages.sql =====
-- Alpha 2.0 · Mensajería entre jugadores: mensajes privados entre imperios y canal de alianza.
-- Instalar después de moons.sql.
--
--  * Privados: por nombre de imperio (único por universo), nunca a NPC ni a uno mismo.
--  * Alianza: visibles para los miembros actuales; la API solo permite escribir si las alianzas están activas.
--  * Solo texto plano (sin caracteres de control salvo salto de línea), asunto ≤ 80 y cuerpo ≤ 2.000 caracteres.
--  * Antiabuso: 10 mensajes por minuto y 200 al día por imperio; bloqueo de remitentes por el destinatario
--    (el remitente bloqueado no recibe pista de ello: su mensaje simplemente no llega).
--  * Cada lado borra su copia; la fila desaparece cuando ambos la han borrado.
--  * Idempotente por (remitente, request_id).


CREATE TABLE nova.messages (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 universe_id bigint NOT NULL,
 sender_id uuid NOT NULL,
 recipient_id uuid,
 alliance_id uuid,
 request_id uuid NOT NULL,
 subject text NOT NULL CHECK(char_length(subject) BETWEEN 1 AND 80 AND subject !~ '[[:cntrl:]]'),
 body text NOT NULL CHECK(char_length(body) BETWEEN 1 AND 2000 AND body !~ '[\x01-\x09\x0b-\x1f\x7f]'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 read_at timestamptz,
 sender_deleted boolean NOT NULL DEFAULT false,
 recipient_deleted boolean NOT NULL DEFAULT false,
 hidden boolean NOT NULL DEFAULT false,
 CHECK((recipient_id IS NULL)<>(alliance_id IS NULL)),
 CHECK(recipient_id IS NULL OR recipient_id<>sender_id),
 UNIQUE(sender_id,request_id),
 FOREIGN KEY(universe_id,sender_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(universe_id,recipient_id) REFERENCES nova.empires(universe_id,id)
);
CREATE INDEX messages_inbox ON nova.messages(recipient_id,id DESC) WHERE NOT recipient_deleted AND NOT hidden;
CREATE INDEX messages_sent ON nova.messages(sender_id,id DESC) WHERE NOT sender_deleted;
CREATE INDEX messages_alliance ON nova.messages(alliance_id,id DESC) WHERE alliance_id IS NOT NULL;
CREATE INDEX messages_rate ON nova.messages(sender_id,created_at);

CREATE TABLE nova.message_blocks (
 empire_id uuid NOT NULL REFERENCES nova.empires(id),
 blocked_id uuid NOT NULL REFERENCES nova.empires(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(empire_id,blocked_id),
 CHECK(empire_id<>blocked_id)
);
ALTER TABLE nova.messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.message_blocks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.messages,nova.message_blocks FROM PUBLIC;
-- Sin privilegios directos para nova_onboarding: todo pasa por las funciones de abajo.

-- Imperio del jugador conectado (o error). Bloquea el imperio para serializar sus órdenes.
CREATE FUNCTION nova.message_actor(p_empire uuid) RETURNS nova.empires
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires;
BEGIN
 SELECT * INTO e FROM nova.empires WHERE id=p_empire AND NOT npc AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 RETURN e;
END $$;

-- Normaliza el texto: saltos de línea Windows → \n, sin espacios sobrantes al principio y al final.
CREATE FUNCTION nova.message_clean(p text) RETURNS text
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$ SELECT btrim(replace(replace(replace(coalesce(p,''),E'\r\n',E'\n'),E'\r',E'\n'),E'\t','  '),E' \n') $$;

-- Envío. p_to: nombre del imperio destinatario, o NULL para el canal de alianza.
CREATE FUNCTION nova.send_message(p_empire uuid,p_request uuid,p_to text,p_subject text,p_body text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; r nova.empires; prev record; ally uuid; subj text; txt text; mid bigint; blocked boolean:=false;
BEGIN
 IF p_request IS NULL THEN RAISE EXCEPTION 'Invalid message'; END IF;
 e:=nova.message_actor(p_empire);
 subj:=btrim(coalesce(p_subject,'')); txt:=nova.message_clean(p_body);
 SELECT id,recipient_id,alliance_id INTO prev FROM nova.messages WHERE sender_id=p_empire AND request_id=p_request;
 IF FOUND THEN RETURN jsonb_build_object('messageId',prev.id::text,'requestId',p_request); END IF;
 IF char_length(subj) NOT BETWEEN 1 AND 80 OR subj ~ '[[:cntrl:]]' OR char_length(txt) NOT BETWEEN 1 AND 2000 OR txt ~ '[\x01-\x09\x0b-\x1f\x7f]' THEN
   RAISE EXCEPTION 'Invalid message';
 END IF;
 IF (SELECT count(*) FROM nova.messages WHERE sender_id=p_empire AND created_at>clock_timestamp()-interval '1 minute')>=10
    OR (SELECT count(*) FROM nova.messages WHERE sender_id=p_empire AND created_at>clock_timestamp()-interval '1 day')>=200 THEN
   RAISE EXCEPTION 'Message rate';
 END IF;
 IF p_to IS NULL THEN
   SELECT alliance_id INTO ally FROM nova.alliance_members WHERE empire_id=p_empire;
   IF ally IS NULL THEN RAISE EXCEPTION 'No alliance'; END IF;
   INSERT INTO nova.messages(universe_id,sender_id,alliance_id,request_id,subject,body) VALUES(e.universe_id,p_empire,ally,p_request,subj,txt) RETURNING id INTO mid;
 ELSE
   SELECT * INTO r FROM nova.empires WHERE universe_id=e.universe_id AND lower(name)=lower(btrim(p_to)) AND NOT npc;
   IF NOT FOUND OR r.id=p_empire THEN RAISE EXCEPTION 'Recipient not found'; END IF;
   blocked:=EXISTS(SELECT 1 FROM nova.message_blocks WHERE empire_id=r.id AND blocked_id=p_empire);
   INSERT INTO nova.messages(universe_id,sender_id,recipient_id,request_id,subject,body,hidden) VALUES(e.universe_id,p_empire,r.id,p_request,subj,txt,blocked) RETURNING id INTO mid;
 END IF;
 RETURN jsonb_build_object('messageId',mid::text,'requestId',p_request);
END $$;

-- Lectura paginada. p_folder: inbox | sent | alliance. p_before: id para paginar (NULL = los más recientes).
CREATE FUNCTION nova.read_messages(p_empire uuid,p_folder text,p_before bigint,p_limit integer DEFAULT 30) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e record; ally uuid; lim integer:=least(greatest(coalesce(p_limit,30),1),50); out jsonb;
BEGIN
 SELECT id,universe_id INTO e FROM nova.empires WHERE id=p_empire AND NOT npc AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_folder NOT IN ('inbox','sent','alliance') THEN RAISE EXCEPTION 'Invalid message'; END IF;
 IF p_folder='alliance' THEN SELECT alliance_id INTO ally FROM nova.alliance_members WHERE empire_id=p_empire; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',m.id::text,'subject',m.subject,'body',m.body,'createdAt',m.created_at,
   'from',s.name,'fromRace',s.race_id,'to',r.name,'read',m.read_at IS NOT NULL OR p_folder<>'inbox','mine',m.sender_id=p_empire) ORDER BY m.id DESC),'[]'::jsonb)
 INTO out FROM (
   SELECT * FROM nova.messages m WHERE (p_before IS NULL OR m.id<p_before) AND CASE p_folder
     WHEN 'inbox' THEN m.recipient_id=p_empire AND NOT m.recipient_deleted AND NOT m.hidden
     WHEN 'sent' THEN m.sender_id=p_empire AND NOT m.sender_deleted AND m.recipient_id IS NOT NULL
     ELSE ally IS NOT NULL AND m.alliance_id=ally END
   ORDER BY m.id DESC LIMIT lim) m
 JOIN nova.empires s ON s.id=m.sender_id LEFT JOIN nova.empires r ON r.id=m.recipient_id;
 RETURN jsonb_build_object('folder',p_folder,'messages',out,'hasAlliance',ally IS NOT NULL OR p_folder<>'alliance');
END $$;

-- Resumen para la instantánea: no leídos y el último mensaje recibido (para el aviso del portal en vivo).
CREATE FUNCTION nova.message_summary(p_empire uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object(
  'unread',(SELECT count(*) FROM nova.messages WHERE recipient_id=p_empire AND read_at IS NULL AND NOT recipient_deleted AND NOT hidden),
  'latest',(SELECT jsonb_build_object('id',m.id::text,'from',s.name,'subject',m.subject) FROM nova.messages m JOIN nova.empires s ON s.id=m.sender_id
            WHERE m.recipient_id=p_empire AND NOT m.recipient_deleted AND NOT m.hidden ORDER BY m.id DESC LIMIT 1),
  'blocked',COALESCE((SELECT jsonb_agg(b.name ORDER BY b.name) FROM nova.message_blocks x JOIN nova.empires b ON b.id=x.blocked_id WHERE x.empire_id=p_empire),'[]'::jsonb))
 FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid
$$;

-- Marcar como leídos (solo mensajes recibidos).
CREATE FUNCTION nova.mark_messages_read(p_empire uuid,p_ids bigint[]) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE n integer;
BEGIN
 PERFORM nova.message_actor(p_empire);
 IF p_ids IS NULL OR cardinality(p_ids) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid message'; END IF;
 UPDATE nova.messages SET read_at=clock_timestamp() WHERE recipient_id=p_empire AND id=ANY(p_ids) AND read_at IS NULL;
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN jsonb_build_object('read',n);
END $$;

-- Borrar la copia propia (recibido o enviado).
CREATE FUNCTION nova.delete_message(p_empire uuid,p_id bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m nova.messages;
BEGIN
 PERFORM nova.message_actor(p_empire);
 SELECT * INTO m FROM nova.messages WHERE id=p_id AND (recipient_id=p_empire OR (sender_id=p_empire AND recipient_id IS NOT NULL)) FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Message not found'; END IF;
 IF m.recipient_id=p_empire THEN UPDATE nova.messages SET recipient_deleted=true WHERE id=p_id; END IF;
 IF m.sender_id=p_empire THEN UPDATE nova.messages SET sender_deleted=true WHERE id=p_id; END IF;
 DELETE FROM nova.messages WHERE id=p_id AND sender_deleted AND (recipient_deleted OR hidden);
 RETURN jsonb_build_object('deleted',p_id::text);
END $$;

-- Bloquear o desbloquear a un remitente por su nombre de imperio.
CREATE FUNCTION nova.block_sender(p_empire uuid,p_name text,p_blocked boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; o uuid;
BEGIN
 e:=nova.message_actor(p_empire);
 SELECT id INTO o FROM nova.empires WHERE universe_id=e.universe_id AND lower(name)=lower(btrim(coalesce(p_name,''))) AND id<>p_empire;
 IF o IS NULL THEN RAISE EXCEPTION 'Recipient not found'; END IF;
 IF p_blocked THEN
   INSERT INTO nova.message_blocks(empire_id,blocked_id) VALUES(p_empire,o) ON CONFLICT DO NOTHING;
   UPDATE nova.messages SET hidden=true WHERE recipient_id=p_empire AND sender_id=o;
 ELSE
   DELETE FROM nova.message_blocks WHERE empire_id=p_empire AND blocked_id=o;
 END IF;
 RETURN jsonb_build_object('name',btrim(p_name),'blocked',p_blocked);
END $$;

REVOKE EXECUTE ON FUNCTION nova.message_actor(uuid),nova.message_clean(text),nova.send_message(uuid,uuid,text,text,text),
 nova.read_messages(uuid,text,bigint,integer),nova.message_summary(uuid),nova.mark_messages_read(uuid,bigint[]),
 nova.delete_message(uuid,bigint),nova.block_sender(uuid,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.send_message(uuid,uuid,text,text,text),nova.read_messages(uuid,text,bigint,integer),nova.message_summary(uuid),
 nova.mark_messages_read(uuid,bigint[]),nova.delete_message(uuid,bigint),nova.block_sender(uuid,text,boolean) TO nova_onboarding;


DO $$
DECLARE b record;
BEGIN
 SELECT * INTO b FROM nova_upgrade_before;
 IF (SELECT count(*) FROM nova.planets)<>b.planets OR (SELECT count(*) FROM nova.empires)<>b.empires THEN RAISE EXCEPTION 'Planetas o imperios cambiados por la actualización'; END IF;
 IF (SELECT string_agg(slug||'='||state,',' ORDER BY slug) FROM nova.universes) IS DISTINCT FROM b.universes THEN RAISE EXCEPTION 'Estado de universos cambiado'; END IF;
 IF (SELECT string_agg(id||'='||enabled,',' ORDER BY id) FROM nova.races) IS DISTINCT FROM b.races THEN RAISE EXCEPTION 'Razas habilitadas cambiadas'; END IF;
 IF to_regclass('nova.messages') IS NULL OR to_regproc('nova.message_summary') IS NULL THEN RAISE EXCEPTION 'Actualización incompleta'; END IF;
 IF NOT has_function_privilege('nova_api','nova.message_summary(uuid)','EXECUTE') THEN RAISE EXCEPTION 'La API no puede usar la mensajería'; END IF;
 RAISE NOTICE 'Alpha 2.0 aplicada: % planetas, % imperios, universos %, razas %',b.planets,b.empires,b.universes,b.races;
END $$;
