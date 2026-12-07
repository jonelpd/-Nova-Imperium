-- Development only. Run after construction.sql.
BEGIN;
CREATE ROLE nova_event_scan NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS;
GRANT USAGE ON SCHEMA nova TO nova_event_scan;
GRANT SELECT(id,empire_id,universe_id,kind,due_at,completed_at) ON nova.events TO nova_event_scan;
GRANT SELECT(id,universe_id,account_id,npc) ON nova.empires TO nova_event_scan;
CREATE POLICY worker_due_scan ON nova.events FOR SELECT TO nova_event_scan
 USING (kind='build' AND completed_at IS NULL AND due_at<=statement_timestamp());
CREATE POLICY worker_human_accounts ON nova.empires FOR SELECT TO nova_event_scan USING (NOT npc AND account_id IS NOT NULL);
COMMIT;
-- A dedicated NOINHERIT LOGIN must be provisioned outside Git with membership
-- of both nova_event_scan and nova_onboarding, SET ROLE allowed.
-- Never use database owner or expose worker credentials to a browser.
