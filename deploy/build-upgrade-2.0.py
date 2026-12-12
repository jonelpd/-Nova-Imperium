"""Genera deploy/upgrade-2.0.sql: migraciones posteriores a Alpha 1.8 en una sola transacción,
con comprobaciones previas y finales. Requiere que la base ya tenga Alpha 1.8 (upgrade-1.8.sql).

Uso: python3 deploy/build-upgrade-2.0.py   (el archivo generado se versiona en el repositorio)
"""
import hashlib
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
MIGRATIONS = ["messages"]

GUARD = r"""-- Nova Imperium · actualización de la base privada a Alpha 2.0 (generado por deploy/build-upgrade-2.0.py; no editar a mano).
-- Ejecutar UNA vez, como administrador, con: psql -X -v ON_ERROR_STOP=1 --single-transaction -d nova_imperium -f deploy/upgrade-2.0.sql
-- Si cualquier comprobación falla, la transacción se revierte entera y la base queda como estaba.
DO $$
BEGIN
 IF current_database() <> 'nova_imperium' OR current_setting('server_version_num')::int < 160000 THEN RAISE EXCEPTION 'Wrong database/version'; END IF;
 IF to_regclass('nova.moons') IS NULL OR to_regclass('nova.tutorial_claims') IS NULL THEN RAISE EXCEPTION 'Falta Alpha 1.8: aplicar antes upgrade-1.8.sql'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nova_onboarding') OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nova_api') THEN RAISE EXCEPTION 'Faltan los roles de servicio'; END IF;
 IF to_regclass('nova.messages') IS NOT NULL OR to_regclass('nova.message_blocks') IS NOT NULL OR to_regproc('nova.send_message') IS NOT NULL
 THEN RAISE EXCEPTION 'Actualización ya aplicada total o parcialmente: revisar a mano, no repetir'; END IF;
END $$;
CREATE TEMP TABLE nova_upgrade_before ON COMMIT DROP AS
 SELECT (SELECT count(*) FROM nova.planets) planets,(SELECT count(*) FROM nova.empires) empires,
        (SELECT string_agg(slug||'='||state,',' ORDER BY slug) FROM nova.universes) universes,
        (SELECT string_agg(id||'='||enabled,',' ORDER BY id) FROM nova.races) races;
"""

FINISH = r"""
DO $$
DECLARE b record;
BEGIN
 SELECT * INTO b FROM nova_upgrade_before;
 IF (SELECT count(*) FROM nova.planets)<>b.planets OR (SELECT count(*) FROM nova.empires)<>b.empires THEN RAISE EXCEPTION 'Planetas o imperios cambiados por la actualización'; END IF;
 IF (SELECT string_agg(slug||'='||state,',' ORDER BY slug) FROM nova.universes) IS DISTINCT FROM b.universes THEN RAISE EXCEPTION 'Estado de universos cambiado'; END IF;
 IF (SELECT string_agg(id||'='||enabled,',' ORDER BY id) FROM nova.races) IS DISTINCT FROM b.races THEN RAISE EXCEPTION 'Razas habilitadas cambiadas'; END IF;
 IF to_regclass('nova.messages') IS NULL OR to_regproc('nova.message_summary') IS NULL THEN RAISE EXCEPTION 'Actualización incompleta'; END IF;
 IF NOT has_function_privilege('nova_api','nova.message_summary(uuid)','EXECUTE') THEN RAISE EXCEPTION 'La API no puede usar la mensajería'; END IF;
 RAISE NOTICE 'Alpha 2.0 aplicada: % planetas, % imperios, universos %, razas %',b.planets,b.empires,b.universes,b.races;
END $$;
"""


def main():
    parts = [GUARD]
    for name in MIGRATIONS:
        sql = (ROOT / "backend" / f"{name}.sql").read_text(encoding="utf-8")
        begins = len(re.findall(r"(?m)^BEGIN;\r?$", sql))
        commits = len(re.findall(r"(?m)^COMMIT;\r?$", sql))
        if (begins, commits) not in ((0, 0), (1, 1)):
            raise SystemExit(f"Transacción inesperada en {name}.sql")
        parts.append(f"\n-- ===== backend/{name}.sql =====\n" + re.sub(r"(?m)^(BEGIN|COMMIT);\r?$", "", sql))
    parts.append(FINISH)
    out = ROOT / "deploy" / "upgrade-2.0.sql"
    out.write_text("".join(parts), encoding="utf-8")
    print(f"{out.relative_to(ROOT)}: {out.stat().st_size} bytes · sha256 {hashlib.sha256(out.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
