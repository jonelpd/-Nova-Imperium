-- Development: after colonization.sql. Non-destructive reconnaissance.
BEGIN;
CREATE TABLE nova.spy_missions (
 empire_id uuid NOT NULL,universe_id bigint NOT NULL,mission_id uuid NOT NULL,
 origin_id bigint NOT NULL,target_id bigint NOT NULL,ships integer NOT NULL CHECK(ships BETWEEN 1 AND 100),
 fuel bigint NOT NULL CHECK(fuel>=0),arrive_at timestamptz NOT NULL,return_at timestamptz NOT NULL,
 phase text NOT NULL DEFAULT 'outbound' CHECK(phase IN ('outbound','returning','done')),
 PRIMARY KEY(empire_id,mission_id),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(empire_id,mission_id) REFERENCES nova.commands(empire_id,request_id),
 FOREIGN KEY(universe_id,origin_id) REFERENCES nova.planets(universe_id,id),
 FOREIGN KEY(universe_id,target_id) REFERENCES nova.planets(universe_id,id),
 CHECK(origin_id<>target_id AND return_at>arrive_at)
);
CREATE INDEX spy_active ON nova.spy_missions(empire_id,arrive_at) WHERE phase<>'done';
CREATE TABLE nova.explored_systems (
 empire_id uuid NOT NULL,universe_id bigint NOT NULL,galaxy smallint NOT NULL CHECK(galaxy BETWEEN 1 AND 5),
 system_no integer NOT NULL CHECK(system_no BETWEEN 1 AND 1000),first_seen timestamptz NOT NULL,
 PRIMARY KEY(empire_id,galaxy,system_no),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id)
);
ALTER TABLE nova.spy_missions ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.explored_systems ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.spy_missions,nova.explored_systems FROM PUBLIC;
GRANT SELECT,INSERT ON nova.spy_missions,nova.explored_systems TO nova_onboarding;
GRANT UPDATE(phase) ON nova.spy_missions TO nova_onboarding;
CREATE POLICY spy_owner ON nova.spy_missions FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=spy_missions.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=spy_missions.universe_id));
CREATE POLICY exploration_owner ON nova.explored_systems FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=explored_systems.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=explored_systems.universe_id));
ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload','colonize','spy') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return') AND completed_at IS NULL AND due_at<=statement_timestamp());

