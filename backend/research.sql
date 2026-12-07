-- Development: install after worker-role.sql. Extends shared chronological queue.
BEGIN;
CREATE TABLE nova.tech_catalog(tech_id text PRIMARY KEY,lab integer NOT NULL,metal integer NOT NULL,crystal integer NOT NULL,hydrogen integer NOT NULL,seconds integer NOT NULL,prerequisites text[] NOT NULL);
INSERT INTO nova.tech_catalog VALUES
('propulsion',1,600,400,0,15,ARRAY[]::text[]),
('energia',1,350,250,0,18,ARRAY[]::text[]),
('ingenieria',1,450,300,0,20,ARRAY[]::text[]),
('impulsos',2,700,400,150,30,ARRAY['propulsion','energia']::text[]),
('hiperespacio',3,1500,1000,400,50,ARRAY['impulsos']::text[]),
('espionaje',1,300,350,50,18,ARRAY[]::text[]),
('armamento',1,450,250,100,22,ARRAY[]::text[]),
('escudos',2,600,550,100,30,ARRAY['energia']::text[]),
('blindaje',2,750,400,100,30,ARRAY['ingenieria']::text[]),
('ia',2,950,750,150,40,ARRAY['energia','espionaje']::text[]),
('terraformacion',3,1600,1200,300,55,ARRAY['ingenieria','ia']::text[]);
ALTER TABLE nova.tech_catalog ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.tech_catalog FROM PUBLIC;
GRANT SELECT ON nova.tech_catalog TO nova_onboarding;
CREATE POLICY tech_catalog_read ON nova.tech_catalog FOR SELECT TO nova_onboarding USING(true);
GRANT SELECT,INSERT ON nova.research TO nova_onboarding;
CREATE POLICY tech_read ON nova.research FOR SELECT TO nova_onboarding USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id));
CREATE POLICY tech_insert ON nova.research FOR INSERT TO nova_onboarding WITH CHECK(level=1 AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id) AND EXISTS(SELECT 1 FROM nova.tech_catalog t WHERE t.tech_id=research.tech_id));
ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research') AND completed_at IS NULL AND due_at<=statement_timestamp());
CREATE UNIQUE INDEX one_active_research ON nova.events(empire_id) WHERE kind='research' AND completed_at IS NULL;
CREATE UNIQUE INDEX one_active_project_per_planet ON nova.events(empire_id,(payload->>'planetId')) WHERE kind IN ('build','research') AND completed_at IS NULL;
CREATE OR REPLACE FUNCTION nova.project_economy(p_planet bigint,p_as_of timestamptz)
RETURNS TABLE(metal numeric,crystal numeric,hydrogen numeric,
 metal_per_hour numeric,crystal_per_hour numeric,hydrogen_per_hour numeric,
 energy_generated numeric,energy_demand numeric,efficiency numeric,storage_capacity numeric,
 calculated_at timestamptz)
LANGUAGE sql STABLE STRICT SECURITY INVOKER SET search_path=pg_catalog AS $$
 WITH levels AS (
   SELECT a.metal,a.crystal,a.hydrogen,a.calculated_at,e.race_id,e.id AS owner_id,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='metal'),0)::numeric AS m,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='cristal'),0)::numeric AS c,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='hidrogeno'),0)::numeric AS h,
    COALESCE(max(b.level) FILTER(WHERE b.building_id='solar'),0)::numeric AS solar
   FROM nova.economy a JOIN nova.planets p ON p.id=a.planet_id
   JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id
   LEFT JOIN nova.buildings b ON b.planet_id=p.id
   WHERE a.planet_id=p_planet
   GROUP BY a.planet_id,a.metal,a.crystal,a.hydrogen,a.calculated_at,e.race_id,e.id
 ), power AS (
   SELECT *,100*solar*CASE WHEN EXISTS(SELECT 1 FROM nova.research r WHERE r.empire_id=levels.owner_id AND r.tech_id='energia' AND r.level=1) THEN 1.25 ELSE 1 END AS generated,
     20*(m+c+h)*CASE race_id WHEN 'veyrathi' THEN 1.10 WHEN 'kharzul' THEN .95 WHEN 'nexari' THEN 1.25 ELSE 1 END AS demand,
     (CASE race_id WHEN 'aster' THEN 1.10 WHEN 'nexari' THEN 1.15 ELSE 1 END)*CASE WHEN EXISTS(SELECT 1 FROM nova.research r WHERE r.empire_id=levels.owner_id AND r.tech_id='ia' AND r.level=1) THEN 1.15 ELSE 1 END AS bonus,
     CASE WHEN EXISTS(SELECT 1 FROM nova.research r WHERE r.empire_id=levels.owner_id AND r.tech_id='terraformacion' AND r.level=1) THEN 150000::numeric ELSE 100000::numeric END AS cap,
     greatest(0,extract(epoch FROM (p_as_of-calculated_at)))/3600 AS hours
   FROM levels
 ), factors AS (
   SELECT *,CASE WHEN demand=0 THEN 1::numeric ELSE least(1,generated/demand) END AS eff FROM power
 ), rates AS (
   SELECT *,120*m*bonus*eff AS rm,80*c*bonus*eff AS rc,40*h*bonus*eff AS rh FROM factors
 )
 SELECT round(least(greatest(cap,metal),metal+rm*hours),6),
        round(least(greatest(cap,crystal),crystal+rc*hours),6),
        round(least(greatest(cap,hydrogen),hydrogen+rh*hours),6),
        round(rm,6),round(rc,6),round(rh,6),generated,demand,round(eff,6),
        cap,greatest(calculated_at,p_as_of)
 FROM rates
