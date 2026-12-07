-- Isolated CI database; data rollback.
BEGIN;
DO $$
DECLARE u bigint; p bigint; q bigint; e uuid; z record; start_at timestamptz:='2026-01-01 00:00:00+00';
BEGIN
 INSERT INTO nova.universes(slug,name) VALUES('ci-economy','CI Economy') RETURNING id INTO u;
 PERFORM nova.seed_universe(u);
 UPDATE nova.races SET enabled=true WHERE id IN ('aster','nexari');
 SELECT empire_id,planet_id INTO e,p FROM nova.found_empire('00000000-0000-4000-8000-000000000201',u,'aster','Economy Aster');
 SELECT planet_id INTO q FROM nova.found_empire('00000000-0000-4000-8000-000000000202',u,'nexari','Economy Nexari');
 UPDATE nova.economy SET calculated_at=start_at WHERE planet_id IN(p,q);
 SELECT * INTO z FROM nova.project_economy(p,start_at+interval '2 hours');
 IF z.metal<>5264 OR z.crystal<>2676 OR z.hydrogen<>1088 OR z.efficiency<>1 THEN RAISE EXCEPTION 'aster production %',z; END IF;
 SELECT * INTO z FROM nova.project_economy(p,start_at-interval '1 hour');
 IF z.metal<>5000 OR z.calculated_at<>start_at THEN RAISE EXCEPTION 'negative elapsed'; END IF;
 SELECT * INTO z FROM nova.project_economy(q,start_at+interval '1 hour');
 IF z.metal<>5138 OR z.energy_demand<>75 THEN RAISE EXCEPTION 'nexari production %',z; END IF;
 UPDATE nova.buildings SET level=0 WHERE planet_id=p AND building_id='solar';
 SELECT * INTO z FROM nova.project_economy(p,start_at+interval '2 hours');
 IF z.metal<>5000 OR z.efficiency<>0 THEN RAISE EXCEPTION 'no power'; END IF;
 UPDATE nova.buildings SET level=1 WHERE planet_id=p AND building_id='solar';
 UPDATE nova.buildings SET level=4 WHERE planet_id=p AND building_id='metal';
 SELECT * INTO z FROM nova.project_economy(p,start_at+interval '1 hour');
 IF z.metal<>5440 OR z.efficiency<>0.833333 THEN RAISE EXCEPTION 'partial power %',z; END IF;
 SELECT * INTO z FROM nova.project_economy(p,start_at+interval '365 days');
 IF z.metal<>100000 OR z.crystal<>100000 OR z.hydrogen<>100000 THEN RAISE EXCEPTION 'storage cap %',z; END IF;
 IF (SELECT metal FROM nova.economy WHERE planet_id=p)<>5000 THEN RAISE EXCEPTION 'read mutated balance'; END IF;
 PERFORM set_config('nova.account_id','00000000-0000-4000-8000-000000000201',true);
 SET LOCAL ROLE nova_onboarding;
 IF EXISTS(SELECT 1 FROM nova.project_economy(q,start_at+interval '1 hour')) THEN RAISE EXCEPTION 'foreign balance visible'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.project_economy(p,start_at+interval '1 hour')) THEN RAISE EXCEPTION 'own balance invisible'; END IF;
 RESET ROLE;
 RAISE NOTICE 'Economy projection assertions passed';
END $$;
ROLLBACK;
