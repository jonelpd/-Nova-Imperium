-- Development-only colony capture. Do not enable on a public server.
BEGIN;
ALTER TABLE nova.attacks ADD COLUMN conquest boolean NOT NULL DEFAULT false;
-- Explicit conquest intent is part of the idempotent command payload.
CREATE FUNCTION nova.queue_attack_mode(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint,p_fleet jsonb,p_conquest boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; item record; target uuid; n bigint:=0; q bigint; dist integer; sec integer; fuel_cost bigint; arrival timestamptz; back_at timestamptz; data jsonb; out_data jsonb;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_conquest IS NULL OR p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target OR p_fleet IS NULL OR jsonb_typeof(p_fleet)<>'object' OR p_fleet='{}'::jsonb THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 FOR item IN SELECT key,value FROM jsonb_each(p_fleet) LOOP
   IF item.key NOT IN ('caza','fragata','carguero') OR jsonb_typeof(item.value)<>'number' OR item.value::text !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
   n:=n+item.value::text::bigint;
 END LOOP;
 IF n>1000 OR NOT (p_fleet?'caza' OR p_fleet?'fragata') THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 IF p_conquest AND NOT (p_fleet?'fragata') THEN RAISE EXCEPTION 'Conquest requires frigate'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text,'fleet',p_fleet);
 IF p_conquest THEN data:=data||jsonb_build_object('conquest',true); END IF;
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
 IF p_conquest AND dst.homeworld THEN RAISE EXCEPTION 'Homeworld protected'; END IF;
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
 INSERT INTO nova.attacks(empire_id,universe_id,mission_id,defender_id,origin_id,target_id,arrive_at,return_at,fleet,fuel,conquest) VALUES(p_empire,u,p_request,target,p_origin,p_target,arrival,back_at,p_fleet,fuel_cost,p_conquest);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'attack_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'attack_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $$;


CREATE OR REPLACE FUNCTION nova.queue_attack(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint,p_fleet jsonb) RETURNS jsonb
LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT nova.queue_attack_mode(p_empire,p_request,p_origin,p_target,p_fleet,false)
$$;
-- Internal only, called from finish_attack after bilateral locks and combat.
-- Conservative v1: reject a capture if any dependent operation is still active.
-- Never change an occupied world's ownership outside this transaction.
CREATE FUNCTION nova.capture_quiet_colony(p_empire uuid,p_mission uuid) RETURNS text
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE m record; p record; bal record;
BEGIN
 SELECT * INTO STRICT m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission AND conquest AND phase='outbound';
 SELECT * INTO STRICT p FROM nova.planets WHERE id=m.target_id AND universe_id=m.universe_id FOR UPDATE;
 IF p.homeworld OR p.owner_id IS DISTINCT FROM m.defender_id THEN RETURN 'protected_target'; END IF;
 IF EXISTS(SELECT 1 FROM nova.inventory WHERE planet_id=p.id AND quantity>0) THEN RETURN 'military_requirements'; END IF;
 IF EXISTS(SELECT 1 FROM nova.events e WHERE e.empire_id=m.defender_id AND e.completed_at IS NULL AND e.payload->>'planetId'=p.id::text)
 OR EXISTS(SELECT 1 FROM nova.transports t WHERE t.phase<>'done' AND (t.origin_id=p.id OR t.target_id=p.id))
 OR EXISTS(SELECT 1 FROM nova.colonizations c WHERE c.phase IN ('outbound','returning') AND c.origin_id=p.id)
 OR EXISTS(SELECT 1 FROM nova.spy_missions s WHERE s.phase<>'done' AND s.origin_id=p.id)
 OR EXISTS(SELECT 1 FROM nova.attacks a WHERE a.phase<>'done' AND (a.origin_id=p.id OR a.target_id=p.id) AND (a.empire_id,a.mission_id)<>(m.empire_id,m.mission_id))
 THEN RETURN 'pending_operations'; END IF;
 -- Settle using old owner's race/tech before moving the balance and buildings.
 PERFORM 1 FROM nova.economy a WHERE a.planet_id=p.id AND a.calculated_at<=m.arrive_at FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invalid conquest chronology'; END IF;
 SELECT * INTO STRICT bal FROM nova.project_economy(p.id,m.arrive_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen,calculated_at=m.arrive_at WHERE planet_id=p.id;
 UPDATE nova.planets SET owner_id=m.empire_id WHERE id=p.id AND owner_id=m.defender_id AND NOT homeworld;
 IF NOT FOUND THEN RAISE EXCEPTION 'Conquest ownership changed'; END IF;
 RETURN 'captured';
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
   report:=jsonb_build_object('outcome','cancelled','reason','protection_or_target_changed');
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


REVOKE EXECUTE ON FUNCTION nova.queue_attack_mode(uuid,uuid,bigint,bigint,jsonb,boolean),nova.capture_quiet_colony(uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.queue_attack_mode(uuid,uuid,bigint,bigint,jsonb,boolean) TO nova_onboarding;
-- capture_quiet_colony is deliberately not granted to API or worker role.
COMMIT;
