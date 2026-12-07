-- Development only; install after attacks.sql. Loot is held until unloaded.
BEGIN;
ALTER TABLE nova.attacks DROP CONSTRAINT attacks_phase_check;
ALTER TABLE nova.attacks ADD CONSTRAINT attacks_phase_check CHECK(phase IN ('outbound','returning','holding','done'));
ALTER TABLE nova.attacks ADD COLUMN loot_metal bigint NOT NULL DEFAULT 0 CHECK(loot_metal>=0),
 ADD COLUMN loot_crystal bigint NOT NULL DEFAULT 0 CHECK(loot_crystal>=0),
 ADD COLUMN loot_hydrogen bigint NOT NULL DEFAULT 0 CHECK(loot_hydrogen>=0),
 ADD CONSTRAINT attack_loot_capacity CHECK(loot_metal+loot_crystal+loot_hydrogen<=coalesce((fleet->>'carguero')::bigint,0)*1000),
 ADD CONSTRAINT attack_loot_phase CHECK(phase IN ('returning','holding') OR loot_metal+loot_crystal+loot_hydrogen=0);
GRANT UPDATE(loot_metal,loot_crystal,loot_hydrogen) ON nova.attacks TO nova_onboarding;
ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload','colonize','spy','attack','unload_loot') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
-- Equal initial allocation, then redistribute unused capacity in stable M/C/H order.
CREATE FUNCTION nova.allocate_loot(p_capacity bigint,p_m bigint,p_c bigint,p_h bigint)
RETURNS TABLE(m bigint,c bigint,h bigint)
LANGUAGE plpgsql IMMUTABLE STRICT SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE rest bigint;
BEGIN
 IF least(p_capacity,p_m,p_c,p_h)<0 OR p_capacity>1000000 THEN RAISE EXCEPTION 'Invalid loot allocation'; END IF;
 m:=least(p_m,p_capacity/3); c:=least(p_c,p_capacity/3); h:=least(p_h,p_capacity/3);
 rest:=p_capacity-m-c-h;
 m:=m+least(rest,p_m-m); rest:=p_capacity-m-c-h;
 c:=c+least(rest,p_c-c); rest:=p_capacity-m-c-h;
 h:=h+least(rest,p_h-h);
 RETURN NEXT;
END $$;
CREATE OR REPLACE FUNCTION nova.finish_attack(p_empire uuid,p_mission uuid,p_result jsonb) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m record; snapshot jsonb; survivors jsonb; defenders jsonb; item record; event_id bigint; report jsonb; bal record; loot record; cap bigint; lm bigint:=0; lc bigint:=0; lh bigint:=0;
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
   -- Loot only on a decisive victory with surviving cargo ships.
   cap:=coalesce((survivors->>'carguero')::bigint,0)*1000;
   IF survivors<>'{}'::jsonb AND defenders='{}'::jsonb AND p_result->>'outcome'='attacker' AND cap>0 THEN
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
 report:=report||jsonb_build_object('loot',jsonb_build_object('metal',lm,'cristal',lc,'hidrogeno',lh),'kind','battle','missionId',p_mission,'targetId',m.target_id::text,'arrivedAt',m.arrive_at);
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at) VALUES(m.universe_id,m.empire_id,event_id,report||jsonb_build_object('side','attacker'),m.arrive_at),(m.universe_id,m.defender_id,NULL,report||jsonb_build_object('side','defender'),m.arrive_at);
 RETURN true;
END $$;

-- Shared by the scheduled return and explicit orbital unloading.
CREATE FUNCTION nova.unload_attack_cargo(p_empire uuid,p_mission uuid,p_at timestamptz) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE m record; item record; delivered_m bigint:=0; delivered_c bigint:=0; delivered_h bigint:=0; delivered record; rm bigint; rc bigint; rh bigint; next_phase text;
BEGIN
 SELECT * INTO STRICT m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF m.phase NOT IN ('returning','holding') THEN RAISE EXCEPTION 'Mission not holding'; END IF;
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
 outcome:=nova.unload_attack_cargo(p_empire,p_mission,ev.due_at);
 IF m.loot_metal+m.loot_crystal+m.loot_hydrogen>0 THEN
   INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
   VALUES(m.universe_id,p_empire,ev.id,outcome||jsonb_build_object('kind','loot_return'),ev.due_at);
 END IF;
END $$;
CREATE FUNCTION nova.retry_loot(p_empire uuid,p_request uuid,p_mission uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE now_at timestamptz; prev record; m record; data jsonb; result jsonb;
BEGIN
 IF p_request IS NULL OR p_mission IS NULL THEN RAISE EXCEPTION 'Invalid loot request'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('missionId',p_mission);
 SELECT c.kind,c.request,c.result INTO prev FROM nova.commands c WHERE c.empire_id=p_empire AND c.request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'unload_loot' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 SELECT * INTO m FROM nova.attacks WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mission not found'; END IF;
 IF m.phase<>'holding' THEN RAISE EXCEPTION 'Mission not holding'; END IF;
 result:=nova.unload_attack_cargo(p_empire,p_mission,now_at);
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(m.universe_id,p_empire,p_request,'unload_loot',data,result);
 RETURN result;
END $$;
REVOKE EXECUTE ON FUNCTION nova.allocate_loot(bigint,bigint,bigint,bigint),nova.unload_attack_cargo(uuid,uuid,timestamptz),nova.retry_loot(uuid,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.unload_attack_cargo(uuid,uuid,timestamptz),nova.retry_loot(uuid,uuid,uuid) TO nova_onboarding;
COMMIT;
