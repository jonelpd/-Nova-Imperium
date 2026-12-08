-- Development-only barter market. Homeworld settlement avoids ownership transfer.
BEGIN;
CREATE TABLE nova.market_offers (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), universe_id bigint NOT NULL,
 seller_id uuid NOT NULL, seller_planet bigint NOT NULL,
 give_resource text NOT NULL CHECK(give_resource IN ('metal','cristal','hidrogeno')),
 want_resource text NOT NULL CHECK(want_resource IN ('metal','cristal','hidrogeno')),
 give_amount integer NOT NULL CHECK(give_amount BETWEEN 1 AND 100000),
 want_amount integer NOT NULL CHECK(want_amount BETWEEN 1 AND 100000),
 state text NOT NULL DEFAULT 'open' CHECK(state IN ('open','filled','cancelled')),
 buyer_id uuid, created_at timestamptz NOT NULL DEFAULT clock_timestamp(), closed_at timestamptz,
 FOREIGN KEY(universe_id,seller_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(universe_id,buyer_id) REFERENCES nova.empires(universe_id,id),
 FOREIGN KEY(universe_id,seller_planet) REFERENCES nova.planets(universe_id,id),
 CHECK(give_resource<>want_resource),
 CHECK((state='filled' AND buyer_id IS NOT NULL AND buyer_id<>seller_id) OR (state<>'filled' AND buyer_id IS NULL)),
 CHECK((state='open')=(closed_at IS NULL))
);
CREATE INDEX market_open ON nova.market_offers(universe_id,created_at,id) WHERE state='open';
CREATE INDEX market_seller ON nova.market_offers(seller_id) WHERE state='open';
ALTER TABLE nova.market_offers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON nova.market_offers FROM PUBLIC;

-- Internal helpers, not callable by API. All calls run inside the same
-- transaction as their caller and must hold the empire mutation locks.
CREATE FUNCTION nova.market_actor(p_empire uuid) RETURNS nova.empires
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE e nova.empires;
BEGIN
 SELECT * INTO e FROM nova.empires WHERE id=p_empire AND NOT npc AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Empire not found'; END IF;
 RETURN e;
END $$;
CREATE FUNCTION nova.market_lock(p_empire uuid) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
BEGIN
 IF NOT pg_try_advisory_xact_lock(hashtextextended('nova-mutate:'||p_empire::text,0)) THEN RAISE EXCEPTION 'Market contention' USING ERRCODE='40001'; END IF;
END $$;
CREATE FUNCTION nova.market_sync(p_empire uuid,p_account uuid,p_cutoff timestamptz) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE saved text:=coalesce(current_setting('nova.account_id',true),'');
BEGIN
 PERFORM set_config('nova.account_id',p_account::text,true);
 IF nova.attack_barrier(p_empire,p_cutoff) THEN RAISE EXCEPTION 'Battle pending' USING ERRCODE='40001'; END IF;
 PERFORM nova.sync_until(p_empire,p_cutoff);
 PERFORM set_config('nova.account_id',saved,true);
END $$;
-- One balance settlement. Negative delta spends, positive delta credits.
-- Check capacity for received resources only; pre-existing excess is preserved.
CREATE FUNCTION nova.market_balance(p_planet bigint,p_at timestamptz,p_m bigint,p_c bigint,p_h bigint) RETURNS void
LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $$
DECLARE b record;
BEGIN
 PERFORM 1 FROM nova.economy a WHERE a.planet_id=p_planet AND a.calculated_at<=p_at FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Invalid market chronology'; END IF;
 SELECT * INTO STRICT b FROM nova.project_economy(p_planet,p_at);
 IF least(b.metal+p_m,b.crystal+p_c,b.hydrogen+p_h)<0 THEN RAISE EXCEPTION 'Insufficient resources'; END IF;
 IF (p_m>0 AND b.metal+p_m>b.storage_capacity) OR (p_c>0 AND b.crystal+p_c>b.storage_capacity) OR (p_h>0 AND b.hydrogen+p_h>b.storage_capacity) THEN RAISE EXCEPTION 'Market storage full'; END IF;
 UPDATE nova.economy SET metal=b.metal+p_m,crystal=b.crystal+p_c,hydrogen=b.hydrogen+p_h,calculated_at=p_at WHERE planet_id=p_planet;
