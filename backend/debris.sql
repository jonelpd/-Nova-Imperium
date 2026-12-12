-- Alpha 1.0.8 · Campos de escombros y recicladores (ciclo clásico de OGame con identidad Nova).
-- Instalar después de fleet-view.sql. Sin cambios destructivos.
-- Reglas: cada batalla deja en las coordenadas del objetivo el 30 % del metal y cristal de las NAVES destruidas
-- de ambos bandos (las defensas no generan escombros). Los recicladores (2.000 de carga) los recogen:
-- primero hasta la mitad de la capacidad en metal, el resto en cristal y, si sobra, más metal.
BEGIN;
INSERT INTO nova.unit_catalog(unit_id,category,yard,metal,crystal,hydrogen,seconds,attack,hull,shield,prerequisites)
VALUES('reciclador','ship',2,1000,600,200,30,1,160,10,ARRAY['propulsion','ingenieria']) ON CONFLICT DO NOTHING;

CREATE TABLE nova.debris_fields (
 universe_id bigint NOT NULL REFERENCES nova.universes(id),
 galaxy integer NOT NULL, system_no integer NOT NULL, orbit integer NOT NULL,
 metal bigint NOT NULL DEFAULT 0 CHECK(metal>=0), crystal bigint NOT NULL DEFAULT 0 CHECK(crystal>=0),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(universe_id,galaxy,system_no,orbit)
);
ALTER TABLE nova.debris_fields ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.debris_fields FROM PUBLIC;
GRANT SELECT ON nova.debris_fields TO nova_onboarding;
-- Los escombros son públicos, como en la vista de galaxia clásica. Solo funciones de confianza los modifican.
CREATE POLICY debris_public_view ON nova.debris_fields FOR SELECT TO nova_onboarding USING(true);

CREATE TABLE nova.recycles (
 empire_id uuid NOT NULL, universe_id bigint NOT NULL, mission_id uuid NOT NULL,
 origin_id bigint NOT NULL, target_id bigint NOT NULL,
 ships integer NOT NULL CHECK(ships BETWEEN 1 AND 1000),
 metal bigint NOT NULL DEFAULT 0 CHECK(metal>=0), crystal bigint NOT NULL DEFAULT 0 CHECK(crystal>=0),
 fuel bigint NOT NULL CHECK(fuel>=0), arrive_at timestamptz NOT NULL, return_at timestamptz NOT NULL,
 phase text NOT NULL DEFAULT 'outbound' CHECK(phase IN ('outbound','returning','holding','done')),
 PRIMARY KEY(empire_id,mission_id),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(empire_id,mission_id) REFERENCES nova.commands(empire_id,request_id),
 FOREIGN KEY(universe_id,origin_id) REFERENCES nova.planets(universe_id,id),
 FOREIGN KEY(universe_id,target_id) REFERENCES nova.planets(universe_id,id),
 CHECK(origin_id<>target_id AND return_at>arrive_at AND metal+crystal<=ships::bigint*2000)
);
ALTER TABLE nova.recycles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.recycles FROM PUBLIC;
GRANT SELECT,INSERT ON nova.recycles TO nova_onboarding;
GRANT UPDATE(metal,crystal,phase) ON nova.recycles TO nova_onboarding;
CREATE POLICY recycle_owner ON nova.recycles FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=recycles.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=recycles.universe_id));
CREATE INDEX active_recycles ON nova.recycles(empire_id,arrive_at) WHERE phase<>'done';

ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload','colonize','spy','attack','unload_loot','recycle','unload_recycle') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return','attack_arrival','recycle_arrival','recycle_return') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return','recycle_arrival','recycle_return') AND completed_at IS NULL AND due_at<=statement_timestamp());

-- Escombros de batalla: se calculan al registrar el informe del atacante a partir de las pérdidas autoritativas.
CREATE FUNCTION nova.battle_debris() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE dm bigint:=0; dc bigint:=0; am bigint; ac bigint; side text; x record; tp record;
BEGIN
 IF NEW.payload->>'kind' IS DISTINCT FROM 'battle' OR NEW.payload->>'outcome' IS NULL OR NEW.payload->>'outcome'='cancelled' THEN RETURN NEW; END IF;
 FOREACH side IN ARRAY ARRAY['attacker','defender'] LOOP
   FOR x IN SELECT l.key,l.value FROM jsonb_each_text(coalesce(NEW.payload->side->'losses','{}'::jsonb)) l LOOP
     IF x.value !~ '^[0-9]{1,9}$' THEN RAISE EXCEPTION 'Invalid battle losses'; END IF;
     SELECT floor(c.metal*x.value::bigint*0.3)::bigint,floor(c.crystal*x.value::bigint*0.3)::bigint INTO am,ac
     FROM nova.unit_catalog c WHERE c.unit_id=x.key AND c.category='ship';
     IF FOUND THEN dm:=dm+am; dc:=dc+ac; END IF;
   END LOOP;
 END LOOP;
 NEW.payload:=NEW.payload||jsonb_build_object('debris',jsonb_build_object('metal',dm,'cristal',dc));
 IF NEW.payload->>'side'='attacker' AND dm+dc>0 THEN
   SELECT * INTO STRICT tp FROM nova.planets WHERE id=(NEW.payload->>'targetId')::bigint AND universe_id=NEW.universe_id;
   INSERT INTO nova.debris_fields(universe_id,galaxy,system_no,orbit,metal,crystal,updated_at) VALUES(NEW.universe_id,tp.galaxy,tp.system_no,tp.orbit,dm,dc,NEW.created_at)
   ON CONFLICT(universe_id,galaxy,system_no,orbit) DO UPDATE SET metal=debris_fields.metal+EXCLUDED.metal,crystal=debris_fields.crystal+EXCLUDED.crystal,updated_at=greatest(debris_fields.updated_at,EXCLUDED.updated_at);
 END IF;
 RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION nova.battle_debris() FROM PUBLIC;
