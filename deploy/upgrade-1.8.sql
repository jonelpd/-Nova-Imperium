-- Nova Imperium · actualización de la base privada a Alpha 1.8 (generado por deploy/build-upgrade.py; no editar a mano).
-- Ejecutar UNA vez, como administrador, con: psql -X -v ON_ERROR_STOP=1 --single-transaction -d nova_imperium -f deploy/upgrade-1.8.sql
-- Si cualquier comprobación falla, la transacción se revierte entera y la base queda como estaba.
DO $$
BEGIN
 IF current_database() <> 'nova_imperium' OR current_setting('server_version_num')::int < 160000 THEN RAISE EXCEPTION 'Wrong database/version'; END IF;
 IF to_regclass('nova.planets') IS NULL OR to_regclass('nova.events') IS NULL THEN RAISE EXCEPTION 'Base Nova no encontrada'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname IN ('nova_api')) OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nova_worker') THEN RAISE EXCEPTION 'Faltan los roles de servicio'; END IF;
 -- Ninguna de las 8 migraciones debe estar aplicada (evita aplicar dos veces o sobre un estado parcial).
 IF EXISTS (SELECT 1 FROM pg_policy WHERE polrelid='nova.attacks'::regclass AND polname='attacks_defender_view')
   OR to_regclass('nova.debris_fields') IS NOT NULL
   OR to_regproc('nova.race_unit') IS NOT NULL OR to_regproc('nova.race_units') IS NOT NULL
   OR EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='nova' AND table_name='tech_catalog' AND column_name='max_level')
   OR to_regclass('nova.expeditions') IS NOT NULL OR to_regclass('nova.tutorial_claims') IS NOT NULL OR to_regclass('nova.moons') IS NOT NULL
 THEN RAISE EXCEPTION 'Actualización ya aplicada total o parcialmente: revisar a mano, no repetir'; END IF;
END $$;
CREATE TEMP TABLE nova_upgrade_before ON COMMIT DROP AS
 SELECT (SELECT count(*) FROM nova.planets) planets,(SELECT count(*) FROM nova.empires) empires,
        (SELECT string_agg(slug||'='||state,',' ORDER BY slug) FROM nova.universes) universes,
        (SELECT string_agg(id||'='||enabled,',' ORDER BY id) FROM nova.races) races;

-- ===== backend/fleet-view.sql =====
-- Alpha 0.9.6 · Vista de flotas (alerta de ataque entrante, como en OGame).
-- El defensor puede ver los ataques en vuelo dirigidos a sus planetas. La API solo expone
-- hora de llegada, coordenadas, número total de naves y si es intento de conquista;
-- nunca la identidad del atacante ni la composición de la flota.
DO $$BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_policy WHERE polrelid='nova.attacks'::regclass AND polname='attacks_defender_view') THEN
  CREATE POLICY attacks_defender_view ON nova.attacks FOR SELECT TO nova_onboarding
   USING (phase='outbound' AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=attacks.defender_id AND e.universe_id=attacks.universe_id));
 END IF;
END$$;

-- ===== backend/debris.sql =====
-- Alpha 1.0.8 · Campos de escombros y recicladores (ciclo clásico de OGame con identidad Nova).
-- Instalar después de fleet-view.sql. Sin cambios destructivos.
-- Reglas: cada batalla deja en las coordenadas del objetivo el 30 % del metal y cristal de las NAVES destruidas
-- de ambos bandos (las defensas no generan escombros). Los recicladores (2.000 de carga) los recogen:
-- primero hasta la mitad de la capacidad en metal, el resto en cristal y, si sobra, más metal.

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


-- ===== backend/races-units.sql =====
-- Alpha 1.0.9 · Naves e instalaciones propias de cada raza (mismos roles, distinta forma de cumplirlos).
-- Instalar después de debris.sql. El catálogo existente pasa a ser el de los Terranos de Aster: no cambia ningún imperio actual.
-- Las misiones dejan de referirse a naves concretas y usan el ROL de la raza del imperio (nova.race_unit).

ALTER TABLE nova.unit_catalog ADD COLUMN race_id text REFERENCES nova.races(id), ADD COLUMN role text, ADD COLUMN cargo integer NOT NULL DEFAULT 0 CHECK(cargo>=0), ADD COLUMN name text;
INSERT INTO nova.unit_catalog(unit_id,category,yard,metal,crystal,hydrogen,seconds,attack,hull,shield,prerequisites,race_id,role,cargo,name) VALUES
 ('arca','ship',1,900,500,200,20,0,100,20,ARRAY['propulsion'],'aster','colonizadora',0,'Arca'),
 ('sonda','ship',1,120,200,30,10,0,10,0,ARRAY['espionaje'],'aster','espionaje',0,'Sonda'),
 ('carguero','ship',1,400,200,100,16,5,80,10,ARRAY['propulsion'],'aster','carga',1000,'Carguero'),
 ('caza','ship',1,350,180,60,15,40,40,10,ARRAY['armamento'],'aster','ligera',0,'Caza'),
 ('fragata','ship',2,950,600,180,35,110,160,50,ARRAY['armamento','blindaje'],'aster','pesada',0,'Fragata'),
 ('reciclador','ship',2,1000,600,200,30,1,160,10,ARRAY['propulsion','ingenieria'],'aster','reciclaje',2000,'Reciclador'),
 ('torreta','defense',1,250,120,0,15,45,60,0,ARRAY['armamento'],'aster','defensa_ataque',0,'Torreta láser'),
 ('generador-escudo','defense',1,500,450,80,25,0,100,150,ARRAY['escudos'],'aster','defensa_escudo',0,'Generador de escudo'),
 ('semilla-cristal','ship',1,700,700,200,22,0,90,40,ARRAY['propulsion'],'veyrathi','colonizadora',0,'Semilla de cristal'),
 ('eco-prismatico','ship',1,80,260,30,9,0,8,6,ARRAY['espionaje'],'veyrathi','espionaje',0,'Eco prismático'),
 ('velo-mercante','ship',1,300,350,100,17,3,60,40,ARRAY['propulsion'],'veyrathi','carga',900,'Velo mercante'),
 ('lanza-luz','ship',1,250,320,70,17,42,23,14,ARRAY['armamento'],'veyrathi','ligera',0,'Lanza de luz'),
 ('guardian-prismatico','ship',2,800,900,220,40,76,98,110,ARRAY['armamento','blindaje'],'veyrathi','pesada',0,'Guardián prismático'),
 ('cosechador-resonante','ship',2,800,800,200,32,1,130,40,ARRAY['propulsion','ingenieria'],'veyrathi','reciclaje',1800,'Cosechador resonante'),
 ('obelisco-luz','defense',1,200,220,20,17,45,34,10,ARRAY['armamento'],'veyrathi','defensa_ataque',0,'Obelisco de luz'),
 ('espejo-escudo','defense',1,350,650,100,28,0,61,230,ARRAY['escudos'],'veyrathi','defensa_escudo',0,'Espejo de escudo'),
 ('espora-colonial','ship',1,650,350,150,16,0,120,0,ARRAY['propulsion'],'kharzul','colonizadora',0,'Espora colonial'),
 ('larva-exploradora','ship',1,100,130,20,7,0,14,0,ARRAY['espionaje'],'kharzul','espionaje',0,'Larva exploradora'),
 ('portador','ship',1,350,150,90,13,4,110,0,ARRAY['propulsion'],'kharzul','carga',1100,'Portador'),
 ('enjambre','ship',1,220,90,40,9,27,45,0,ARRAY['armamento'],'kharzul','ligera',0,'Enjambre'),
 ('leviatan','ship',2,1000,450,200,38,98,234,10,ARRAY['armamento','blindaje'],'kharzul','pesada',0,'Leviatán'),
 ('devorador','ship',2,900,450,180,26,2,200,0,ARRAY['propulsion','ingenieria'],'kharzul','reciclaje',2200,'Devorador'),
 ('espina-acida','defense',1,200,80,0,11,41,68,0,ARRAY['armamento'],'kharzul','defensa_ataque',0,'Espina ácida'),
 ('membrana-viva','defense',1,450,300,60,20,0,176,90,ARRAY['escudos'],'kharzul','defensa_escudo',0,'Membrana viva'),
 ('nucleo-semilla','ship',1,850,550,250,20,0,100,25,ARRAY['propulsion'],'nexari','colonizadora',0,'Núcleo semilla'),
 ('dron-espia','ship',1,140,180,40,8,0,12,4,ARRAY['espionaje'],'nexari','espionaje',0,'Dron espía'),
 ('transportador-modular','ship',1,420,220,120,15,5,85,15,ARRAY['propulsion'],'nexari','carga',1000,'Transportador modular'),
 ('interceptor','ship',1,330,200,90,14,37,37,12,ARRAY['armamento'],'nexari','ligera',0,'Interceptor'),
 ('centinela','ship',2,900,650,260,34,102,146,60,ARRAY['armamento','blindaje'],'nexari','pesada',0,'Centinela'),
 ('desensamblador','ship',2,950,650,250,28,2,150,20,ARRAY['propulsion','ingenieria'],'nexari','reciclaje',2000,'Desensamblador'),
 ('torre-punteria','defense',1,260,140,30,15,42,56,5,ARRAY['armamento'],'nexari','defensa_ataque',0,'Torre de puntería'),
 ('campo-contencion','defense',1,480,480,120,24,0,97,160,ARRAY['escudos'],'nexari','defensa_escudo',0,'Campo de contención')
ON CONFLICT(unit_id) DO UPDATE SET race_id=EXCLUDED.race_id,role=EXCLUDED.role,cargo=EXCLUDED.cargo,name=EXCLUDED.name,attack=EXCLUDED.attack,hull=EXCLUDED.hull,shield=EXCLUDED.shield;
ALTER TABLE nova.unit_catalog ALTER COLUMN race_id SET NOT NULL, ALTER COLUMN role SET NOT NULL, ALTER COLUMN name SET NOT NULL,
 ADD CONSTRAINT unit_role_valid CHECK(role IN ('colonizadora','espionaje','carga','ligera','pesada','reciclaje','defensa_ataque','defensa_escudo')),
 ADD CONSTRAINT unit_role_unique UNIQUE(race_id,role);

-- La capacidad de botín depende de la nave de carga de cada raza.
ALTER TABLE nova.attacks DROP CONSTRAINT attack_loot_capacity,
 ADD CONSTRAINT attack_loot_capacity CHECK(loot_metal+loot_crystal+loot_hydrogen<=coalesce((fleet->>'carguero')::bigint,0)*1000+coalesce((fleet->>'velo-mercante')::bigint,0)*900+coalesce((fleet->>'portador')::bigint,0)*1100+coalesce((fleet->>'transportador-modular')::bigint,0)*1000);

