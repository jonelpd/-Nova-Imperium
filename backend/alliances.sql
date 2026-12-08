-- Development-only alliance membership. Diplomacy and PvP integration follow.
BEGIN;
CREATE TABLE nova.alliances(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), universe_id bigint NOT NULL REFERENCES nova.universes(id),
 name text NOT NULL CHECK(name=btrim(name) AND char_length(name) BETWEEN 3 AND 40 AND name !~ '[[:cntrl:]]'),
 tag text NOT NULL CHECK(tag ~ '^[A-Z0-9]{2,6}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(universe_id,id), UNIQUE(universe_id,tag)
);
CREATE UNIQUE INDEX alliance_names ON nova.alliances(universe_id,lower(name));
CREATE TABLE nova.alliance_members(
 universe_id bigint NOT NULL, alliance_id uuid NOT NULL, empire_id uuid PRIMARY KEY,
 role text NOT NULL CHECK(role IN ('leader','officer','member')), joined_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(universe_id,alliance_id) REFERENCES nova.alliances(universe_id,id) ON DELETE CASCADE,
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id)
);
CREATE UNIQUE INDEX one_alliance_leader ON nova.alliance_members(alliance_id) WHERE role='leader';
CREATE INDEX alliance_roster ON nova.alliance_members(alliance_id,joined_at);
CREATE TABLE nova.alliance_applications(
 universe_id bigint NOT NULL, alliance_id uuid NOT NULL, empire_id uuid PRIMARY KEY,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(universe_id,alliance_id) REFERENCES nova.alliances(universe_id,id) ON DELETE CASCADE,
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id)
);
CREATE INDEX alliance_pending ON nova.alliance_applications(alliance_id,created_at);
ALTER TABLE nova.alliances ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.alliance_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.alliance_applications ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.alliances,nova.alliance_members,nova.alliance_applications FROM PUBLIC;

