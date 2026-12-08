-- Audit hardening, apply after diplomacy.sql. No destructive changes.
BEGIN;
CREATE OR REPLACE FUNCTION nova.sync_until(p_empire uuid,p_cutoff timestamptz) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz; ev record; pid bigint; bal record; old_level integer; target_level integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND nova.actor_matches(e.id,e.account_id,e.npc)) THEN
   RAISE EXCEPTION 'Empire not found';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 IF p_cutoff IS NULL OR p_cutoff>clock_timestamp() THEN RAISE EXCEPTION 'Invalid synchronization cutoff'; END IF;
 -- A trusted internal battle/market function may settle precisely at arrival;
 -- direct runtime invokers must not advance past an unresolved battle.
 IF current_user<>pg_get_userbyid((SELECT nspowner FROM pg_namespace WHERE nspname='nova')) AND nova.attack_barrier(p_empire,p_cutoff) THEN
   RAISE EXCEPTION 'Battle pending' USING ERRCODE='40001';
 END IF;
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
CREATE OR REPLACE FUNCTION nova.unload_attack_cargo(p_empire uuid,p_mission uuid,p_at timestamptz) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE m record; item record; delivered_m bigint:=0; delivered_c bigint:=0; delivered_h bigint:=0; delivered record; rm bigint; rc bigint; rh bigint; next_phase text;
BEGIN
 SELECT * INTO STRICT m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF m.phase NOT IN ('returning','holding') THEN RAISE EXCEPTION 'Mission not holding'; END IF;
 IF p_at IS NULL OR p_at>clock_timestamp() OR (m.phase='returning' AND NOT EXISTS(SELECT 1 FROM nova.events e WHERE e.empire_id=p_empire AND e.request_id=p_mission AND e.kind='attack_return' AND e.completed_at IS NULL AND e.due_at=p_at)) THEN RAISE EXCEPTION 'Invalid return chronology'; END IF;
 IF m.loot_metal+m.loot_crystal+m.loot_hydrogen>0 THEN
   SELECT * INTO STRICT delivered FROM nova.unload_transport_cargo(p_empire,m.origin_id,p_at,m.loot_metal,m.loot_crystal,m.loot_hydrogen);
   delivered_m:=delivered.m; delivered_c:=delivered.c; delivered_h:=delivered.h;
 END IF;
 rm:=m.loot_metal-delivered_m; rc:=m.loot_crystal-delivered_c; rh:=m.loot_hydrogen-delivered_h;
 next_phase:=CASE WHEN rm+rc+rh=0 THEN 'done' ELSE 'holding' END;
 IF next_phase='done' THEN
   FOR item IN SELECT key,value::bigint AS n FROM jsonb_each_text(m.fleet) LOOP
     UPDATE nova.inventory SET quantity=quantity+item.n WHERE planet_id=m.origin_id AND unit_id=item.key;
     IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved fleet'; END IF;
   END LOOP;
 END IF;
 UPDATE nova.attacks SET loot_metal=rm,loot_crystal=rc,loot_hydrogen=rh,phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 RETURN jsonb_build_object('missionId',p_mission,'phase',next_phase,'delivered',jsonb_build_object('metal',delivered_m,'cristal',delivered_c,'hidrogeno',delivered_h),'remaining',jsonb_build_object('metal',rm,'cristal',rc,'hidrogeno',rh));
END $$;
CREATE OR REPLACE FUNCTION nova.return_attack(p_empire uuid,p_mission uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE m record; ev record; outcome jsonb;
BEGIN
 SELECT * INTO STRICT m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF m.phase='done' THEN RETURN; END IF;
 IF m.phase<>'returning' THEN RAISE EXCEPTION 'Battle pending' USING ERRCODE='40001'; END IF;
 SELECT id,due_at INTO STRICT ev FROM nova.events WHERE empire_id=p_empire AND request_id=p_mission AND kind='attack_return' AND completed_at IS NULL;
 IF ev.due_at>clock_timestamp() THEN RAISE EXCEPTION 'Return not due'; END IF;
 outcome:=nova.unload_attack_cargo(p_empire,p_mission,ev.due_at);
 IF m.loot_metal+m.loot_crystal+m.loot_hydrogen>0 THEN
   INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
   VALUES(m.universe_id,p_empire,ev.id,outcome||jsonb_build_object('kind','loot_return'),ev.due_at);
 END IF;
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
   IF coalesce(p_result->>'outcome','') NOT IN ('attacker','defender','draw','mutual_destruction') THEN RAISE EXCEPTION 'Invalid battle outcome'; END IF;
   survivors:=p_result->'attacker'->'survivors'; defenders:=p_result->'defender'->'survivors';
   IF p_result->>'ruleset' IS DISTINCT FROM 'combat-v1' OR jsonb_typeof(survivors) IS DISTINCT FROM 'object' OR jsonb_typeof(defenders) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Invalid battle result'; END IF;
   IF EXISTS(SELECT 1 FROM jsonb_each_text(survivors) x WHERE NOT (m.fleet?x.key) OR x.value !~ '^[1-9][0-9]*$' OR x.value::numeric>(m.fleet->>x.key)::numeric) OR EXISTS(SELECT 1 FROM jsonb_each_text(defenders) x WHERE NOT ((snapshot->'defender')?x.key) OR x.value !~ '^[1-9][0-9]*$' OR x.value::numeric>(snapshot->'defender'->>x.key)::numeric) THEN RAISE EXCEPTION 'Invalid survivors'; END IF;
   UPDATE nova.inventory SET quantity=coalesce((defenders->>unit_id)::bigint,0) WHERE planet_id=m.target_id AND quantity>0;
   report:=p_result;
   -- Loot only on a decisive victory with surviving cargo ships.
   cap:=coalesce((survivors->>'carguero')::bigint,0)*1000;
   IF m.conquest THEN
     IF defenders<>'{}'::jsonb OR (p_result->>'outcome') IS DISTINCT FROM 'attacker' OR coalesce((survivors->>'fragata')::bigint,0)<1 THEN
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




COMMIT;