-- Nave o defensa que cumple un rol para la raza de un imperio. Solo devuelve un identificador del catálogo público.
CREATE FUNCTION nova.race_unit(p_empire uuid,p_role text) RETURNS text
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT c.unit_id FROM nova.empires e JOIN nova.unit_catalog c ON c.race_id=e.race_id AND c.role=p_role WHERE e.id=p_empire
$$;
REVOKE EXECUTE ON FUNCTION nova.race_unit(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.race_unit(uuid,text) TO nova_onboarding,nova_event_scan,nova_battle_worker,nova_npc_worker;

CREATE OR REPLACE FUNCTION nova.queue_transport(p_empire uuid, p_request uuid, p_origin bigint, p_target bigint, p_count integer, p_m bigint, p_c bigint, p_h bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
 SELECT quantity INTO available FROM nova.inventory WHERE planet_id=p_origin AND unit_id=nova.race_unit(p_empire,'carga') FOR UPDATE;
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
 UPDATE nova.inventory SET quantity=quantity-p_count WHERE planet_id=p_origin AND unit_id=nova.race_unit(p_empire,'carga');
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'transport',data,out_data);
 INSERT INTO nova.transports(empire_id,universe_id,mission_id,origin_id,target_id,ships,metal,crystal,hydrogen,fuel,arrive_at,return_at) VALUES(p_empire,u,p_request,p_origin,p_target,p_count,p_m,p_c,p_h,fuel_cost,arrival,back_at);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'transport_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'transport_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $function$;

CREATE OR REPLACE FUNCTION nova.retry_transport(p_empire uuid, p_request uuid, p_mission uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
   UPDATE nova.inventory SET quantity=quantity+tr.ships WHERE planet_id=tr.origin_id AND unit_id=nova.race_unit(p_empire,'carga');
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved inventory'; END IF;
 END IF;
 UPDATE nova.transports SET metal=m,crystal=c,hydrogen=h,phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 out_data:=data||jsonb_build_object('phase',next_phase,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c,'hidrogeno',delivered.h));
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(tr.universe_id,p_empire,p_request,'unload',data,out_data);
 RETURN out_data;
END $function$;

CREATE OR REPLACE FUNCTION nova.resolve_transport(p_empire uuid, p_event bigint, p_mission uuid, p_kind text, p_at timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
   UPDATE nova.inventory SET quantity=quantity+tr.ships WHERE planet_id=tr.origin_id AND unit_id=nova.race_unit(p_empire,'carga');
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved inventory'; END IF;
 END IF;
 UPDATE nova.transports SET metal=remaining_m,crystal=remaining_c,hydrogen=remaining_h,phase=new_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
 VALUES(tr.universe_id,p_empire,p_event,jsonb_build_object('kind',p_kind,'missionId',p_mission,'phase',new_phase,'planetId',dest::text,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c,'hidrogeno',delivered.h),'remaining',jsonb_build_object('metal',remaining_m,'cristal',remaining_c,'hidrogeno',remaining_h)),p_at);
END $function$;

CREATE OR REPLACE FUNCTION nova.queue_colonization(p_empire uuid, p_request uuid, p_origin bigint, p_target bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; speed numeric; sec integer; data jsonb; out_data jsonb; arrival timestamptz; back_at timestamptz;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND nova.actor_matches(e.id,e.account_id,e.npc);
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
 UPDATE nova.inventory SET quantity=quantity-1 WHERE planet_id=p_origin AND unit_id=nova.race_unit(p_empire,'colonizadora') AND quantity>=1;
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
END $function$;

CREATE OR REPLACE FUNCTION nova.resolve_colonization(p_empire uuid, p_event bigint, p_mission uuid, p_kind text, p_at timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE tr record; next_phase text; claimed integer;
BEGIN
 SELECT * INTO STRICT tr FROM nova.colonizations WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 IF p_kind='colonize_arrival' AND tr.phase='outbound' THEN
   IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-colony:'||tr.target_id::text,0)) THEN RAISE EXCEPTION 'Colonization contention' USING ERRCODE='40001'; END IF;
   IF EXISTS(SELECT 1 FROM nova.planets WHERE id=tr.target_id AND owner_id IS NULL AND planet_type<>'Gaseoso') THEN
     IF EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND e.npc AND nova.actor_matches(e.id,e.account_id,e.npc)) THEN
       IF NOT nova.npc_colonization_is_first(p_empire,p_mission) THEN RAISE EXCEPTION 'Earlier colonization pending' USING ERRCODE='40001'; END IF;
     ELSE
       IF NOT nova.colonization_is_first(p_empire,p_mission) THEN RAISE EXCEPTION 'Earlier colonization pending' USING ERRCODE='40001'; END IF;
     END IF;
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
   UPDATE nova.inventory SET quantity=quantity+1 WHERE planet_id=tr.origin_id AND unit_id=nova.race_unit(p_empire,'colonizadora');
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved ark'; END IF;
   next_phase:='returned';
 ELSIF p_kind='colonize_return' AND tr.phase='colonized' THEN
   RETURN;
 ELSE RAISE EXCEPTION 'Invalid colonization phase';
 END IF;
 UPDATE nova.colonizations SET phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
 VALUES(tr.universe_id,p_empire,p_event,jsonb_build_object('kind',p_kind,'missionId',p_mission,'phase',next_phase,'targetId',tr.target_id::text),p_at);
END $function$;

CREATE OR REPLACE FUNCTION nova.queue_spy(p_empire uuid, p_request uuid, p_origin bigint, p_target bigint, p_count integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
 UPDATE nova.inventory SET quantity=quantity-p_count WHERE planet_id=p_origin AND unit_id=nova.race_unit(p_empire,'espionaje') AND quantity>=p_count;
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
END $function$;

CREATE OR REPLACE FUNCTION nova.resolve_spy(p_empire uuid, p_event bigint, p_mission uuid, p_kind text, p_at timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
   UPDATE nova.inventory SET quantity=quantity+m.ships WHERE planet_id=m.origin_id AND unit_id=nova.race_unit(p_empire,'espionaje');
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved probes'; END IF;
   intel:=jsonb_build_object('targetId',m.target_id::text,'returnedProbes',m.ships);
   next_phase:='done';
 ELSE RAISE EXCEPTION 'Invalid spy phase';
 END IF;
 UPDATE nova.spy_missions SET phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
 VALUES(m.universe_id,p_empire,p_event,intel||jsonb_build_object('kind',p_kind,'missionId',p_mission,'phase',next_phase),p_at);
END $function$;

CREATE OR REPLACE FUNCTION nova.queue_recycle(p_empire uuid, p_request uuid, p_origin bigint, p_target bigint, p_count integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
 SELECT quantity INTO available FROM nova.inventory WHERE planet_id=p_origin AND unit_id=nova.race_unit(p_empire,'reciclaje') FOR UPDATE;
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
 UPDATE nova.inventory SET quantity=quantity-p_count WHERE planet_id=p_origin AND unit_id=nova.race_unit(p_empire,'reciclaje');
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'recycle',data,out_data);
 INSERT INTO nova.recycles(empire_id,universe_id,mission_id,origin_id,target_id,ships,fuel,arrive_at,return_at) VALUES(p_empire,u,p_request,p_origin,p_target,p_count,fuel_cost,arrival,back_at);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'recycle_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'recycle_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $function$;

CREATE OR REPLACE FUNCTION nova.resolve_recycle(p_empire uuid, p_event bigint, p_mission uuid, p_kind text, p_at timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
     INSERT INTO nova.inventory(planet_id,unit_id,quantity) VALUES(r.origin_id,nova.race_unit(p_empire,'reciclaje'),r.ships)
     ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=inventory.quantity+EXCLUDED.quantity;
   END IF;
   UPDATE nova.recycles SET metal=rm,crystal=rc,phase=new_phase WHERE empire_id=p_empire AND mission_id=p_mission;
   payload:=jsonb_build_object('kind','recycle_return','missionId',p_mission,'planetId',r.origin_id::text,'phase',new_phase,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c),'remaining',jsonb_build_object('metal',rm,'cristal',rc));
 ELSE RAISE EXCEPTION 'Invalid recycle phase'; END IF;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at) VALUES(r.universe_id,p_empire,p_event,payload,p_at);
END $function$;

CREATE OR REPLACE FUNCTION nova.retry_recycle(p_empire uuid, p_request uuid, p_mission uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
   INSERT INTO nova.inventory(planet_id,unit_id,quantity) VALUES(r.origin_id,nova.race_unit(p_empire,'reciclaje'),r.ships)
   ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=inventory.quantity+EXCLUDED.quantity;
 END IF;
 UPDATE nova.recycles SET metal=m,crystal=c,phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 out_data:=data||jsonb_build_object('phase',next_phase,'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c));
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(r.universe_id,p_empire,p_request,'unload_recycle',data,out_data);
 RETURN out_data;
END $function$;

CREATE OR REPLACE FUNCTION nova.queue_attack_mode(p_empire uuid, p_request uuid, p_origin bigint, p_target bigint, p_fleet jsonb, p_conquest boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; item record; target uuid; n bigint:=0; q bigint; dist integer; sec integer; fuel_cost bigint; arrival timestamptz; back_at timestamptz; data jsonb; out_data jsonb;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_conquest IS NULL OR p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target OR p_fleet IS NULL OR jsonb_typeof(p_fleet)<>'object' OR p_fleet='{}'::jsonb THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 FOR item IN SELECT key,value FROM jsonb_each(p_fleet) LOOP
   IF item.key NOT IN (nova.race_unit(p_empire,'ligera'),nova.race_unit(p_empire,'pesada'),nova.race_unit(p_empire,'carga')) OR jsonb_typeof(item.value)<>'number' OR item.value::text !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
   n:=n+item.value::text::bigint;
 END LOOP;
 IF n>1000 OR NOT (p_fleet?nova.race_unit(p_empire,'ligera') OR p_fleet?nova.race_unit(p_empire,'pesada')) THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 IF p_conquest AND NOT (p_fleet?nova.race_unit(p_empire,'pesada')) THEN RAISE EXCEPTION 'Conquest requires frigate'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text,'fleet',p_fleet);
 IF p_conquest THEN data:=data||jsonb_build_object('conquest',true); END IF;
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'attack' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 target:=nova.attack_target(p_empire,p_target);
 SELECT * INTO STRICT dst FROM nova.planets WHERE id=p_target AND owner_id=target AND universe_id=u;
 IF p_conquest AND dst.homeworld THEN RAISE EXCEPTION 'Homeworld protected'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='armamento' AND level=1) OR (src.galaxy<>dst.galaxy AND NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1)) THEN RAISE EXCEPTION 'Attack prerequisites'; END IF;
 IF (SELECT count(*) FROM nova.attacks WHERE empire_id=p_empire AND phase<>'done')>=5 THEN RAISE EXCEPTION 'Fleet limit'; END IF;
 FOR item IN SELECT key,value::bigint AS q FROM jsonb_each_text(p_fleet) ORDER BY key LOOP
   UPDATE nova.inventory SET quantity=quantity-item.q WHERE planet_id=p_origin AND unit_id=item.key AND quantity>=item.q;
   IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 END LOOP;
 dist:=abs(src.galaxy-dst.galaxy)*60+abs(src.system_no-dst.system_no)+abs(src.orbit-dst.orbit)*2;
 sec:=greatest(8,ceil((15+dist)/(1+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='impulsos' AND level=1) THEN .35 ELSE 0 END+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='hiperespacio' AND level=1) THEN .65 ELSE 0 END)*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .9 ELSE 1 END));
 fuel_cost:=greatest(5,ceil((8+dist/5.0)*n));
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.hydrogen<fuel_cost THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 arrival:=clock_timestamp()+make_interval(secs=>sec); back_at:=arrival+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',fuel_cost,'arriveAt',arrival,'returnAt',back_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen-fuel_cost,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'attack',data,out_data);
 INSERT INTO nova.attacks(empire_id,universe_id,mission_id,defender_id,origin_id,target_id,arrive_at,return_at,fleet,fuel,conquest) VALUES(p_empire,u,p_request,target,p_origin,p_target,arrival,back_at,p_fleet,fuel_cost,p_conquest);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'attack_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'attack_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $function$;

CREATE OR REPLACE FUNCTION nova.finish_attack(p_empire uuid, p_mission uuid, p_result jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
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
   cap:=coalesce((survivors->>nova.race_unit(p_empire,'carga'))::bigint,0)*(SELECT c.cargo FROM nova.unit_catalog c WHERE c.unit_id=nova.race_unit(p_empire,'carga'));
   IF m.conquest THEN
     IF defenders<>'{}'::jsonb OR (p_result->>'outcome') IS DISTINCT FROM 'attacker' OR coalesce((survivors->>nova.race_unit(p_empire,'pesada'))::bigint,0)<1 THEN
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
END $function$;

CREATE OR REPLACE FUNCTION nova.refresh_ranking(p_universe bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE seen timestamptz; total bigint;
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-ranking:'||p_universe::text,0)) THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=p_universe AND state='open') THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM nova.ranking_meta WHERE universe_id=p_universe AND snapshot_at>clock_timestamp()-interval '5 minutes') THEN RETURN false; END IF;
 seen:=clock_timestamp();
 DELETE FROM nova.ranking_rows WHERE universe_id=p_universe;
 DELETE FROM nova.alliance_ranking_rows WHERE universe_id=p_universe;
 WITH assets AS (
   SELECT p.owner_id AS eid,500::numeric AS pts FROM nova.planets p WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL
   SELECT p.owner_id,100::numeric*b.level FROM nova.buildings b JOIN nova.planets p ON p.id=b.planet_id WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL
   SELECT r.empire_id,150::numeric*r.level FROM nova.research r JOIN nova.empires e ON e.id=r.empire_id WHERE e.universe_id=p_universe
 ), units AS (
   SELECT p.owner_id AS eid,i.unit_id,i.quantity::numeric AS qty FROM nova.inventory i JOIN nova.planets p ON p.id=i.planet_id WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL SELECT t.empire_id,nova.race_unit(t.empire_id,'carga'),t.ships::numeric FROM nova.transports t WHERE t.universe_id=p_universe AND t.phase<>'done'
   UNION ALL SELECT c.empire_id,nova.race_unit(c.empire_id,'colonizadora'),1::numeric FROM nova.colonizations c WHERE c.universe_id=p_universe AND c.phase IN ('outbound','returning')
   UNION ALL SELECT s.empire_id,nova.race_unit(s.empire_id,'espionaje'),s.ships::numeric FROM nova.spy_missions s WHERE s.universe_id=p_universe AND s.phase<>'done'
   UNION ALL SELECT a.empire_id,j.key,j.value::numeric FROM nova.attacks a CROSS JOIN LATERAL jsonb_each_text(a.fleet) j WHERE a.universe_id=p_universe AND a.phase<>'done'
 ), all_points AS (
   SELECT eid,pts FROM assets
   UNION ALL SELECT u.eid,u.qty*(c.metal+c.crystal+c.hydrogen)::numeric/100 FROM units u JOIN nova.unit_catalog c ON c.unit_id=u.unit_id
 ), points AS (
   SELECT eid,floor(sum(pts)) AS score FROM all_points GROUP BY eid
 ), ranked AS (
   SELECT row_number() OVER(ORDER BY coalesce(p.score,0) DESC,e.id) AS position,e.name,e.race_id,e.npc,coalesce(p.score,0) AS score
   FROM nova.empires e LEFT JOIN points p ON p.eid=e.id WHERE e.universe_id=p_universe
 ), collective AS (
   SELECT a.id,a.name,a.tag,count(m.empire_id) AS members,coalesce(sum(p.score),0) AS score
   FROM nova.alliances a JOIN nova.alliance_members m ON m.alliance_id=a.id
   LEFT JOIN points p ON p.eid=m.empire_id WHERE a.universe_id=p_universe GROUP BY a.id,a.name,a.tag
 ), collective_ranked AS (
   SELECT row_number() OVER(ORDER BY score DESC,id) AS position,name,tag,members,score FROM collective
 ), saved_collective AS (
   INSERT INTO nova.alliance_ranking_rows(universe_id,position,name,tag,members,score)
   SELECT p_universe,position,name,tag,members,score FROM collective_ranked WHERE position<=100
   RETURNING position
 )
 INSERT INTO nova.ranking_rows(universe_id,position,empire_name,race_id,npc,score)
 SELECT p_universe,position,name,race_id,npc,score FROM ranked WHERE position<=100;
 SELECT count(*) INTO total FROM nova.empires WHERE universe_id=p_universe;
 INSERT INTO nova.ranking_meta(universe_id,snapshot_at,empire_count) VALUES(p_universe,seen,total)
 ON CONFLICT(universe_id) DO UPDATE SET snapshot_at=EXCLUDED.snapshot_at,empire_count=EXCLUDED.empire_count;
 RETURN true;
END $function$;

CREATE OR REPLACE FUNCTION nova.npc_step(p_empire uuid, p_plan boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE n record; p bigint; cutoff timestamptz; candidate record; result_data jsonb; saved text; saved_account text; bal record; selected text:='idle'; target bigint; colony_limit integer; owned_count integer;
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
   colony_limit:=CASE n.profile WHEN 'expansion' THEN 3 ELSE 2 END;
   SELECT count(*) INTO owned_count FROM nova.planets WHERE owner_id=p_empire AND universe_id=n.universe_id;
   IF owned_count<colony_limit AND NOT EXISTS(SELECT 1 FROM nova.colonizations WHERE empire_id=p_empire AND phase IN ('outbound','returning'))
     AND EXISTS(SELECT 1 FROM nova.inventory WHERE planet_id=p AND unit_id=nova.race_unit(p_empire,'colonizadora') AND quantity>=1)
     AND EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1) THEN
     -- Search only public map fields, not private plans of other empires.
     SELECT t.id INTO target FROM nova.planets t JOIN nova.planets src ON src.id=p
     WHERE t.universe_id=n.universe_id AND t.galaxy=src.galaxy AND t.system_no BETWEEN greatest(1,src.system_no-5) AND least(1000,src.system_no+5)
       AND t.owner_id IS NULL AND t.planet_type<>'Gaseoso'
     ORDER BY abs(t.system_no-src.system_no),abs(t.orbit-src.orbit),t.id LIMIT 1;
     IF FOUND THEN
       BEGIN
         result_data:=nova.queue_colonization(p_empire,gen_random_uuid(),p,target);
         selected:='colonize';
       EXCEPTION WHEN raise_exception THEN
         IF SQLERRM NOT IN ('Insufficient resources','Target unavailable','Insufficient ships','Colonization prerequisites','Colonization already pending','Fleet limit') THEN RAISE; END IF;
       END;
     END IF;
   END IF;
   IF selected='idle' THEN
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
     ('manufacture',nova.race_unit(p_empire,'defensa_ataque'),3,13),
     ('manufacture',nova.race_unit(p_empire,'ligera'),3,14),
     ('manufacture',nova.race_unit(p_empire,'colonizadora'),1,15),
     ('research','ingenieria',1,16),
     ('build','laboratorio',2,17),
     ('research','espionaje',1,18),
     ('research','ia',1,19),
     ('research','escudos',1,20),
     ('manufacture',nova.race_unit(p_empire,'defensa_escudo'),2,21),
     ('build','metal',4,22),
     ('build','solar',3,23),
     ('build','cristal',4,24),
     ('build','hidrogeno',3,25)
   ) x(kind,asset,goal,priority) ORDER BY priority,kind,asset
   LOOP
     IF candidate.kind='manufacture' AND candidate.asset=nova.race_unit(p_empire,'colonizadora') AND
       (owned_count>=colony_limit OR EXISTS(SELECT 1 FROM nova.colonizations WHERE empire_id=p_empire AND phase IN ('outbound','returning'))) THEN CONTINUE; END IF;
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
 END IF;
 UPDATE nova.npc_schedule SET next_at=clock_timestamp()+interval '30 seconds' WHERE empire_id=p_empire;
 PERFORM set_config('nova.npc_id',saved,true);
 PERFORM set_config('nova.account_id',saved_account,true);
 RETURN jsonb_build_object('status',selected,'order',result_data);
END $function$;

CREATE OR REPLACE FUNCTION nova.queue_manufacture(p_empire uuid, p_request uuid, p_planet bigint, p_unit text, p_quantity integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
 SELECT * INTO t FROM nova.unit_catalog WHERE unit_id=p_unit AND race_id=(SELECT e.race_id FROM nova.empires e WHERE e.id=p_empire);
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
END $function$;




-- ===== backend/races-tiers.sql =====
-- Alpha 1.1.0 · Escalera militar por raza: 10 escalones de naves y 8 defensas (6 de ataque y 2 escudos).
-- Instalar después de races-units.sql. Las unidades publicadas conservan sus identificadores y valores.
-- Desbloqueo por nivel de astillero y combinaciones de tecnologías; insignia única por imperio; escudo mayor uno por planeta.

ALTER TABLE nova.unit_catalog DROP CONSTRAINT unit_role_valid,
 ADD COLUMN max_per_empire integer CHECK(max_per_empire>0), ADD COLUMN max_per_planet integer CHECK(max_per_planet>0);
INSERT INTO nova.unit_catalog(unit_id,category,yard,metal,crystal,hydrogen,seconds,attack,hull,shield,prerequisites,race_id,role,cargo,name,max_per_empire,max_per_planet) VALUES
 ('arca','ship',1,900,500,200,20,0,100,20,ARRAY['propulsion'],'aster','colonizadora',0,'Arca',NULL,NULL),
 ('sonda','ship',1,120,200,30,10,0,10,0,ARRAY['espionaje'],'aster','espionaje',0,'Sonda',NULL,NULL),
 ('carguero','ship',1,400,200,100,16,5,80,10,ARRAY['propulsion'],'aster','carga',1000,'Carguero',NULL,NULL),
 ('reciclador','ship',2,1000,600,200,30,1,160,10,ARRAY['propulsion','ingenieria'],'aster','reciclaje',2000,'Reciclador',NULL,NULL),
 ('caza','ship',1,350,180,60,15,40,40,10,ARRAY['armamento'],'aster','ligera',0,'Caza',NULL,NULL),
 ('halcon','ship',2,600,400,120,22,75,95,25,ARRAY['armamento','impulsos'],'aster','caza_pesado',0,'Halcón',NULL,NULL),
 ('martillo','ship',3,800,550,220,28,150,85,20,ARRAY['armamento','energia'],'aster','bombardero',0,'Martillo',NULL,NULL),
 ('fragata','ship',2,950,600,180,35,110,160,50,ARRAY['armamento','blindaje'],'aster','pesada',0,'Fragata',NULL,NULL),
 ('destructor','ship',4,1600,1100,400,50,230,310,90,ARRAY['armamento','blindaje','impulsos'],'aster','destructor',0,'Destructor',NULL,NULL),
 ('crucero','ship',5,2600,1800,700,75,390,540,170,ARRAY['armamento','blindaje','escudos'],'aster','crucero',0,'Crucero',NULL,NULL),
 ('crucero-de-batalla','ship',7,4200,3000,1100,110,660,860,270,ARRAY['armamento','blindaje','escudos','energia'],'aster','crucero_batalla',0,'Crucero de batalla',NULL,NULL),
 ('acorazado-dominio','ship',8,7000,5000,1800,160,1150,1480,440,ARRAY['armamento','blindaje','escudos','hiperespacio'],'aster','acorazado',0,'Acorazado Dominio',NULL,NULL),
 ('titan','ship',10,14000,10000,3500,280,2450,3100,900,ARRAY['armamento','blindaje','escudos','hiperespacio','ingenieria'],'aster','dreadnought',0,'Titán',NULL,NULL),
 ('imperator','ship',12,40000,30000,10000,600,6080,7840,2700,ARRAY['armamento','blindaje','escudos','hiperespacio','ia'],'aster','insignia',0,'Imperator',1,NULL),
 ('torreta','defense',1,250,120,0,15,45,60,0,ARRAY['armamento'],'aster','defensa_ataque',0,'Torreta láser',NULL,NULL),
 ('canon-de-riel','defense',2,600,300,50,25,110,150,20,ARRAY['armamento','blindaje'],'aster','defensa_pesada',0,'Cañón de riel',NULL,NULL),
 ('canon-de-iones','defense',3,800,600,150,32,90,130,120,ARRAY['armamento','energia'],'aster','defensa_ionica',0,'Cañón de iones',NULL,NULL),
 ('artilleria-orbital','defense',5,2000,1500,300,50,330,420,60,ARRAY['armamento','blindaje','energia'],'aster','defensa_artilleria',0,'Artillería orbital',NULL,NULL),
 ('lanzador-de-plasma','defense',8,5000,4000,1500,120,920,950,220,ARRAY['armamento','escudos','hiperespacio'],'aster','defensa_plasma',0,'Lanzador de plasma',NULL,NULL),
 ('fortaleza-bastion','defense',11,15000,12000,4000,300,2700,3700,950,ARRAY['armamento','blindaje','escudos','ia'],'aster','defensa_fortaleza',0,'Fortaleza Bastión',NULL,NULL),
 ('generador-escudo','defense',1,500,450,80,25,0,100,150,ARRAY['escudos'],'aster','defensa_escudo',0,'Generador de escudo',NULL,NULL),
 ('gran-cupula','defense',6,4000,4000,1000,90,0,1500,1800,ARRAY['escudos','energia'],'aster','defensa_escudo_mayor',0,'Gran cúpula',NULL,1),
 ('semilla-cristal','ship',1,700,700,200,22,0,90,40,ARRAY['propulsion'],'veyrathi','colonizadora',0,'Semilla de cristal',NULL,NULL),
 ('eco-prismatico','ship',1,80,260,30,9,0,8,6,ARRAY['espionaje'],'veyrathi','espionaje',0,'Eco prismático',NULL,NULL),
 ('velo-mercante','ship',1,300,350,100,17,3,60,40,ARRAY['propulsion'],'veyrathi','carga',900,'Velo mercante',NULL,NULL),
 ('cosechador-resonante','ship',2,800,800,200,32,1,130,40,ARRAY['propulsion','ingenieria'],'veyrathi','reciclaje',1800,'Cosechador resonante',NULL,NULL),
 ('lanza-luz','ship',1,250,320,70,17,42,23,14,ARRAY['armamento'],'veyrathi','ligera',0,'Lanza de luz',NULL,NULL),
 ('arco-prismatico','ship',2,480,540,120,23,86,69,34,ARRAY['armamento','impulsos'],'veyrathi','caza_pesado',0,'Arco prismático',NULL,NULL),
 ('lagrima-ardiente','ship',3,640,742,220,29,173,61,27,ARRAY['armamento','energia'],'veyrathi','bombardero',0,'Lágrima ardiente',NULL,NULL),
 ('guardian-prismatico','ship',2,800,900,220,40,76,98,110,ARRAY['armamento','blindaje'],'veyrathi','pesada',0,'Guardián prismático',NULL,NULL),
 ('espada-del-alba','ship',4,1280,1485,400,52,209,176,122,ARRAY['armamento','blindaje','impulsos'],'veyrathi','destructor',0,'Espada del alba',NULL,NULL),
 ('catedral-de-luz','ship',5,2080,2430,700,79,354,307,230,ARRAY['armamento','blindaje','escudos'],'veyrathi','crucero',0,'Catedral de luz',NULL,NULL),
 ('custodio-celeste','ship',7,3360,4050,1100,116,671,547,364,ARRAY['armamento','blindaje','escudos','energia'],'veyrathi','crucero_batalla',0,'Custodio celeste',NULL,NULL),
 ('heraldo-solar','ship',8,5600,6750,1800,168,1169,942,594,ARRAY['armamento','blindaje','escudos','hiperespacio'],'veyrathi','acorazado',0,'Heraldo solar',NULL,NULL),
 ('santuario-errante','ship',10,11200,13500,3500,294,2491,1973,1215,ARRAY['armamento','blindaje','escudos','hiperespacio','ingenieria'],'veyrathi','dreadnought',0,'Santuario errante',NULL,NULL),
 ('corona-estelar','ship',12,32000,40500,10000,630,5340,4311,3645,ARRAY['armamento','blindaje','escudos','hiperespacio','ia'],'veyrathi','insignia',0,'Corona estelar',1,NULL),
 ('obelisco-luz','defense',1,200,220,20,17,45,34,10,ARRAY['armamento'],'veyrathi','defensa_ataque',0,'Obelisco de luz',NULL,NULL),
 ('prisma-ardiente','defense',2,480,405,50,26,127,108,27,ARRAY['armamento','blindaje'],'veyrathi','defensa_pesada',0,'Prisma ardiente',NULL,NULL),
 ('resonador-de-fase','defense',3,640,810,150,34,104,94,162,ARRAY['armamento','energia'],'veyrathi','defensa_ionica',0,'Resonador de fase',NULL,NULL),
 ('faro-estelar','defense',5,1600,2025,300,52,299,238,81,ARRAY['armamento','blindaje','energia'],'veyrathi','defensa_artilleria',0,'Faro estelar',NULL,NULL),
 ('lanza-solar','defense',8,4000,5400,1500,126,935,605,297,ARRAY['armamento','escudos','hiperespacio'],'veyrathi','defensa_plasma',0,'Lanza solar',NULL,NULL),
 ('aguja-del-alba','defense',11,12000,16200,4000,315,2745,2355,1282,ARRAY['armamento','blindaje','escudos','ia'],'veyrathi','defensa_fortaleza',0,'Aguja del alba',NULL,NULL),
 ('espejo-escudo','defense',1,350,650,100,28,0,61,230,ARRAY['escudos'],'veyrathi','defensa_escudo',0,'Espejo de escudo',NULL,NULL),
 ('boveda-celeste','defense',6,3200,5400,1000,94,0,852,2430,ARRAY['escudos','energia'],'veyrathi','defensa_escudo_mayor',0,'Bóveda celeste',NULL,1),
 ('espora-colonial','ship',1,650,350,150,16,0,120,0,ARRAY['propulsion'],'kharzul','colonizadora',0,'Espora colonial',NULL,NULL),
 ('larva-exploradora','ship',1,100,130,20,7,0,14,0,ARRAY['espionaje'],'kharzul','espionaje',0,'Larva exploradora',NULL,NULL),
 ('portador','ship',1,350,150,90,13,4,110,0,ARRAY['propulsion'],'kharzul','carga',1100,'Portador',NULL,NULL),
 ('devorador','ship',2,900,450,180,26,2,200,0,ARRAY['propulsion','ingenieria'],'kharzul','reciclaje',2200,'Devorador',NULL,NULL),
 ('enjambre','ship',1,220,90,40,9,27,45,0,ARRAY['armamento'],'kharzul','ligera',0,'Enjambre',NULL,NULL),
 ('acechador','ship',2,510,240,108,15,47,92,6,ARRAY['armamento','impulsos'],'kharzul','caza_pesado',0,'Acechador',NULL,NULL),
 ('escupidor','ship',3,680,330,198,20,95,82,5,ARRAY['armamento','energia'],'kharzul','bombardero',0,'Escupidor',NULL,NULL),
 ('leviatan','ship',2,1000,450,200,38,98,234,10,ARRAY['armamento','blindaje'],'kharzul','pesada',0,'Leviatán',NULL,NULL),
 ('desgarrador','ship',4,1360,660,360,35,192,395,22,ARRAY['armamento','blindaje','impulsos'],'kharzul','destructor',0,'Desgarrador',NULL,NULL),
 ('colmena-de-guerra','ship',5,2210,1080,630,52,326,689,42,ARRAY['armamento','blindaje','escudos'],'kharzul','crucero',0,'Colmena de guerra',NULL,NULL),
 ('kraken','ship',7,3570,1800,990,77,516,1024,68,ARRAY['armamento','blindaje','escudos','energia'],'kharzul','crucero_batalla',0,'Kraken',NULL,NULL),
 ('behemot','ship',8,5950,3000,1620,112,899,1763,110,ARRAY['armamento','blindaje','escudos','hiperespacio'],'kharzul','acorazado',0,'Behemot',NULL,NULL),
 ('devastador-abisal','ship',10,11900,6000,3150,196,1915,3693,225,ARRAY['armamento','blindaje','escudos','hiperespacio','ingenieria'],'kharzul','dreadnought',0,'Devastador abisal',NULL,NULL),
 ('madre-del-abismo','ship',12,34000,18000,9000,420,2325,4569,675,ARRAY['armamento','blindaje','escudos','hiperespacio','ia'],'kharzul','insignia',0,'Madre del abismo',1,NULL),
 ('espina-acida','defense',1,200,80,0,11,41,68,0,ARRAY['armamento'],'kharzul','defensa_ataque',0,'Espina ácida',NULL,NULL),
 ('lanzador-de-esporas','defense',2,510,180,45,18,70,145,5,ARRAY['armamento','blindaje'],'kharzul','defensa_pesada',0,'Lanzador de esporas',NULL,NULL),
 ('glandula-corrosiva','defense',3,680,360,135,22,57,125,30,ARRAY['armamento','energia'],'kharzul','defensa_ionica',0,'Glándula corrosiva',NULL,NULL),
 ('mortero-de-magma','defense',5,1700,900,270,35,276,536,15,ARRAY['armamento','blindaje','energia'],'kharzul','defensa_artilleria',0,'Mortero de magma',NULL,NULL),
 ('fauce-de-lava','defense',8,4250,2400,1350,84,719,1132,55,ARRAY['armamento','escudos','hiperespacio'],'kharzul','defensa_plasma',0,'Fauce de lava',NULL,NULL),
 ('ciudadela-viviente','defense',11,12750,7200,3600,210,2110,4408,238,ARRAY['armamento','blindaje','escudos','ia'],'kharzul','defensa_fortaleza',0,'Ciudadela viviente',NULL,NULL),
 ('membrana-viva','defense',1,450,300,60,20,0,176,90,ARRAY['escudos'],'kharzul','defensa_escudo',0,'Membrana viva',NULL,NULL),
 ('gran-caparazon','defense',6,3400,2400,900,63,0,1914,450,ARRAY['escudos','energia'],'kharzul','defensa_escudo_mayor',0,'Gran caparazón',NULL,1),
 ('nucleo-semilla','ship',1,850,550,250,20,0,100,25,ARRAY['propulsion'],'nexari','colonizadora',0,'Núcleo semilla',NULL,NULL),
 ('dron-espia','ship',1,140,180,40,8,0,12,4,ARRAY['espionaje'],'nexari','espionaje',0,'Dron espía',NULL,NULL),
 ('transportador-modular','ship',1,420,220,120,15,5,85,15,ARRAY['propulsion'],'nexari','carga',1000,'Transportador modular',NULL,NULL),
 ('desensamblador','ship',2,950,650,250,28,2,150,20,ARRAY['propulsion','ingenieria'],'nexari','reciclaje',2000,'Desensamblador',NULL,NULL),
 ('interceptor','ship',1,330,200,90,14,37,37,12,ARRAY['armamento'],'nexari','ligera',0,'Interceptor',NULL,NULL),
 ('vector','ship',2,600,400,168,21,75,96,28,ARRAY['armamento','impulsos'],'nexari','caza_pesado',0,'Vector',NULL,NULL),
 ('fragmentador','ship',3,800,550,308,27,151,85,22,ARRAY['armamento','energia'],'nexari','bombardero',0,'Fragmentador',NULL,NULL),
 ('centinela','ship',2,900,650,260,34,102,146,60,ARRAY['armamento','blindaje'],'nexari','pesada',0,'Centinela',NULL,NULL),
 ('disruptor','ship',4,1600,1100,560,48,207,279,99,ARRAY['armamento','blindaje','impulsos'],'nexari','destructor',0,'Disruptor',NULL,NULL),
 ('ejecutor','ship',5,2600,1800,980,71,352,487,187,ARRAY['armamento','blindaje','escudos'],'nexari','crucero',0,'Ejecutor',NULL,NULL),
 ('paradigma','ship',7,4200,3000,1540,104,640,834,297,ARRAY['armamento','blindaje','escudos','energia'],'nexari','crucero_batalla',0,'Paradigma',NULL,NULL),
 ('arconte','ship',8,7000,5000,2520,152,1116,1436,484,ARRAY['armamento','blindaje','escudos','hiperespacio'],'nexari','acorazado',0,'Arconte',NULL,NULL),
 ('monada','ship',10,14000,10000,4900,266,2377,3008,990,ARRAY['armamento','blindaje','escudos','hiperespacio','ingenieria'],'nexari','dreadnought',0,'Mónada',NULL,NULL),
 ('singularidad','ship',12,40000,30000,14000,570,5689,7336,2970,ARRAY['armamento','blindaje','escudos','hiperespacio','ia'],'nexari','insignia',0,'Singularidad',1,NULL),
 ('torre-punteria','defense',1,260,140,30,15,42,56,5,ARRAY['armamento'],'nexari','defensa_ataque',0,'Torre de puntería',NULL,NULL),
 ('canon-lineal','defense',2,600,300,70,24,111,151,22,ARRAY['armamento','blindaje'],'nexari','defensa_pesada',0,'Cañón lineal',NULL,NULL),
 ('proyector-de-pulso','defense',3,800,600,210,30,91,131,132,ARRAY['armamento','energia'],'nexari','defensa_ionica',0,'Proyector de pulso',NULL,NULL),
 ('bateria-de-precision','defense',5,2000,1500,420,48,298,379,66,ARRAY['armamento','blindaje','energia'],'nexari','defensa_artilleria',0,'Batería de precisión',NULL,NULL),
 ('rayo-de-particulas','defense',8,5000,4000,2100,114,893,922,242,ARRAY['armamento','escudos','hiperespacio'],'nexari','defensa_plasma',0,'Rayo de partículas',NULL,NULL),
 ('bastion-matriz','defense',11,15000,12000,5600,285,2620,3590,1045,ARRAY['armamento','blindaje','escudos','ia'],'nexari','defensa_fortaleza',0,'Bastión matriz',NULL,NULL),
 ('campo-contencion','defense',1,480,480,120,24,0,97,160,ARRAY['escudos'],'nexari','defensa_escudo',0,'Campo de contención',NULL,NULL),
 ('matriz-total','defense',6,4000,4000,1400,86,0,1352,1980,ARRAY['escudos','energia'],'nexari','defensa_escudo_mayor',0,'Matriz total',NULL,1)
ON CONFLICT(unit_id) DO UPDATE SET category=EXCLUDED.category,yard=EXCLUDED.yard,metal=EXCLUDED.metal,crystal=EXCLUDED.crystal,hydrogen=EXCLUDED.hydrogen,seconds=EXCLUDED.seconds,
 attack=EXCLUDED.attack,hull=EXCLUDED.hull,shield=EXCLUDED.shield,prerequisites=EXCLUDED.prerequisites,race_id=EXCLUDED.race_id,role=EXCLUDED.role,cargo=EXCLUDED.cargo,name=EXCLUDED.name,
 max_per_empire=EXCLUDED.max_per_empire,max_per_planet=EXCLUDED.max_per_planet;
ALTER TABLE nova.unit_catalog ADD CONSTRAINT unit_role_valid CHECK(role IN ('colonizadora','espionaje','carga','reciclaje','ligera','caza_pesado','bombardero','pesada','destructor','crucero','crucero_batalla','acorazado','dreadnought','insignia','defensa_ataque','defensa_pesada','defensa_ionica','defensa_artilleria','defensa_plasma','defensa_fortaleza','defensa_escudo','defensa_escudo_mayor'));

-- Unidades de una raza que cumplen alguno de los roles dados.
CREATE FUNCTION nova.race_units(p_empire uuid,p_roles text[]) RETURNS text[]
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT COALESCE(array_agg(c.unit_id ORDER BY c.unit_id),ARRAY[]::text[]) FROM nova.empires e JOIN nova.unit_catalog c ON c.race_id=e.race_id AND c.role=ANY(p_roles) WHERE e.id=p_empire
$$;
REVOKE EXECUTE ON FUNCTION nova.race_units(uuid,text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.race_units(uuid,text[]) TO nova_onboarding,nova_event_scan,nova_battle_worker,nova_npc_worker;

CREATE OR REPLACE FUNCTION nova.queue_attack_mode(p_empire uuid, p_request uuid, p_origin bigint, p_target bigint, p_fleet jsonb, p_conquest boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; dst record; bal record; item record; target uuid; n bigint:=0; q bigint; dist integer; sec integer; fuel_cost bigint; arrival timestamptz; back_at timestamptz; data jsonb; out_data jsonb;
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_conquest IS NULL OR p_request IS NULL OR p_origin IS NULL OR p_target IS NULL OR p_origin=p_target OR p_fleet IS NULL OR jsonb_typeof(p_fleet)<>'object' OR p_fleet='{}'::jsonb THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 FOR item IN SELECT key,value FROM jsonb_each(p_fleet) LOOP
   IF item.key <> ALL(nova.race_units(p_empire,ARRAY['ligera','caza_pesado','pesada','bombardero','destructor','crucero','crucero_batalla','acorazado','dreadnought','insignia','carga'])) OR jsonb_typeof(item.value)<>'number' OR item.value::text !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
   n:=n+item.value::text::bigint;
 END LOOP;
 IF n>1000 OR NOT (p_fleet ?| nova.race_units(p_empire,ARRAY['ligera','caza_pesado','pesada','bombardero','destructor','crucero','crucero_batalla','acorazado','dreadnought','insignia'])) THEN RAISE EXCEPTION 'Invalid fleet'; END IF;
 IF p_conquest AND NOT (p_fleet ?| nova.race_units(p_empire,ARRAY['pesada','bombardero','destructor','crucero','crucero_batalla','acorazado','dreadnought','insignia'])) THEN RAISE EXCEPTION 'Conquest requires frigate'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'targetId',p_target::text,'fleet',p_fleet);
 IF p_conquest THEN data:=data||jsonb_build_object('conquest',true); END IF;
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'attack' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 target:=nova.attack_target(p_empire,p_target);
 SELECT * INTO STRICT dst FROM nova.planets WHERE id=p_target AND owner_id=target AND universe_id=u;
 IF p_conquest AND dst.homeworld THEN RAISE EXCEPTION 'Homeworld protected'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='armamento' AND level=1) OR (src.galaxy<>dst.galaxy AND NOT EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='propulsion' AND level=1)) THEN RAISE EXCEPTION 'Attack prerequisites'; END IF;
 IF (SELECT count(*) FROM nova.attacks WHERE empire_id=p_empire AND phase<>'done')>=5 THEN RAISE EXCEPTION 'Fleet limit'; END IF;
 FOR item IN SELECT key,value::bigint AS q FROM jsonb_each_text(p_fleet) ORDER BY key LOOP
   UPDATE nova.inventory SET quantity=quantity-item.q WHERE planet_id=p_origin AND unit_id=item.key AND quantity>=item.q;
   IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 END LOOP;
 dist:=abs(src.galaxy-dst.galaxy)*60+abs(src.system_no-dst.system_no)+abs(src.orbit-dst.orbit)*2;
 sec:=greatest(8,ceil((15+dist)/(1+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='impulsos' AND level=1) THEN .35 ELSE 0 END+CASE WHEN EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id='hiperespacio' AND level=1) THEN .65 ELSE 0 END)*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .9 ELSE 1 END));
 fuel_cost:=greatest(5,ceil((8+dist/5.0)*n));
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.hydrogen<fuel_cost THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 arrival:=clock_timestamp()+make_interval(secs=>sec); back_at:=arrival+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',fuel_cost,'arriveAt',arrival,'returnAt',back_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen-fuel_cost,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'attack',data,out_data);
 INSERT INTO nova.attacks(empire_id,universe_id,mission_id,defender_id,origin_id,target_id,arrive_at,return_at,fleet,fuel,conquest) VALUES(p_empire,u,p_request,target,p_origin,p_target,arrival,back_at,p_fleet,fuel_cost,p_conquest);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'attack_arrival',jsonb_build_object('missionId',p_request),arrival),(u,p_empire,p_request,'attack_return',jsonb_build_object('missionId',p_request),back_at);
 RETURN out_data;
