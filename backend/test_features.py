import os
import unittest
from unittest.mock import patch
from test_onboarding import request
class FeatureTest(unittest.TestCase):
    def test_features(self):
        self.assertEqual(request("GET","/v1/features",None)[0],401)
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"0","NOVA_CONQUEST_ENABLED":"1","NOVA_MARKET_ENABLED":"0","NOVA_ALLIANCE_ENABLED":"0","NOVA_DIPLOMACY_ENABLED":"0"}):
            self.assertEqual(request("GET","/v1/features","alice"),(200,{"pvp":False,"conquest":False,"market":False,"alliance":False,"diplomacy":False}))
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1","NOVA_CONQUEST_ENABLED":"1","NOVA_MARKET_ENABLED":"1","NOVA_ALLIANCE_ENABLED":"1","NOVA_DIPLOMACY_ENABLED":"1"}):
            self.assertEqual(request("GET","/v1/features","alice"),(200,{"pvp":True,"conquest":True,"market":True,"alliance":True,"diplomacy":True}))
if __name__=="__main__":
    unittest.main(verbosity=2)
