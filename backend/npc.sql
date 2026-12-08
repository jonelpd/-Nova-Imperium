-- Development-only autonomous civilizations. Install after conquest.sql.
BEGIN;
CREATE ROLE nova_npc_worker NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
GRANT USAGE ON SCHEMA nova TO nova_npc_worker;
CREATE TABLE nova.npc_schedule (
 empire_id uuid PRIMARY KEY REFERENCES nova.empires(id),
 universe_id bigint NOT NULL, profile text NOT NULL CHECK(profile IN ('economy','science','expansion','industry')),
 next_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id)
);
CREATE INDEX npc_due ON nova.npc_schedule(next_at,empire_id);
ALTER TABLE nova.npc_schedule ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.npc_schedule FROM PUBLIC;

-- NPC context is accepted ONLY when executing as the schema owner (trusted
-- internal SECURITY DEFINER entry point), never from the API service role.
CREATE FUNCTION nova.actor_matches(p_id uuid,p_account uuid,p_npc boolean) RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT CASE WHEN p_npc THEN
   current_user=pg_get_userbyid((SELECT nspowner FROM pg_namespace WHERE nspname='nova'))
   AND p_id::text=coalesce(current_setting('nova.npc_id',true),'')
 ELSE p_account=nullif(current_setting('nova.account_id',true),'')::uuid END
$$;
REVOKE EXECUTE ON FUNCTION nova.actor_matches(uuid,uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.actor_matches(uuid,uuid,boolean) TO nova_onboarding;
CREATE OR REPLACE FUNCTION nova.sync_until(p_empire uuid,p_cutoff timestamptz) RETURNS timestamptz
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE cutoff timestamptz; ev record; pid bigint; bal record; old_level integer; target_level integer;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND nova.actor_matches(e.id,e.account_id,e.npc)) THEN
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
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND e.npc AND nova.actor_matches(e.id,e.account_id,e.npc)) AND nova.attack_barrier(p_empire,cutoff) THEN RAISE EXCEPTION 'Battle pending' USING ERRCODE='40001'; END IF;
 RETURN nova.sync_until(p_empire,cutoff);
END $$;

