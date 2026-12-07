-- Development: after transport.sql. No conquest or transfer of occupied worlds.
BEGIN;
CREATE TABLE nova.colonizations (
 empire_id uuid NOT NULL, universe_id bigint NOT NULL, mission_id uuid NOT NULL,
 origin_id bigint NOT NULL,target_id bigint NOT NULL,arrive_at timestamptz NOT NULL,return_at timestamptz NOT NULL,
 phase text NOT NULL DEFAULT 'outbound' CHECK(phase IN ('outbound','returning','colonized','returned')),
 PRIMARY KEY(empire_id,mission_id),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(empire_id,mission_id) REFERENCES nova.commands(empire_id,request_id),
 FOREIGN KEY(universe_id,origin_id) REFERENCES nova.planets(universe_id,id),
 FOREIGN KEY(universe_id,target_id) REFERENCES nova.planets(universe_id,id),
 CHECK(origin_id<>target_id AND return_at>arrive_at)
);
CREATE INDEX colonization_priority ON nova.colonizations(target_id,arrive_at,empire_id,mission_id) WHERE phase='outbound';
CREATE INDEX colonization_active ON nova.colonizations(empire_id,arrive_at) WHERE phase IN ('outbound','returning');
ALTER TABLE nova.colonizations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.colonizations FROM PUBLIC;
GRANT SELECT,INSERT ON nova.colonizations TO nova_onboarding;
GRANT UPDATE(phase) ON nova.colonizations TO nova_onboarding;
CREATE POLICY colonization_owner ON nova.colonizations FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=colonizations.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=colonizations.universe_id));
ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload','colonize') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return') AND completed_at IS NULL AND due_at<=statement_timestamp());
CREATE POLICY colony_claim ON nova.planets FOR UPDATE TO nova_onboarding
 USING(owner_id IS NULL AND planet_type<>'Gaseoso')
 WITH CHECK(NOT homeworld AND planet_type<>'Gaseoso' AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=owner_id AND e.universe_id=planets.universe_id));
GRANT INSERT(metal,crystal,hydrogen,calculated_at) ON nova.economy TO nova_onboarding;
ALTER POLICY onboard_economy ON nova.economy WITH CHECK(metal=5000 AND crystal=2500 AND hydrogen=1000 AND EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=planet_id AND p.homeworld AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p.owner_id AND e.universe_id=p.universe_id)));
CREATE POLICY colony_economy ON nova.economy FOR INSERT TO nova_onboarding WITH CHECK(metal=500 AND crystal=250 AND hydrogen=100 AND EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id AND NOT p.homeworld));

