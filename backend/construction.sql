-- Development only. Run after economy.sql. All operations use trusted API role + account RLS.
BEGIN;
GRANT UPDATE(metal,crystal,hydrogen,calculated_at) ON nova.economy TO nova_onboarding;
GRANT UPDATE(level) ON nova.buildings TO nova_onboarding;
GRANT SELECT,INSERT ON nova.commands,nova.events TO nova_onboarding;
GRANT UPDATE(result) ON nova.commands TO nova_onboarding;
GRANT UPDATE(completed_at) ON nova.events TO nova_onboarding;
GRANT USAGE ON SEQUENCE nova.events_id_seq TO nova_onboarding;
CREATE POLICY construction_economy_update ON nova.economy FOR UPDATE TO nova_onboarding
 USING (EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id))
 WITH CHECK (EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
CREATE POLICY construction_buildings_insert ON nova.buildings FOR INSERT TO nova_onboarding
 WITH CHECK (level=1 AND building_id IN ('metal','cristal','hidrogeno','solar','laboratorio','astillero')
 AND EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
CREATE POLICY construction_buildings_update ON nova.buildings FOR UPDATE TO nova_onboarding
 USING (EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id))
 WITH CHECK (level BETWEEN 1 AND 20 AND EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
CREATE POLICY construction_commands ON nova.commands FOR ALL TO nova_onboarding
 USING (EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id))
 WITH CHECK (kind='build' AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
CREATE POLICY construction_events ON nova.events FOR ALL TO nova_onboarding
 USING (EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id))
 WITH CHECK (kind='build' AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
CREATE UNIQUE INDEX one_active_construction_per_planet ON nova.events(empire_id,(payload->>'planetId'))
 WHERE kind='build' AND completed_at IS NULL;
CREATE INDEX construction_due_by_empire ON nova.events(empire_id,due_at,id) WHERE kind='build' AND completed_at IS NULL;

CREATE FUNCTION nova.sync_construction(p_empire uuid) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz; ev record; pid bigint; bal record; old_level integer; target_level integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc) THEN
   RAISE EXCEPTION 'Empire not found';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 cutoff:=clock_timestamp();
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind='build' AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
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

CREATE FUNCTION nova.queue_construction(p_empire uuid,p_request uuid,p_planet bigint,p_building text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; level_now integer; base_cost integer; m numeric; c numeric; sec integer; bal record; prev record; data jsonb; out_data jsonb; end_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e
 WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_planet IS NULL OR p_building IS NULL THEN RAISE EXCEPTION 'Invalid construction'; END IF;
 base_cost:=CASE p_building WHEN 'metal' THEN 300 WHEN 'cristal' THEN 250 WHEN 'hidrogeno' THEN 200 WHEN 'solar' THEN 250 WHEN 'laboratorio' THEN 500 WHEN 'astillero' THEN 700 ELSE NULL END;
 IF base_cost IS NULL THEN RAISE EXCEPTION 'Invalid construction'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_planet::text,'buildingId',p_building);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'build' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=p_planet AND p.owner_id=p_empire AND p.universe_id=u) THEN RAISE EXCEPTION 'Planet not found'; END IF;
 PERFORM 1 FROM nova.economy WHERE planet_id=p_planet FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 IF EXISTS(SELECT 1 FROM nova.events WHERE empire_id=p_empire AND kind='build' AND completed_at IS NULL AND payload->>'planetId'=p_planet::text) THEN RAISE EXCEPTION 'Construction busy'; END IF;
 SELECT COALESCE(max(level),0) INTO level_now FROM nova.buildings WHERE planet_id=p_planet AND building_id=p_building;
 IF level_now>=20 THEN RAISE EXCEPTION 'Maximum level'; END IF;
 m:=ceil(base_cost*power(1.55::numeric,level_now)); c:=ceil(m*.4);
 sec:=ceil((8+4*level_now)*CASE race WHEN 'veyrathi' THEN 1.10 WHEN 'kharzul' THEN .85 WHEN 'nexari' THEN .95 ELSE 1 END);
 SELECT * INTO STRICT bal FROM nova.project_economy(p_planet,now_at);
 IF bal.metal<m OR bal.crystal<c THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 end_at:=now_at+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('requestId',p_request,'targetLevel',level_now+1,'cost',jsonb_build_object('metal',m::text,'cristal',c::text),'dueAt',end_at,'durationSeconds',sec);
 UPDATE nova.economy SET metal=bal.metal-m,crystal=bal.crystal-c,hydrogen=bal.hydrogen,calculated_at=bal.calculated_at WHERE planet_id=p_planet;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'build',data,out_data);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'build',out_data,end_at);
 RETURN out_data;
END $$;
REVOKE EXECUTE ON FUNCTION nova.sync_construction(uuid),nova.queue_construction(uuid,uuid,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.sync_construction(uuid),nova.queue_construction(uuid,uuid,bigint,text) TO nova_onboarding;
COMMIT;