CREATE TRIGGER battle_debris BEFORE INSERT ON nova.reports FOR EACH ROW EXECUTE FUNCTION nova.battle_debris();

-- Recogida: solo para una misión propia en fase de ida, a su hora de llegada y en las coordenadas del objetivo.
CREATE FUNCTION nova.collect_debris(p_empire uuid,p_mission uuid,p_at timestamptz) RETURNS TABLE(m bigint,c bigint,left_m bigint,left_c bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r record; tp record; f record; cap bigint;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND nova.actor_matches(e.id,e.account_id,e.npc)) THEN RAISE EXCEPTION 'Empire not found'; END IF;
 SELECT * INTO r FROM nova.recycles WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF NOT FOUND OR r.phase<>'outbound' OR r.arrive_at<>p_at OR r.metal+r.crystal<>0 THEN RAISE EXCEPTION 'Invalid recycle phase'; END IF;
 SELECT * INTO STRICT tp FROM nova.planets WHERE id=r.target_id AND universe_id=r.universe_id;
 SELECT * INTO f FROM nova.debris_fields WHERE universe_id=r.universe_id AND galaxy=tp.galaxy AND system_no=tp.system_no AND orbit=tp.orbit FOR UPDATE;
 m:=0; c:=0; left_m:=0; left_c:=0;
 IF FOUND THEN
   cap:=r.ships::bigint*2000;
   m:=least(f.metal,cap/2); c:=least(f.crystal,cap-m); m:=least(f.metal,cap-c);
   left_m:=f.metal-m; left_c:=f.crystal-c;
   IF left_m+left_c=0 THEN DELETE FROM nova.debris_fields WHERE universe_id=f.universe_id AND galaxy=f.galaxy AND system_no=f.system_no AND orbit=f.orbit;
   ELSE UPDATE nova.debris_fields SET metal=left_m,crystal=left_c,updated_at=p_at WHERE universe_id=f.universe_id AND galaxy=f.galaxy AND system_no=f.system_no AND orbit=f.orbit; END IF;
 END IF;
 RETURN NEXT;
END $$;

CREATE FUNCTION nova.resolve_recycle(p_empire uuid,p_event bigint,p_mission uuid,p_kind text,p_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE r record; got record; delivered record; rm bigint; rc bigint; new_phase text; payload jsonb;
BEGIN
 SELECT * INTO STRICT r FROM nova.recycles WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF p_kind='recycle_arrival' THEN
   IF r.phase<>'outbound' THEN RAISE EXCEPTION 'Invalid recycle phase'; END IF;
   SELECT * INTO STRICT got FROM nova.collect_debris(p_empire,p_mission,p_at);
   UPDATE nova.recycles SET metal=got.m,crystal=got.c,phase='returning' WHERE empire_id=p_empire AND mission_id=p_mission;
   payload:=jsonb_build_object('kind','recycle_arrival','missionId',p_mission,'planetId',r.target_id::text,'collected',jsonb_build_object('metal',got.m,'cristal',got.c),'debrisLeft',jsonb_build_object('metal',got.left_m,'cristal',got.left_c));
 ELSIF p_kind='recycle_return' THEN
   IF r.phase<>'returning' THEN RAISE EXCEPTION 'Invalid recycle phase'; END IF;
   SELECT * INTO STRICT delivered FROM nova.unload_transport_cargo(p_empire,r.origin_id,p_at,r.metal,r.crystal,0);
   rm:=r.metal-delivered.m; rc:=r.crystal-delivered.c;
   new_phase:=CASE WHEN rm+rc>0 THEN 'holding' ELSE 'done' END;
   IF new_phase='done' THEN
     INSERT INTO nova.inventory(planet_id,unit_id,quantity) VALUES(r.origin_id,'reciclador',r.ships)
     ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=inventory.quantity+EXCLUDED.quantity;
   END IF;
   UPDATE nova.recycles SET metal=rm,crystal=rc,phase=new_phase WHERE empire_id=p_empire AND mission_id=p_mission;
   payload:=jsonb_build_object('kind','recycle_return','missionId',p_mission,'planetId',r.origin_id::text,'phase',new_phase,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c),'remaining',jsonb_build_object('metal',rm,'cristal',rc));
 ELSE RAISE EXCEPTION 'Invalid recycle phase'; END IF;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at) VALUES(r.universe_id,p_empire,p_event,payload,p_at);