END $function$;

CREATE OR REPLACE FUNCTION nova.finish_attack(p_empire uuid, p_mission uuid, p_result jsonb)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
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
   cap:=coalesce((survivors->>nova.race_unit(p_empire,'carga'))::bigint,0)*(SELECT c.cargo FROM nova.unit_catalog c WHERE c.unit_id=nova.race_unit(p_empire,'carga'));
   IF m.conquest THEN
     IF defenders<>'{}'::jsonb OR (p_result->>'outcome') IS DISTINCT FROM 'attacker' OR NOT (survivors ?| nova.race_units(p_empire,ARRAY['pesada','bombardero','destructor','crucero','crucero_batalla','acorazado','dreadnought','insignia'])) THEN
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
END $function$;

CREATE OR REPLACE FUNCTION nova.queue_manufacture(p_empire uuid, p_request uuid, p_planet bigint, p_unit text, p_quantity integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog'
AS $function$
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
 SELECT * INTO t FROM nova.unit_catalog WHERE unit_id=p_unit AND race_id=(SELECT e.race_id FROM nova.empires e WHERE e.id=p_empire);
 IF NOT FOUND THEN RAISE EXCEPTION 'Invalid manufacture'; END IF;
 -- Límites de unidades únicas (Alpha 1.1.0): nave insignia por imperio y escudo mayor por planeta.
 IF t.max_per_planet IS NOT NULL AND COALESCE((SELECT quantity FROM nova.inventory WHERE planet_id=p_planet AND unit_id=p_unit),0)
    +COALESCE((SELECT sum((ev.payload->>'quantity')::integer) FROM nova.events ev WHERE ev.empire_id=p_empire AND ev.kind='manufacture' AND ev.completed_at IS NULL AND ev.payload->>'unitId'=p_unit AND ev.payload->>'planetId'=p_planet::text),0)
    +p_quantity>t.max_per_planet THEN RAISE EXCEPTION 'Unit limit'; END IF;
 IF t.max_per_empire IS NOT NULL AND COALESCE((SELECT sum(i.quantity) FROM nova.inventory i JOIN nova.planets pl ON pl.id=i.planet_id WHERE pl.owner_id=p_empire AND i.unit_id=p_unit),0)
    +COALESCE((SELECT sum((ev.payload->>'quantity')::integer) FROM nova.events ev WHERE ev.empire_id=p_empire AND ev.kind='manufacture' AND ev.completed_at IS NULL AND ev.payload->>'unitId'=p_unit),0)
    +COALESCE((SELECT sum((a.fleet->>p_unit)::integer) FROM nova.attacks a WHERE a.empire_id=p_empire AND a.phase<>'done' AND a.fleet ? p_unit),0)
    +p_quantity>t.max_per_empire THEN RAISE EXCEPTION 'Unit limit'; END IF;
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
END $function$;



-- ===== backend/research-levels.sql =====
-- Alpha 1.3 · Investigación por niveles (estilo OGame) e identidad económica por raza.
-- Instalar después de races-tiers.sql. Idempotente respecto a su propio contenido.
--
-- 1. Cada tecnología sube de nivel: coste ×factor y tiempo ×time_factor por nivel, laboratorio
--    requerido creciente y efecto creciente. El nivel 1 rinde exactamente como antes.
-- 2. Las comprobaciones «tener la tecnología» pasan a «nivel ≥ 1» en todas las funciones.
-- 3. nova.race_economy: modificadores de producción y energía por raza y recurso.


ALTER TABLE nova.tech_catalog ADD COLUMN IF NOT EXISTS max_level integer NOT NULL DEFAULT 10;
ALTER TABLE nova.tech_catalog ADD COLUMN IF NOT EXISTS factor numeric NOT NULL DEFAULT 2;
ALTER TABLE nova.tech_catalog ADD COLUMN IF NOT EXISTS time_factor numeric NOT NULL DEFAULT 1.5;
ALTER TABLE nova.tech_catalog ADD COLUMN IF NOT EXISTS effect text NOT NULL DEFAULT '';
ALTER TABLE nova.tech_catalog DROP CONSTRAINT IF EXISTS tech_levels_valid;
ALTER TABLE nova.tech_catalog ADD CONSTRAINT tech_levels_valid CHECK (max_level BETWEEN 1 AND 30 AND factor>=1 AND time_factor>=1);
UPDATE nova.tech_catalog t SET max_level=v.max_level,effect=v.effect FROM (VALUES
 ('propulsion',10,'Permite viajar entre planetas. Cada nivel adicional: +5 % de velocidad de las flotas.'),
 ('energia',12,'Nivel 1: +25 % de energía de las centrales. Cada nivel adicional: +5 %.'),
 ('ingenieria',10,'Nivel 1: construcción un 15 % más rápida. Cada nivel adicional: un 5 % más rápida (mínimo, la mitad del tiempo).'),
 ('impulsos',10,'Nivel 1: +35 % de velocidad de las flotas. Cada nivel adicional: +10 %.'),
 ('hiperespacio',8,'Nivel 1: +65 % de velocidad de las flotas. Cada nivel adicional: +15 %.'),
 ('espionaje',1,'Permite enviar sondas de espionaje.'),
 ('armamento',15,'+10 % de ataque de naves y defensas por nivel.'),
 ('escudos',15,'Nivel 1: +20 % de escudos. Cada nivel adicional: +10 %.'),
 ('blindaje',15,'+10 % de casco de naves y defensas por nivel.'),
 ('ia',10,'Nivel 1: +15 % de producción. Cada nivel adicional: +3 %.'),
 ('terraformacion',8,'Nivel 1: almacén de 150 000. Cada nivel adicional: +25 000.')
) v(tech_id,max_level,effect) WHERE t.tech_id=v.tech_id;

CREATE OR REPLACE FUNCTION nova.tech_level(p_empire uuid,p_tech text) RETURNS integer
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT COALESCE((SELECT r.level FROM nova.research r WHERE r.empire_id=p_empire AND r.tech_id=p_tech),0)
$$;
GRANT EXECUTE ON FUNCTION nova.tech_level(uuid,text) TO nova_onboarding;

-- El nivel de una tecnología ya investigada sube con UPDATE (antes solo se insertaba el nivel 1).
GRANT UPDATE(level) ON nova.research TO nova_onboarding;
ALTER POLICY tech_insert ON nova.research WITH CHECK(level>=1 AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id) AND EXISTS(SELECT 1 FROM nova.tech_catalog t WHERE t.tech_id=research.tech_id AND research.level<=t.max_level));
DROP POLICY IF EXISTS tech_update ON nova.research;
CREATE POLICY tech_update ON nova.research FOR UPDATE TO nova_onboarding USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id))
 WITH CHECK(level>=1 AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id) AND EXISTS(SELECT 1 FROM nova.tech_catalog t WHERE t.tech_id=research.tech_id AND research.level<=t.max_level));

