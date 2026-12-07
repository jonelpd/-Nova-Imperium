-- Development-only PvP, installed after espionage.sql. Public launch disabled by API default.
BEGIN;
CREATE ROLE nova_battle_worker NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
GRANT USAGE ON SCHEMA nova TO nova_battle_worker;
CREATE TABLE nova.attacks(
 empire_id uuid NOT NULL,universe_id bigint NOT NULL,mission_id uuid NOT NULL,defender_id uuid NOT NULL,
 origin_id bigint NOT NULL,target_id bigint NOT NULL,arrive_at timestamptz NOT NULL,return_at timestamptz NOT NULL,
 fleet jsonb NOT NULL CHECK(jsonb_typeof(fleet)='object'),fuel bigint NOT NULL CHECK(fuel>=0),
 phase text NOT NULL DEFAULT 'outbound' CHECK(phase IN ('outbound','returning','done')),
 PRIMARY KEY(empire_id,mission_id),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(universe_id,defender_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(empire_id,mission_id) REFERENCES nova.commands(empire_id,request_id),
 FOREIGN KEY(universe_id,origin_id) REFERENCES nova.planets(universe_id,id),
 FOREIGN KEY(universe_id,target_id) REFERENCES nova.planets(universe_id,id),
 CHECK(empire_id<>defender_id AND origin_id<>target_id AND return_at>arrive_at)
);
ALTER TABLE nova.attacks ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.attacks FROM PUBLIC;
GRANT SELECT,INSERT ON nova.attacks TO nova_onboarding;
GRANT UPDATE(phase) ON nova.attacks TO nova_onboarding;
CREATE POLICY attacks_owner ON nova.attacks FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=attacks.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=attacks.universe_id));
CREATE INDEX attack_outgoing ON nova.attacks(empire_id,arrive_at,mission_id) WHERE phase='outbound';
CREATE INDEX attack_incoming ON nova.attacks(defender_id,arrive_at,mission_id) WHERE phase='outbound';
CREATE INDEX attack_due ON nova.attacks(arrive_at,empire_id,mission_id) WHERE phase='outbound';
ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload','colonize','spy','attack') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return','attack_arrival') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return') AND completed_at IS NULL AND due_at<=statement_timestamp());

CREATE FUNCTION nova.attack_barrier(p_empire uuid,p_cutoff timestamptz) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires WHERE id=p_empire AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT npc) THEN RAISE EXCEPTION 'Empire not found'; END IF;
 RETURN EXISTS(SELECT 1 FROM nova.attacks WHERE phase='outbound' AND (empire_id=p_empire OR defender_id=p_empire) AND arrive_at<=p_cutoff);
END $$;
CREATE FUNCTION nova.attack_target(p_empire uuid,p_target bigint) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE u bigint; target uuid;
BEGIN
 SELECT universe_id INTO u FROM nova.empires WHERE id=p_empire AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 SELECT e.id INTO target FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=p_target AND p.universe_id=u AND e.id<>p_empire AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Target unavailable'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-mutate:'||target::text,0)) THEN RAISE EXCEPTION 'Battle contention' USING ERRCODE='40001'; END IF;
 IF EXISTS(SELECT 1 FROM nova.empires WHERE id IN (p_empire,target) AND protection_until>clock_timestamp()) THEN RAISE EXCEPTION 'Empire protected'; END IF;
 RETURN target;