-- A short universe-scoped lock serializes membership transitions, not gameplay.
-- Requests are authenticated by the existing server account context.
CREATE FUNCTION nova.alliance_command(p_empire uuid,p_request uuid,p_kind text,p_data jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; own nova.alliance_members; target_member nova.alliance_members;
 aid uuid; tid uuid; aname text; atag text; previous record; out_data jsonb; member_count integer;
BEGIN
 e:=nova.market_actor(p_empire);
 IF p_request IS NULL OR p_kind IS NULL OR p_data IS NULL OR jsonb_typeof(p_data)<>'object' THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-alliance:'||e.universe_id::text,0)) THEN RAISE EXCEPTION 'Alliance contention' USING ERRCODE='40001'; END IF;
 SELECT c.kind,c.request,c.result INTO previous FROM nova.commands c WHERE c.empire_id=p_empire AND c.request_id=p_request;
 IF FOUND THEN
   IF previous.kind<>p_kind OR previous.request<>p_data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN previous.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=e.universe_id AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO own FROM nova.alliance_members WHERE empire_id=p_empire;
 IF p_kind='alliance_create' THEN
   IF (SELECT count(*) FROM jsonb_object_keys(p_data))<>2 OR jsonb_typeof(p_data->'name') IS DISTINCT FROM 'string' OR jsonb_typeof(p_data->'tag') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
   aname:=p_data->>'name'; atag:=p_data->>'tag';
   IF aname<>btrim(aname) OR char_length(aname) NOT BETWEEN 3 AND 40 OR aname~'[[:cntrl:]]' OR atag!~'^[A-Z0-9]{2,6}$' THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
   IF own.empire_id IS NOT NULL THEN RAISE EXCEPTION 'Already member'; END IF;
   IF EXISTS(SELECT 1 FROM nova.alliances WHERE universe_id=e.universe_id AND (lower(name)=lower(aname) OR tag=atag)) THEN RAISE EXCEPTION 'Alliance name in use'; END IF;
   INSERT INTO nova.alliances(universe_id,name,tag) VALUES(e.universe_id,aname,atag) RETURNING id INTO aid;
   INSERT INTO nova.alliance_members(universe_id,alliance_id,empire_id,role) VALUES(e.universe_id,aid,p_empire,'leader');
   DELETE FROM nova.alliance_applications WHERE empire_id=p_empire;
 ELSIF p_kind='alliance_apply' THEN
   IF (SELECT count(*) FROM jsonb_object_keys(p_data))<>1 OR jsonb_typeof(p_data->'allianceId') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
   aid:=(p_data->>'allianceId')::uuid;
   IF own.empire_id IS NOT NULL THEN RAISE EXCEPTION 'Already member'; END IF;
   IF NOT EXISTS(SELECT 1 FROM nova.alliances WHERE id=aid AND universe_id=e.universe_id) THEN RAISE EXCEPTION 'Alliance not found'; END IF;
   IF EXISTS(SELECT 1 FROM nova.alliance_applications WHERE empire_id=p_empire) THEN RAISE EXCEPTION 'Application pending'; END IF;
   IF (SELECT count(*) FROM nova.alliance_applications WHERE alliance_id=aid)>=100 THEN RAISE EXCEPTION 'Application limit'; END IF;
   INSERT INTO nova.alliance_applications(universe_id,alliance_id,empire_id) VALUES(e.universe_id,aid,p_empire);
 ELSIF p_kind='alliance_withdraw' THEN
   IF p_data<>'{}'::jsonb THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
   DELETE FROM nova.alliance_applications WHERE empire_id=p_empire RETURNING alliance_id INTO aid;
   IF NOT FOUND THEN RAISE EXCEPTION 'Application not found'; END IF;
 ELSE
   IF own.empire_id IS NULL THEN RAISE EXCEPTION 'Not a member'; END IF;
   aid:=own.alliance_id;
   IF p_kind IN ('alliance_accept','alliance_reject','alliance_kick','alliance_promote','alliance_demote','alliance_transfer') THEN
     IF (SELECT count(*) FROM jsonb_object_keys(p_data))<>1 OR jsonb_typeof(p_data->'empireId') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
     tid:=(p_data->>'empireId')::uuid;
     IF tid=p_empire THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
     IF p_kind IN ('alliance_accept','alliance_reject') THEN
       IF own.role NOT IN ('leader','officer') THEN RAISE EXCEPTION 'Alliance permission denied'; END IF;
       IF NOT EXISTS(SELECT 1 FROM nova.alliance_applications WHERE empire_id=tid AND alliance_id=aid AND universe_id=e.universe_id) THEN RAISE EXCEPTION 'Application not found'; END IF;
       IF p_kind='alliance_accept' THEN
         IF EXISTS(SELECT 1 FROM nova.alliance_members WHERE empire_id=tid) THEN RAISE EXCEPTION 'Already member'; END IF;
         IF (SELECT count(*) FROM nova.alliance_members WHERE alliance_id=aid)>=50 THEN RAISE EXCEPTION 'Alliance full'; END IF;
         INSERT INTO nova.alliance_members(universe_id,alliance_id,empire_id,role) VALUES(e.universe_id,aid,tid,'member');
       END IF;
       DELETE FROM nova.alliance_applications WHERE empire_id=tid AND alliance_id=aid;
     ELSE
       IF own.role<>'leader' THEN RAISE EXCEPTION 'Alliance permission denied'; END IF;
       SELECT * INTO target_member FROM nova.alliance_members WHERE empire_id=tid AND alliance_id=aid;
       IF NOT FOUND THEN RAISE EXCEPTION 'Member not found'; END IF;
       IF p_kind='alliance_kick' THEN
         DELETE FROM nova.alliance_members WHERE empire_id=tid;
       ELSIF p_kind='alliance_promote' THEN
         UPDATE nova.alliance_members SET role='officer' WHERE empire_id=tid AND role='member';
         IF NOT FOUND THEN RAISE EXCEPTION 'Invalid member role'; END IF;
       ELSIF p_kind='alliance_demote' THEN
         UPDATE nova.alliance_members SET role='member' WHERE empire_id=tid AND role='officer';
         IF NOT FOUND THEN RAISE EXCEPTION 'Invalid member role'; END IF;
       ELSE
         UPDATE nova.alliance_members SET role='member' WHERE empire_id=p_empire;
         UPDATE nova.alliance_members SET role='leader' WHERE empire_id=tid;
       END IF;
     END IF;
   ELSIF p_kind IN ('alliance_leave','alliance_disband') THEN
     IF p_data<>'{}'::jsonb THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
     IF p_kind='alliance_leave' THEN
       IF own.role='leader' THEN RAISE EXCEPTION 'Transfer leadership first'; END IF;
       DELETE FROM nova.alliance_members WHERE empire_id=p_empire;
     ELSE
       IF own.role<>'leader' THEN RAISE EXCEPTION 'Alliance permission denied'; END IF;
       IF (SELECT count(*) FROM nova.alliance_members WHERE alliance_id=aid)>1 THEN RAISE EXCEPTION 'Alliance not empty'; END IF;
       DELETE FROM nova.alliances WHERE id=aid;
     END IF;
   ELSE RAISE EXCEPTION 'Invalid alliance order';
   END IF;
 END IF;
 out_data:=jsonb_build_object('allianceId',aid,'action',p_kind,'ok',true);
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(e.universe_id,p_empire,p_request,p_kind,p_data,out_data);
 RETURN out_data;
END $$;
CREATE FUNCTION nova.read_alliances(p_universe bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('alliances',coalesce((SELECT jsonb_agg(q ORDER BY q.tag) FROM
 (SELECT a.id AS "allianceId",a.name,a.tag,(SELECT count(*) FROM nova.alliance_members m WHERE m.alliance_id=a.id) AS "memberCount"
 FROM nova.alliances a WHERE a.universe_id=p_universe ORDER BY a.tag LIMIT 100) q),'[]'::jsonb))
 WHERE EXISTS(SELECT 1 FROM nova.universes v WHERE v.id=p_universe AND v.state='open')
 AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.universe_id=p_universe AND NOT e.npc AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid)
$$;
CREATE FUNCTION nova.read_own_alliance(p_empire uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; own nova.alliance_members; a nova.alliances; pending jsonb; roster jsonb;
BEGIN
 e:=nova.market_actor(p_empire);
 SELECT * INTO own FROM nova.alliance_members WHERE empire_id=p_empire;
 IF NOT FOUND THEN
   RETURN jsonb_build_object('alliance',NULL,'application',(SELECT jsonb_build_object('allianceId',v.id,'name',v.name,'tag',v.tag) FROM nova.alliance_applications x JOIN nova.alliances v ON v.id=x.alliance_id WHERE x.empire_id=p_empire));
 END IF;
 SELECT * INTO STRICT a FROM nova.alliances WHERE id=own.alliance_id;
 SELECT coalesce(jsonb_agg(jsonb_build_object('empireId',m.empire_id,'name',x.name,'raceId',x.race_id,'role',m.role) ORDER BY m.joined_at,m.empire_id),'[]'::jsonb)
 INTO roster FROM nova.alliance_members m JOIN nova.empires x ON x.id=m.empire_id WHERE m.alliance_id=a.id;
 pending:='[]'::jsonb;
 IF own.role IN ('leader','officer') THEN
   SELECT coalesce(jsonb_agg(jsonb_build_object('empireId',m.empire_id,'name',x.name,'raceId',x.race_id) ORDER BY m.created_at,m.empire_id),'[]'::jsonb)
   INTO pending FROM nova.alliance_applications m JOIN nova.empires x ON x.id=m.empire_id WHERE m.alliance_id=a.id;
 END IF;
 RETURN jsonb_build_object('alliance',jsonb_build_object('allianceId',a.id,'name',a.name,'tag',a.tag,'role',own.role,'members',roster,'applications',pending),'application',NULL);
END $$;
REVOKE EXECUTE ON FUNCTION nova.alliance_command(uuid,uuid,text,jsonb),nova.read_alliances(bigint),nova.read_own_alliance(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.alliance_command(uuid,uuid,text,jsonb),nova.read_alliances(bigint),nova.read_own_alliance(uuid) TO nova_onboarding;
COMMIT;