-- Identidad económica: misma función, distinto rendimiento según la raza.
CREATE TABLE IF NOT EXISTS nova.race_economy(
 race_id text PRIMARY KEY,
 metal numeric NOT NULL, crystal numeric NOT NULL, hydrogen numeric NOT NULL,
 energy numeric NOT NULL, demand numeric NOT NULL,
 CHECK (metal>0 AND crystal>0 AND hydrogen>0 AND energy>0 AND demand>0));
INSERT INTO nova.race_economy VALUES
 ('aster',   1.10,1.10,1.10,1.00,1.00),  -- equilibrados: +10 % en todo
 ('veyrathi',0.95,1.25,1.05,1.10,1.10),  -- jardines de cristal y resonadores eficientes
 ('kharzul', 1.20,0.90,1.15,1.00,0.95),  -- excavadoras vivas y sacos de gas
 ('nexari',  1.15,1.15,1.15,1.10,1.25)   -- autómatas productivos con red hambrienta de energía
ON CONFLICT(race_id) DO UPDATE SET metal=EXCLUDED.metal,crystal=EXCLUDED.crystal,hydrogen=EXCLUDED.hydrogen,energy=EXCLUDED.energy,demand=EXCLUDED.demand;
ALTER TABLE nova.race_economy ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.race_economy FROM PUBLIC;
GRANT SELECT ON nova.race_economy TO nova_onboarding;
DROP POLICY IF EXISTS race_economy_read ON nova.race_economy;
CREATE POLICY race_economy_read ON nova.race_economy FOR SELECT TO nova_onboarding USING(true);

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
 ), tech AS (
   SELECT l.*,nova.tech_level(l.owner_id,'energia') AS te,nova.tech_level(l.owner_id,'ia') AS ti,nova.tech_level(l.owner_id,'terraformacion') AS tt,
    COALESCE(r.metal,1) AS rm_k,COALESCE(r.crystal,1) AS rc_k,COALESCE(r.hydrogen,1) AS rh_k,COALESCE(r.energy,1) AS re_k,COALESCE(r.demand,1) AS rd_k
   FROM levels l LEFT JOIN nova.race_economy r ON r.race_id=l.race_id
 ), power AS (
   SELECT *,100*solar*re_k*CASE WHEN te>0 THEN 1.20+.05*te ELSE 1 END AS generated,
     20*(m+c+h)*rd_k AS demand,
     CASE WHEN ti>0 THEN 1.12+.03*ti ELSE 1 END AS bonus,
     CASE WHEN tt>0 THEN 125000+25000*tt ELSE 100000 END::numeric AS cap,
     greatest(0,extract(epoch FROM (p_as_of-calculated_at)))/3600 AS hours
   FROM tech
 ), factors AS (
   SELECT *,CASE WHEN demand=0 THEN 1::numeric ELSE least(1,generated/demand) END AS eff FROM power
 ), rates AS (
   SELECT *,120*m*rm_k*bonus*eff AS rm,80*c*rc_k*bonus*eff AS rc,40*h*rh_k*bonus*eff AS rh FROM factors
 )
 SELECT round(least(greatest(cap,metal),metal+rm*hours),6),
        round(least(greatest(cap,crystal),crystal+rc*hours),6),
        round(least(greatest(cap,hydrogen),hydrogen+rh*hours),6),
        round(rm,6),round(rc,6),round(rh,6),generated,demand,round(eff,6),
        cap,greatest(calculated_at,p_as_of)
 FROM rates
