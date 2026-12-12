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
BEGIN;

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
COMMIT;
