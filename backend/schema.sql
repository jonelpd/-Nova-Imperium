-- Nova Imperium 0.8 / PostgreSQL 15+ / isolated development database only.
-- Private schema; never expose it in browser-facing Data API configuration.
BEGIN;
CREATE SCHEMA nova;
REVOKE ALL ON SCHEMA nova FROM PUBLIC;
CREATE TABLE nova.races (
 id text PRIMARY KEY, name text NOT NULL UNIQUE,
 enabled boolean NOT NULL DEFAULT false,
 CHECK (id ~ '^[a-z][a-z0-9_]{1,31}$')
);
INSERT INTO nova.races (id,name) VALUES ('aster','Terranos de Aster'),('veyrathi','Veyrathi'),('kharzul','Khar''Zul'),('nexari','Nexari');
CREATE TABLE nova.universes (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 slug text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9][a-z0-9-]{1,47}$'),
 name text NOT NULL, state text NOT NULL DEFAULT 'development' CHECK(state IN ('development','open','closed')),
 created_at timestamptz NOT NULL DEFAULT now()
);
-- Identity is supplied exclusively by a trusted server after verifying its auth token.
CREATE TABLE nova.empires (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 universe_id bigint NOT NULL REFERENCES nova.universes(id),
 account_id uuid, npc boolean NOT NULL DEFAULT false,
 race_id text NOT NULL REFERENCES nova.races(id),
 name text NOT NULL CHECK (name=btrim(name) AND char_length(name) BETWEEN 3 AND 40 AND name !~ '[[:cntrl:]]'),
 created_at timestamptz NOT NULL DEFAULT now(),
 protection_until timestamptz NOT NULL DEFAULT (now()+interval '72 hours'),
 CHECK ((npc AND account_id IS NULL) OR (NOT npc AND account_id IS NOT NULL)),
 UNIQUE(universe_id,id), UNIQUE(universe_id,account_id)
);
CREATE UNIQUE INDEX empire_names ON nova.empires(universe_id,lower(name));
CREATE TABLE nova.planets (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 universe_id bigint NOT NULL REFERENCES nova.universes(id),
 galaxy smallint NOT NULL CHECK(galaxy BETWEEN 1 AND 5),
 system_no integer NOT NULL CHECK(system_no BETWEEN 1 AND 1000),
 orbit smallint NOT NULL CHECK(orbit BETWEEN 1 AND 17),
 planet_type text NOT NULL CHECK(planet_type IN ('Terrestre','Volcánico','Helado','Desértico','Gaseoso','Exótico')),
 owner_id uuid, homeworld boolean NOT NULL DEFAULT false,
 UNIQUE(universe_id,galaxy,system_no,orbit), UNIQUE(universe_id,id),
 FOREIGN KEY(universe_id,owner_id) REFERENCES nova.empires(universe_id,id),
 CHECK(NOT homeworld OR owner_id IS NOT NULL),
 CHECK(planet_type <> 'Gaseoso' OR owner_id IS NULL)
);
CREATE UNIQUE INDEX empire_one_homeworld ON nova.planets(universe_id,owner_id) WHERE homeworld;
CREATE INDEX planets_owner ON nova.planets(universe_id,owner_id);
CREATE INDEX free_homeworlds ON nova.planets(universe_id,galaxy,system_no,orbit) WHERE owner_id IS NULL AND planet_type='Terrestre';
CREATE TABLE nova.economy (
 planet_id bigint PRIMARY KEY REFERENCES nova.planets(id),
 metal numeric(24,6) NOT NULL DEFAULT 5000 CHECK(metal>=0),
 crystal numeric(24,6) NOT NULL DEFAULT 2500 CHECK(crystal>=0),
 hydrogen numeric(24,6) NOT NULL DEFAULT 1000 CHECK(hydrogen>=0),
 calculated_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE nova.buildings (
 planet_id bigint REFERENCES nova.planets(id), building_id text NOT NULL,
 level integer NOT NULL CHECK(level>=0), PRIMARY KEY(planet_id,building_id)
);
CREATE TABLE nova.research (
 empire_id uuid REFERENCES nova.empires(id), tech_id text NOT NULL,
 level integer NOT NULL CHECK(level>=0), PRIMARY KEY(empire_id,tech_id)
);
CREATE TABLE nova.inventory (
 planet_id bigint REFERENCES nova.planets(id), unit_id text NOT NULL,
 quantity bigint NOT NULL CHECK(quantity>=0), PRIMARY KEY(planet_id,unit_id)
);
CREATE TABLE nova.commands (
 universe_id bigint NOT NULL, empire_id uuid NOT NULL, request_id uuid NOT NULL,
 kind text NOT NULL, request jsonb NOT NULL CHECK(jsonb_typeof(request)='object'),
 result jsonb, created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(empire_id,request_id),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id)
);
CREATE TABLE nova.events (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 universe_id bigint NOT NULL, empire_id uuid NOT NULL,
 request_id uuid NOT NULL, kind text NOT NULL, payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 due_at timestamptz NOT NULL, completed_at timestamptz,
 attempts integer NOT NULL DEFAULT 0 CHECK(attempts>=0),
 UNIQUE(empire_id,request_id,kind),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(empire_id,request_id) REFERENCES nova.commands(empire_id,request_id)
);
CREATE INDEX events_due ON nova.events(due_at,id) WHERE completed_at IS NULL;
CREATE TABLE nova.reports (
 id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 universe_id bigint NOT NULL, empire_id uuid NOT NULL, event_id bigint UNIQUE REFERENCES nova.events(id),
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(universe_id,empire_id) REFERENCES nova.empires(universe_id,id)
);
CREATE INDEX reports_owner ON nova.reports(empire_id,id DESC);
-- Defence in depth: no browser-facing policies. A dedicated, trusted backend
-- service role with narrowly scoped grants/policies must be configured separately.
ALTER TABLE nova.races ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.universes ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.empires ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.planets ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.economy ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.buildings ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.research ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.inventory ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.commands ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.events ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.reports ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA nova FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA nova FROM PUBLIC;
-- Same unsigned 32-bit hash as the local Alpha; database coordinates are 1-based.
CREATE FUNCTION nova.world_hash(g integer,s integer,o integer) RETURNS bigint
LANGUAGE sql IMMUTABLE STRICT SECURITY INVOKER SET search_path=pg_catalog AS $$
 SELECT ((g::bigint*73856093) # (s::bigint*19349663) # (o::bigint*83492791)) & 4294967295::bigint
$$;
CREATE FUNCTION nova.seed_universe(p_universe bigint) RETURNS bigint
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE n bigint;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=p_universe AND state='development') THEN
   RAISE EXCEPTION 'Universe must be in development';
 END IF;
 INSERT INTO nova.planets(universe_id,galaxy,system_no,orbit,planet_type)
 SELECT p_universe,g,s,o,CASE WHEN g=1 AND s=1 AND o=3 THEN 'Terrestre'
 ELSE (ARRAY['Terrestre','Volcánico','Helado','Desértico','Gaseoso','Exótico'])[(nova.world_hash(g,s,o)%6+1)::integer] END
 FROM generate_series(1,5) AS gg(g)
 CROSS JOIN generate_series(1,1000) AS ss(s)
 CROSS JOIN LATERAL generate_series(1,(3+nova.world_hash(g,s,1)%15)::integer) AS oo(o)
 ON CONFLICT(universe_id,galaxy,system_no,orbit) DO NOTHING;
 GET DIAGNOSTICS n=ROW_COUNT;
 RETURN n;