$$;

CREATE OR REPLACE FUNCTION nova.research_cost(p_tech text,p_level integer)
RETURNS TABLE(metal bigint,crystal bigint,hydrogen bigint,seconds numeric,lab integer)
LANGUAGE sql STABLE STRICT SET search_path=pg_catalog AS $$
 SELECT ceil(t.metal*power(t.factor,p_level-1))::bigint,ceil(t.crystal*power(t.factor,p_level-1))::bigint,ceil(t.hydrogen*power(t.factor,p_level-1))::bigint,
        t.seconds*power(t.time_factor,p_level-1),t.lab+(p_level-1)/2
 FROM nova.tech_catalog t WHERE t.tech_id=p_tech AND p_level BETWEEN 1 AND t.max_level
$$;
GRANT EXECUTE ON FUNCTION nova.research_cost(text,integer) TO nova_onboarding;

CREATE OR REPLACE FUNCTION nova.queue_research(p_empire uuid,p_request uuid,p_planet bigint,p_tech text) RETURNS jsonb
LANGUAGE plpgsql SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; t record; k record; bal record; prev record; data jsonb; out_data jsonb; sec integer; end_at timestamptz; lvl integer;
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
 lvl:=nova.tech_level(p_empire,p_tech)+1;
 IF lvl>t.max_level THEN RAISE EXCEPTION 'Research completed'; END IF;
 IF EXISTS(SELECT 1 FROM nova.events WHERE empire_id=p_empire AND completed_at IS NULL AND (kind='research' OR (kind='build' AND payload->>'planetId'=p_planet::text))) THEN RAISE EXCEPTION 'Research busy'; END IF;
 SELECT * INTO STRICT k FROM nova.research_cost(p_tech,lvl);
 IF COALESCE((SELECT level FROM nova.buildings WHERE planet_id=p_planet AND building_id='laboratorio'),0)<k.lab OR EXISTS(SELECT 1 FROM unnest(t.prerequisites) x(id) WHERE nova.tech_level(p_empire,x.id)<1) THEN RAISE EXCEPTION 'Research prerequisites'; END IF;
 PERFORM 1 FROM nova.economy WHERE planet_id=p_planet FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_planet,now_at);
 IF bal.metal<k.metal OR bal.crystal<k.crystal OR bal.hydrogen<k.hydrogen THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 sec:=ceil(k.seconds*CASE race WHEN 'veyrathi' THEN .85 WHEN 'kharzul' THEN 1.15 WHEN 'nexari' THEN .95 ELSE 1 END);
 end_at:=now_at+make_interval(secs=>sec);
 out_data:=data||jsonb_build_object('requestId',p_request,'targetLevel',lvl,'cost',jsonb_build_object('metal',k.metal::text,'cristal',k.crystal::text,'hidrogeno',k.hydrogen::text),'dueAt',end_at,'durationSeconds',sec);
 UPDATE nova.economy SET metal=bal.metal-k.metal,crystal=bal.crystal-k.crystal,hydrogen=bal.hydrogen-k.hydrogen,calculated_at=bal.calculated_at WHERE planet_id=p_planet;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'research',data,out_data);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'research',out_data,end_at);
 RETURN out_data;
END $$;

-- Reescritura de la versión instalada de cada función que consulta la investigación.
DO $migrate$
DECLARE f record; def text; orig text; n integer:=0;
BEGIN
 FOR f IN SELECT p.oid,p.proname FROM pg_proc p JOIN pg_namespace s ON s.oid=p.pronamespace
          WHERE s.nspname='nova' AND p.prokind='f' AND p.proname NOT IN ('project_economy','queue_research','tech_level','research_cost')
            AND pg_get_functiondef(p.oid) ~ 'nova\.research' LOOP
   def:=pg_get_functiondef(f.oid); orig:=def;
   -- Finalización de un evento de investigación: sube exactamente un nivel.
   def:=replace(def,$a$IF EXISTS(SELECT 1 FROM nova.research WHERE empire_id=p_empire AND tech_id=ev.payload->>'techId') THEN RAISE EXCEPTION 'Duplicate research event'; END IF;$a$,
                    $b$IF COALESCE((ev.payload->>'targetLevel')::integer,1)<>nova.tech_level(p_empire,ev.payload->>'techId')+1 THEN RAISE EXCEPTION 'Duplicate research event'; END IF;$b$);
   def:=replace(def,$a$INSERT INTO nova.research(empire_id,tech_id,level) VALUES(p_empire,ev.payload->>'techId',1);$a$,
                    $b$INSERT INTO nova.research(empire_id,tech_id,level) VALUES(p_empire,ev.payload->>'techId',COALESCE((ev.payload->>'targetLevel')::integer,1)) ON CONFLICT(empire_id,tech_id) DO UPDATE SET level=EXCLUDED.level;$b$);
   -- Tecnologías del combate: niveles en lugar de una lista.
   def:=regexp_replace(def,$a$coalesce\(jsonb_agg\(tech_id\),'\[\]'::jsonb\) INTO (\w+) FROM nova\.research WHERE empire_id=([\w.]+) AND level=1$a$,
                    $b$coalesce(jsonb_object_agg(tech_id,level),'{}'::jsonb) INTO \1 FROM nova.research WHERE empire_id=\2 AND level>=1$b$,'g');
   -- Velocidad de las flotas: propulsión, impulsos e hiperespacio escalan con el nivel.
   def:=regexp_replace(def,$a$CASE WHEN EXISTS\(SELECT 1 FROM nova\.research WHERE empire_id=([\w.]+) AND tech_id='impulsos' AND level=1\) THEN \.35 ELSE 0 END$a$,
                    $b$CASE WHEN nova.tech_level(\1,'impulsos')>0 THEN .25+.10*nova.tech_level(\1,'impulsos') ELSE 0 END+.05*greatest(0,nova.tech_level(\1,'propulsion')-1)$b$,'g');
   def:=regexp_replace(def,$a$CASE WHEN EXISTS\(SELECT 1 FROM nova\.research WHERE empire_id=([\w.]+) AND tech_id='hiperespacio' AND level=1\) THEN \.65 ELSE 0 END$a$,
                    $b$CASE WHEN nova.tech_level(\1,'hiperespacio')>0 THEN .50+.15*nova.tech_level(\1,'hiperespacio') ELSE 0 END$b$,'g');
   -- Ingeniería: cada nivel acelera la construcción (mínimo, la mitad del tiempo).
   def:=regexp_replace(def,$a$CASE WHEN EXISTS\(SELECT 1 FROM nova\.research WHERE empire_id=([\w.]+) AND tech_id='ingenieria' AND level=1\) THEN \.85 ELSE 1 END$a$,
                    $b$CASE WHEN nova.tech_level(\1,'ingenieria')>0 THEN greatest(.5,.85*power(.95,nova.tech_level(\1,'ingenieria')-1)) ELSE 1 END$b$,'g');
   -- Resto: «tener la tecnología» = nivel ≥ 1.
   def:=regexp_replace(def,$a$(nova\.research[^;]*?\m(?:\w+\.)?)level=1\M$a$,'\1level>=1','g');
   def:=regexp_replace(def,$a$(nova\.research[^;]*?\m(?:\w+\.)?)level=1\M$a$,'\1level>=1','g');
   IF def<>orig THEN EXECUTE def; n:=n+1; END IF;
   IF def ~ 'nova\.research[^;]*\mlevel=1\M' THEN RAISE EXCEPTION 'research-levels: % still checks level=1',f.proname; END IF;
 END LOOP;
 RAISE NOTICE 'research-levels: % functions rewritten',n;
END $migrate$;


-- ===== backend/expeditions.sql =====
-- Alpha 1.5 · Expediciones al espacio profundo (posición 16 de un sistema, como en OGame).
-- Instalar después de research-levels.sql.
--
-- Una flota viaja al vacío, explora 1-3 turnos y vuelve con lo que encuentre. El resultado se decide
-- al terminar la exploración (no al enviarla), así que no puede preverse eligiendo el identificador
-- de la orden. Resultados: nada, recursos, reliquia, naves abandonadas, retraso, regreso anticipado,
-- piratas, flota alienígena o agujero negro (este último solo en exploraciones de 2 o 3 turnos).


