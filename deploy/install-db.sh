#!/usr/bin/env bash
# Run only on a fresh dedicated PostgreSQL cluster/database as administrator.
set -euo pipefail
cd "$(dirname "$0")/.."
PSQL=(psql -X -v ON_ERROR_STOP=1)
if [[ "$("${PSQL[@]}" -Atc 'SELECT current_database()')" != nova_imperium ]]; then
 echo 'Refusing database other than nova_imperium' >&2; exit 1
fi
if [[ "$("${PSQL[@]}" -Atc "SELECT count(*) FROM pg_namespace WHERE nspname='nova'")" != 0 ]] || [[ "$("${PSQL[@]}" -Atc "SELECT count(*) FROM pg_roles WHERE rolname IN ('nova_onboarding','nova_event_scan','nova_battle_worker','nova_npc_worker','nova_api','nova_worker')")" != 0 ]]; then
 echo 'Existing Nova schema or roles: stop and review migrations; no destructive retry.' >&2; exit 1
fi
if [[ "$("${PSQL[@]}" -Atc "SELECT current_setting('server_version_num')::int >= 160000")" != t ]]; then
 echo 'PostgreSQL 16 or newer required' >&2; exit 1
fi
for file in schema.sql onboarding-role.sql economy.sql construction.sql worker-role.sql research.sql shipyard.sql transport.sql colonization.sql espionage.sql attacks.sql loot.sql conquest.sql npc.sql expansion-ranking.sql market.sql alliances.sql diplomacy.sql audit-hardening.sql fleet-view.sql debris.sql races-units.sql races-tiers.sql research-levels.sql expeditions.sql tutorial.sql moons.sql messages.sql; do
 "${PSQL[@]}" -f "backend/$file"
done
"${PSQL[@]}" -f deploy/runtime-roles.sql
echo 'Schema and service roles installed. No universe has been opened.'
