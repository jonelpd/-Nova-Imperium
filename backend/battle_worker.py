"""Dedicated battle worker functions; only server-sourced inputs."""
import logging
import psycopg
from psycopg.types.json import Jsonb
from combat import Force,resolve_battle

def _tech(raw):
    """Instantánea de tecnologías: lista antigua (nivel 1) o {tecnología: nivel} desde Alpha 1.3."""
    return dict(raw) if isinstance(raw,dict) else frozenset(raw)
log=logging.getLogger("nova.battle")

def process_due(factory,limit=32):
    with factory() as conn:
        conn.execute("SET LOCAL ROLE nova_battle_worker")
        due=conn.execute("SELECT * FROM nova.due_attacks(%s)",(limit,)).fetchall()
    completed=0
    for row in due:
        try:
            with factory() as conn:
                conn.execute("SET LOCAL ROLE nova_battle_worker")
                args=(row["empire_id"],row["mission_id"])
                snap=conn.execute("SELECT nova.prepare_attack(%s,%s) AS snapshot",args).fetchone()["snapshot"]
                if snap is None: continue
                result={} if snap["cancelled"] else resolve_battle(Force(snap["attacker"],snap["attackerRace"],_tech(snap["attackerTech"])),Force(snap["defender"],snap["defenderRace"],_tech(snap["defenderTech"])))
                done=conn.execute("SELECT nova.finish_attack(%s,%s,%s) AS done",args+(Jsonb(result),)).fetchone()["done"]
            completed+=int(done)
        except (psycopg.Error,ValueError) as exc:
            log.warning("Battle retry: %s (%s)",row["mission_id"],getattr(exc,"sqlstate",None))
    return completed