CREATE TABLE nova.expeditions (
 empire_id uuid NOT NULL, universe_id bigint NOT NULL, mission_id uuid NOT NULL,
 origin_id bigint NOT NULL, galaxy integer NOT NULL, system_no integer NOT NULL,
 explore integer NOT NULL CHECK(explore BETWEEN 1 AND 3),
 fleet jsonb NOT NULL, sent jsonb NOT NULL,
 metal bigint NOT NULL DEFAULT 0 CHECK(metal>=0), crystal bigint NOT NULL DEFAULT 0 CHECK(crystal>=0), hydrogen bigint NOT NULL DEFAULT 0 CHECK(hydrogen>=0),
 fuel bigint NOT NULL CHECK(fuel>=0), travel_seconds integer NOT NULL CHECK(travel_seconds>0),
 arrive_at timestamptz NOT NULL, explore_until timestamptz NOT NULL, return_at timestamptz,
 outcome text CHECK(outcome IN ('nothing','resources','relic','ships','delay','early','pirates','aliens','blackhole')),
 phase text NOT NULL DEFAULT 'outbound' CHECK(phase IN ('outbound','returning','done','lost')),
 PRIMARY KEY(empire_id,mission_id),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(empire_id,mission_id) REFERENCES nova.commands(empire_id,request_id),
 FOREIGN KEY(universe_id,origin_id) REFERENCES nova.planets(universe_id,id),
 CHECK(explore_until>arrive_at)
);
ALTER TABLE nova.expeditions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.expeditions FROM PUBLIC;
GRANT SELECT,INSERT ON nova.expeditions TO nova_onboarding;
GRANT UPDATE(fleet,metal,crystal,hydrogen,return_at,outcome,phase) ON nova.expeditions TO nova_onboarding;
CREATE POLICY expedition_owner ON nova.expeditions FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=expeditions.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=expeditions.universe_id));
CREATE INDEX active_expeditions ON nova.expeditions(empire_id,explore_until) WHERE phase IN ('outbound','returning');

ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload','colonize','spy','attack','unload_loot','recycle','unload_recycle','expedition') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));
ALTER POLICY construction_events ON nova.events WITH CHECK(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return','attack_arrival','recycle_arrival','recycle_return','expedition_event','expedition_return') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=events.universe_id));
ALTER POLICY worker_due_scan ON nova.events USING(kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return','recycle_arrival','recycle_return','expedition_event','expedition_return') AND completed_at IS NULL AND due_at<=statement_timestamp());

-- Sub-tiradas deterministas a partir de una tirada base (sin tocar el generador global).
CREATE FUNCTION nova.exp_rand(p_seed float8,p_i integer) RETURNS float8
LANGUAGE sql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
 SELECT ('x'||substr(md5(p_seed::text||':'||p_i::text),1,8))::bit(32)::bigint/4294967296.0
$$;

-- Valor (metal+cristal), carga y potencia de una flota {unidad: cantidad}.
CREATE FUNCTION nova.fleet_stats(p_fleet jsonb) RETURNS TABLE(value bigint,cargo bigint,ships bigint)
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT COALESCE(sum(f.value::bigint*(u.metal+u.crystal)),0)::bigint,COALESCE(sum(f.value::bigint*u.cargo),0)::bigint,COALESCE(sum(f.value::bigint),0)::bigint
 FROM jsonb_each_text(COALESCE(p_fleet,'{}'::jsonb)) f JOIN nova.unit_catalog u ON u.unit_id=f.key
$$;

-- Flota de una raza con un valor objetivo repartido entre papeles: [[papel,cuota],...].
CREATE FUNCTION nova.compose_fleet(p_race text,p_value bigint,p_shares jsonb) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE s record; u record; out_f jsonb:='{}'::jsonb; n bigint; first boolean:=true;
BEGIN
 FOR s IN SELECT x->>0 AS role,(x->>1)::numeric AS share FROM jsonb_array_elements(p_shares) x LOOP
   SELECT unit_id,metal+crystal AS v INTO u FROM nova.unit_catalog WHERE race_id=p_race AND role=s.role;
   IF NOT FOUND THEN CONTINUE; END IF;
   n:=floor(p_value*s.share/greatest(u.v,1));
   IF first THEN n:=greatest(n,1); END IF;
   IF n>0 THEN out_f:=out_f||jsonb_build_object(u.unit_id,least(n,5000)); END IF;
   first:=false;
 END LOOP;
 RETURN out_f;
END $$;

-- Combate simplificado de expedición (hasta 6 rondas, pérdidas proporcionales a la potencia).
-- Devuelve el formato de informe de batalla que entiende la repetición del portal.
CREATE FUNCTION nova.expedition_battle(p_own jsonb,p_enemy jsonb,p_seed float8) RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path=pg_catalog AS $$
DECLARE own jsonb:=p_own; foe jsonb:=p_enemy; rounds jsonb:='[]'::jsonb; r integer; po numeric; pe numeric; d_o numeric; d_e numeric;
 fo numeric; fe numeric; nown jsonb; nfoe jsonb; k record; i integer:=0; total_o bigint; total_e bigint; outcome text;
BEGIN
 FOR r IN 1..6 LOOP
   SELECT COALESCE(sum(f.value::numeric*u.attack),0),COALESCE(sum(f.value::numeric*(u.hull+u.shield)),0) INTO po,d_o FROM jsonb_each_text(own) f JOIN nova.unit_catalog u ON u.unit_id=f.key;
   SELECT COALESCE(sum(f.value::numeric*u.attack),0),COALESCE(sum(f.value::numeric*(u.hull+u.shield)),0) INTO pe,d_e FROM jsonb_each_text(foe) f JOIN nova.unit_catalog u ON u.unit_id=f.key;
   IF d_o=0 OR d_e=0 THEN EXIT; END IF;
   fe:=least(1,po*.45/d_e); fo:=least(1,pe*.45/d_o);
   nown:='{}'::jsonb; nfoe:='{}'::jsonb;
   FOR k IN SELECT key,value::bigint AS q FROM jsonb_each_text(own) ORDER BY key LOOP
     i:=i+1; nown:=nown||jsonb_build_object(k.key,greatest(0,least(k.q,floor(k.q*(1-fo)+nova.exp_rand(p_seed,100+i))))::bigint);
   END LOOP;
   FOR k IN SELECT key,value::bigint AS q FROM jsonb_each_text(foe) ORDER BY key LOOP
     i:=i+1; nfoe:=nfoe||jsonb_build_object(k.key,greatest(0,least(k.q,floor(k.q*(1-fe)+nova.exp_rand(p_seed,100+i))))::bigint);
   END LOOP;
   own:=nown; foe:=nfoe;
   rounds:=rounds||jsonb_build_array(jsonb_build_object('round',r,'attackerRemaining',own,'defenderRemaining',foe,'attackerFireTicks',round(po),'defenderFireTicks',round(pe)));
   SELECT COALESCE(sum(value::bigint),0) INTO total_o FROM jsonb_each_text(own);
   SELECT COALESCE(sum(value::bigint),0) INTO total_e FROM jsonb_each_text(foe);
   EXIT WHEN total_o=0 OR total_e=0;
 END LOOP;
 SELECT COALESCE(sum(value::bigint),0) INTO total_o FROM jsonb_each_text(own);
 SELECT COALESCE(sum(value::bigint),0) INTO total_e FROM jsonb_each_text(foe);
 outcome:=CASE WHEN total_o=0 AND total_e=0 THEN 'mutual_destruction' WHEN total_e=0 THEN 'attacker' WHEN total_o=0 THEN 'defender' ELSE 'draw' END;
 RETURN jsonb_build_object('kind','battle','outcome',outcome,'rounds',rounds,
  'attacker',jsonb_build_object('survivors',(SELECT COALESCE(jsonb_object_agg(key,value) FILTER (WHERE value::bigint>0),'{}'::jsonb) FROM jsonb_each_text(own)),
                                'losses',(SELECT COALESCE(jsonb_object_agg(s.key,s.value::bigint-COALESCE((own->>s.key)::bigint,0)) FILTER (WHERE s.value::bigint>COALESCE((own->>s.key)::bigint,0)),'{}'::jsonb) FROM jsonb_each_text(p_own) s)),
  'defender',jsonb_build_object('survivors',(SELECT COALESCE(jsonb_object_agg(key,value) FILTER (WHERE value::bigint>0),'{}'::jsonb) FROM jsonb_each_text(foe)),
                                'losses',(SELECT COALESCE(jsonb_object_agg(s.key,s.value::bigint-COALESCE((foe->>s.key)::bigint,0)) FILTER (WHERE s.value::bigint>COALESCE((foe->>s.key)::bigint,0)),'{}'::jsonb) FROM jsonb_each_text(p_enemy) s)),
  'survivors',own);
END $$;

CREATE FUNCTION nova.expedition_slots(p_empire uuid) RETURNS integer
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$ SELECT 1+nova.tech_level(p_empire,'propulsion')/3 $$;

CREATE FUNCTION nova.queue_expedition(p_empire uuid,p_request uuid,p_origin bigint,p_galaxy integer,p_system integer,p_fleet jsonb,p_explore integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE u bigint; race text; now_at timestamptz; prev record; src record; bal record; item record; n bigint:=0; dist integer; sec integer; fuel_cost bigint;
 arrival timestamptz; until_at timestamptz; data jsonb; out_data jsonb; allowed text[];
BEGIN
 SELECT e.universe_id,e.race_id INTO u,race FROM nova.empires e WHERE e.id=p_empire AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT e.npc;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 IF p_request IS NULL OR p_origin IS NULL OR p_galaxy IS NULL OR p_system IS NULL OR p_explore IS NULL OR p_explore NOT BETWEEN 1 AND 3
    OR p_fleet IS NULL OR jsonb_typeof(p_fleet)<>'object' OR p_fleet='{}'::jsonb THEN RAISE EXCEPTION 'Invalid expedition'; END IF;
 allowed:=nova.race_units(p_empire,ARRAY['ligera','caza_pesado','pesada','bombardero','destructor','crucero','crucero_batalla','acorazado','dreadnought','insignia','carga','reciclaje','espionaje']);
 FOR item IN SELECT key,value FROM jsonb_each(p_fleet) LOOP
   IF item.key <> ALL(allowed) OR jsonb_typeof(item.value)<>'number' OR item.value::text !~ '^[1-9][0-9]{0,3}$' THEN RAISE EXCEPTION 'Invalid expedition'; END IF;
   n:=n+item.value::text::bigint;
 END LOOP;
 IF n>1000 THEN RAISE EXCEPTION 'Invalid expedition'; END IF;
 now_at:=nova.sync_construction(p_empire);
 data:=jsonb_build_object('planetId',p_origin::text,'galaxy',p_galaxy,'system',p_system,'fleet',p_fleet,'explore',p_explore);
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'expedition' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=u AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO src FROM nova.planets WHERE id=p_origin AND owner_id=p_empire AND universe_id=u;
 IF NOT FOUND THEN RAISE EXCEPTION 'Planet not found'; END IF;
 IF p_galaxy NOT BETWEEN 1 AND (SELECT max(galaxy) FROM nova.planets WHERE universe_id=u) OR p_system NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Invalid expedition'; END IF;
 IF nova.tech_level(p_empire,'propulsion')<1 THEN RAISE EXCEPTION 'Expedition prerequisites'; END IF;
 IF (SELECT count(*) FROM nova.expeditions WHERE empire_id=p_empire AND phase IN ('outbound','returning'))>=nova.expedition_slots(p_empire) THEN RAISE EXCEPTION 'Expedition limit'; END IF;
 FOR item IN SELECT key,value::bigint AS q FROM jsonb_each_text(p_fleet) ORDER BY key LOOP
   UPDATE nova.inventory SET quantity=quantity-item.q WHERE planet_id=p_origin AND unit_id=item.key AND quantity>=item.q;
   IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient ships'; END IF;
 END LOOP;
 -- El espacio profundo está «más allá» de la órbita 15: 30 unidades extra de distancia.
 dist:=abs(src.galaxy-p_galaxy)*60+abs(src.system_no-p_system)+30;
 sec:=greatest(8,ceil((15+dist)/(1+CASE WHEN nova.tech_level(p_empire,'impulsos')>0 THEN .25+.10*nova.tech_level(p_empire,'impulsos') ELSE 0 END+.05*greatest(0,nova.tech_level(p_empire,'propulsion')-1)+CASE WHEN nova.tech_level(p_empire,'hiperespacio')>0 THEN .50+.15*nova.tech_level(p_empire,'hiperespacio') ELSE 0 END)*CASE race WHEN 'aster' THEN .95 WHEN 'kharzul' THEN .9 ELSE 1 END));
 fuel_cost:=greatest(10,ceil((8+dist/5.0)*n+p_explore*n*2));
 PERFORM 1 FROM nova.economy WHERE planet_id=p_origin FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_origin,now_at);
 IF bal.hydrogen<fuel_cost THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 arrival:=now_at+make_interval(secs=>sec); until_at:=arrival+make_interval(secs=>45*p_explore);
 out_data:=data||jsonb_build_object('missionId',p_request,'fuel',fuel_cost,'durationSeconds',sec,'arriveAt',arrival,'exploreUntil',until_at);
 UPDATE nova.economy SET metal=bal.metal,crystal=bal.crystal,hydrogen=bal.hydrogen-fuel_cost,calculated_at=bal.calculated_at WHERE planet_id=p_origin;
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(u,p_empire,p_request,'expedition',data,out_data);
 INSERT INTO nova.expeditions(empire_id,universe_id,mission_id,origin_id,galaxy,system_no,explore,fleet,sent,fuel,travel_seconds,arrive_at,explore_until)
   VALUES(p_empire,u,p_request,p_origin,p_galaxy,p_system,p_explore,p_fleet,p_fleet,fuel_cost,sec,arrival,until_at);
 INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(u,p_empire,p_request,'expedition_event',jsonb_build_object('missionId',p_request),until_at);
 RETURN out_data;
END $$;

-- Tirada base: aleatoria al resolver. Solo las pruebas fijan nova.expedition_roll (la API nunca lo hace).
CREATE FUNCTION nova.expedition_outcome(p_race text,p_explore integer,p_roll float8) RETURNS text
LANGUAGE plpgsql IMMUTABLE STRICT SET search_path=pg_catalog AS $$
DECLARE w jsonb; e integer:=p_explore-1; acc numeric:=0; total numeric; k record;
BEGIN
 w:=jsonb_build_object('nothing',30-6*e,'resources',26+3*e,'ships',12+e,'relic',3+e,'delay',8,'early',6,'pirates',9,'aliens',5+e,'blackhole',CASE WHEN p_explore>1 THEN 1.5 ELSE 0 END);
 IF p_race='aster' THEN w:=w||jsonb_build_object('resources',(w->>'resources')::numeric+4,'nothing',(w->>'nothing')::numeric-4);
 ELSIF p_race='veyrathi' THEN w:=w||jsonb_build_object('relic',(w->>'relic')::numeric+2,'nothing',(w->>'nothing')::numeric-2);
 ELSIF p_race='kharzul' THEN w:=w||jsonb_build_object('ships',(w->>'ships')::numeric+3,'pirates',(w->>'pirates')::numeric-3);
 ELSIF p_race='nexari' THEN w:=w||jsonb_build_object('nothing',(w->>'nothing')::numeric-5,'early',(w->>'early')::numeric+2,'resources',(w->>'resources')::numeric+3);
 END IF;
 SELECT sum(value::numeric) INTO total FROM jsonb_each_text(w);
 FOR k IN SELECT key,value::numeric AS v FROM jsonb_each_text(w) ORDER BY array_position(ARRAY['nothing','resources','ships','relic','delay','early','pirates','aliens','blackhole'],key) LOOP
   acc:=acc+k.v/total;
   IF p_roll<acc THEN RETURN k.key; END IF;
 END LOOP;
 RETURN 'nothing';
END $$;

CREATE FUNCTION nova.resolve_expedition(p_empire uuid,p_event bigint,p_mission uuid,p_kind text,p_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE x record; race text; roll float8; v_outcome text; ef numeric; st record; v_fleet jsonb; found jsonb:='{}'::jsonb; battle jsonb; enemy jsonb; enemy_race text; enemy_name text;
 total bigint:=0; cap bigint; rm bigint:=0; rc bigint:=0; rh bigint:=0; mix numeric[]; back_sec integer; back_at timestamptz; payload jsonb; delivered record; item record; others text[];
BEGIN
 SELECT * INTO STRICT x FROM nova.expeditions WHERE empire_id=p_empire AND mission_id=p_mission FOR UPDATE;
 SELECT race_id INTO STRICT race FROM nova.empires WHERE id=p_empire;
 IF p_kind='expedition_event' THEN
   IF x.phase<>'outbound' THEN RAISE EXCEPTION 'Invalid expedition phase'; END IF;
   roll:=COALESCE(nullif(current_setting('nova.expedition_roll',true),'')::float8,random());
   v_outcome:=nova.expedition_outcome(race,x.explore,roll);
   ef:=1+.25*(x.explore-1); v_fleet:=x.fleet;
   SELECT * INTO STRICT st FROM nova.fleet_stats(v_fleet);
   mix:=CASE race WHEN 'veyrathi' THEN ARRAY[.40,.45,.15] WHEN 'kharzul' THEN ARRAY[.60,.20,.20] WHEN 'nexari' THEN ARRAY[.45,.35,.20] ELSE ARRAY[.50,.33,.17] END;
   others:=ARRAY(SELECT r FROM unnest(ARRAY['aster','veyrathi','kharzul','nexari']) r WHERE r<>race);
   back_sec:=x.travel_seconds;
   IF v_outcome IN ('resources','relic') THEN
     total:=round((st.value*(.35+.75*nova.exp_rand(roll,1))+2000*x.explore)*ef*CASE WHEN v_outcome='relic' THEN 3 ELSE 1 END);
   ELSIF v_outcome='ships' THEN
     found:=nova.compose_fleet(race,round(st.value*(.10+.25*nova.exp_rand(roll,2))*ef)::bigint,'[["ligera",0.5],["caza_pesado",0.25],["carga",0.15],["pesada",0.10]]'::jsonb);
     FOR item IN SELECT key,value::bigint AS q FROM jsonb_each_text(found) LOOP
       v_fleet:=v_fleet||jsonb_build_object(item.key,COALESCE((v_fleet->>item.key)::bigint,0)+item.q);
     END LOOP;
   ELSIF v_outcome='delay' THEN back_sec:=ceil(x.travel_seconds*(1.6+.8*nova.exp_rand(roll,3)));
   ELSIF v_outcome='early' THEN back_sec:=greatest(5,ceil(x.travel_seconds*.5));
   ELSIF v_outcome IN ('pirates','aliens') THEN
     enemy_race:=others[1+floor(nova.exp_rand(roll,4)*3)::integer];
     enemy:=CASE v_outcome WHEN 'pirates' THEN nova.compose_fleet(enemy_race,round(st.value*(.30+.40*nova.exp_rand(roll,5)))::bigint,'[["ligera",0.6],["caza_pesado",0.3],["pesada",0.1]]'::jsonb)
                         ELSE nova.compose_fleet(enemy_race,round(st.value*(.70+.60*nova.exp_rand(roll,5)))::bigint,'[["pesada",0.3],["destructor",0.4],["crucero",0.3]]'::jsonb) END;
     enemy_name:=CASE v_outcome WHEN 'pirates' THEN 'Corsarios renegados' ELSE 'Vigías del Vacío' END;
     battle:=nova.expedition_battle(v_fleet,enemy,roll);
     v_fleet:=battle->'survivors'; battle:=battle-'survivors';
     IF v_outcome='pirates' AND battle->>'outcome'='attacker' THEN total:=round(st.value*(.10+.15*nova.exp_rand(roll,6))); END IF;
   END IF;
   IF total>0 THEN
     SELECT cargo INTO cap FROM nova.fleet_stats(v_fleet);
     total:=least(total,cap);
     rm:=floor(total*mix[1]); rc:=floor(total*mix[2]); rh:=total-rm-rc;
   END IF;
   IF v_outcome='blackhole' OR v_fleet='{}'::jsonb OR (SELECT ships FROM nova.fleet_stats(v_fleet))=0 THEN
     UPDATE nova.expeditions SET fleet='{}'::jsonb,outcome=v_outcome,phase='lost' WHERE empire_id=p_empire AND mission_id=p_mission;
     back_at:=NULL;
   ELSE
     back_at:=p_at+make_interval(secs=>back_sec);
     UPDATE nova.expeditions SET fleet=v_fleet,metal=rm,crystal=rc,hydrogen=rh,return_at=back_at,outcome=v_outcome,phase='returning' WHERE empire_id=p_empire AND mission_id=p_mission;
     INSERT INTO nova.events(universe_id,empire_id,request_id,kind,payload,due_at) VALUES(x.universe_id,p_empire,p_mission,'expedition_return',jsonb_build_object('missionId',p_mission),back_at);
   END IF;
   payload:=jsonb_build_object('kind','expedition','missionId',p_mission,'outcome',CASE WHEN v_outcome<>'blackhole' AND back_at IS NULL THEN 'destroyed' ELSE v_outcome END,
     'variant',floor(nova.exp_rand(roll,9)*4)::integer,'race',race,'explore',x.explore,
     'coords',jsonb_build_object('galaxy',x.galaxy,'system',x.system_no,'orbit',16),'sent',x.sent,'fleet',CASE WHEN back_at IS NULL THEN '{}'::jsonb ELSE v_fleet END,'found',found,
     'resources',jsonb_build_object('metal',rm,'cristal',rc,'hidrogeno',rh),'returnAt',back_at,'side','attacker');
   IF battle IS NOT NULL THEN payload:=payload||jsonb_build_object('battle',battle||jsonb_build_object('side','attacker','title',enemy_name),'enemy',jsonb_build_object('race',enemy_race,'name',enemy_name)); END IF;
 ELSIF p_kind='expedition_return' THEN
   IF x.phase<>'returning' THEN RAISE EXCEPTION 'Invalid expedition phase'; END IF;
   IF x.metal+x.crystal+x.hydrogen>0 THEN
     SELECT * INTO STRICT delivered FROM nova.unload_transport_cargo(p_empire,x.origin_id,p_at,x.metal,x.crystal,x.hydrogen);
   ELSE
     SELECT 0::bigint AS m,0::bigint AS c,0::bigint AS h INTO delivered;
   END IF;
   FOR item IN SELECT key,value::bigint AS q FROM jsonb_each_text(x.fleet) WHERE value::bigint>0 LOOP
     INSERT INTO nova.inventory(planet_id,unit_id,quantity) VALUES(x.origin_id,item.key,item.q)
     ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=inventory.quantity+EXCLUDED.quantity;
   END LOOP;
   UPDATE nova.expeditions SET phase='done' WHERE empire_id=p_empire AND mission_id=p_mission;
   payload:=jsonb_build_object('kind','expedition_return','missionId',p_mission,'planetId',x.origin_id::text,'outcome',x.outcome,'fleet',x.fleet,
     'delivered',jsonb_build_object('metal',delivered.m,'cristal',delivered.c,'hidrogeno',delivered.h),
     'lostCargo',jsonb_build_object('metal',x.metal-delivered.m,'cristal',x.crystal-delivered.c,'hidrogeno',x.hydrogen-delivered.h));
 ELSE RAISE EXCEPTION 'Invalid expedition phase'; END IF;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at) VALUES(x.universe_id,p_empire,p_event,payload,p_at);
END $$;

-- sync_until y el escáner del worker procesan los dos eventos nuevos.
DO $patch$
DECLARE def text; orig text;
BEGIN
 def:=pg_get_functiondef('nova.sync_until(uuid,timestamptz)'::regprocedure); orig:=def;
 def:=replace(def,$a$'recycle_arrival','recycle_return') AND completed_at IS NULL AND due_at<=cutoff$a$,$b$'recycle_arrival','recycle_return','expedition_event','expedition_return') AND completed_at IS NULL AND due_at<=cutoff$b$);
 def:=replace(def,$a$   IF ev.kind IN ('recycle_arrival','recycle_return') THEN$a$,$b$   IF ev.kind IN ('expedition_event','expedition_return') THEN
     PERFORM nova.resolve_expedition(p_empire,ev.id,ev.request_id,ev.kind,ev.due_at);
     UPDATE nova.events SET completed_at=ev.due_at WHERE id=ev.id;
     CONTINUE;
   END IF;
   IF ev.kind IN ('recycle_arrival','recycle_return') THEN$b$);
 IF def=orig OR position('resolve_expedition' IN def)=0 OR position($c$'expedition_event','expedition_return') AND completed_at$c$ IN def)=0 THEN RAISE EXCEPTION 'expeditions: sync_until patch failed'; END IF;
 EXECUTE def;