END $$;
CREATE FUNCTION nova.return_attack(p_empire uuid,p_mission uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE m record; item record;
BEGIN
 SELECT * INTO STRICT m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF m.phase='done' THEN RETURN; END IF;
 IF m.phase<>'returning' THEN RAISE EXCEPTION 'Battle pending' USING ERRCODE='40001'; END IF;
 FOR item IN SELECT key,value::bigint AS n FROM jsonb_each_text(m.fleet) LOOP
   UPDATE nova.inventory SET quantity=quantity+item.n WHERE planet_id=m.origin_id AND unit_id=item.key;
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved fleet'; END IF;
 END LOOP;
 UPDATE nova.attacks SET phase='done' WHERE empire_id=p_empire AND mission_id=p_mission;
END $$;
CREATE FUNCTION nova.sync_until(p_empire uuid,p_cutoff timestamptz) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz; ev record; pid bigint; bal record; old_level integer; target_level integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc) THEN
   RAISE EXCEPTION 'Empire not found';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 cutoff:=p_cutoff;
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return') AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
   IF ev.kind='attack_return' THEN
     PERFORM nova.return_attack(p_empire,ev.request_id);
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
   IF ev.kind IN ('spy_arrival','spy_return') THEN
     PERFORM nova.resolve_spy(p_empire,ev.id,ev.request_id,ev.kind,ev.due_at);
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
   IF ev.kind IN ('colonize_arrival','colonize_return') THEN
     PERFORM nova.resolve_colonization(p_empire,ev.id,ev.request_id,ev.kind,ev.due_at);
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
   IF ev.kind IN ('transport_arrival','transport_return') THEN
     PERFORM nova.resolve_transport(p_empire,ev.id,ev.request_id,ev.kind,ev.due_at);
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
   IF ev.kind='manufacture' THEN
     pid:=(ev.payload->>'planetId')::bigint;
     IF NOT EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=pid AND p.owner_id=p_empire AND p.universe_id=ev.universe_id) THEN RAISE EXCEPTION 'Invalid manufacturing owner'; END IF;
     IF NOT EXISTS(SELECT 1 FROM nova.unit_catalog c WHERE c.unit_id=ev.payload->>'unitId') OR (ev.payload->>'quantity')::integer NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid manufacturing event'; END IF;
     INSERT INTO nova.inventory(planet_id,unit_id,quantity) VALUES(pid,ev.payload->>'unitId',(ev.payload->>'quantity')::integer)
     ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=inventory.quantity+EXCLUDED.quantity;
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
   IF ev.kind='research' THEN
     IF EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id=ev.payload->>'techId') THEN RAISE EXCEPTION 'Duplicate research event'; END IF;
     FOR pid IN SELECT p.id FROM nova.planets p WHERE p.owner_id=p_empire AND p.universe_id=ev.universe_id ORDER BY p.id LOOP
       PERFORM 1 FROM nova.economy a WHERE a.planet_id=pid AND a.calculated_at<=ev.due_at FOR UPDATE;
       IF NOT FOUND THEN RAISE EXCEPTION 'Invalid research chronology'; END IF;
       SELECT * INTO STRICT bal FROM nova.project_economy(pid,ev.due_at);
       UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen,calculated_at=ev.due_at WHERE planet_id=pid;
     END LOOP;
     INSERT INTO nova.research(empire_id,tech_id,level) VALUES(p_empire,ev.payload->>'techId',1);
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
   pid:=(ev.payload->>'planetId')::bigint;
   IF NOT EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=pid AND p.owner_id=p_empire AND p.universe_id=ev.universe_id) THEN RAISE EXCEPTION 'Invalid construction owner'; END IF;
   PERFORM 1 FROM nova.economy a WHERE a.planet_id=pid AND a.calculated_at<=ev.due_at FOR UPDATE;
   IF NOT FOUND THEN RAISE EXCEPTION 'Invalid construction chronology'; END IF;
   SELECT * INTO STRICT bal FROM nova.project_economy(pid,ev.due_at);
   SELECT COALESCE(max(level),0) INTO old_level FROM nova.buildings WHERE planet_id=pid AND building_id=ev.payload->>'buildingId';
   target_level:=(ev.payload->>'targetLevel')::integer;
   IF target_level<>old_level+1 THEN RAISE EXCEPTION 'Invalid construction level'; END IF;
   UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen,calculated_at=ev.due_at WHERE planet_id=pid;
   UPDATE nova.buildings SET level=target_level WHERE planet_id=pid AND building_id=ev.payload->>'buildingId';
   IF NOT FOUND THEN
     INSERT INTO nova.buildings(planet_id,building_id,level) VALUES(pid,ev.payload->>'buildingId',target_level);
   END IF;
   UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
 END LOOP;
 RETURN cutoff;
END $$;







CREATE OR REPLACE FUNCTION nova.sync_construction(p_empire uuid) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz;
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 cutoff:=clock_timestamp();
 IF nova.attack_barrier(p_empire,cutoff) THEN RAISE EXCEPTION 'Battle pending' USING ERRCODE='40001'; END IF;
 RETURN nova.sync_until(p_empire,cutoff);
