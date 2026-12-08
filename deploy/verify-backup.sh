#!/usr/bin/env bash
# Restore only into a NEW disposable database on the same isolated cluster.
set -euo pipefail
file="${1:?Usage: verify-backup.sh path/to/nova.dump}"
[[ -f "$file" && -f "$file.sha256" ]] || exit 1
(cd "$(dirname "$file")" && sha256sum -c "$(basename "$file").sha256")
db="nova_restore_$(date +%s)_$$"
createdb "$db"
trap 'dropdb --if-exists "$db"' EXIT
pg_restore --exit-on-error --single-transaction --dbname="$db" "$file"
psql -X -v ON_ERROR_STOP=1 --dbname="$db" -c 'SELECT count(*) AS races FROM nova.races' -c 'SELECT count(*) AS planets FROM nova.planets' -c 'SELECT count(*) AS empires FROM nova.empires'
echo 'Restore rehearsal completed; disposable database will be deleted.'
