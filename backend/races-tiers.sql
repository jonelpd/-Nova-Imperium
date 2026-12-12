-- Alpha 1.1.0 · Escalera militar por raza: 10 escalones de naves y 8 defensas (6 de ataque y 2 escudos).
-- Instalar después de races-units.sql. Las unidades publicadas conservan sus identificadores y valores.
-- Desbloqueo por nivel de astillero y combinaciones de tecnologías; insignia única por imperio; escudo mayor uno por planeta.
BEGIN;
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

COMMIT;