END $$;

CREATE FUNCTION nova.queue_recycle(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint,p_count integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; distance integer; speed numeric; sec integer; fuel_cost bigint; available bigint; data jsonb; out_data jsonb; arrival timestamptz; back_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target OR p_count IS NULL OR p_count NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Invalid recycle'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text,'quantity',p_count);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'recycle' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 SELECT * INTO dst FROM nova.planets WHERE id=p_target AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1) THEN RAISE EXCEPTION 'Recycle prerequisites'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.debris_fields WHERE universe_id=u AND galaxy=dst.galaxy AND system_no=dst.system_no AND orbit=dst.orbit AND metal+crystal>0) THEN RAISE EXCEPTION 'No debris'; END IF;
 IF (SELECT count(*) FROM nova.recycles WHERE empire_id=p_empire AND phase<>'done')>=20 THEN RAISE EXCEPTION 'Fleet limit'; END IF;
 SELECT quantity INTO available FROM nova.inventory WHERE planet_id=p_origin AND unit_id='reciclador' FOR UPDATE;
 IF NOT FOUND OR available<p_count THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 distance:=abs(src.galaxy-dst.galaxy)*60+abs(src.system_no-dst.system_no)+abs(src.orbit-dst.orbit)*2;
 speed:=1+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='impulsos' AND level=1) THEN .35 ELSE 0 END+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='hiperespacio' AND level=1) THEN .65 ELSE 0 END;
 -- Los recicladores son lentos: un 40 % más de tiempo que un carguero.
 sec:=greatest(10,ceil((15+distance)/speed*1.4*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .90 ELSE 1 END));
 fuel_cost:=greatest(5,ceil((8+distance/5.0)*p_count));
 PERFORM 1 FROM nova.economy WHERE planet_id=p_origin FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.hydrogen<fuel_cost THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 arrival:=now_at+make_interval(secs=>sec); back_at:=arrival+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',fuel_cost,'durationSeconds',sec,'arriveAt',arrival,'returnAt',back_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen-fuel_cost,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 UPDATE nova.inventory SET quantity=quantity-p_count WHERE planet_id=p_origin AND unit_id='reciclador';
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'recycle',data,out_data);
 INSERT INTO nova.recycles(empire_id,universe_id,mission_id,origin_id,target_id,ships,fuel,arrive_at,return_at) VALUES(p_empire,u,p_request,p_origin,p_target,p_count,fuel_cost,arrival,back_at);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'recycle_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'recycle_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $$;

CREATE FUNCTION nova.retry_recycle(p_empire uuid,p_request uuid,p_mission uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE now_at timestamptz; r record; prev record; delivered record; data jsonb; out_data jsonb; m bigint; c bigint; next_phase text;
BEGIN
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('missionId',p_mission);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'unload_recycle' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 SELECT * INTO r FROM nova.recycles WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Mission not found'; END IF;
 IF r.phase<>'holding' THEN RAISE EXCEPTION 'Mission not holding'; END IF;
 SELECT * INTO STRICT delivered FROM nova.unload_transport_cargo(p_empire,r.origin_id,now_at,r.metal,r.crystal,0);
 m:=r.metal-delivered.m; c:=r.crystal-delivered.c;
 next_phase:=CASE WHEN m+c=0 THEN 'done' ELSE 'holding' END;
 IF next_phase='done' THEN
   INSERT INTO nova.inventory(planet_id,unit_id,quantity) VALUES(r.origin_id,'reciclador',r.ships)
   ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=inventory.quantity+EXCLUDED.quantity;
 END IF;
 UPDATE nova.recycles SET metal=m,crystal=c,phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 out_data:=data||jsonb_build_object('phase',next_phase,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c));
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(r.universe_id,p_empire,p_request,'unload_recycle',data,out_data);
 RETURN out_data;
END $$;

CREATE OR REPLACE FUNCTION nova.sync_until(p_empire uuid, p_cutoff timestamp with time zone)
 RETURNS timestamp with time zone
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
 FOR ev IN SELECT * FROM nova.events WHERE empire_id=p_empire AND kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return','recycle_arrival','recycle_return') AND completed_at IS NULL AND due_at<=cutoff ORDER BY due_at,id FOR UPDATE LOOP
   IF ev.kind IN ('recycle_arrival','recycle_return') THEN
     PERFORM nova.resolve_recycle(p_empire,ev.id,ev.request_id,ev.kind,ev.due_at);
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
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
END $function$;

REVOKE EXECUTE ON FUNCTION nova.collect_debris(uuid,uuid,timestamptz),nova.resolve_recycle(uuid,bigint,uuid,text,timestamptz),nova.queue_recycle(uuid,uuid,bigint,bigint,integer),nova.retry_recycle(uuid,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.collect_debris(uuid,uuid,timestamptz),nova.resolve_recycle(uuid,bigint,uuid,text,timestamptz),nova.queue_recycle(uuid,uuid,bigint,bigint,integer),nova.retry_recycle(uuid,uuid,uuid) TO nova_onboarding;
COMMIT;
