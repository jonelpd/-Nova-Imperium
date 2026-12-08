-- Development: after npc.sql. Shared colonization rules, cached ranking.
BEGIN;
-- This internal arbiter is executable only by migration owner, not onboarding.
CREATE FUNCTION nova.npc_colonization_is_first(p_empire uuid,p_mission uuid) RETURNS boolean
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE own record;
BEGIN
 SELECT c.* INTO own FROM nova.colonizations c JOIN nova.empires e ON e.id=c.empire_id AND e.universe_id=c.universe_id
 WHERE c.empire_id=p_empire AND c.mission_id=p_mission AND c.phase='outbound' AND e.npc AND nova.actor_matches(e.id,e.account_id,e.npc);
 IF NOT FOUND THEN RAISE EXCEPTION 'Mission not found'; END IF;
 RETURN NOT EXISTS(SELECT 1 FROM nova.colonizations c WHERE c.target_id=own.target_id AND c.phase='outbound'
 AND (c.arrive_at,c.empire_id,c.mission_id)<(own.arrive_at,own.empire_id,own.mission_id));
END $$;
REVOKE EXECUTE ON FUNCTION nova.npc_colonization_is_first(uuid,uuid) FROM PUBLIC;
CREATE OR REPLACE FUNCTION nova.queue_colonization(p_empire uuid,p_request uuid,p_origin bigint,p_target bigint) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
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
 UPDATE nova.inventory SET quantity=quantity-1 WHERE planet_id=p_origin AND unit_id='arca' AND quantity>=1;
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
END $$;

CREATE OR REPLACE FUNCTION nova.resolve_colonization(p_empire uuid,p_event bigint,p_mission uuid,p_kind text,p_at timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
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
   UPDATE nova.inventory SET quantity=quantity+1 WHERE planet_id=tr.origin_id AND unit_id='arca';
   IF NOT FOUND THEN RAISE EXCEPTION 'Missing reserved ark'; END IF;
   next_phase:='returned';
 ELSIF p_kind='colonize_return' AND tr.phase='colonized' THEN
   RETURN;
 ELSE RAISE EXCEPTION 'Invalid colonization phase';
 END IF;
 UPDATE nova.colonizations SET phase=next_phase WHERE empire_id=p_empire AND mission_id=p_mission;
 INSERT INTO nova.reports(universe_id,empire_id,event_id,payload,created_at)
 VALUES(tr.universe_id,p_empire,p_event,jsonb_build_object('kind',p_kind,'missionId',p_mission,'phase',next_phase,'targetId',tr.target_id::text),p_at);
END $$;

CREATE OR REPLACE FUNCTION nova.npc_step(p_empire uuid,p_plan boolean) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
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
     AND EXISTS(SELECT 1 FROM nova.inventory WHERE planet_id=p AND unit_id='arca' AND quantity>=1)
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
     ('manufacture','torreta',3,13),
     ('manufacture','caza',3,14),
     ('manufacture','arca',1,15),
     ('research','ingenieria',1,16),
     ('build','laboratorio',2,17),
     ('research','espionaje',1,18),
     ('research','ia',1,19),
     ('research','escudos',1,20),
     ('manufacture','generador-escudo',2,21),
     ('build','metal',4,22),
     ('build','solar',3,23),
     ('build','cristal',4,24),
     ('build','hidrogeno',3,25)
   ) x(kind,asset,goal,priority) ORDER BY priority,kind,asset
   LOOP
     IF candidate.kind='manufacture' AND candidate.asset='arca' AND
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
END $$;

