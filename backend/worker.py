"""Autonomous construction worker. Run separately from the public WSGI API.
Only trusted, dedicated NOINHERIT database login. No HTTP endpoint.
"""
import logging
import os
import signal
import time
import threading
from battle_worker import process_due
from npc_worker import process_npcs
import psycopg
from psycopg.rows import dict_row

log=logging.getLogger("nova.worker")
def connect():
    return psycopg.connect(os.environ["NOVA_WORKER_DATABASE_URL"],row_factory=dict_row,
        connect_timeout=5,options="-c statement_timeout=10000 -c lock_timeout=3000")

def discover(conn, excluded, limit):
    conn.execute("SET LOCAL ROLE nova_event_scan")
    return conn.execute("""SELECT ev.empire_id,e.account_id,min(ev.due_at) AS first_due
       FROM nova.events ev JOIN nova.empires e ON e.id=ev.empire_id AND e.universe_id=ev.universe_id
       WHERE ev.kind IN ('build','research','manufacture','transport_arrival','transport_return','colonize_arrival','colonize_return','spy_arrival','spy_return','attack_return','recycle_arrival','recycle_return','expedition_event','expedition_return') AND ev.completed_at IS NULL AND ev.due_at<=statement_timestamp()
       AND NOT (ev.empire_id=ANY(%s::uuid[]))
       GROUP BY ev.empire_id,e.account_id ORDER BY min(ev.due_at),ev.empire_id LIMIT %s""",(list(excluded),limit)).fetchall()

def process(conn, empire_id, account_id):
    conn.execute("SET LOCAL ROLE nova_onboarding")
    conn.execute("SELECT set_config('nova.account_id',%s,true)",(str(account_id),))
    locked=conn.execute("SELECT pg_try_advisory_xact_lock(hashtextextended('nova-mutate:'||%s::text,0)) AS locked",(str(empire_id),)).fetchone()["locked"]
    if not locked:
        return False
    # Reuse the same lock and chronological transaction as the authenticated API.
    # No client request or user access token is required for a scheduled event.
    conn.execute("SELECT nova.sync_construction(%s)",(empire_id,))
    return True

class Worker:
    def __init__(self, factory=connect, batch=64):
        if not 1<=batch<=256:
            raise ValueError("Invalid batch")
        self.factory,self.batch=factory,batch
        self.retry={}
    def once(self):
        # Always drain accepted attacks, even when new launches are disabled.
        process_due(self.factory)
        process_npcs(self.factory,os.environ.get('NOVA_NPC_ENABLED')=='1')
        # Cached scores, at most one universe per pass.
        with self.factory() as conn:
            conn.execute("SET LOCAL ROLE nova_npc_worker")
            conn.execute("SELECT nova.refresh_due_ranking()")
        now=time.monotonic()
        self.retry={k:v for k,v in self.retry.items() if v>now}
        with self.factory() as conn:
            due=discover(conn,self.retry,self.batch)
        stats={"selected":len(due),"processed":0,"busy":0,"failed":0}
        for row in due:
            key=row["empire_id"]
            try:
                with self.factory() as conn:
                    processed=process(conn,key,row["account_id"])
                stats["processed" if processed else "busy"]+=1
                if not processed:
                    self.retry[key]=time.monotonic()+2
            except psycopg.Error as exc:
                # The connection context rolls back partial effects.
                self.retry[key]=time.monotonic()+30
                stats["failed"]+=1
                log.warning("Empire event retry: %s SQLSTATE=%s",key,exc.sqlstate)
        return stats

def main():
    logging.basicConfig(level=logging.INFO,format="%(asctime)s %(levelname)s %(message)s")
    stop=threading.Event()
    for sig in (signal.SIGINT,signal.SIGTERM):
        signal.signal(sig,lambda *_:stop.set())
    w=Worker()
    while not stop.is_set():
        try:
            stats=w.once()
            if stats["selected"]:
                log.info("Worker batch %s",stats)
            delay=0.25 if stats["selected"]==w.batch else 2
        except psycopg.Error as exc:
            log.warning("Worker database unavailable SQLSTATE=%s",exc.sqlstate)
            delay=10
        stop.wait(delay)

if __name__=="__main__":
    main()
