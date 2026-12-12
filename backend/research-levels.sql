-- Alpha 1.3 · Investigación por niveles (estilo OGame) e identidad económica por raza.
-- Instalar después de races-tiers.sql. Idempotente respecto a su propio contenido.
--
-- 1. Cada tecnología sube de nivel: coste ×factor y tiempo ×time_factor por nivel, laboratorio
--    requerido creciente y efecto creciente. El nivel 1 rinde exactamente como antes.
-- 2. Las comprobaciones «tener la tecnología» pasan a «nivel ≥ 1» en todas las funciones.
-- 3. nova.race_economy: modificadores de producción y energía por raza y recurso.
BEGIN;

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
COMMIT;
