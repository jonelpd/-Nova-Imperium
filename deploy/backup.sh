#!/usr/bin/env bash
# Run as postgres or dedicated trusted backup operator on the local server.
set -euo pipefail
# Match PostgreSQL server major version, not the default client on PATH.
export PATH="/usr/lib/postgresql/16/bin:$PATH"
for cmd in pg_dump pg_restore; do
  [[ "$("$cmd" --version)" =~ PostgreSQL\)\ 16\. ]] || { echo 'PostgreSQL 16 client required' >&2; exit 1; }
done
umask 077
dir="${NOVA_BACKUP_DIR:-/var/backups/nova-imperium}"
[[ -d "$dir" && -w "$dir" ]] || { echo 'Backup directory missing or not writable' >&2; exit 1; }
export PGDATABASE=nova_imperium
stamp="$(date -u +%Y%m%dT%H%M%SZ)"
file="$dir/nova-$stamp.dump"
[[ ! -e "$file" ]] || { echo 'Backup timestamp collision' >&2; exit 1; }
tmp="$(mktemp "$dir/.nova-XXXXXX")"
trap 'rm -f -- "$tmp"' EXIT
pg_dump --format=custom --compress=6 --file="$tmp"
pg_restore --list "$tmp" >/dev/null
# Atomic publication; no retention/deletion before a verified dump.
mv -n -- "$tmp" "$file"
[[ ! -e "$tmp" ]] || exit 1
(cd "$dir" && sha256sum "$(basename "$file")" > "$(basename "$file").sha256")
echo "Backup: $file"
