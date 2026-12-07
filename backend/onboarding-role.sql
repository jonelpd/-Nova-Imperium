-- Run only as database administrator after schema.sql. Assign membership to a
-- dedicated LOGIN role through secure deployment configuration, never the DB owner.
BEGIN;
CREATE ROLE nova_onboarding NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
GRANT USAGE ON SCHEMA nova TO nova_onboarding;
GRANT SELECT ON nova.races,nova.universes,nova.empires,nova.planets TO nova_onboarding;
GRANT INSERT(universe_id,account_id,race_id,name) ON nova.empires TO nova_onboarding;
GRANT UPDATE(owner_id,homeworld) ON nova.planets TO nova_onboarding;
GRANT INSERT(planet_id) ON nova.economy TO nova_onboarding;
GRANT INSERT(planet_id,building_id,level) ON nova.buildings TO nova_onboarding;
GRANT EXECUTE ON FUNCTION nova.found_empire(uuid,bigint,text,text) TO nova_onboarding;
GRANT SELECT ON nova.economy,nova.buildings TO nova_onboarding;
-- Transaction-local identity is set by the trusted API after authentication.
-- No grants to PUBLIC, anon or authenticated.
CREATE POLICY onboard_races ON nova.races FOR SELECT TO nova_onboarding USING (true);
CREATE POLICY onboard_universes ON nova.universes FOR SELECT TO nova_onboarding USING (true);
CREATE POLICY onboard_empires_read ON nova.empires FOR SELECT TO nova_onboarding USING (account_id=nullif(current_setting('nova.account_id',true),'')::uuid AND NOT npc);
CREATE POLICY onboard_empires_insert ON nova.empires FOR INSERT TO nova_onboarding WITH CHECK (NOT npc AND account_id=nullif(current_setting('nova.account_id',true),'')::uuid);
CREATE POLICY onboard_planets_read ON nova.planets FOR SELECT TO nova_onboarding USING (true);
CREATE POLICY onboard_planets_claim ON nova.planets FOR UPDATE TO nova_onboarding USING (owner_id IS NULL AND planet_type='Terrestre') WITH CHECK (homeworld AND planet_type='Terrestre' AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=owner_id AND e.universe_id=planets.universe_id));
CREATE POLICY onboard_economy ON nova.economy FOR INSERT TO nova_onboarding WITH CHECK (EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=planet_id AND p.homeworld AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p.owner_id AND e.universe_id=p.universe_id)));
CREATE POLICY onboard_buildings ON nova.buildings FOR INSERT TO nova_onboarding WITH CHECK (level=1 AND building_id IN ('metal','cristal','hidrogeno','solar') AND EXISTS(SELECT 1 FROM nova.planets p WHERE p.id=planet_id AND p.homeworld AND EXISTS(SELECT 1 FROM nova.empires e WHERE e.id=p.owner_id AND e.universe_id=p.universe_id)));
CREATE POLICY onboard_economy_read ON nova.economy FOR SELECT TO nova_onboarding USING (EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
CREATE POLICY onboard_buildings_read ON nova.buildings FOR SELECT TO nova_onboarding USING (EXISTS(SELECT 1 FROM nova.planets p JOIN nova.empires e ON e.id=p.owner_id AND e.universe_id=p.universe_id WHERE p.id=planet_id));
COMMIT;
