-- Development-only diplomacy; install after alliances.sql.
BEGIN;
CREATE TABLE nova.diplomatic_relations(
 universe_id bigint NOT NULL, alliance_a uuid NOT NULL, alliance_b uuid NOT NULL,
 state text NOT NULL DEFAULT 'neutral' CHECK(state IN ('neutral','pact','war')),
 proposed_by uuid, proposal text CHECK(proposal IN ('pact','peace')),
 changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(alliance_a,alliance_b),
 FOREIGN KEY(universe_id,alliance_a) REFERENCES nova.alliances(universe_id,id) ON DELETE CASCADE,
 FOREIGN KEY(universe_id,alliance_b) REFERENCES nova.alliances(universe_id,id) ON DELETE CASCADE,
 CHECK(alliance_a<alliance_b),
 CHECK((proposal IS NULL AND proposed_by IS NULL) OR (proposal IS NOT NULL AND proposed_by IS NOT NULL AND proposed_by IN (alliance_a,alliance_b))),
 CHECK(proposal IS NULL OR (proposal='pact' AND state='neutral') OR (proposal='peace' AND state='war'))
);
CREATE INDEX diplomatic_a ON nova.diplomatic_relations(universe_id,alliance_a);
CREATE INDEX diplomatic_b ON nova.diplomatic_relations(universe_id,alliance_b);
ALTER TABLE nova.diplomatic_relations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.diplomatic_relations FROM PUBLIC;
CREATE INDEX attack_universe_due ON nova.attacks(universe_id,arrive_at) WHERE phase='outbound';
-- Use the same short lock for membership, diplomacy and battle decisions.
-- Reject changes while due battles await resolution: no retroactive diplomacy.
CREATE FUNCTION nova.diplomacy_lock(p_universe bigint) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-alliance:'||p_universe::text,0)) THEN RAISE EXCEPTION 'Diplomacy contention' USING ERRCODE='40001'; END IF;
END $$;
CREATE FUNCTION nova.diplomacy_guard_due(p_universe bigint) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
BEGIN
 IF EXISTS(SELECT 1 FROM nova.attacks WHERE universe_id=p_universe AND phase='outbound' AND arrive_at<=clock_timestamp()) THEN RAISE EXCEPTION 'Battle pending' USING ERRCODE='40001'; END IF;
END $$;
CREATE FUNCTION nova.diplomacy_protected(p_attacker uuid,p_defender uuid) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT EXISTS(SELECT 1 FROM nova.alliance_members a JOIN nova.alliance_members b ON a.universe_id=b.universe_id
 WHERE a.empire_id=p_attacker AND b.empire_id=p_defender AND
 (a.alliance_id=b.alliance_id OR EXISTS(SELECT 1 FROM nova.diplomatic_relations r
 WHERE r.alliance_a=least(a.alliance_id,b.alliance_id) AND r.alliance_b=greatest(a.alliance_id,b.alliance_id) AND r.state='pact')))
$$;
CREATE OR REPLACE FUNCTION nova.alliance_command(p_empire uuid,p_request uuid,p_kind text,p_data jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; own nova.alliance_members; target_member nova.alliance_members;
 aid uuid; tid uuid; aname text; atag text; previous record; out_data jsonb; member_count integer;
BEGIN
 e:=nova.market_actor(p_empire);
 IF p_request IS NULL OR p_kind IS NULL OR p_data IS NULL OR jsonb_typeof(p_data)<>'object' THEN RAISE EXCEPTION 'Invalid alliance order'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-alliance:'||e.universe_id::text,0)) THEN RAISE EXCEPTION 'Alliance contention' USING ERRCODE='40001'; END IF;
 PERFORM nova.diplomacy_guard_due(e.universe_id);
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

CREATE OR REPLACE FUNCTION nova.attack_target(p_empire uuid,p_target bigint) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE u bigint; target uuid;
BEGIN
 SELECT universe_id INTO u FROM nova.empires WHERE id=p_empire AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 SELECT e.id INTO target FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=p_target AND p.universe_id=u AND e.id<>p_empire AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Target unavailable'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-mutate:'||target::text,0)) THEN RAISE EXCEPTION 'Battle contention' USING ERRCODE='40001'; END IF;
 IF EXISTS(SELECT 1 FROM nova.empires WHERE id IN (p_empire,target) AND protection_until>clock_timestamp()) THEN RAISE EXCEPTION 'Empire protected'; END IF;
 PERFORM nova.diplomacy_lock(u);
 IF nova.diplomacy_protected(p_empire,target) THEN RAISE EXCEPTION 'Diplomatic protection'; END IF;
 RETURN target;