END $$;
CREATE FUNCTION nova.create_market_offer(p_empire uuid,p_request uuid,p_give text,p_give_n integer,p_want text,p_want_n integer) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; prev record; pid bigint; t timestamptz; oid uuid; data jsonb; out_data jsonb;
BEGIN
 e:=nova.market_actor(p_empire);
 IF p_request IS NULL OR p_give IS NULL OR p_want IS NULL OR p_give NOT IN ('metal','cristal','hidrogeno') OR p_want NOT IN ('metal','cristal','hidrogeno') OR p_give=p_want OR p_give_n IS NULL OR p_want_n IS NULL OR p_give_n NOT BETWEEN 1 AND 100000 OR p_want_n NOT BETWEEN 1 AND 100000 THEN RAISE EXCEPTION 'Invalid offer'; END IF;
 PERFORM nova.market_lock(p_empire);
 data:=jsonb_build_object('giveResource',p_give,'giveAmount',p_give_n,'wantResource',p_want,'wantAmount',p_want_n);
 SELECT c.kind,c.request,c.result INTO prev FROM nova.commands c WHERE c.empire_id=p_empire AND c.request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'market_create' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=e.universe_id AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 IF (SELECT count(*) FROM nova.market_offers WHERE seller_id=p_empire AND state='open')>=10 THEN RAISE EXCEPTION 'Offer limit'; END IF;
 SELECT id INTO STRICT pid FROM nova.planets WHERE owner_id=p_empire AND universe_id=e.universe_id AND homeworld;
 t:=clock_timestamp();
 PERFORM nova.market_sync(p_empire,e.account_id,t);
 PERFORM nova.market_balance(pid,t,CASE WHEN p_give='metal' THEN -p_give_n ELSE 0 END,CASE WHEN p_give='cristal' THEN -p_give_n ELSE 0 END,CASE WHEN p_give='hidrogeno' THEN -p_give_n ELSE 0 END);
 INSERT INTO nova.market_offers(universe_id,seller_id,seller_planet,give_resource,give_amount,want_resource,want_amount)
 VALUES(e.universe_id,p_empire,pid,p_give,p_give_n,p_want,p_want_n) RETURNING id INTO oid;
 out_data:=data||jsonb_build_object('offerId',oid,'state','open');
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(e.universe_id,p_empire,p_request,'market_create',data,out_data);
 RETURN out_data;
