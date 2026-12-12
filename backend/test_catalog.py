import unittest
from test_onboarding import request
class CatalogTest(unittest.TestCase):
    def test_catalog(self):
        self.assertEqual(request("GET","/v1/catalog",None)[0],401)
        status,data=request("GET","/v1/catalog","alice")
        self.assertEqual(status,200,data)
        self.assertEqual(len(data["technologies"]),11)
        self.assertEqual(len(data["units"]),88)
        self.assertEqual(next(x for x in data["units"] if x["unit_id"]=="reciclador")["prerequisites"],["propulsion","ingenieria"])
        self.assertEqual(next(x for x in data["units"] if x["unit_id"]=="fragata")["prerequisites"],["armamento","blindaje"])
if __name__=="__main__":
    unittest.main(verbosity=2)
