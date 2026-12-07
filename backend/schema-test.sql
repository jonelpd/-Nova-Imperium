-- Run as migration owner in a disposable database AFTER schema.sql. All data rolls back.
BEGIN;
DO $$
DECLARE u bigint; u2 bigint; p bigint; q bigint; e uuid; e2 uuid; x record; n bigint;
BEGIN
 INSERT INTO nova.universes(slug,name) VALUES('test-alpha','Test Alpha') RETURNING id INTO u;
 INSERT INTO nova.universes(slug,name) VALUES('test-beta','Test Beta') RETURNING id INTO u2;
 n:=nova.seed_universe(u);
 IF n<15000 OR n>85000 THEN RAISE EXCEPTION 'Invalid universe size %',n; END IF;
 IF nova.seed_universe(u)<>0 THEN RAISE EXCEPTION 'Seed not idempotent'; END IF;
 PERFORM nova.seed_universe(u2);
 BEGIN
  PERFORM nova.found_empire('00000000-0000-4000-8000-000000000001',u,'aster','Test One');
  RAISE EXCEPTION 'TEST: disabled race accepted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Race not enabled' THEN RAISE; END IF; END;
 UPDATE nova.races SET enabled=true WHERE id IN ('aster','veyrathi');
 SELECT * INTO x FROM nova.found_empire('00000000-0000-4000-8000-000000000001',u,'aster','Test One'); e:=x.empire_id;p:=x.planet_id;
 SELECT * INTO x FROM nova.found_empire('00000000-0000-4000-8000-000000000001',u,'aster','Test One');
 IF x.empire_id<>e OR x.planet_id<>p THEN RAISE EXCEPTION 'Retry changed empire'; END IF;
 SELECT * INTO x FROM nova.found_empire('00000000-0000-4000-8000-000000000002',u,'veyrathi','Test Two');e2:=x.empire_id;q:=x.planet_id;
 IF q=p OR e=e2 THEN RAISE EXCEPTION 'Duplicate ownership'; END IF;
 IF (SELECT metal FROM nova.economy WHERE planet_id=p)<>5000 THEN RAISE EXCEPTION 'Incorrect starter resources'; END IF;
 IF (SELECT count(*) FROM nova.buildings WHERE planet_id=p)<>4 THEN RAISE EXCEPTION 'Incorrect starter buildings'; END IF;
 BEGIN
  PERFORM nova.found_empire('00000000-0000-4000-8000-000000000001',u,'veyrathi','Test One');
  RAISE EXCEPTION 'TEST: race change accepted';
 EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'Empire already exists' THEN RAISE; END IF; END;
 BEGIN
  UPDATE nova.planets SET owner_id=e WHERE universe_id=u2 AND planet_type='Terrestre';
  RAISE EXCEPTION 'TEST: cross-universe owner accepted';
 EXCEPTION WHEN foreign_key_violation THEN NULL; END;
 IF (SELECT count(*) FROM nova.empires WHERE universe_id=u)<>2 THEN RAISE EXCEPTION 'Invalid empire count'; END IF;
 RAISE NOTICE 'Sequential database assertions passed. Concurrent tests remain required.';
END $$;
ROLLBACK;