END $$;

CREATE OR REPLACE FUNCTION nova.prepare_attack(p_empire uuid,p_mission uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m record; id_to_lock uuid; attacker record; defender record; af jsonb; df jsonb; atc jsonb; dtc jsonb; saved text;
BEGIN
 SELECT * INTO m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission AND phase='outbound' AND arrive_at<=clock_timestamp();
 IF NOT FOUND THEN RETURN NULL; END IF;
 FOR id_to_lock IN SELECT id FROM unnest(ARRAY[m.empire_id,m.defender_id]) x(id) ORDER BY id LOOP
   IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-mutate:'||id_to_lock::text,0)) THEN RAISE EXCEPTION 'Battle contention' USING ERRCODE='40001'; END IF;
 END LOOP;
 SELECT * INTO m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission AND phase='outbound' FOR UPDATE;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF EXISTS(SELECT 1 FROM nova.attacks a WHERE a.phase='outbound' AND (a.empire_id IN (m.empire_id,m.defender_id) OR a.defender_id IN (m.empire_id,m.defender_id)) AND (a.arrive_at,a.empire_id,a.mission_id)<(m.arrive_at,m.empire_id,m.mission_id)) THEN RAISE EXCEPTION 'Earlier battle pending' USING ERRCODE='40001'; END IF;
 PERFORM nova.diplomacy_lock(m.universe_id);
 SELECT * INTO STRICT attacker FROM nova.empires WHERE id=m.empire_id;
 SELECT * INTO STRICT defender FROM nova.empires WHERE id=m.defender_id;
 saved:=coalesce(current_setting('nova.account_id',true),'');
 PERFORM set_config('nova.account_id',attacker.account_id::text,true);
 PERFORM nova.sync_until(attacker.id,m.arrive_at);
 PERFORM set_config('nova.account_id',defender.account_id::text,true);
 PERFORM nova.sync_until(defender.id,m.arrive_at);
 PERFORM set_config('nova.account_id',saved,true);
 IF nova.diplomacy_protected(m.empire_id,m.defender_id) THEN
   RETURN jsonb_build_object('cancelled',true,'attacker',m.fleet,'reason','diplomatic_protection');
 END IF;
 IF attacker.protection_until>m.arrive_at OR defender.protection_until>m.arrive_at OR NOT EXISTS(SELECT 1 FROM nova.planets WHERE id=m.target_id AND owner_id=m.defender_id) THEN
   RETURN jsonb_build_object('cancelled',true,'attacker',m.fleet);
 END IF;
 SELECT coalesce(jsonb_object_agg(unit_id,quantity),'{}'::jsonb) INTO df FROM nova.inventory WHERE planet_id=m.target_id AND quantity>0;
 SELECT coalesce(jsonb_agg(tech_id),'[]'::jsonb) INTO atc FROM nova.research WHERE empire_id=m.empire_id AND level=1;
 SELECT coalesce(jsonb_agg(tech_id),'[]'::jsonb) INTO dtc FROM nova.research WHERE empire_id=m.defender_id AND level=1;
 RETURN jsonb_build_object('cancelled',false,'attacker',m.fleet,'defender',df,'attackerRace',attacker.race_id,'defenderRace',defender.race_id,'attackerTech',atc,'defenderTech',dtc);
END $$;

CREATE OR REPLACE FUNCTION nova.finish_attack(p_empire uuid,p_mission uuid,p_result jsonb) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m record; snapshot jsonb; survivors jsonb; defenders jsonb; item record; event_id bigint; report jsonb; bal record; loot record; cap bigint; lm bigint:=0; lc bigint:=0; lh bigint:=0; captured text:='not_requested';
BEGIN
 snapshot:=nova.prepare_attack(p_empire,p_mission);
 IF snapshot IS NULL THEN RETURN false; END IF;
 SELECT * INTO STRICT m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission;
 SELECT id INTO STRICT event_id FROM nova.events WHERE empire_id=p_empire AND request_id=p_mission AND kind='attack_arrival' AND completed_at IS NULL;
 IF (snapshot->>'cancelled')::boolean THEN
   survivors:=m.fleet;
   report:=jsonb_build_object('outcome','cancelled','reason',coalesce(snapshot->>'reason','protection_or_target_changed'));
   IF m.conquest THEN captured:='cancelled'; END IF;
 ELSE
   survivors:=p_result->'attacker'->'survivors'; defenders:=p_result->'defender'->'survivors';
   IF p_result->>'ruleset' IS DISTINCT FROM 'combat-v1' OR jsonb_typeof(survivors) IS DISTINCT FROM 'object' OR jsonb_typeof(defenders) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Invalid battle result'; END IF;
   IF EXISTS(SELECT 1 FROM jsonb_each_text(survivors) x WHERE NOT (m.fleet?x.key) OR x.value !~ '^[1-9][0-9]*$' OR x.value::numeric>(m.fleet->>x.key)::numeric) OR EXISTS(SELECT 1 FROM jsonb_each_text(defenders) x WHERE NOT ((snapshot->'defender')?x.key) OR x.value !~ '^[1-9][0-9]*$' OR x.value::numeric>(snapshot->'defender'->>x.key)::numeric) THEN RAISE EXCEPTION 'Invalid survivors'; END IF;
   UPDATE nova.inventory SET quantity=coalesce((defenders->>unit_id)::bigint,0) WHERE planet_id=m.target_id AND quantity>0;
   report:=p_result;
   -- Loot only on a decisive victory with surviving cargo ships.
   cap:=coalesce((survivors->>'carguero')::bigint,0)*1000;
   IF m.conquest THEN
     IF defenders<>'{}'::jsonb OR p_result->>'outcome'<>'attacker' OR coalesce((survivors->>'fragata')::bigint,0)<1 THEN
       captured:='military_requirements';
     ELSE
       captured:=nova.capture_quiet_colony(p_empire,p_mission);
     END IF;
   ELSIF survivors<>'{}'::jsonb AND defenders='{}'::jsonb AND p_result->>'outcome'='attacker' AND cap>0 THEN
     PERFORM 1 FROM nova.economy a WHERE a.planet_id=m.target_id AND a.calculated_at<=m.arrive_at FOR UPDATE;
     IF NOT FOUND THEN RAISE EXCEPTION 'Invalid loot chronology'; END IF;
     SELECT * INTO STRICT bal FROM nova.project_economy(m.target_id,m.arrive_at);
     SELECT * INTO STRICT loot FROM nova.allocate_loot(cap,floor(bal.metal/2)::bigint,floor(bal.crystal/2)::bigint,floor(bal.hydrogen/2)::bigint);
     lm:=loot.m; lc:=loot.c; lh:=loot.h;
     UPDATE nova.economy SET metal=bal.metal-lm,crystal=bal.crystal-lc,hydrogen=bal.hydrogen-lh,calculated_at=m.arrive_at WHERE planet_id=m.target_id;
   END IF;
 END IF;
 UPDATE nova.attacks SET fleet=survivors,loot_metal=lm,loot_crystal=lc,loot_hydrogen=lh,phase=CASE WHEN survivors='{}'::jsonb THEN 'done' ELSE 'returning' END WHERE empire_id=p_empire AND mission_id=p_mission;
 UPDATE nova.events SET completed_at=m.arrive_at WHERE id=event_id;
 report:=report||jsonb_build_object('conquest',captured,'loot',jsonb_build_object('metal',lm,'cristal',lc,'hidrogeno',lh),'kind','battle','missionId',p_mission,'targetId',m.target_id::text,'arrivedAt',m.arrive_at);
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at) VALUES(m.universe_id,m.empire_id,event_id,report||jsonb_build_object('side','attacker'),m.arrive_at),(m.universe_id,m.defender_id,NULL,report||jsonb_build_object('side','defender'),m.arrive_at);
 RETURN true;
