-- Alpha 1.0.9 · Naves e instalaciones propias de cada raza (mismos roles, distinta forma de cumplirlos).
-- Instalar después de debris.sql. El catálogo existente pasa a ser el de los Terranos de Aster: no cambia ningún imperio actual.
-- Las misiones dejan de referirse a naves concretas y usan el ROL de la raza del imperio (nova.race_unit).
BEGIN;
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


COMMIT;
