-- Development: install after shipyard.sql. Transport between owned planets only.
BEGIN;
CREATE TABLE nova.transports (
 empire_id uuid NOT NULL, universe_id bigint NOT NULL, mission_id uuid NOT NULL,
 origin_id bigint NOT NULL, target_id bigint NOT NULL,
 ships integer NOT NULL CHECK(ships BETWEEN 1 AND 1000),
 metal bigint NOT NULL CHECK(metal>=0), crystal bigint NOT NULL CHECK(crystal>=0), hydrogen bigint NOT NULL CHECK(hydrogen>=0),
 fuel bigint NOT NULL CHECK(fuel>=0), arrive_at timestamptz NOT NULL, return_at timestamptz NOT NULL,
 phase text NOT NULL DEFAULT 'outbound' CHECK(phase IN ('outbound','returning','holding','done')),
 PRIMARY KEY(empire_id,mission_id),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(empire_id,mission_id) REFERENCES nova.commands(empire_id,request_id),
 FOREIGN KEY(universe_id,origin_id) REFERENCES nova.planets(universe_id,id),
 FOREIGN KEY(universe_id,target_id) REFERENCES nova.planets(universe_id,id),
 CHECK(origin_id<>target_id AND return_at>arrive_at AND metal+crystal+hydrogen<=ships::bigint*1000)
);
ALTER TABLE nova.transports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.transports FROM PUBLIC;
GRANT SELECT,INSERT ON nova.transports TO nova_onboarding;
GRANT UPDATE(metal,crystal,hydrogen,phase) ON nova.transports TO nova_onboarding;
CREATE POLICY transport_owner ON nova.transports FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=transports.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=transports.universe_id));
GRANT SELECT,INSERT ON nova.reports TO nova_onboarding;
GRANT USAGE ON SEQUENCE nova.reports_id_seq TO nova_onboarding;
CREATE POLICY transport_report_owner ON nova.reports FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=reports.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=reports.universe_id) AND EXISTS(SELECT 1 FROM nova.events ev WHERE ev.id=event_id AND ev.empire_id=reports.empire_id AND ev.universe_id=reports.universe_id));
ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research','manufacture','transport_arrival','transport_return') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research','manufacture','transport_arrival','transport_return') AND completed_at IS NULL AND due_at<=statement_timestamp());
CREATE INDEX active_transports ON nova.transports(empire_id,arrive_at) WHERE phase<>'done';

CREATE FUNCTION nova.unload_transport_cargo(p_empire uuid,p_planet bigint,p_at timestamptz,p_m bigint,p_c bigint,p_h bigint)
RETURNS TABLE(m bigint,c bigint,h bigint)
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE bal record;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=p_planet AND e.id=p_empire) THEN RAISE EXCEPTION 'Planet not found'; END IF;
 PERFORM 1 FROM nova.economy a WHERE a.planet_id=p_planet AND a.calculated_at<=p_at FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invalid transport chronology'; END IF;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_planet,p_at);
 m:=least(p_m,greatest(0,floor(bal.storage_capacity-bal.metal)))::bigint;
 c:=least(p_c,greatest(0,floor(bal.storage_capacity-bal.crystal)))::bigint;
 h:=least(p_h,greatest(0,floor(bal.storage_capacity-bal.hydrogen)))::bigint;
 UPDATE nova.economy SET metal=bal.metal+m,crystal=bal.crystal+c,hydrogen=bal.hydrogen+h,calculated_at=p_at WHERE planet_id=p_planet;
 RETURN NEXT;
END $$;

CREATE FUNCTION nova.resolve_transport(p_empire uuid,p_event bigint,p_mission uuid,p_kind text,p_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE tr record; delivered record; remaining_m bigint; remaining_c bigint; remaining_h bigint; new_phase text; dest bigint;
BEGIN
 SELECT * INTO STRICT tr FROM nova.transports WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF (p_kind='transport_arrival' AND tr.phase<>'outbound') OR (p_kind='transport_return' AND tr.phase<>'returning') THEN RAISE EXCEPTION 'Invalid transport phase'; END IF;
 IF p_kind NOT IN ('transport_arrival','transport_return') THEN RAISE EXCEPTION 'Invalid transport phase'; END IF;
 dest:=CASE WHEN p_kind='transport_arrival' THEN tr.target_id ELSE tr.origin_id END;
 SELECT * INTO STRICT delivered FROM nova.unload_transport_cargo(p_empire,dest,p_at,tr.metal,tr.crystal,tr.hydrogen);
 remaining_m:=tr.metal-delivered.m; remaining_c:=tr.crystal-delivered.c; remaining_h:=tr.hydrogen-delivered.h;
 new_phase:=CASE WHEN p_kind='transport_arrival' THEN 'returning' WHEN remaining_m+remaining_c+remaining_h>0 THEN 'holding' ELSE 'done' END;
 IF new_phase='done' THEN
   UPDATE nova.inventory SET quantity=quantity+tr.ships WHERE planet_id=tr.origin_id AND unit_id='carguero';
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved inventory'; END IF;
 END IF;
 UPDATE nova.transports SET metal=remaining_m,crystal=remaining_c,hydrogen=remaining_h,phase=new_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
 VALUES(tr.universe_id,p_empire,p_event,jsonb_build_object('kind',p_kind,'missionId',p_mission,'phase',new_phase,'planetId',dest::text,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c,'hidrogeno',delivered.h),'remaining',jsonb_build_object('metal',remaining_m,'cristal',remaining_c,'hidrogeno',remaining_h)),p_at);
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
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research','manufacture','transport_arrival','transport_return') AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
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