END $$;



CREATE FUNCTION nova.diplomacy_command(p_empire uuid,p_request uuid,p_kind text,p_other uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; own nova.alliance_members; r nova.diplomatic_relations; lo uuid; hi uuid; data jsonb; out_data jsonb; prev record;
BEGIN
 e:=nova.market_actor(p_empire);
 IF p_request IS NULL OR p_other IS NULL OR p_kind IS NULL THEN RAISE EXCEPTION 'Invalid diplomatic order'; END IF;
 PERFORM nova.diplomacy_lock(e.universe_id);
 data:=jsonb_build_object('allianceId',p_other);
 SELECT c.kind,c.request,c.result INTO prev FROM nova.commands c WHERE c.empire_id=p_empire AND c.request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>p_kind OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 PERFORM nova.diplomacy_guard_due(e.universe_id);
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=e.universe_id AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO own FROM nova.alliance_members WHERE empire_id=p_empire;
 IF NOT FOUND OR own.role<>'leader' THEN RAISE EXCEPTION 'Alliance permission denied'; END IF;
 IF p_other=own.alliance_id OR NOT EXISTS(SELECT 1 FROM nova.alliances WHERE id=p_other AND universe_id=e.universe_id) THEN RAISE EXCEPTION 'Alliance not found'; END IF;
 lo:=least(own.alliance_id,p_other); hi:=greatest(own.alliance_id,p_other);
 SELECT * INTO r FROM nova.diplomatic_relations WHERE alliance_a=lo AND alliance_b=hi;
 IF NOT FOUND THEN
   IF p_kind NOT IN ('diplomacy_propose_pact','diplomacy_war') THEN RAISE EXCEPTION 'Invalid diplomatic transition'; END IF;
   IF (SELECT count(*) FROM nova.diplomatic_relations WHERE universe_id=e.universe_id AND (alliance_a=own.alliance_id OR alliance_b=own.alliance_id))>=100 OR
      (SELECT count(*) FROM nova.diplomatic_relations WHERE universe_id=e.universe_id AND (alliance_a=p_other OR alliance_b=p_other))>=100 THEN RAISE EXCEPTION 'Diplomatic limit'; END IF;
   INSERT INTO nova.diplomatic_relations(universe_id,alliance_a,alliance_b) VALUES(e.universe_id,lo,hi) RETURNING * INTO r;
 END IF;
 IF p_kind='diplomacy_propose_pact' OR p_kind='diplomacy_propose_peace' THEN
   IF r.proposal IS NOT NULL OR (p_kind='diplomacy_propose_pact' AND r.state<>'neutral') OR (p_kind='diplomacy_propose_peace' AND r.state<>'war') THEN RAISE EXCEPTION 'Invalid diplomatic transition'; END IF;
   r.proposal:=CASE WHEN p_kind='diplomacy_propose_pact' THEN 'pact' ELSE 'peace' END; r.proposed_by:=own.alliance_id;
 ELSIF p_kind IN ('diplomacy_accept','diplomacy_reject','diplomacy_withdraw') THEN
   IF r.proposal IS NULL OR (p_kind='diplomacy_withdraw' AND r.proposed_by<>own.alliance_id) OR (p_kind<>'diplomacy_withdraw' AND r.proposed_by=own.alliance_id) THEN RAISE EXCEPTION 'Invalid diplomatic transition'; END IF;
   IF p_kind='diplomacy_accept' THEN r.state:='pact'; r.changed_at:=clock_timestamp(); END IF;
   r.proposal:=NULL; r.proposed_by:=NULL;
 ELSIF p_kind='diplomacy_war' THEN
   IF r.state<>'neutral' OR r.proposal IS NOT NULL THEN RAISE EXCEPTION 'Invalid diplomatic transition'; END IF;
   r.state:='war'; r.changed_at:=clock_timestamp();
 ELSIF p_kind='diplomacy_end_pact' THEN
   IF r.state<>'pact' OR r.changed_at>clock_timestamp()-interval '24 hours' THEN RAISE EXCEPTION 'Pact still active'; END IF;
   r.state:='neutral'; r.changed_at:=clock_timestamp();
 ELSE RAISE EXCEPTION 'Invalid diplomatic order';
 END IF;
 IF r.state='neutral' AND r.proposal IS NULL THEN
   DELETE FROM nova.diplomatic_relations WHERE alliance_a=lo AND alliance_b=hi;
 ELSE
   UPDATE nova.diplomatic_relations SET state=r.state,proposal=r.proposal,proposed_by=r.proposed_by,changed_at=r.changed_at WHERE alliance_a=lo AND alliance_b=hi;
 END IF;
 out_data:=data||jsonb_build_object('state',r.state,'proposal',r.proposal,'action',p_kind);
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(e.universe_id,p_empire,p_request,p_kind,data,out_data);
 RETURN out_data;
END $$;
CREATE FUNCTION nova.read_diplomacy(p_empire uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; aid uuid;
BEGIN
 e:=nova.market_actor(p_empire);
 SELECT alliance_id INTO aid FROM nova.alliance_members WHERE empire_id=p_empire;
 RETURN jsonb_build_object('relations',coalesce((SELECT jsonb_agg(jsonb_build_object('allianceId',a.id,'name',a.name,'tag',a.tag,'state',r.state,'proposal',r.proposal,'proposedByOwn',coalesce(r.proposed_by=aid,false),'changedAt',r.changed_at) ORDER BY a.tag)
 FROM nova.diplomatic_relations r JOIN nova.alliances a ON a.id=CASE WHEN r.alliance_a=aid THEN r.alliance_b ELSE r.alliance_a END
 WHERE r.universe_id=e.universe_id AND (r.alliance_a=aid OR r.alliance_b=aid)),'[]'::jsonb));
END $$;
CREATE TABLE nova.alliance_ranking_rows(
 universe_id bigint NOT NULL REFERENCES nova.universes(id),position bigint NOT NULL,
 name text NOT NULL,tag text NOT NULL,members bigint NOT NULL,score numeric NOT NULL,
 PRIMARY KEY(universe_id,position)
);
ALTER TABLE nova.alliance_ranking_rows ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.alliance_ranking_rows FROM PUBLIC;
CREATE OR REPLACE FUNCTION nova.refresh_ranking(p_universe bigint) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE seen timestamptz; total bigint;
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-ranking:'||p_universe::text,0)) THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=p_universe AND state='open') THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM nova.ranking_meta WHERE universe_id=p_universe AND snapshot_at>clock_timestamp()-interval '5 minutes') THEN RETURN false; END IF;
 seen:=clock_timestamp();
 DELETE FROM nova.ranking_rows WHERE universe_id=p_universe;
 DELETE FROM nova.alliance_ranking_rows WHERE universe_id=p_universe;
 WITH assets AS (
   SELECT p.owner_id AS eid,500::numeric AS pts FROM nova.planets p WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL
   SELECT p.owner_id,100::numeric*b.level FROM nova.buildings b JOIN nova.planets p ON p.id=b.planet_id WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL
   SELECT r.empire_id,150::numeric*r.level FROM nova.research r JOIN nova.empires e ON e.id=r.empire_id WHERE e.universe_id=p_universe
 ), units AS (
   SELECT p.owner_id AS eid,i.unit_id,i.quantity::numeric AS qty FROM nova.inventory i JOIN nova.planets p ON p.id=i.planet_id WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL SELECT t.empire_id,'carguero',t.ships::numeric FROM nova.transports t WHERE t.universe_id=p_universe AND t.phase<>'done'
   UNION ALL SELECT c.empire_id,'arca',1::numeric FROM nova.colonizations c WHERE c.universe_id=p_universe AND c.phase IN ('outbound','returning')
   UNION ALL SELECT s.empire_id,'sonda',s.ships::numeric FROM nova.spy_missions s WHERE s.universe_id=p_universe AND s.phase<>'done'
   UNION ALL SELECT a.empire_id,j.key,j.value::numeric FROM nova.attacks a CROSS JOIN LATERAL jsonb_each_text(a.fleet) j WHERE a.universe_id=p_universe AND a.phase<>'done'
 ), all_points AS (
   SELECT eid,pts FROM assets
   UNION ALL SELECT u.eid,u.qty*(c.metal+c.crystal+c.hydrogen)::numeric/100 FROM units u JOIN nova.unit_catalog c ON c.unit_id=u.unit_id
 ), points AS (
   SELECT eid,floor(sum(pts)) AS score FROM all_points GROUP BY eid
 ), ranked AS (
   SELECT row_number() OVER(ORDER BY coalesce(p.score,0) DESC,e.id) AS position,e.name,e.race_id,e.npc,coalesce(p.score,0) AS score
   FROM nova.empires e LEFT JOIN points p ON p.eid=e.id WHERE e.universe_id=p_universe
 ), collective AS (
   SELECT a.id,a.name,a.tag,count(m.empire_id) AS members,coalesce(sum(p.score),0) AS score
   FROM nova.alliances a JOIN nova.alliance_members m ON m.alliance_id=a.id
   LEFT JOIN points p ON p.eid=m.empire_id WHERE a.universe_id=p_universe GROUP BY a.id,a.name,a.tag
 ), collective_ranked AS (
   SELECT row_number() OVER(ORDER BY score DESC,id) AS position,name,tag,members,score FROM collective
 ), saved_collective AS (
   INSERT INTO nova.alliance_ranking_rows(universe_id,position,name,tag,members,score)
   SELECT p_universe,position,name,tag,members,score FROM collective_ranked WHERE position<=100
   RETURNING position
 )
 INSERT INTO nova.ranking_rows(universe_id,position,empire_name,race_id,npc,score)
 SELECT p_universe,position,name,race_id,npc,score FROM ranked WHERE position<=100;
 SELECT count(*) INTO total FROM nova.empires WHERE universe_id=p_universe;
 INSERT INTO nova.ranking_meta(universe_id,snapshot_at,empire_count) VALUES(p_universe,seen,total)
 ON CONFLICT(universe_id) DO UPDATE SET snapshot_at=EXCLUDED.snapshot_at,empire_count=EXCLUDED.empire_count;
 RETURN true;
END $$;

CREATE FUNCTION nova.read_alliance_ranking(p_universe bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('snapshotAt',m.snapshot_at,'ready',m.snapshot_at IS NOT NULL,
 'entries',coalesce((SELECT jsonb_agg(jsonb_build_object('position',r.position,'name',r.name,'tag',r.tag,'members',r.members,'score',r.score::text) ORDER BY r.position)
 FROM nova.alliance_ranking_rows r WHERE r.universe_id=v.id),'[]'::jsonb))
 FROM nova.universes v LEFT JOIN nova.ranking_meta m ON m.universe_id=v.id WHERE v.id=p_universe AND v.state='open'
$$;
REVOKE EXECUTE ON FUNCTION nova.diplomacy_lock(bigint),nova.diplomacy_guard_due(bigint),nova.diplomacy_protected(uuid,uuid),nova.diplomacy_command(uuid,uuid,text,uuid),nova.read_diplomacy(uuid),nova.read_alliance_ranking(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.diplomacy_command(uuid,uuid,text,uuid),nova.read_diplomacy(uuid),nova.read_alliance_ranking(bigint) TO nova_onboarding;
-- Existing snapshots predate collective ranking; rebuild on next worker pass.
DELETE FROM nova.ranking_meta;
COMMIT;