-- Narrow cross-account arbitration, returns only a boolean; no rival mission details.
-- Owned by the migration administrator, fixed search_path, no dynamic SQL.
CREATE FUNCTION nova.colonization_is_first(p_empire uuid,p_mission uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE own record;
BEGIN
 SELECT c.* INTO own FROM nova.colonizations c JOIN nova.empires e ON e.id=c.empire_id AND e.universe_id=c.universe_id
 WHERE c.empire_id=p_empire AND c.mission_id=p_mission AND c.phase='outbound'
 AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mission not found'; END IF;
 RETURN NOT EXISTS(SELECT 1 FROM nova.colonizations c WHERE c.target_id=own.target_id AND c.phase='outbound'
 AND (c.arrive_at,c.empire_id,c.mission_id)<(own.arrive_at,own.empire_id,own.mission_id));
END $$;
CREATE FUNCTION nova.resolve_colonization(p_empire uuid,p_event bigint,p_mission uuid,p_kind text,p_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE tr record; next_phase text; claimed integer;
BEGIN
 SELECT * INTO STRICT tr FROM nova.colonizations WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF p_kind='colonize_arrival' AND tr.phase='outbound' THEN
   IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-colony:'||tr.target_id::text,0)) THEN RAISE EXCEPTION 'Colonization contention' USING ERRCODE='40001'; END IF;
   IF EXISTS(SELECT 1 FROM nova.planets WHERE id=tr.target_id AND owner_id IS NULL AND planet_type<>'Gaseoso') THEN
     IF NOT nova.colonization_is_first(p_empire,p_mission) THEN RAISE EXCEPTION 'Earlier colonization pending' USING ERRCODE='40001'; END IF;
     UPDATE nova.planets SET owner_id=p_empire,homeworld=false WHERE id=tr.target_id AND universe_id=tr.universe_id AND owner_id IS NULL AND planet_type<>'Gaseoso';
     GET DIAGNOSTICS claimed=ROW_COUNT;
   ELSE claimed:=0;
   END IF;
   IF claimed=1 THEN
     INSERT INTO nova.economy(planet_id,metal,crystal,hydrogen,calculated_at) VALUES(tr.target_id,500,250,100,p_at);
     INSERT INTO nova.buildings(planet_id,building_id,level) SELECT tr.target_id,b.id,1 FROM unnest(ARRAY['metal','cristal','hidrogeno','solar']) b(id);
     next_phase:='colonized';
   ELSE next_phase:='returning';
   END IF;
 ELSIF p_kind='colonize_return' AND tr.phase='returning' THEN
   UPDATE nova.inventory SET quantity=quantity+1 WHERE planet_id=tr.origin_id AND unit_id='arca';
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved ark'; END IF;
   next_phase:='returned';
 ELSIF p_kind='colonize_return' AND tr.phase='colonized' THEN
   RETURN;
 ELSE RAISE EXCEPTION 'Invalid colonization phase';
 END IF;
 UPDATE nova.colonizations SET phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
 VALUES(tr.universe_id,p_empire,p_event,jsonb_build_object('kind',p_kind,'missionId',p_mission,'phase',next_phase,'targetId',tr.target_id::text),p_at);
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
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return') AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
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





CREATE FUNCTION nova.queue_colonization(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; speed numeric; sec integer; data jsonb; out_data jsonb; arrival timestamptz; back_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target THEN RAISE EXCEPTION 'Invalid colonization'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'colonize' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-colony:'||p_target::text,0)) THEN RAISE EXCEPTION 'Colonization contention' USING ERRCODE='40001'; END IF;
 SELECT * INTO dst FROM nova.planets WHERE id=p_target AND universe_id=u AND owner_id IS NULL AND planet_type<>'Gaseoso';
 IF NOT FOUND THEN RAISE EXCEPTION 'Target unavailable'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1) THEN RAISE EXCEPTION 'Colonization prerequisites'; END IF;
 IF (SELECT count(*) FROM nova.colonizations WHERE empire_id=p_empire AND phase IN ('outbound','returning'))>=20 THEN RAISE EXCEPTION 'Fleet limit'; END IF;
 IF EXISTS(SELECT 1 FROM nova.colonizations WHERE empire_id=p_empire AND target_id=p_target AND phase='outbound') THEN RAISE EXCEPTION 'Colonization already pending'; END IF;
 UPDATE nova.inventory SET quantity=quantity-1 WHERE planet_id=p_origin AND unit_id='arca' AND quantity>=1;
 IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 PERFORM 1 FROM nova.economy WHERE planet_id=p_origin FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.hydrogen<150 THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 speed:=1+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='impulsos' AND level=1) THEN .35 ELSE 0 END+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='hiperespacio' AND level=1) THEN .65 ELSE 0 END;
 sec:=greatest(8,ceil((30+abs(src.system_no-dst.system_no)+60*abs(src.galaxy-dst.galaxy))/speed*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .90 ELSE 1 END));
 arrival:=greatest(now_at,clock_timestamp())+make_interval(secs=>sec); back_at:=arrival+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',150,'durationSeconds',sec,'arriveAt',arrival,'returnAt',back_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen-150,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'colonize',data,out_data);
 INSERT INTO nova.colonizations(empire_id,universe_id,mission_id,origin_id,target_id,arrive_at,return_at) VALUES(p_empire,u,p_request,p_origin,p_target,arrival,back_at);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'colonize_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'colonize_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $$;
REVOKE EXECUTE ON FUNCTION nova.colonization_is_first(uuid,uuid),nova.resolve_colonization(uuid,bigint,uuid,text,timestamptz),nova.queue_colonization(uuid,uuid,bigint,bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.colonization_is_first(uuid,uuid),nova.resolve_colonization(uuid,bigint,uuid,text,timestamptz),nova.queue_colonization(uuid,uuid,bigint,bigint) TO nova_onboarding;
COMMIT;