END $$;
CREATE FUNCTION nova.found_empire(p_account uuid,p_universe bigint,p_race text,p_name text)
RETURNS TABLE(empire_id uuid,planet_id bigint)
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE eid uuid; pid bigint; existing_race text; existing_name text;
BEGIN
 IF p_account IS NULL OR p_universe IS NULL OR p_race IS NULL OR p_name IS NULL THEN
   RAISE EXCEPTION 'Missing authenticated identity or empire data';
 END IF;
 -- Serialize simultaneous retries by account+universe (not a global lock).
 PERFORM pg_advisory_xact_lock(hashtextextended(p_account::text||':'||p_universe::text,0));
 SELECT e.id,e.race_id,e.name INTO eid,existing_race,existing_name
 FROM nova.empires e WHERE e.universe_id=p_universe AND e.account_id=p_account;
 IF FOUND THEN
   IF existing_race<>p_race OR existing_name<>btrim(p_name) THEN RAISE EXCEPTION 'Empire already exists'; END IF;
   SELECT p.id INTO STRICT pid FROM nova.planets p WHERE p.universe_id=p_universe AND p.owner_id=eid AND p.homeworld;
   RETURN QUERY SELECT eid,pid; RETURN;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=p_universe AND state IN ('development','open')) THEN
   RAISE EXCEPTION 'Universe not accepting new empires';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.races WHERE id=p_race AND enabled) THEN RAISE EXCEPTION 'Race not enabled'; END IF;
 -- Row lock prevents simultaneous allocation of the same starting planet.
 SELECT p.id INTO pid FROM nova.planets p
 WHERE p.universe_id=p_universe AND p.owner_id IS NULL AND p.planet_type='Terrestre'
 ORDER BY p.galaxy,p.system_no,p.orbit LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF pid IS NULL THEN RAISE EXCEPTION 'No starting planet currently available'; END IF;
 INSERT INTO nova.empires(universe_id,account_id,race_id,name) VALUES(p_universe,p_account,p_race,btrim(p_name)) RETURNING id INTO eid;
 UPDATE nova.planets SET owner_id=eid,homeworld=true WHERE id=pid;
 INSERT INTO nova.economy(planet_id) VALUES(pid);
 INSERT INTO nova.buildings(planet_id,building_id,level)
 SELECT pid,building_id,1 FROM unnest(ARRAY['metal','cristal','hidrogeno','solar']) AS b(building_id);
 RETURN QUERY SELECT eid,pid;
END $$;
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA nova FROM PUBLIC;
COMMIT;