END $patch$;

REVOKE EXECUTE ON FUNCTION nova.exp_rand(float8,integer),nova.fleet_stats(jsonb),nova.compose_fleet(text,bigint,jsonb),nova.expedition_battle(jsonb,jsonb,float8),nova.expedition_slots(uuid),nova.queue_expedition(uuid,uuid,bigint,integer,integer,jsonb,integer),nova.expedition_outcome(text,integer,float8),nova.resolve_expedition(uuid,bigint,uuid,text,timestamptz) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.exp_rand(float8,integer),nova.fleet_stats(jsonb),nova.compose_fleet(text,bigint,jsonb),nova.expedition_battle(jsonb,jsonb,float8),nova.expedition_slots(uuid),nova.queue_expedition(uuid,uuid,bigint,integer,integer,jsonb,integer),nova.expedition_outcome(text,integer,float8),nova.resolve_expedition(uuid,bigint,uuid,text,timestamptz) TO nova_onboarding;


-- ===== backend/tutorial.sql =====
-- Alpha 1.7 · Tutorial de la primera hora: 12 misiones encadenadas con recompensa.
-- Instalar después de expeditions.sql.
--
-- El servidor decide si una misión está cumplida (mirando edificios, investigación, flota y
-- expediciones reales) y entrega la recompensa en el planeta natal. Las misiones se cobran en orden
-- y una sola vez (clave primaria), así que repetir la petición no duplica nada. El texto narrativo
-- de cada raza vive en el cliente (online/tutorial.mjs).


CREATE TABLE nova.tutorial_claims (
 empire_id uuid NOT NULL, universe_id bigint NOT NULL,
 step integer NOT NULL CHECK(step BETWEEN 1 AND 12),
 claimed_at timestamptz NOT NULL DEFAULT now(),
 metal bigint NOT NULL CHECK(metal>=0), crystal bigint NOT NULL CHECK(crystal>=0), hydrogen bigint NOT NULL CHECK(hydrogen>=0),
 PRIMARY KEY(empire_id,step),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id)
);
ALTER TABLE nova.tutorial_claims ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.tutorial_claims FROM PUBLIC;
GRANT SELECT,INSERT ON nova.tutorial_claims TO nova_onboarding;
CREATE POLICY tutorial_owner ON nova.tutorial_claims FOR ALL TO nova_onboarding
 USING(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=tutorial_claims.universe_id))
 WITH CHECK(EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=tutorial_claims.universe_id));

-- Definición de las misiones: objetivo (tipo, identificador, nivel) y recompensa.
CREATE FUNCTION nova.tutorial_steps()
RETURNS TABLE(step integer,goal text,target text,level integer,metal bigint,crystal bigint,hydrogen bigint)
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 VALUES
 (1,'start','',0,500::bigint,250::bigint,0::bigint),
 (2,'building','metal',2,300,150,0),
 (3,'building','solar',2,350,200,0),
 (4,'building','cristal',2,400,250,50),
 (5,'building','hidrogeno',2,450,300,100),
 (6,'building','laboratorio',1,600,400,100),
 (7,'research','energia',1,500,400,150),
 (8,'research','armamento',1,600,350,150),
 (9,'building','astillero',1,800,500,200),
 (10,'role','ligera',1,900,600,250),
 (11,'role','defensa_ataque',1,900,600,250),
 (12,'expedition','',1,2000,1500,800)
$$;

-- ¿Está cumplido el objetivo de la misión para este imperio?
CREATE FUNCTION nova.tutorial_goal_met(p_empire uuid,p_goal text,p_target text,p_level integer) RETURNS boolean
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT CASE p_goal
  WHEN 'start' THEN true
  WHEN 'building' THEN EXISTS(SELECT 1 FROM nova.buildings b JOIN nova.planets p ON p.id=b.planet_id
       WHERE p.owner_id=p_empire AND b.building_id=p_target AND b.level>=p_level)
  WHEN 'research' THEN EXISTS(SELECT 1 FROM nova.research r WHERE r.empire_id=p_empire AND r.tech_id=p_target AND r.level>=p_level)
  WHEN 'role' THEN EXISTS(SELECT 1 FROM nova.inventory i JOIN nova.planets p ON p.id=i.planet_id JOIN nova.unit_catalog u ON u.unit_id=i.unit_id
       WHERE p.owner_id=p_empire AND u.role=p_target AND i.quantity>=p_level)
  WHEN 'expedition' THEN EXISTS(SELECT 1 FROM nova.expeditions x WHERE x.empire_id=p_empire)
  ELSE false END
$$;

-- Estado del tutorial para la instantánea del portal.
CREATE FUNCTION nova.tutorial_status(p_empire uuid) RETURNS jsonb
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object(
  'claimed',COALESCE((SELECT jsonb_agg(c.step ORDER BY c.step) FROM nova.tutorial_claims c WHERE c.empire_id=p_empire),'[]'::jsonb),
  'steps',(SELECT jsonb_agg(jsonb_build_object('step',s.step,'goal',s.goal,'target',s.target,'level',s.level,
     'reward',jsonb_build_object('metal',s.metal,'cristal',s.crystal,'hidrogeno',s.hydrogen),
     'done',nova.tutorial_goal_met(p_empire,s.goal,s.target,s.level)) ORDER BY s.step) FROM nova.tutorial_steps() s))
$$;

-- Cobra la recompensa de la siguiente misión. Errores: 'Empire not found', 'Tutorial order',
-- 'Tutorial pending' (objetivo sin cumplir) y 'Tutorial claimed' (ya cobrada).
CREATE FUNCTION nova.claim_tutorial(p_empire uuid,p_step integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE emp record; s record; home bigint; cutoff timestamptz; got record; nxt integer;
BEGIN
 SELECT id,universe_id INTO emp FROM nova.empires WHERE id=p_empire AND NOT npc
   AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 IF EXISTS(SELECT 1 FROM nova.tutorial_claims WHERE empire_id=p_empire AND step=p_step) THEN RAISE EXCEPTION 'Tutorial claimed'; END IF;
 SELECT COALESCE(max(step),0)+1 INTO nxt FROM nova.tutorial_claims WHERE empire_id=p_empire;
 IF p_step<>nxt THEN RAISE EXCEPTION 'Tutorial order'; END IF;
 SELECT * INTO s FROM nova.tutorial_steps() t WHERE t.step=p_step;
 IF NOT FOUND THEN RAISE EXCEPTION 'Tutorial order'; END IF;
 -- Procesa primero lo que ya haya vencido (una construcción recién terminada cuenta).
 cutoff:=nova.sync_construction(p_empire);
 IF NOT nova.tutorial_goal_met(p_empire,s.goal,s.target,s.level) THEN RAISE EXCEPTION 'Tutorial pending'; END IF;
 SELECT id INTO home FROM nova.planets WHERE owner_id=p_empire AND universe_id=emp.universe_id ORDER BY homeworld DESC,id LIMIT 1;
 IF home IS NULL THEN RAISE EXCEPTION 'Empire not found'; END IF;
 SELECT * INTO got FROM nova.unload_transport_cargo(p_empire,home,cutoff,s.metal,s.crystal,s.hydrogen);
 INSERT INTO nova.tutorial_claims(empire_id,universe_id,step,metal,crystal,hydrogen) VALUES(p_empire,emp.universe_id,p_step,got.m,got.c,got.h);
 RETURN jsonb_build_object('step',p_step,'planetId',home::text,'reward',jsonb_build_object('metal',got.m,'cristal',got.c,'hidrogeno',got.h),
   'capped',got.m<s.metal OR got.c<s.crystal OR got.h<s.hydrogen);
END $$;

REVOKE EXECUTE ON FUNCTION nova.tutorial_steps(),nova.tutorial_goal_met(uuid,text,text,integer),nova.tutorial_status(uuid),nova.claim_tutorial(uuid,integer) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.tutorial_steps(),nova.tutorial_goal_met(uuid,text,text,integer),nova.tutorial_status(uuid),nova.claim_tutorial(uuid,integer) TO nova_onboarding;


-- ===== backend/moons.sql =====
-- Alpha 1.8 · Lunas: nacen de los grandes combates y dan acceso al sensor phalanx y al salto cuántico.
-- Instalar después de tutorial.sql.
--
-- Reglas (inspiradas en OGame, escaladas a la economía de Nova):
--  * Cada batalla con escombros junto a un planeta sin luna tiene un 1 % de probabilidad de formar
--    una luna por cada 20.000 unidades de escombros, con un máximo del 20 %.
--  * La luna pertenece al dueño del planeta (si el planeta cambia de manos, la luna también).
--  * Instalaciones, pagadas con los recursos del planeta bajo la luna:
--      base    · base lunar (niveles 1-10, requisito de las demás)
--      phalanx · sensor phalanx (niveles 1-10, base ≥ 1): alcance nivel²−1 sistemas en la misma galaxia
--      gate    · salto cuántico (nivel 1, base ≥ 2): mueve naves al instante entre dos lunas propias;
--                después necesita 1 h para recargarse en ambos extremos.
--  * Las mejoras terminan solas: el nivel efectivo se calcula al leer (sin worker).


CREATE TABLE nova.moons (
 planet_id bigint PRIMARY KEY,
 universe_id bigint NOT NULL,
 size_km integer NOT NULL CHECK(size_km BETWEEN 2000 AND 9000),
 created_at timestamptz NOT NULL DEFAULT now(),
 base_level integer NOT NULL DEFAULT 0 CHECK(base_level BETWEEN 0 AND 10),
 phalanx_level integer NOT NULL DEFAULT 0 CHECK(phalanx_level BETWEEN 0 AND 10),
 gate_level integer NOT NULL DEFAULT 0 CHECK(gate_level BETWEEN 0 AND 1),
 upgrade text CHECK(upgrade IN ('base','phalanx','gate')),
 upgrade_due timestamptz,
 gate_ready_at timestamptz NOT NULL DEFAULT '-infinity',
 FOREIGN KEY(universe_id,planet_id) REFERENCES nova.planets(universe_id,id),
 CHECK((upgrade IS NULL)=(upgrade_due IS NULL))
);
ALTER TABLE nova.moons ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.moons FROM PUBLIC;
GRANT SELECT ON nova.moons TO nova_onboarding;
-- Que un planeta tiene luna se ve en la vista de galaxia, como en el clásico. Solo funciones de confianza la modifican.
CREATE POLICY moons_public_view ON nova.moons FOR SELECT TO nova_onboarding USING(true);

ALTER POLICY construction_commands ON nova.commands WITH CHECK(kind IN ('build','research','manufacture','transport','unload','colonize','spy','attack','unload_loot','recycle','unload_recycle','expedition','moon_build','phalanx','moon_jump') AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=empire_id AND e.universe_id=commands.universe_id));

-- Coste y duración de la siguiente mejora.
CREATE FUNCTION nova.moon_cost(p_kind text,p_level integer)
RETURNS TABLE(metal bigint,crystal bigint,hydrogen bigint,seconds integer)
LANGUAGE sql IMMUTABLE SET search_path=pg_catalog AS $$
 SELECT (b.m*power(2,p_level))::bigint,(b.c*power(2,p_level))::bigint,(b.h*power(2,p_level))::bigint,(b.s*(p_level+1))::integer
 FROM (VALUES('base',4000,8000,2000,90),('phalanx',4000,8000,4000,120),('gate',40000,80000,40000,600)) b(k,m,c,h,s) WHERE b.k=p_kind
$$;

-- Niveles efectivos (una mejora vencida ya cuenta).
CREATE FUNCTION nova.moon_levels(m nova.moons,p_at timestamptz DEFAULT now())
RETURNS TABLE(base integer,phalanx integer,gate integer,upgrading text,due timestamptz)
LANGUAGE sql STABLE SET search_path=pg_catalog AS $$
 SELECT m.base_level+COALESCE(m.upgrade='base' AND m.upgrade_due<=p_at,false)::int,
        m.phalanx_level+COALESCE(m.upgrade='phalanx' AND m.upgrade_due<=p_at,false)::int,
        m.gate_level+COALESCE(m.upgrade='gate' AND m.upgrade_due<=p_at,false)::int,
        CASE WHEN m.upgrade_due>p_at THEN m.upgrade END, CASE WHEN m.upgrade_due>p_at THEN m.upgrade_due END
$$;

-- Aplica una mejora vencida (llamado al principio de cada orden lunar).
CREATE FUNCTION nova.moon_settle(p_planet bigint) RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 UPDATE nova.moons SET
  base_level=base_level+(upgrade='base')::int, phalanx_level=phalanx_level+(upgrade='phalanx')::int, gate_level=gate_level+(upgrade='gate')::int,
  upgrade=NULL, upgrade_due=NULL
 WHERE planet_id=p_planet AND upgrade_due<=now()
$$;

-- Lunas del imperio para la instantánea del portal.
CREATE FUNCTION nova.moon_status(p_empire uuid) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT COALESCE(jsonb_agg(jsonb_build_object(
   'planetId',m.planet_id::text,'sizeKm',m.size_km,'createdAt',m.created_at,
   'base',l.base,'phalanx',l.phalanx,'gate',l.gate,'upgrade',l.upgrading,'upgradeDue',l.due,
   'gateReadyAt',CASE WHEN m.gate_ready_at>now() THEN m.gate_ready_at END,
   'phalanxRange',CASE WHEN l.phalanx>0 THEN l.phalanx*l.phalanx-1 END,
   'next',jsonb_build_object(
     'base',CASE WHEN l.base<10 THEN (SELECT jsonb_build_object('metal',c.metal,'cristal',c.crystal,'hidrogeno',c.hydrogen,'seconds',c.seconds) FROM nova.moon_cost('base',l.base) c) END,
     'phalanx',CASE WHEN l.phalanx<10 THEN (SELECT jsonb_build_object('metal',c.metal,'cristal',c.crystal,'hidrogeno',c.hydrogen,'seconds',c.seconds) FROM nova.moon_cost('phalanx',l.phalanx) c) END,
     'gate',CASE WHEN l.gate<1 THEN (SELECT jsonb_build_object('metal',c.metal,'cristal',c.crystal,'hidrogeno',c.hydrogen,'seconds',c.seconds) FROM nova.moon_cost('gate',l.gate) c) END)
  ) ORDER BY m.planet_id),'[]'::jsonb)
 FROM nova.moons m JOIN nova.planets p ON p.id=m.planet_id AND p.universe_id=m.universe_id
 CROSS JOIN LATERAL nova.moon_levels(m) l
 WHERE p.owner_id=p_empire
$$;

