"""Security regression checks, isolated PostgreSQL only."""
import io
import unittest
import uuid
import psycopg
from test_onboarding import URL,request
from api import read_json,ApiError

class AuditTests(unittest.TestCase):
    def test_strict_json(self):
        for raw in (b'{"kind":"build","kind":"attack"}',b'{"fleet":{"caza":1,"caza":2}}',b'{"value":NaN}',b'{"value":Infinity}',b'{"value":-Infinity}',b'\xff',b'['*1500+b']'*1500):
            with self.subTest(raw=raw[:80]):
                with self.assertRaises(ApiError) as err:
                    read_json({"CONTENT_TYPE":"application/json","CONTENT_LENGTH":str(len(raw)),"wsgi.input":io.BytesIO(raw)})
                self.assertEqual(err.exception.status,400)
        with self.assertRaises(ApiError):
            read_json({"CONTENT_TYPE":"application/json","CONTENT_LENGTH":"10","wsgi.input":io.BytesIO(b'{}')})
        self.assertEqual(read_json({"CONTENT_TYPE":"application/json","CONTENT_LENGTH":"7","wsgi.input":io.BytesIO(b'{"x":1}')}),{"x":1})
    def test_future_cutoff_and_cross_account(self):
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-audit','CI Audit') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true WHERE id='aster'")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        status,data=request("POST","/v1/empires","alice",{"universeId":u,"raceId":"aster","name":"Audit Alice"})
        self.assertEqual(status,200,data)
        e=data["empire"]["empire_id"]
        with psycopg.connect(URL) as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            c.execute("SELECT set_config('nova.account_id','00000000-0000-4000-8000-000000000101',true)")
            with self.assertRaises(psycopg.errors.RaiseException) as err:
                c.execute("SELECT nova.sync_until(%s,clock_timestamp()+interval '1 day')",(e,))
            self.assertIn("Invalid synchronization cutoff",str(err.exception))
            c.rollback()
        with psycopg.connect(URL) as c:
            c.execute("SET LOCAL ROLE nova_onboarding")
            c.execute("SELECT set_config('nova.account_id','00000000-0000-4000-8000-000000000102',true)")
            with self.assertRaises(psycopg.errors.RaiseException):
                c.execute("SELECT nova.sync_until(%s,clock_timestamp())",(e,))
            c.rollback()
        self.assertEqual(request("GET",f"/v1/empires/{e}/state","alice")[0],200)
if __name__=="__main__":
    unittest.main(verbosity=2)