-- Narrow read-only cross-account intelligence. Only an authenticated owner's
-- actual due, unresolved spy event can authorize this snapshot. No account IDs,
-- credentials, other colonies, research, commands, cargo or active fleet routes.
-- The target snapshot is committed state at observation, NOT historical replay.
CREATE FUNCTION nova.observe_spy_target(p_empire uuid,p_event bigint,p_mission uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE mission record; target record; out_data jsonb; stored record; seen timestamptz; protected boolean;
BEGIN
 SELECT m.* INTO mission FROM nova.spy_missions m JOIN nova.empires e ON e.id=m.empire_id AND e.universe_id=m.universe_id
 JOIN nova.events v ON v.empire_id=m.empire_id AND v.universe_id=m.universe_id AND v.request_id=m.mission_id
 WHERE m.empire_id=p_empire AND m.mission_id=p_mission AND m.phase='outbound'
 AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc
 AND v.id=p_event AND v.kind='spy_arrival' AND v.completed_at IS NULL AND v.due_at<=clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'Mission not found'; END IF;
 seen:=clock_timestamp();
 SELECT p.id,p.galaxy,p.system_no,p.orbit,p.planet_type,p.owner_id,e.name,e.race_id,e.protection_until
 INTO STRICT target FROM nova.planets p LEFT JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id
 WHERE p.id=mission.target_id AND p.universe_id=mission.universe_id;
 protected:=target.owner_id IS NOT NULL AND target.owner_id<>p_empire AND coalesce(target.protection_until>seen,false);
 out_data:=jsonb_build_object('targetId',target.id::text,'galaxy',target.galaxy,'system',target.system_no,'orbit',target.orbit,'type',target.planet_type,
 'status',CASE WHEN target.owner_id IS NULL THEN 'free' WHEN target.owner_id=p_empire THEN 'own' ELSE 'occupied' END,
 'observedAt',seen,'protected',protected,'detail','basic');
 IF target.owner_id IS NULL OR protected THEN RETURN out_data; END IF;
 out_data:=out_data||jsonb_build_object('empireName',target.name,'raceId',target.race_id);
 IF mission.ships>=2 THEN
   SELECT a.metal,a.crystal,a.hydrogen,a.calculated_at INTO stored FROM nova.economy a WHERE a.planet_id=target.id;
   IF FOUND THEN
     out_data:=out_data||jsonb_build_object('detail','resources','resources',jsonb_build_object('metal',floor(stored.metal/100)*100,'cristal',floor(stored.crystal/100)*100,'hidrogeno',floor(stored.hydrogen/100)*100),'resourcesRecordedAt',stored.calculated_at);
   END IF;
 END IF;
 IF mission.ships>=5 THEN
   out_data:=out_data||jsonb_build_object('detail','military','stationedUnits',
     (SELECT COALESCE(jsonb_object_agg(i.unit_id,i.quantity::text),'{}'::jsonb) FROM nova.inventory i JOIN nova.unit_catalog c ON c.unit_id=i.unit_id WHERE i.planet_id=target.id AND i.quantity>0));
 END IF;
 RETURN out_data;
END $$;

CREATE FUNCTION nova.resolve_spy(p_empire uuid,p_event bigint,p_mission uuid,p_kind text,p_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE m record; intel jsonb; next_phase text;
BEGIN
 SELECT * INTO STRICT m FROM nova.spy_missions WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF p_kind='spy_arrival' AND m.phase='outbound' THEN
   intel:=nova.observe_spy_target(p_empire,p_event,p_mission);
   INSERT INTO nova.explored_systems(empire_id,universe_id,galaxy,system_no,first_seen)
   VALUES(p_empire,m.universe_id,(intel->>'galaxy')::smallint,(intel->>'system')::integer,p_at)
   ON CONFLICT(empire_id,galaxy,system_no) DO NOTHING;
   next_phase:='returning';
 ELSIF p_kind='spy_return' AND m.phase='returning' THEN
   UPDATE nova.inventory SET quantity=quantity+m.ships WHERE planet_id=m.origin_id AND unit_id='sonda';
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved probes'; END IF;
   intel:=jsonb_build_object('targetId',m.target_id::text,'returnedProbes',m.ships);
   next_phase:='done';
 ELSE RAISE EXCEPTION 'Invalid spy phase';
 END IF;
 UPDATE nova.spy_missions SET phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
 VALUES(m.universe_id,p_empire,p_event,intel||jsonb_build_object('kind',p_kind,'missionId',p_mission,'phase',next_phase),p_at);
END $$;

CREATE OR REPLACE FUNCTION nova.sync_construction(p_empire uuid) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz; ev record; pid bigint; bal record; old_level integer; target_level integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc) THEN
   RAISE EXCEPTION 'Empire not found';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 cutoff:=clock_timestamp();
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return') AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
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






CREATE FUNCTION nova.queue_spy(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint,p_count integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; distance integer; speed numeric; sec integer; fuel_cost bigint; data jsonb; out_data jsonb; arrival timestamptz; back_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target OR p_count IS NULL OR p_count NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid spy'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text,'quantity',p_count);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'spy' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 SELECT * INTO dst FROM nova.planets WHERE id=p_target AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='espionaje' AND level=1) OR (src.galaxy<>dst.galaxy AND NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1)) THEN RAISE EXCEPTION 'Spy prerequisites'; END IF;
 IF (SELECT count(*) FROM nova.spy_missions WHERE empire_id=p_empire AND phase<>'done')>=20 THEN RAISE EXCEPTION 'Fleet limit'; END IF;
 UPDATE nova.inventory SET quantity=quantity-p_count WHERE planet_id=p_origin AND unit_id='sonda' AND quantity>=p_count;
 IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 distance:=abs(src.galaxy-dst.galaxy)*60+abs(src.system_no-dst.system_no)+abs(src.orbit-dst.orbit)*2;
 speed:=1+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='impulsos' AND level=1) THEN .35 ELSE 0 END+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='hiperespacio' AND level=1) THEN .65 ELSE 0 END;
 sec:=greatest(8,ceil((15+distance)/(speed*1.5)*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .90 ELSE 1 END));
 fuel_cost:=greatest(5,ceil((8+distance/5.0)*p_count*.5));
 PERFORM 1 FROM nova.economy WHERE planet_id=p_origin FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.hydrogen<fuel_cost THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 arrival:=now_at+make_interval(secs=>sec); back_at:=arrival+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',fuel_cost,'durationSeconds',sec,'arriveAt',arrival,'returnAt',back_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen-fuel_cost,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'spy',data,out_data);
 INSERT INTO nova.spy_missions(empire_id,universe_id,mission_id,origin_id,target_id,ships,fuel,arrive_at,return_at) VALUES(p_empire,u,p_request,p_origin,p_target,p_count,fuel_cost,arrival,back_at);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'spy_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'spy_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $$;
REVOKE EXECUTE ON FUNCTION nova.observe_spy_target(uuid,bigint,uuid),nova.resolve_spy(uuid,bigint,uuid,text,timestamptz),nova.queue_spy(uuid,uuid,bigint,bigint,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.observe_spy_target(uuid,bigint,uuid),nova.resolve_spy(uuid,bigint,uuid,text,timestamptz),nova.queue_spy(uuid,uuid,bigint,bigint,integer) TO nova_onboarding;
COMMIT;
