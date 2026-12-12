-- Alpha 1.7 · Tutorial de la primera hora: 12 misiones encadenadas con recompensa.
-- Instalar después de expeditions.sql.
--
-- El servidor decide si una misión está cumplida (mirando edificios, investigación, flota y
-- expediciones reales) y entrega la recompensa en el planeta natal. Las misiones se cobran en orden
-- y una sola vez (clave primaria), así que repetir la petición no duplica nada. El texto narrativo
-- de cada raza vive en el cliente (online/tutorial.mjs).
BEGIN;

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
COMMIT;