-- Nacimiento de una luna tras una batalla (se ejecuta después de battle_debris: orden alfabético de disparadores).
CREATE FUNCTION nova.battle_moon() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE total bigint; chance numeric; roll numeric; tp record; sz integer;
BEGIN
 IF NEW.payload->>'kind' IS DISTINCT FROM 'battle' OR NEW.payload->>'side' IS DISTINCT FROM 'attacker' OR NEW.payload->'debris' IS NULL THEN RETURN NEW; END IF;
 total:=(NEW.payload->'debris'->>'metal')::bigint+(NEW.payload->'debris'->>'cristal')::bigint;
 IF total<=0 THEN RETURN NEW; END IF;
 SELECT * INTO tp FROM nova.planets WHERE id=(NEW.payload->>'targetId')::bigint AND universe_id=NEW.universe_id;
 IF NOT FOUND OR tp.owner_id IS NULL OR EXISTS(SELECT 1 FROM nova.moons WHERE planet_id=tp.id) THEN RETURN NEW; END IF;
 chance:=least(20,total/20000.0);
 roll:=COALESCE(nullif(current_setting('nova.moon_roll',true),'')::numeric,random()*100);
 NEW.payload:=NEW.payload||jsonb_build_object('moonChance',round(chance,2));
 IF roll>=chance THEN RETURN NEW; END IF;
 -- Cuantos más escombros, mayor la luna (2.000-9.000 km).
 sz:=least(9000,2000+floor(chance*350)::int+floor(random()*500)::int);
 INSERT INTO nova.moons(planet_id,universe_id,size_km,created_at) VALUES(tp.id,tp.universe_id,sz,NEW.created_at);
 NEW.payload:=NEW.payload||jsonb_build_object('moon',jsonb_build_object('created',true,'sizeKm',sz));
 INSERT INTO nova.reports(universe_id,empire_id,payload,created_at) VALUES(tp.universe_id,tp.owner_id,
   jsonb_build_object('kind','moon','planetId',tp.id::text,'sizeKm',sz,'target',jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit)),NEW.created_at);
 RETURN NEW;
END $$;
REVOKE EXECUTE ON FUNCTION nova.battle_moon() FROM PUBLIC;
CREATE TRIGGER battle_moon BEFORE INSERT ON nova.reports FOR EACH ROW EXECUTE FUNCTION nova.battle_moon();

-- Comprobaciones comunes: imperio del jugador conectado, luna propia y bloqueo del imperio.
CREATE FUNCTION nova.moon_owned(p_empire uuid,p_planet bigint) RETURNS nova.moons
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m nova.moons;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p_empire AND NOT e.npc AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid) THEN
   RAISE EXCEPTION 'Empire not found';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0));
 PERFORM nova.moon_settle(p_planet);
 SELECT mo.* INTO m FROM nova.moons mo JOIN nova.planets p ON p.id=mo.planet_id AND p.universe_id=mo.universe_id
 WHERE mo.planet_id=p_planet AND p.owner_id=p_empire FOR UPDATE OF mo;
 IF NOT FOUND THEN RAISE EXCEPTION 'Moon not found'; END IF;
 RETURN m;
END $$;

-- Paga recursos del planeta bajo la luna (proyectando la economía hasta ahora).
CREATE FUNCTION nova.moon_pay(p_empire uuid,p_planet bigint,p_m bigint,p_c bigint,p_h bigint) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE at timestamptz; bal record;
BEGIN
 at:=nova.sync_construction(p_empire);
 PERFORM 1 FROM nova.economy WHERE planet_id=p_planet FOR UPDATE;
 SELECT * INTO STRICT bal FROM nova.project_economy(p_planet,at);
 IF bal.metal<p_m OR bal.crystal<p_c OR bal.hydrogen<p_h THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 UPDATE nova.economy SET metal=bal.metal-p_m,crystal=bal.crystal-p_c,hydrogen=bal.hydrogen-p_h,calculated_at=bal.calculated_at WHERE planet_id=p_planet;
END $$;

-- Idempotencia: misma petición → mismo resultado; petición distinta con el mismo id → conflicto.
CREATE FUNCTION nova.moon_replay(p_empire uuid,p_request uuid,p_kind text,p_data jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE prev record;
BEGIN
 SELECT kind,request,result INTO prev FROM nova.commands WHERE empire_id=p_empire AND request_id=p_request;
 IF NOT FOUND THEN RETURN NULL; END IF;
 IF prev.kind<>p_kind OR prev.request<>p_data THEN RAISE EXCEPTION 'Request conflict'; END IF;
 RETURN prev.result;
END $$;

CREATE FUNCTION nova.moon_record(p_empire uuid,p_request uuid,p_kind text,p_data jsonb,p_result jsonb) RETURNS jsonb
LANGUAGE sql SECURITY DEFINER SET search_path=pg_catalog AS $$
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result)
 SELECT e.universe_id,p_empire,p_request,p_kind,p_data,p_result FROM nova.empires e WHERE e.id=p_empire
 RETURNING result
$$;

-- Mejora de una instalación lunar.
CREATE FUNCTION nova.queue_moon_build(p_empire uuid,p_request uuid,p_planet bigint,p_kind text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m nova.moons; l record; c record; data jsonb; prev jsonb; lvl integer; res jsonb;
BEGIN
 IF p_request IS NULL OR p_planet IS NULL OR p_kind NOT IN ('base','phalanx','gate') THEN RAISE EXCEPTION 'Invalid moon order'; END IF;
 data:=jsonb_build_object('planetId',p_planet::text,'facility',p_kind);
 m:=nova.moon_owned(p_empire,p_planet);
 prev:=nova.moon_replay(p_empire,p_request,'moon_build',data); IF prev IS NOT NULL THEN RETURN prev; END IF;
 IF m.upgrade IS NOT NULL THEN RAISE EXCEPTION 'Moon busy'; END IF;
 SELECT * INTO l FROM nova.moon_levels(m);
 lvl:=CASE p_kind WHEN 'base' THEN l.base WHEN 'phalanx' THEN l.phalanx ELSE l.gate END;
 IF lvl>=(CASE p_kind WHEN 'gate' THEN 1 ELSE 10 END) THEN RAISE EXCEPTION 'Maximum level'; END IF;
 IF p_kind='phalanx' AND l.base<1 OR p_kind='gate' AND l.base<2 THEN RAISE EXCEPTION 'Moon base required'; END IF;
 SELECT * INTO c FROM nova.moon_cost(p_kind,lvl);
 PERFORM nova.moon_pay(p_empire,p_planet,c.metal,c.crystal,c.hydrogen);
 UPDATE nova.moons SET upgrade=p_kind,upgrade_due=now()+make_interval(secs=>c.seconds) WHERE planet_id=p_planet;
 res:=data||jsonb_build_object('requestId',p_request,'targetLevel',lvl+1,'dueAt',now()+make_interval(secs=>c.seconds),'durationSeconds',c.seconds,
   'cost',jsonb_build_object('metal',c.metal,'cristal',c.crystal,'hidrogeno',c.hydrogen));
 RETURN nova.moon_record(p_empire,p_request,'moon_build',data,res);
END $$;

-- Sensor phalanx: muestra los movimientos de flota hacia y desde los planetas de un sistema.
CREATE FUNCTION nova.phalanx_scan(p_empire uuid,p_request uuid,p_planet bigint,p_galaxy integer,p_system integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE m nova.moons; l record; tp record; data jsonb; prev jsonb; moves jsonb; res jsonb; cost constant bigint:=1000;
BEGIN
 IF p_request IS NULL OR p_planet IS NULL OR p_galaxy NOT BETWEEN 1 AND 5 OR p_system NOT BETWEEN 1 AND 1000 THEN RAISE EXCEPTION 'Invalid moon order'; END IF;
 data:=jsonb_build_object('planetId',p_planet::text,'galaxy',p_galaxy,'system',p_system);
 m:=nova.moon_owned(p_empire,p_planet);
 prev:=nova.moon_replay(p_empire,p_request,'phalanx',data); IF prev IS NOT NULL THEN RETURN prev; END IF;
 SELECT * INTO l FROM nova.moon_levels(m);
 IF l.phalanx<1 THEN RAISE EXCEPTION 'Phalanx required'; END IF;
 SELECT * INTO STRICT tp FROM nova.planets WHERE id=p_planet;
 IF tp.galaxy<>p_galaxy OR abs(tp.system_no-p_system)>l.phalanx*l.phalanx-1 THEN RAISE EXCEPTION 'Phalanx range'; END IF;
 PERFORM nova.moon_pay(p_empire,p_planet,0,0,cost);
 WITH sys AS (SELECT id,galaxy,system_no,orbit FROM nova.planets WHERE universe_id=m.universe_id AND galaxy=p_galaxy AND system_no=p_system),
 mv AS (
  SELECT 'attack' kind,a.empire_id,a.origin_id,a.target_id,CASE a.phase WHEN 'outbound' THEN a.arrive_at ELSE a.return_at END eta,a.phase,
         (SELECT sum(v::bigint) FROM jsonb_each_text(a.fleet) f(k,v))::bigint ships FROM nova.attacks a WHERE a.universe_id=m.universe_id AND a.phase IN ('outbound','returning')
  UNION ALL SELECT 'transport',t.empire_id,t.origin_id,t.target_id,CASE t.phase WHEN 'outbound' THEN t.arrive_at ELSE t.return_at END,t.phase,t.ships FROM nova.transports t WHERE t.universe_id=m.universe_id AND t.phase IN ('outbound','returning')
  UNION ALL SELECT 'spy',s.empire_id,s.origin_id,s.target_id,CASE s.phase WHEN 'outbound' THEN s.arrive_at ELSE s.return_at END,s.phase,s.ships FROM nova.spy_missions s WHERE s.universe_id=m.universe_id AND s.phase IN ('outbound','returning')
  UNION ALL SELECT 'colonize',c.empire_id,c.origin_id,c.target_id,CASE c.phase WHEN 'outbound' THEN c.arrive_at ELSE c.return_at END,c.phase,1 FROM nova.colonizations c WHERE c.universe_id=m.universe_id AND c.phase IN ('outbound','returning')
  UNION ALL SELECT 'recycle',r.empire_id,r.origin_id,r.target_id,CASE r.phase WHEN 'outbound' THEN r.arrive_at ELSE r.return_at END,r.phase,r.ships FROM nova.recycles r WHERE r.universe_id=m.universe_id AND r.phase IN ('outbound','returning')
 )
 SELECT COALESCE(jsonb_agg(jsonb_build_object('kind',mv.kind,'empire',e.name,'phase',mv.phase,'eta',mv.eta,'ships',mv.ships,
   'origin',jsonb_build_object('galaxy',o.galaxy,'system',o.system_no,'orbit',o.orbit),
   'target',jsonb_build_object('galaxy',t.galaxy,'system',t.system_no,'orbit',t.orbit)) ORDER BY mv.eta),'[]'::jsonb)
 INTO moves
 FROM mv JOIN nova.planets o ON o.id=mv.origin_id JOIN nova.planets t ON t.id=mv.target_id JOIN nova.empires e ON e.id=mv.empire_id
 WHERE mv.eta>now() AND (mv.origin_id IN (SELECT id FROM sys) OR mv.target_id IN (SELECT id FROM sys));
 res:=data||jsonb_build_object('requestId',p_request,'scannedAt',now(),'cost',jsonb_build_object('hidrogeno',cost),'movements',moves);
 INSERT INTO nova.reports(universe_id,empire_id,payload) VALUES(m.universe_id,p_empire,
   jsonb_build_object('kind','phalanx','galaxy',p_galaxy,'system',p_system,'movements',moves,'from',jsonb_build_object('galaxy',tp.galaxy,'system',tp.system_no,'orbit',tp.orbit)));
 RETURN nova.moon_record(p_empire,p_request,'phalanx',data,res);
END $$;

-- Salto cuántico: naves (no defensas) del planeta de una luna al planeta de otra luna propia.
CREATE FUNCTION nova.moon_jump(p_empire uuid,p_request uuid,p_from bigint,p_to bigint,p_fleet jsonb) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE a nova.moons; b nova.moons; la record; lb record; data jsonb; prev jsonb; x record; total bigint:=0; res jsonb; ready timestamptz;
BEGIN
 IF p_request IS NULL OR p_from IS NULL OR p_to IS NULL OR p_from=p_to OR jsonb_typeof(p_fleet)<>'object' THEN RAISE EXCEPTION 'Invalid moon order'; END IF;
 data:=jsonb_build_object('planetId',p_from::text,'targetId',p_to::text,'fleet',p_fleet);
 a:=nova.moon_owned(p_empire,p_from); b:=nova.moon_owned(p_empire,p_to);
 prev:=nova.moon_replay(p_empire,p_request,'moon_jump',data); IF prev IS NOT NULL THEN RETURN prev; END IF;
 SELECT * INTO la FROM nova.moon_levels(a); SELECT * INTO lb FROM nova.moon_levels(b);
 IF la.gate<1 OR lb.gate<1 THEN RAISE EXCEPTION 'Gate required'; END IF;
 IF a.gate_ready_at>now() OR b.gate_ready_at>now() THEN RAISE EXCEPTION 'Gate charging'; END IF;
 PERFORM nova.sync_construction(p_empire);
 FOR x IN SELECT f.key unit,f.value qty FROM jsonb_each(p_fleet) f LOOP
   IF jsonb_typeof(x.qty)<>'number' OR x.qty::text !~ '^[0-9]{1,6}$' OR x.qty::text::bigint<1 THEN RAISE EXCEPTION 'Invalid moon order'; END IF;
   IF NOT EXISTS(SELECT 1 FROM nova.unit_catalog c JOIN nova.empires e ON e.id=p_empire WHERE c.unit_id=x.unit AND c.category='ship' AND (c.race_id IS NULL OR c.race_id=e.race_id)) THEN
     RAISE EXCEPTION 'Invalid moon order';
   END IF;
   UPDATE nova.inventory SET quantity=quantity-x.qty::text::bigint WHERE planet_id=p_from AND unit_id=x.unit AND quantity>=x.qty::text::bigint;
   IF NOT FOUND THEN RAISE EXCEPTION 'Insufficient units'; END IF;
   INSERT INTO nova.inventory(planet_id,unit_id,quantity) VALUES(p_to,x.unit,x.qty::text::bigint)
   ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=inventory.quantity+EXCLUDED.quantity;
   total:=total+x.qty::text::bigint;
 END LOOP;
 IF total<1 OR total>100000 THEN RAISE EXCEPTION 'Invalid moon order'; END IF;
 ready:=now()+interval '1 hour';
 UPDATE nova.moons SET gate_ready_at=ready WHERE planet_id IN (p_from,p_to);
 res:=data||jsonb_build_object('requestId',p_request,'ships',total,'jumpedAt',now(),'gateReadyAt',ready);
 RETURN nova.moon_record(p_empire,p_request,'moon_jump',data,res);
END $$;

REVOKE EXECUTE ON FUNCTION nova.moon_cost(text,integer),nova.moon_levels(nova.moons,timestamptz),nova.moon_settle(bigint),nova.moon_status(uuid),
 nova.moon_owned(uuid,bigint),nova.moon_pay(uuid,bigint,bigint,bigint,bigint),nova.moon_replay(uuid,uuid,text,jsonb),nova.moon_record(uuid,uuid,text,jsonb,jsonb),
 nova.queue_moon_build(uuid,uuid,bigint,text),nova.phalanx_scan(uuid,uuid,bigint,integer,integer),nova.moon_jump(uuid,uuid,bigint,bigint,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.moon_cost(text,integer),nova.moon_levels(nova.moons,timestamptz),nova.moon_status(uuid),
 nova.queue_moon_build(uuid,uuid,bigint,text),nova.phalanx_scan(uuid,uuid,bigint,integer,integer),nova.moon_jump(uuid,uuid,bigint,bigint,jsonb) TO nova_onboarding;


DO $$
DECLARE b record;
BEGIN
 SELECT * INTO b FROM nova_upgrade_before;
 IF (SELECT count(*) FROM nova.planets)<>b.planets OR (SELECT count(*) FROM nova.empires)<>b.empires THEN RAISE EXCEPTION 'Planetas o imperios cambiados por la actualización'; END IF;
 IF (SELECT string_agg(slug||'='||state,',' ORDER BY slug) FROM nova.universes) IS DISTINCT FROM b.universes THEN RAISE EXCEPTION 'Estado de universos cambiado'; END IF;
 IF (SELECT string_agg(id||'='||enabled,',' ORDER BY id) FROM nova.races) IS DISTINCT FROM b.races THEN RAISE EXCEPTION 'Razas habilitadas cambiadas'; END IF;
 IF to_regclass('nova.moons') IS NULL OR to_regclass('nova.tutorial_claims') IS NULL OR to_regclass('nova.expeditions') IS NULL THEN RAISE EXCEPTION 'Actualización incompleta'; END IF;
 IF (SELECT count(*) FROM nova.unit_catalog)<88 THEN RAISE EXCEPTION 'Catálogo de unidades incompleto'; END IF;
 RAISE NOTICE 'Alpha 1.8 aplicada: % planetas, % imperios, universos %, razas %',b.planets,b.empires,b.universes,b.races;
END $$;