END $$;
CREATE FUNCTION nova.queue_attack(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint,p_fleet jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; item record; target uuid; n bigint:=0; q bigint; dist integer; sec integer; fuel_cost bigint; arrival timestamptz; back_at timestamptz; data jsonb; out_data jsonb;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target OR p_fleet IS NULL OR jsonb_typeof(p_fleet)<>'object' OR p_fleet='{}'::jsonb THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 FOR item IN SELECT key,value FROM jsonb_each(p_fleet) LOOP
   IF item.key NOT IN ('caza','fragata','carguero') OR jsonb_typeof(item.value)<>'number' OR item.value::text !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
   n:=n+item.value::text::bigint;
 END LOOP;
 IF n>1000 OR NOT (p_fleet?'caza' OR p_fleet?'fragata') THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text,'fleet',p_fleet);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'attack' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 target:=nova.attack_target(p_empire,p_target);
 SELECT * INTO STRICT dst FROM nova.planets WHERE id=p_target AND owner_id=target AND universe_id=u;
 IF NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='armamento' AND level=1) OR (src.galaxy<>dst.galaxy AND NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1)) THEN RAISE EXCEPTION 'Attack prerequisites'; END IF;
 IF (SELECT count(*) FROM nova.attacks WHERE empire_id=p_empire AND phase<>'done')>=5 THEN RAISE EXCEPTION 'Fleet limit'; END IF;
 FOR item IN SELECT key,value::bigint AS q FROM jsonb_each_text(p_fleet) ORDER BY key LOOP
   UPDATE nova.inventory SET quantity=quantity-item.q WHERE planet_id=p_origin AND unit_id=item.key AND quantity>=item.q;
   IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 END LOOP;
 dist:=abs(src.galaxy-dst.galaxy)*60+abs(src.system_no-dst.system_no)+abs(src.orbit-dst.orbit)*2;
 sec:=greatest(8,ceil((15+dist)/(1+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='impulsos' AND level=1) THEN .35 ELSE 0 END+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='hiperespacio' AND level=1) THEN .65 ELSE 0 END)*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .9 ELSE 1 END));
 fuel_cost:=greatest(5,ceil((8+dist/5.0)*n));
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.hydrogen<fuel_cost THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 arrival:=clock_timestamp()+make_interval(secs=>sec); back_at:=arrival+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',fuel_cost,'arriveAt',arrival,'returnAt',back_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen-fuel_cost,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'attack',data,out_data);
 INSERT INTO nova.attacks(empire_id,universe_id,mission_id,defender_id,origin_id,target_id,arrive_at,return_at,fleet,fuel) VALUES(p_empire,u,p_request,target,p_origin,p_target,arrival,back_at,p_fleet,fuel_cost);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'attack_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'attack_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $$;

-- Only battle worker may invoke cross-account operations. Must run both calls in
-- ONE transaction; prepare takes both locks and processes all preceding events.
CREATE FUNCTION nova.due_attacks(p_limit integer) RETURNS TABLE(empire_id uuid,mission_id uuid)
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT a.empire_id,a.mission_id FROM nova.attacks a WHERE a.phase='outbound' AND a.arrive_at<=statement_timestamp() ORDER BY a.arrive_at,a.empire_id,a.mission_id LIMIT greatest(0,least(p_limit,64))
$$;
CREATE FUNCTION nova.prepare_attack(p_empire uuid,p_mission uuid) RETURNS jsonb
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
 SELECT * INTO STRICT attacker FROM nova.empires WHERE id=m.empire_id;
 SELECT * INTO STRICT defender FROM nova.empires WHERE id=m.defender_id;
 saved:=coalesce(current_setting('nova.account_id',true),'');
 PERFORM set_config('nova.account_id',attacker.account_id::text,true);
 PERFORM nova.sync_until(attacker.id,m.arrive_at);
 PERFORM set_config('nova.account_id',defender.account_id::text,true);
 PERFORM nova.sync_until(defender.id,m.arrive_at);
 PERFORM set_config('nova.account_id',saved,true);
 IF attacker.protection_until>m.arrive_at OR defender.protection_until>m.arrive_at OR NOT EXISTS(SELECT 1 FROM nova.planets WHERE id=m.target_id AND owner_id=m.defender_id) THEN
   RETURN jsonb_build_object('cancelled',true,'attacker',m.fleet);
 END IF;
 SELECT coalesce(jsonb_object_agg(unit_id,quantity),'{}'::jsonb) INTO df FROM nova.inventory WHERE planet_id=m.target_id AND quantity>0;
 SELECT coalesce(jsonb_agg(tech_id),'[]'::jsonb) INTO atc FROM nova.research WHERE empire_id=m.empire_id AND level=1;
 SELECT coalesce(jsonb_agg(tech_id),'[]'::jsonb) INTO dtc FROM nova.research WHERE empire_id=m.defender_id AND level=1;
 RETURN jsonb_build_object('cancelled',false,'attacker',m.fleet,'defender',df,'attackerRace',attacker.race_id,'defenderRace',defender.race_id,'attackerTech',atc,'defenderTech',dtc);
