"""Genera deploy/upgrade-1.8.sql: las 8 migraciones posteriores a la instalación de Northflank
(commit c547303) en una sola transacción, con comprobaciones previas y finales.

Uso: python3 deploy/build-upgrade.py   (el archivo generado se versiona en el repositorio)
"""
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
MIGRATIONS = ["fleet-view", "debris", "races-units", "races-tiers", "research-levels", "expeditions", "tutorial", "moons"]

GUARD = r"""-- Nova Imperium · actualización de la base privada a Alpha 1.8 (generado por deploy/build-upgrade.py; no editar a mano).
-- Ejecutar UNA vez, como administrador, con: psql -X -v ON_ERROR_STOP=1 --single-transaction -d nova_imperium -f deploy/upgrade-1.8.sql
-- Si cualquier comprobación falla, la transacción se revierte entera y la base queda como estaba.
DO $$
BEGIN
 IF current_database() <> 'nova_imperium' OR current_setting('server_version_num')::int < 160000 THEN RAISE EXCEPTION 'Wrong database/version'; END IF;
 IF to_regclass('nova.planets') IS NULL OR to_regclass('nova.events') IS NULL THEN RAISE EXCEPTION 'Base Nova no encontrada'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname IN ('nova_api')) OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='nova_worker') THEN RAISE EXCEPTION 'Faltan los roles de servicio'; END IF;
 -- Ninguna de las 8 migraciones debe estar aplicada (evita aplicar dos veces o sobre un estado parcial).
 IF EXISTS (SELECT 1 FROM pg_policy WHERE polrelid='nova.attacks'::regclass AND polname='attacks_defender_view')
   OR to_regclass('nova.debris_fields') IS NOT NULL
   OR to_regproc('nova.race_unit') IS NOT NULL OR to_regproc('nova.race_units') IS NOT NULL
   OR EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='nova' AND table_name='tech_catalog' AND column_name='max_level')
   OR to_regclass('nova.expeditions') IS NOT NULL OR to_regclass('nova.tutorial_claims') IS NOT NULL OR to_regclass('nova.moons') IS NOT NULL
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
 IF to_regclass('nova.moons') IS NULL OR to_regclass('nova.tutorial_claims') IS NULL OR to_regclass('nova.expeditions') IS NULL THEN RAISE EXCEPTION 'Actualización incompleta'; END IF;
 IF (SELECT count(*) FROM nova.unit_catalog)<88 THEN RAISE EXCEPTION 'Catálogo de unidades incompleto'; END IF;
 RAISE NOTICE 'Alpha 1.8 aplicada: % planetas, % imperios, universos %, razas %',b.planets,b.empires,b.universes,b.races;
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
    out = ROOT / "deploy" / "upgrade-1.8.sql"
    out.write_text("".join(parts), encoding="utf-8")
    print(f"{out.relative_to(ROOT)}: {out.stat().st_size} bytes")


if __name__ == "__main__":
    main()