CREATE OR REPLACE FUNCTION nova.queue_construction(p_empire uuid,p_request uuid,p_planet bigint,p_building text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; level_now integer; base_cost integer; m numeric; c numeric; sec integer; bal record; prev record; data jsonb; out_data jsonb; end_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e
 WHERE e.id=p_empire AND nova.actor_matches(e.id,e.account_id,e.npc);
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

CREATE OR REPLACE FUNCTION nova.queue_research(p_empire uuid,p_request uuid,p_planet bigint,p_tech text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; t record; bal record; prev record; data jsonb; out_data jsonb; sec integer; end_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND nova.actor_matches(e.id,e.account_id,e.npc);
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
CREATE OR REPLACE FUNCTION nova.queue_manufacture(p_empire uuid,p_request uuid,p_planet bigint,p_unit text,p_quantity integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; now_at timestamptz; t record; bal record; prev record; data jsonb; out_data jsonb; sec integer; end_at timestamptz;
BEGIN
 SELECT e.universe_id INTO u FROM nova.empires e WHERE e.id=p_empire AND nova.actor_matches(e.id,e.account_id,e.npc);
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

-- Admin-only bootstrap. One named NPC per enabled race in each universe.
-- No service grants; does not create login accounts or reuse human identities.
CREATE FUNCTION nova.seed_npcs(p_universe bigint) RETURNS integer
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE r record; eid uuid; pid bigint; added integer:=0;
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-npc-seed:'||p_universe::text,0));
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=p_universe AND state IN ('development','open')) THEN RAISE EXCEPTION 'Universe unavailable'; END IF;
 FOR r IN SELECT * FROM (VALUES
 ('aster','NPC - Consorcio de Aster','economy'),('veyrathi','NPC - Consejo Veyrathi','science'),
 ('kharzul','NPC - Dominio Kharzul','expansion'),('nexari','NPC - Colectivo Nexari','industry')) x(race_id,name,profile)
 WHERE EXISTS(SELECT 1 FROM nova.races t WHERE t.id=x.race_id AND t.enabled)
 LOOP
   IF EXISTS(SELECT 1 FROM nova.npc_schedule n JOIN nova.empires e ON e.id=n.empire_id WHERE n.universe_id=p_universe AND e.race_id=r.race_id) THEN CONTINUE; END IF;
   SELECT p.id INTO pid FROM nova.planets p WHERE p.universe_id=p_universe AND p.owner_id IS NULL AND p.planet_type='Terrestre'
   ORDER BY p.galaxy DESC,p.system_no DESC,p.orbit DESC LIMIT 1 FOR UPDATE SKIP LOCKED;
   IF NOT FOUND THEN RAISE EXCEPTION 'No starting planet currently available'; END IF;
   INSERT INTO nova.empires(universe_id,npc,race_id,name) VALUES(p_universe,true,r.race_id,r.name) RETURNING id INTO eid;
   UPDATE nova.planets SET owner_id=eid,homeworld=true WHERE id=pid;
   INSERT INTO nova.economy(planet_id) VALUES(pid);
   INSERT INTO nova.buildings(planet_id,building_id,level) SELECT pid,id,1 FROM unnest(ARRAY['metal','cristal','hidrogeno','solar']) b(id);
   INSERT INTO nova.npc_schedule(empire_id,universe_id,profile) VALUES(eid,p_universe,r.profile);
   added:=added+1;
 END LOOP;
 RETURN added;
END $$;
CREATE FUNCTION nova.due_npcs(p_limit integer) RETURNS TABLE(empire_id uuid)
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT n.empire_id FROM nova.npc_schedule n JOIN nova.empires e ON e.id=n.empire_id AND e.npc
 WHERE n.next_at<=statement_timestamp() ORDER BY n.next_at,n.empire_id LIMIT greatest(0,least(p_limit,64))
$$;
-- One decision per 30 seconds; synchronize already accepted events even when
-- new NPC decisions are disabled. All spending goes through shared queues.
CREATE FUNCTION nova.npc_step(p_empire uuid,p_plan boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE n record; p bigint; cutoff timestamptz; candidate record; result_data jsonb; saved text; saved_account text; bal record; selected text:='idle';
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0)) THEN RETURN jsonb_build_object('status','busy'); END IF;
 SELECT ns.* INTO n FROM nova.npc_schedule ns JOIN nova.empires e ON e.id=ns.empire_id AND e.npc AND e.account_id IS NULL
 WHERE ns.empire_id=p_empire AND ns.next_at<=clock_timestamp() FOR UPDATE OF ns;
 IF NOT FOUND THEN RETURN jsonb_build_object('status','not_due'); END IF;
 SELECT id INTO STRICT p FROM nova.planets WHERE owner_id=p_empire AND universe_id=n.universe_id AND homeworld;
 saved:=coalesce(current_setting('nova.npc_id',true),'');
 saved_account:=coalesce(current_setting('nova.account_id',true),'');
 PERFORM set_config('nova.npc_id',p_empire::text,true);
 PERFORM set_config('nova.account_id','',true);
 cutoff:=nova.sync_construction(p_empire);
 IF p_plan IS TRUE AND EXISTS(SELECT 1 FROM nova.universes WHERE id=n.universe_id AND state='open') THEN
   -- Fixed finite priority list. Distinct profiles reorder early investments.
   -- One successful command per step, no free resources, no hidden bonuses.
   FOR candidate IN SELECT * FROM (VALUES
     ('build','solar',2,1),
     ('build','metal',2,CASE n.profile WHEN 'economy' THEN 2 WHEN 'industry' THEN 3 ELSE 6 END),
     ('build','cristal',2,CASE n.profile WHEN 'economy' THEN 3 ELSE 7 END),
     ('build','hidrogeno',2,CASE n.profile WHEN 'expansion' THEN 2 ELSE 8 END),
     ('build','laboratorio',1,CASE n.profile WHEN 'science' THEN 2 ELSE 5 END),
     ('research','energia',1,CASE n.profile WHEN 'science' THEN 3 ELSE 9 END),
     ('research','propulsion',1,CASE n.profile WHEN 'expansion' THEN 3 ELSE 10 END),
     ('research','armamento',1,11),
     ('build','astillero',1,CASE n.profile WHEN 'industry' THEN 2 ELSE 12 END),
     ('manufacture','torreta',3,13),
     ('manufacture','caza',3,14),
     ('manufacture','arca',1,15),
     ('research','ingenieria',1,16),
     ('build','laboratorio',2,17),
     ('research','espionaje',1,18),
     ('research','ia',1,19),
     ('research','escudos',1,20),
     ('manufacture','generador-escudo',2,21),
     ('build','metal',4,22),
     ('build','solar',3,23),
     ('build','cristal',4,24),
     ('build','hidrogeno',3,25)
   ) x(kind,asset,goal,priority) ORDER BY priority,kind,asset
   LOOP
     IF candidate.kind='build' AND coalesce((SELECT level FROM nova.buildings WHERE planet_id=p AND building_id=candidate.asset),0)>=candidate.goal THEN CONTINUE; END IF;
     IF candidate.kind='research' AND EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id=candidate.asset AND level=1) THEN CONTINUE; END IF;
     IF candidate.kind='manufacture' AND coalesce((SELECT quantity FROM nova.inventory WHERE planet_id=p AND unit_id=candidate.asset),0)>=candidate.goal THEN CONTINUE; END IF;
     BEGIN
       IF candidate.kind='build' THEN result_data:=nova.queue_construction(p_empire,gen_random_uuid(),p,candidate.asset);
       ELSIF candidate.kind='research' THEN result_data:=nova.queue_research(p_empire,gen_random_uuid(),p,candidate.asset);
       ELSE result_data:=nova.queue_manufacture(p_empire,gen_random_uuid(),p,candidate.asset,1);
       END IF;
       selected:=candidate.kind;
       EXIT;
     EXCEPTION WHEN raise_exception THEN
       IF SQLERRM NOT IN ('Insufficient resources','Construction busy','Research busy','Research prerequisites','Manufacture busy','Manufacture prerequisites') THEN RAISE; END IF;
     END;
   END LOOP;
 END IF;
 UPDATE nova.npc_schedule SET next_at=clock_timestamp()+interval '30 seconds' WHERE empire_id=p_empire;
 PERFORM set_config('nova.npc_id',saved,true);
 PERFORM set_config('nova.account_id',saved_account,true);
 RETURN jsonb_build_object('status',selected,'order',result_data);
END $$;
REVOKE EXECUTE ON FUNCTION nova.seed_npcs(bigint),nova.due_npcs(integer),nova.npc_step(uuid,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.due_npcs(integer),nova.npc_step(uuid,boolean) TO nova_npc_worker;
COMMIT;