END $$;
CREATE FUNCTION nova.finish_attack(p_empire uuid,p_mission uuid,p_result jsonb) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m record; snapshot jsonb; survivors jsonb; defenders jsonb; item record; event_id bigint; report jsonb;
BEGIN
 snapshot:=nova.prepare_attack(p_empire,p_mission);
 IF snapshot IS NULL THEN RETURN false; END IF;
 SELECT * INTO STRICT m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission;
 SELECT id INTO STRICT event_id FROM nova.events WHERE empire_id=p_empire AND request_id=p_mission AND kind='attack_arrival' AND completed_at IS NULL;
 IF (snapshot->>'cancelled')::boolean THEN
   survivors:=m.fleet;
   report:=jsonb_build_object('outcome','cancelled','reason','protection_or_target_changed');
 ELSE
   survivors:=p_result->'attacker'->'survivors'; defenders:=p_result->'defender'->'survivors';
   IF p_result->>'ruleset' IS DISTINCT FROM 'combat-v1' OR jsonb_typeof(survivors) IS DISTINCT FROM 'object' OR jsonb_typeof(defenders) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Invalid battle result'; END IF;
   IF EXISTS(SELECT 1 FROM jsonb_each_text(survivors) x WHERE NOT (m.fleet?x.key) OR x.value !~ '^[1-9][0-9]*$' OR x.value::numeric>(m.fleet->>x.key)::numeric) OR EXISTS(SELECT 1 FROM jsonb_each_text(defenders) x WHERE NOT ((snapshot->'defender')?x.key) OR x.value !~ '^[1-9][0-9]*$' OR x.value::numeric>(snapshot->'defender'->>x.key)::numeric) THEN RAISE EXCEPTION 'Invalid survivors'; END IF;
   UPDATE nova.inventory SET quantity=coalesce((defenders->>unit_id)::bigint,0) WHERE planet_id=m.target_id AND quantity>0;
   report:=p_result;
 END IF;
 UPDATE nova.attacks SET fleet=survivors,phase=CASE WHEN survivors='{}'::jsonb THEN 'done' ELSE 'returning' END WHERE empire_id=p_empire AND mission_id=p_mission;
 UPDATE nova.events SET completed_at=m.arrive_at WHERE id=event_id;
 report:=report||jsonb_build_object('kind','battle','missionId',p_mission,'targetId',m.target_id::text,'arrivedAt',m.arrive_at);
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at) VALUES(m.universe_id,m.empire_id,event_id,report||jsonb_build_object('side','attacker'),m.arrive_at),(m.universe_id,m.defender_id,NULL,report||jsonb_build_object('side','defender'),m.arrive_at);
 RETURN true;
END $$;
REVOKE EXECUTE ON FUNCTION nova.attack_barrier(uuid,timestamptz),nova.attack_target(uuid,bigint),nova.return_attack(uuid,uuid),nova.sync_until(uuid,timestamptz),nova.queue_attack(uuid,uuid,bigint,bigint,jsonb),nova.due_attacks(integer),nova.prepare_attack(uuid,uuid),nova.finish_attack(uuid,uuid,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.attack_barrier(uuid,timestamptz),nova.attack_target(uuid,bigint),nova.return_attack(uuid,uuid),nova.sync_until(uuid,timestamptz),nova.queue_attack(uuid,uuid,bigint,bigint,jsonb) TO nova_onboarding;
GRANT EXECUTE ON FUNCTION nova.due_attacks(integer),nova.prepare_attack(uuid,uuid),nova.finish_attack(uuid,uuid,jsonb) TO nova_battle_worker;
COMMIT;