CREATE FUNCTION nova.queue_transport(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint,p_count integer,p_m bigint,p_c bigint,p_h bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; distance integer; speed numeric; sec integer; fuel_cost bigint; available bigint; data jsonb; out_data jsonb; arrival timestamptz; back_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target OR p_count IS NULL OR p_count NOT BETWEEN 1 AND 1000 OR p_m IS NULL OR p_c IS NULL OR p_h IS NULL OR least(p_m,p_c,p_h)<0 OR greatest(p_m,p_c,p_h)>1000000 OR p_m+p_c+p_h NOT BETWEEN 1 AND p_count::bigint*1000 THEN RAISE EXCEPTION 'Invalid cargo'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text,'quantity',p_count,'cargo',jsonb_build_object('metal',p_m,'cristal',p_c,'hidrogeno',p_h));
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'transport' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 SELECT * INTO dst FROM nova.planets WHERE id=p_target AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1) THEN RAISE EXCEPTION 'Transport prerequisites'; END IF;
 IF (SELECT count(*) FROM nova.transports WHERE empire_id=p_empire AND phase<>'done')>=20 THEN RAISE EXCEPTION 'Fleet limit'; END IF;
 SELECT quantity INTO available FROM nova.inventory WHERE planet_id=p_origin AND unit_id='carguero' FOR UPDATE;
 IF NOT FOUND OR available<p_count THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 distance:=abs(src.galaxy-dst.galaxy)*60+abs(src.system_no-dst.system_no)+abs(src.orbit-dst.orbit)*2;
 speed:=1+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='impulsos' AND level=1) THEN .35 ELSE 0 END+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='hiperespacio' AND level=1) THEN .65 ELSE 0 END;
 sec:=greatest(8,ceil((15+distance)/speed*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .90 ELSE 1 END));
 fuel_cost:=greatest(5,ceil((8+distance/5.0)*p_count));
 PERFORM 1 FROM nova.economy WHERE planet_id=p_origin FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.metal<p_m OR bal.crystal<p_c OR bal.hydrogen<p_h+fuel_cost THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 arrival:=now_at+make_interval(secs=>sec); back_at:=arrival+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',fuel_cost,'durationSeconds',sec,'arriveAt',arrival,'returnAt',back_at);
 UPDATE nova.economy SET metal=bal.metal-p_m,crystal=bal.crystal-p_c,hydrogen=bal.hydrogen-p_h-fuel_cost,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 UPDATE nova.inventory SET quantity=quantity-p_count WHERE planet_id=p_origin AND unit_id='carguero';
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'transport',data,out_data);
 INSERT INTO nova.transports(empire_id,universe_id,mission_id,origin_id,target_id,ships,metal,crystal,hydrogen,fuel,arrive_at,return_at) VALUES(p_empire,u,p_request,p_origin,p_target,p_count,p_m,p_c,p_h,fuel_cost,arrival,back_at);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'transport_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'transport_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $$;

CREATE FUNCTION nova.retry_transport(p_empire uuid,p_request uuid,p_mission uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE now_at timestamptz; tr record; prev record; delivered record; data jsonb; out_data jsonb; m bigint; c bigint; h bigint; next_phase text;
BEGIN
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('missionId',p_mission);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'unload' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 SELECT * INTO tr FROM nova.transports WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mission not found'; END IF;
 IF tr.phase<>'holding' THEN RAISE EXCEPTION 'Mission not holding'; END IF;
 SELECT * INTO STRICT delivered FROM nova.unload_transport_cargo(p_empire,tr.origin_id,now_at,tr.metal,tr.crystal,tr.hydrogen);
 m:=tr.metal-delivered.m; c:=tr.crystal-delivered.c; h:=tr.hydrogen-delivered.h;
 next_phase:=CASE WHEN m+c+h=0 THEN 'done' ELSE 'holding' END;
 IF next_phase='done' THEN
   UPDATE nova.inventory SET quantity=quantity+tr.ships WHERE planet_id=tr.origin_id AND unit_id='carguero';
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved inventory'; END IF;
 END IF;
 UPDATE nova.transports SET metal=m,crystal=c,hydrogen=h,phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 out_data:=data||jsonb_build_object('phase',next_phase,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c,'hidrogeno',delivered.h));
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(tr.universe_id,p_empire,p_request,'unload',data,out_data);
 RETURN out_data;
END $$;
REVOKE EXECUTE ON FUNCTION nova.unload_transport_cargo(uuid,bigint,timestamptz,bigint,bigint,bigint),nova.resolve_transport(uuid,bigint,uuid,text,timestamptz),nova.queue_transport(uuid,uuid,bigint,bigint,integer,bigint,bigint,bigint),nova.retry_transport(uuid,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.unload_transport_cargo(uuid,bigint,timestamptz,bigint,bigint,bigint),nova.resolve_transport(uuid,bigint,uuid,text,timestamptz),nova.queue_transport(uuid,uuid,bigint,bigint,integer,bigint,bigint,bigint),nova.retry_transport(uuid,uuid,uuid) TO nova_onboarding;
COMMIT;
