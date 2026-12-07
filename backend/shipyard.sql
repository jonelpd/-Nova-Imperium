-- Development: install after research.sql. Existing artwork and unit definitions.
BEGIN;
CREATE TABLE nova.unit_catalog(unit_id text PRIMARY KEY,category text NOT NULL CHECK(category IN ('ship','defense')),yard integer NOT NULL,metal integer NOT NULL,crystal integer NOT NULL,hydrogen integer NOT NULL,seconds integer NOT NULL,attack integer NOT NULL,hull integer NOT NULL,shield integer NOT NULL,prerequisites text[] NOT NULL);
INSERT INTO nova.unit_catalog VALUES
('arca','ship',1,900,500,200,20,0,100,20,ARRAY['propulsion']::text[]),
('sonda','ship',1,120,200,30,10,0,10,0,ARRAY['espionaje']::text[]),
('carguero','ship',1,400,200,100,16,5,80,10,ARRAY['propulsion']::text[]),
('caza','ship',1,350,180,60,15,40,40,10,ARRAY['armamento']::text[]),
('fragata','ship',2,950,600,180,35,110,160,50,ARRAY['armamento','blindaje']::text[]),
('torreta','defense',1,250,120,0,15,45,60,0,ARRAY['armamento']::text[]),
('generador-escudo','defense',1,500,450,80,25,0,100,150,ARRAY['escudos']::text[]);
ALTER TABLE nova.unit_catalog ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.unit_catalog FROM PUBLIC;
GRANT SELECT ON nova.unit_catalog TO nova_onboarding;
CREATE POLICY unit_catalog_read ON nova.unit_catalog FOR SELECT TO nova_onboarding USING(true);
GRANT SELECT,INSERT ON nova.inventory TO nova_onboarding;
GRANT UPDATE(quantity) ON nova.inventory TO nova_onboarding;
CREATE POLICY inventory_read ON nova.inventory FOR SELECT TO nova_onboarding USING(EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
CREATE POLICY inventory_insert ON nova.inventory FOR INSERT TO nova_onboarding WITH CHECK(quantity BETWEEN 1 AND 100 AND EXISTS(SELECT 1 FROM nova.unit_catalog c WHERE c.unit_id=inventory.unit_id) AND EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
CREATE POLICY inventory_update ON nova.inventory FOR UPDATE TO nova_onboarding USING(EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id)) WITH CHECK(quantity>=0 AND EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research','manufacture') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research','manufacture') AND completed_at IS NULL AND due_at<=statement_timestamp());
CREATE UNIQUE INDEX one_active_manufacture_per_planet ON nova.events(empire_id,(payload->>'planetId')) WHERE kind='manufacture' AND completed_at IS NULL;
CREATE OR REPLACE FUNCTION nova.sync_construction(p_empire uuid) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz; ev record; pid bigint; bal record; old_level integer; target_level integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc) THEN
   RAISE EXCEPTION 'Empire not found';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 cutoff:=clock_timestamp();
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research','manufacture') AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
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



CREATE FUNCTION nova.queue_manufacture(p_empire uuid,p_request uuid,p_planet bigint,p_unit text,p_quantity integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; now_at timestamptz; t record; bal record; prev record; data jsonb; out_data jsonb; sec integer; end_at timestamptz;
BEGIN
 SELECT e.universe_id INTO u FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_planet IS NULL OR p_unit IS NULL OR p_quantity IS NULL OR p_quantity NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'Invalid manufacture'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_planet::text,'unitId',p_unit,'quantity',p_quantity);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'manufacture' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=p_planet AND p.owner_id=p_empire AND p.universe_id=u) THEN RAISE EXCEPTION 'Planet not found'; END IF;
 SELECT * INTO t FROM nova.unit_catalog WHERE unit_id=p_unit;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invalid manufacture'; END IF;
 IF EXISTS(SELECT 1 FROM nova.events WHERE empire_id=p_empire AND kind='manufacture' AND completed_at IS NULL AND payload->>'planetId'=p_planet::text) THEN RAISE EXCEPTION 'Manufacture busy'; END IF;
 IF COALESCE((SELECT level FROM nova.buildings WHERE planet_id=p_planet AND building_id='astillero'),0)<t.yard OR EXISTS(SELECT 1 FROM unnest(t.prerequisites) x(id) WHERE NOT EXISTS(SELECT 1 FROM nova.research r WHERE r.empire_id=p_empire AND r.tech_id=x.id AND r.level=1)) THEN RAISE EXCEPTION 'Manufacture prerequisites'; END IF;
 PERFORM 1 FROM nova.economy WHERE planet_id=p_planet FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_planet,now_at);
 IF bal.metal<t.metal*p_quantity OR bal.crystal<t.crystal*p_quantity OR bal.hydrogen<t.hydrogen*p_quantity THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 sec:=t.seconds*p_quantity;
 end_at:=now_at+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('requestId',p_request,'category',t.category,'cost',jsonb_build_object('metal',(t.metal*p_quantity)::text,'cristal',(t.crystal*p_quantity)::text,'hidrogeno',(t.hydrogen*p_quantity)::text),'dueAt',end_at,'durationSeconds',sec);
 UPDATE nova.economy SET metal=bal.metal-t.metal*p_quantity,crystal=bal.crystal-t.crystal*p_quantity,hydrogen=bal.hydrogen-t.hydrogen*p_quantity,calculated_at=bal.calculated_at WHERE planet_id=p_planet;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'manufacture',data,out_data);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'manufacture',out_data,end_at);
 RETURN out_data;
END $$;
REVOKE EXECUTE ON FUNCTION nova.queue_manufacture(uuid,uuid,bigint,text,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.queue_manufacture(uuid,uuid,bigint,text,integer) TO nova_onboarding;
COMMIT;