CREATE TABLE nova.ranking_meta(
 universe_id bigint PRIMARY KEY REFERENCES nova.universes(id),
 snapshot_at timestamptz NOT NULL,
 empire_count bigint NOT NULL CHECK(empire_count>=0)
);
CREATE TABLE nova.ranking_rows(
 universe_id bigint NOT NULL REFERENCES nova.universes(id),position bigint NOT NULL,
 empire_name text NOT NULL,race_id text NOT NULL,npc boolean NOT NULL,score numeric NOT NULL CHECK(score>=0),
 PRIMARY KEY(universe_id,position)
);
ALTER TABLE nova.ranking_meta ENABLE ROW LEVEL SECURITY;
ALTER TABLE nova.ranking_rows ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.ranking_meta,nova.ranking_rows FROM PUBLIC;
-- Entire leaderboard atomically replaced, never expose live balances, account
-- identifiers, detailed inventory, or private routes. Keep only top 100 rows.
CREATE FUNCTION nova.refresh_ranking(p_universe bigint) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE seen timestamptz; total bigint;
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-ranking:'||p_universe::text,0)) THEN RETURN false; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=p_universe AND state='open') THEN RETURN false; END IF;
 IF EXISTS(SELECT 1 FROM nova.ranking_meta WHERE universe_id=p_universe AND snapshot_at>clock_timestamp()-interval '5 minutes') THEN RETURN false; END IF;
 seen:=clock_timestamp();
 DELETE FROM nova.ranking_rows WHERE universe_id=p_universe;
 WITH assets AS (
   SELECT p.owner_id AS eid,500::numeric AS pts FROM nova.planets p WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL
   SELECT p.owner_id,100::numeric*b.level FROM nova.buildings b JOIN nova.planets p ON p.id=b.planet_id WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL
   SELECT r.empire_id,150::numeric*r.level FROM nova.research r JOIN nova.empires e ON e.id=r.empire_id WHERE e.universe_id=p_universe
 ), units AS (
   SELECT p.owner_id AS eid,i.unit_id,i.quantity::numeric AS qty FROM nova.inventory i JOIN nova.planets p ON p.id=i.planet_id WHERE p.universe_id=p_universe AND p.owner_id IS NOT NULL
   UNION ALL SELECT t.empire_id,'carguero',t.ships::numeric FROM nova.transports t WHERE t.universe_id=p_universe AND t.phase<>'done'
   UNION ALL SELECT c.empire_id,'arca',1::numeric FROM nova.colonizations c WHERE c.universe_id=p_universe AND c.phase IN ('outbound','returning')
   UNION ALL SELECT s.empire_id,'sonda',s.ships::numeric FROM nova.spy_missions s WHERE s.universe_id=p_universe AND s.phase<>'done'
   UNION ALL SELECT a.empire_id,j.key,j.value::numeric FROM nova.attacks a CROSS JOIN LATERAL jsonb_each_text(a.fleet) j WHERE a.universe_id=p_universe AND a.phase<>'done'
 ), all_points AS (
   SELECT eid,pts FROM assets
   UNION ALL SELECT u.eid,u.qty*(c.metal+c.crystal+c.hydrogen)::numeric/100 FROM units u JOIN nova.unit_catalog c ON c.unit_id=u.unit_id
 ), points AS (
   SELECT eid,floor(sum(pts)) AS score FROM all_points GROUP BY eid
 ), ranked AS (
   SELECT row_number() OVER(ORDER BY coalesce(p.score,0) DESC,e.id) AS position,e.name,e.race_id,e.npc,coalesce(p.score,0) AS score
   FROM nova.empires e LEFT JOIN points p ON p.eid=e.id WHERE e.universe_id=p_universe
 )
 INSERT INTO nova.ranking_rows(universe_id,position,empire_name,race_id,npc,score)
 SELECT p_universe,position,name,race_id,npc,score FROM ranked WHERE position<=100;
 SELECT count(*) INTO total FROM nova.empires WHERE universe_id=p_universe;
 INSERT INTO nova.ranking_meta(universe_id,snapshot_at,empire_count) VALUES(p_universe,seen,total)
 ON CONFLICT(universe_id) DO UPDATE SET snapshot_at=EXCLUDED.snapshot_at,empire_count=EXCLUDED.empire_count;
 RETURN true;
END $$;
CREATE FUNCTION nova.refresh_due_ranking() RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE u bigint;
BEGIN
 SELECT v.id INTO u FROM nova.universes v LEFT JOIN nova.ranking_meta m ON m.universe_id=v.id
 WHERE v.state='open' AND (m.snapshot_at IS NULL OR m.snapshot_at<=statement_timestamp()-interval '5 minutes')
 ORDER BY m.snapshot_at NULLS FIRST,v.id LIMIT 1;
 IF NOT FOUND THEN RETURN false; END IF;
 RETURN nova.refresh_ranking(u);
END $$;
CREATE FUNCTION nova.read_ranking(p_universe bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('snapshotAt',m.snapshot_at,'empireCount',coalesce(m.empire_count,0),
 'ready',m.snapshot_at IS NOT NULL,'entries',coalesce((SELECT jsonb_agg(jsonb_build_object('position',r.position,'name',r.empire_name,'raceId',r.race_id,'npc',r.npc,'score',r.score::text) ORDER BY r.position)
 FROM nova.ranking_rows r WHERE r.universe_id=v.id),'[]'::jsonb))
 FROM nova.universes v LEFT JOIN nova.ranking_meta m ON m.universe_id=v.id WHERE v.id=p_universe AND v.state='open'
$$;
REVOKE EXECUTE ON FUNCTION nova.refresh_ranking(bigint),nova.refresh_due_ranking(),nova.read_ranking(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.refresh_ranking(bigint),nova.refresh_due_ranking() TO nova_npc_worker;
GRANT EXECUTE ON FUNCTION nova.read_ranking(bigint) TO nova_onboarding;
COMMIT;