END $$;
CREATE FUNCTION nova.accept_market_offer(p_empire uuid,p_request uuid,p_offer uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; seller nova.empires; o nova.market_offers; prev record; pid bigint; t timestamptz; data jsonb; out_data jsonb;
BEGIN
 e:=nova.market_actor(p_empire);
 IF p_request IS NULL OR p_offer IS NULL THEN RAISE EXCEPTION 'Invalid offer'; END IF;
 SELECT * INTO o FROM nova.market_offers WHERE id=p_offer AND universe_id=e.universe_id;
 IF NOT FOUND OR o.seller_id=p_empire THEN RAISE EXCEPTION 'Offer not found'; END IF;
 -- Stable lock order for reciprocal trades; try-lock avoids deadlocks with PvP.
 PERFORM nova.market_lock(least(p_empire,o.seller_id));
 PERFORM nova.market_lock(greatest(p_empire,o.seller_id));
 data:=jsonb_build_object('offerId',p_offer);
 SELECT c.kind,c.request,c.result INTO prev FROM nova.commands c WHERE c.empire_id=p_empire AND c.request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'market_accept' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 SELECT * INTO STRICT o FROM nova.market_offers WHERE id=p_offer FOR UPDATE;
 IF o.state<>'open' THEN RAISE EXCEPTION 'Offer closed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.universes WHERE id=e.universe_id AND state='open') THEN RAISE EXCEPTION 'Universe not open'; END IF;
 SELECT * INTO STRICT seller FROM nova.empires WHERE id=o.seller_id AND universe_id=e.universe_id AND NOT npc;
 IF NOT EXISTS(SELECT 1 FROM nova.planets WHERE id=o.seller_planet AND owner_id=seller.id AND homeworld) THEN RAISE EXCEPTION 'Offer unavailable'; END IF;
 SELECT id INTO STRICT pid FROM nova.planets WHERE owner_id=p_empire AND universe_id=e.universe_id AND homeworld;
 t:=clock_timestamp();
 PERFORM nova.market_sync(p_empire,e.account_id,t);
 PERFORM nova.market_sync(seller.id,seller.account_id,t);
 PERFORM nova.market_balance(pid,t,
   CASE WHEN o.give_resource='metal' THEN o.give_amount WHEN o.want_resource='metal' THEN -o.want_amount ELSE 0 END,
   CASE WHEN o.give_resource='cristal' THEN o.give_amount WHEN o.want_resource='cristal' THEN -o.want_amount ELSE 0 END,
   CASE WHEN o.give_resource='hidrogeno' THEN o.give_amount WHEN o.want_resource='hidrogeno' THEN -o.want_amount ELSE 0 END);
 PERFORM nova.market_balance(o.seller_planet,t,CASE WHEN o.want_resource='metal' THEN o.want_amount ELSE 0 END,CASE WHEN o.want_resource='cristal' THEN o.want_amount ELSE 0 END,CASE WHEN o.want_resource='hidrogeno' THEN o.want_amount ELSE 0 END);
 UPDATE nova.market_offers SET state='filled',buyer_id=p_empire,closed_at=t WHERE id=p_offer;
 out_data:=data||jsonb_build_object('state','filled','giveResource',o.give_resource,'giveAmount',o.give_amount,'wantResource',o.want_resource,'wantAmount',o.want_amount);
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(e.universe_id,p_empire,p_request,'market_accept',data,out_data);
 INSERT INTO nova.reports(universe_id,empire_id,payload,created_at) VALUES(e.universe_id,p_empire,out_data||jsonb_build_object('kind','trade','side','buyer'),t),(e.universe_id,seller.id,out_data||jsonb_build_object('kind','trade','side','seller'),t);
 RETURN out_data;
END $$;
CREATE FUNCTION nova.cancel_market_offer(p_empire uuid,p_request uuid,p_offer uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e nova.empires; o nova.market_offers; prev record; data jsonb; out_data jsonb; t timestamptz;
BEGIN
 e:=nova.market_actor(p_empire);
 IF p_request IS NULL OR p_offer IS NULL THEN RAISE EXCEPTION 'Invalid offer'; END IF;
 PERFORM nova.market_lock(p_empire);
 data:=jsonb_build_object('offerId',p_offer);
 SELECT c.kind,c.request,c.result INTO prev FROM nova.commands c WHERE c.empire_id=p_empire AND c.request_id=p_request;
 IF FOUND THEN
   IF prev.kind<>'market_cancel' OR prev.request<>data THEN RAISE EXCEPTION 'Request conflict'; END IF;
   RETURN prev.result;
 END IF;
 SELECT * INTO o FROM nova.market_offers WHERE id=p_offer AND seller_id=p_empire AND universe_id=e.universe_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Offer not found'; END IF;
 IF o.state<>'open' THEN RAISE EXCEPTION 'Offer closed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM nova.planets WHERE id=o.seller_planet AND owner_id=p_empire AND homeworld) THEN RAISE EXCEPTION 'Offer unavailable'; END IF;
 t:=clock_timestamp();
 PERFORM nova.market_sync(p_empire,e.account_id,t);
 PERFORM nova.market_balance(o.seller_planet,t,CASE WHEN o.give_resource='metal' THEN o.give_amount ELSE 0 END,CASE WHEN o.give_resource='cristal' THEN o.give_amount ELSE 0 END,CASE WHEN o.give_resource='hidrogeno' THEN o.give_amount ELSE 0 END);
 UPDATE nova.market_offers SET state='cancelled',closed_at=t WHERE id=p_offer;
 out_data:=data||jsonb_build_object('state','cancelled');
 INSERT INTO nova.commands(universe_id,empire_id,request_id,kind,request,result) VALUES(e.universe_id,p_empire,p_request,'market_cancel',data,out_data);
 RETURN out_data;
END $$;
CREATE FUNCTION nova.read_market(p_universe bigint) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT jsonb_build_object('offers',coalesce((SELECT jsonb_agg(q ORDER BY q."createdAt",q."offerId") FROM
 (SELECT o.id AS "offerId",e.name AS seller,e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid AS own,
 o.give_resource AS "giveResource",o.give_amount AS "giveAmount",o.want_resource AS "wantResource",o.want_amount AS "wantAmount",o.created_at AS "createdAt"
 FROM nova.market_offers o JOIN nova.empires e ON e.id=o.seller_id WHERE o.universe_id=p_universe AND o.state='open' ORDER BY o.created_at,o.id LIMIT 100) q),'[]'::jsonb))
 WHERE EXISTS(SELECT 1 FROM nova.universes v WHERE v.id=p_universe AND v.state='open')
 AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.universe_id=p_universe AND NOT e.npc AND e.account_id=nullif(current_setting('nova.account_id',true),'')::uuid)
$$;
REVOKE EXECUTE ON FUNCTION nova.market_actor(uuid),nova.market_lock(uuid),nova.market_sync(uuid,uuid,timestamptz),nova.market_balance(bigint,timestamptz,bigint,bigint,bigint),nova.create_market_offer(uuid,uuid,text,integer,text,integer),nova.accept_market_offer(uuid,uuid,uuid),nova.cancel_market_offer(uuid,uuid,uuid),nova.read_market(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION nova.create_market_offer(uuid,uuid,text,integer,text,integer),nova.accept_market_offer(uuid,uuid,uuid),nova.cancel_market_offer(uuid,uuid,uuid),nova.read_market(bigint) TO nova_onboarding;
COMMIT;
