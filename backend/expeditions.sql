-- Alpha 1.5 · Expediciones al espacio profundo (posición 16 de un sistema, como en OGame).
-- Instalar después de research-levels.sql.
--
-- Una flota viaja al vacío, explora 1-3 turnos y vuelve con lo que encuentre. El resultado se decide
-- al terminar la exploración (no al enviarla), así que no puede preverse eligiendo el identificador
-- de la orden. Resultados: nada, recursos, reliquia, naves abandonadas, retraso, regreso anticipado,
-- piratas, flota alienígena o agujero negro (este último solo en exploraciones de 2 o 3 turnos).
BEGIN;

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
COMMIT;
