"""Bounded autonomous NPC decision scheduler. No external AI or API costs."""
import logging
import psycopg
log=logging.getLogger("nova.npc")

def process_npcs(factory,enabled=False,limit=32):
    with factory() as conn:
        conn.execute("SET LOCAL ROLE nova_npc_worker")
        due=conn.execute("SELECT * FROM nova.due_npcs(%s)",(limit,)).fetchall()
    processed=0
    for row in due:
        try:
            with factory() as conn:
                conn.execute("SET LOCAL ROLE nova_npc_worker")
                result=conn.execute("SELECT nova.npc_step(%s,%s) AS result",(row["empire_id"],enabled)).fetchone()["result"]
            processed+=int(result["status"] not in ("busy","not_due"))
        except psycopg.Error as exc:
            log.warning("NPC retry %s SQLSTATE=%s",row["empire_id"],exc.sqlstate)
    return processed