$$;

CREATE OR REPLACE FUNCTION nova.sync_construction(p_empire uuid) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz; ev record; pid bigint; bal record; old_level integer; target_level integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc) THEN
   RAISE EXCEPTION 'Empire not found';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 cutoff:=clock_timestamp();
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research') AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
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


CREATE OR REPLACE FUNCTION nova.queue_construction(p_empire uuid,p_request uuid,p_planet bigint,p_building text) RETURNS jsonb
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
 IF EXISTS(SELECT 1 FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research') AND completed_at IS NULL AND payload->>'planetId'=p_planet::text) THEN RAISE EXCEPTION 'Construction busy'; END IF;
 SELECT COALESCE(max(level),0) INTO level_now FROM nova.buildings WHERE planet_id=p_planet AND building_id=p_building;
 IF level_now>=20 THEN RAISE EXCEPTION 'Maximum level'; END IF;
 m:=ceil(base_cost*power(1.55::numeric,level_now)); c:=ceil(m*.4);
 sec:=ceil((8+4*level_now)*CASE race WHEN 'veyrathi' THEN 1.10 WHEN 'kharzul' THEN .85 WHEN 'nexari' THEN .95 ELSE 1 END * CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='ingenieria' AND level=1) THEN .85 ELSE 1 END);
 SELECT * INTO STRICT bal FROM nova.project_economy(p_planet,now_at);
 IF bal.metal<m OR bal.crystal<c THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 end_at:=now_at+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('requestId',p_request,'targetLevel',level_now+1,'cost',jsonb_build_object('metal',m::text,'cristal',c::text),'dueAt',end_at,'durationSeconds',sec);
 UPDATE nova.economy SET metal=bal.metal-m,crystal=bal.crystal-c,hydrogen=bal.hydrogen,calculated_at=bal.calculated_at WHERE planet_id=p_planet;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'build',data,out_data);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'build',out_data,end_at);
 RETURN out_data;
END $$;

CREATE FUNCTION nova.queue_research(p_empire uuid,p_request uuid,p_planet bigint,p_tech text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; t record; bal record; prev record; data jsonb; out_data jsonb; sec integer; end_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_planet IS NULL OR p_tech IS NULL THEN RAISE EXCEPTION 'Invalid research'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_planet::text,'techId',p_tech);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'research' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=p_planet AND p.owner_id=p_empire AND p.universe_id=u) THEN RAISE EXCEPTION 'Planet not found'; END IF;
 SELECT * INTO t FROM nova.tech_catalog WHERE tech_id=p_tech;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invalid research'; END IF;
 IF EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id=p_tech) THEN RAISE EXCEPTION 'Research completed'; END IF;
 IF EXISTS(SELECT 1 FROM nova.events WHERE empire_id=p_empire AND completed_at IS NULL AND (kind='research' OR (kind='build' AND payload->>'planetId'=p_planet::text))) THEN RAISE EXCEPTION 'Research busy'; END IF;
 IF COALESCE((SELECT level FROM nova.buildings WHERE planet_id=p_planet AND building_id='laboratorio'),0)<t.lab OR EXISTS(SELECT 1 FROM unnest(t.prerequisites) x(id) WHERE NOT EXISTS(SELECT 1 FROM nova.research r WHERE r.empire_id=p_empire AND r.tech_id=x.id AND r.level=1)) THEN RAISE EXCEPTION 'Research prerequisites'; END IF;
 PERFORM 1 FROM nova.economy WHERE planet_id=p_planet FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_planet,now_at);
 IF bal.metal<t.metal OR bal.crystal<t.crystal OR bal.hydrogen<t.hydrogen THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 sec:=ceil(t.seconds*CASE race WHEN 'veyrathi' THEN .85 WHEN 'kharzul' THEN 1.15 WHEN 'nexari' THEN .95 ELSE 1 END);
 end_at:=now_at+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('requestId',p_request,'cost',jsonb_build_object('metal',t.metal::text,'cristal',t.crystal::text,'hidrogeno',t.hydrogen::text),'dueAt',end_at,'durationSeconds',sec);
 UPDATE nova.economy SET metal=bal.metal-t.metal,crystal=bal.crystal-t.crystal,hydrogen=bal.hydrogen-t.hydrogen,calculated_at=bal.calculated_at WHERE planet_id=p_planet;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'research',data,out_data);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'research',out_data,end_at);
 RETURN out_data;
END $$;
REVOKE EXECUTE ON FUNCTION nova.queue_research(uuid,uuid,bigint,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.queue_research(uuid,uuid,bigint,text) TO nova_onboarding;
COMMIT;
