"""Naves e instalaciones propias de cada raza: catálogo, mecánicas, equilibrio e integración. Solo BD desechable."""
import os
import unittest
import uuid
import psycopg
from psycopg.rows import dict_row
from unittest.mock import patch
from test_onboarding import URL,request
from battle_worker import process_due
from combat import CATALOG,Force,resolve_battle
from race_catalog import CAT,ROLES
import balance_sim

class RaceCatalogTests(unittest.TestCase):
    def test_catalog_matches_engine_and_database(self):
        with psycopg.connect(URL,row_factory=dict_row) as c:
            db={r["unit_id"]:r for r in c.execute("SELECT * FROM nova.unit_catalog").fetchall()}
        self.assertEqual(len(db),88)
        for race,units in CAT.items():
            self.assertEqual(len(units),len(ROLES))
            for role,(uid,name,yard,m,cr,h,sec,a,hu,sh,cargo) in zip(ROLES,units):
                row=db[uid]
                self.assertEqual((row["max_per_empire"],row["max_per_planet"]),(1 if role=="insignia" else None,1 if role=="defensa_escudo_mayor" else None))
                self.assertEqual((row["race_id"],row["role"],row["name"],row["yard"],row["metal"],row["crystal"],row["hydrogen"],row["seconds"],row["attack"],row["hull"],row["shield"],row["cargo"]),(race,role,name,yard,m,cr,h,sec,a,hu,sh,cargo))
                self.assertEqual(CATALOG[uid][1:],(a,hu,sh))
                self.assertEqual(CATALOG[uid][0],"defense" if role.startswith("defensa") else "ship")

    def test_balance_within_band(self):
        for band,table in balance_sim.table().items():
            for race,eff in table.items():
                self.assertTrue(0.85<=eff<=1.16,(band,race,eff))
        for race,m in balance_sim.flagship().items():
            self.assertTrue(1.15<=m<=1.6,(race,m))   # decisiva, pero cae ante una flota ~1,3 veces su coste

    def test_tier_ladder(self):
        from race_catalog import MILITARY,DEFENSE
        for race,units in CAT.items():
            by={role:u for role,u in zip(ROLES,units)}
            self.assertEqual(len(units),22)
            cost=[sum(by[r][3:6]) for r in MILITARY]
            yards=[by[r][2] for r in MILITARY]
            self.assertEqual(len(MILITARY),10); self.assertEqual(len(DEFENSE),8)
            # cada escalón de línea (salvo apoyo táctico 2-3) es más caro y se desbloquea igual o más tarde
            line=[MILITARY.index(r) for r in ("ligera","pesada","destructor","crucero","crucero_batalla","acorazado","dreadnought","insignia")]
            self.assertEqual([cost[i] for i in line],sorted(cost[i] for i in line))
            self.assertEqual([yards[i] for i in line],sorted(yards[i] for i in line))
            self.assertEqual(yards,sorted(yards))   # la escalera siempre sube con el astillero

    def test_racial_mechanics(self):
        tech=frozenset()
        # Penetración Nexari: el mismo daño contra escudos pesados causa más bajas.
        target={"campo-contencion":20}
        normal=resolve_battle(Force({"centinela":30},"aster",tech),Force(target,"aster",tech))
        piercing=resolve_battle(Force({"centinela":30},"nexari",tech),Force(target,"aster",tech))
        self.assertGreater(sum(piercing["defender"]["losses"].values()),sum(normal["defender"]["losses"].values()))
        # Regeneración Khar'Zul: el Leviatán aguanta más rondas que sin regenerar.
        import combat
        regen=resolve_battle(Force({"interceptor":60},"aster",tech),Force({"leviatan":20},"kharzul",tech))
        saved=dict(combat.REGENERATION); combat.REGENERATION.clear()
        try: plain=resolve_battle(Force({"interceptor":60},"aster",tech),Force({"leviatan":20},"kharzul",tech))
        finally: combat.REGENERATION.update(saved)
        self.assertGreaterEqual(sum(regen["defender"]["survivors"].values()),sum(plain["defender"]["survivors"].values()))
        self.assertGreater(sum(regen["attacker"]["losses"].values())+sum(regen["defender"]["survivors"].values()),sum(plain["attacker"]["losses"].values())+sum(plain["defender"]["survivors"].values())-1)

    def test_missions_use_race_roles(self):
        factory=lambda:psycopg.connect(URL,row_factory=dict_row)
        with psycopg.connect(URL) as c:
            u=c.execute("INSERT INTO nova.universes(slug,name) VALUES('ci-races','CI razas') RETURNING id").fetchone()[0]
            c.execute("SELECT nova.seed_universe(%s)",(u,))
            c.execute("UPDATE nova.races SET enabled=true")
            c.execute("UPDATE nova.universes SET state='open' WHERE id=%s",(u,))
        e={}
        for token,race in (("load-91","veyrathi"),("load-92","kharzul")):
            status,data=request("POST","/v1/empires",token,{"universeId":u,"raceId":race,"name":"Raza "+race})
            self.assertEqual(status,200,data); e[race]=data["empire"]
        v,k=e["veyrathi"],e["kharzul"]
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.inventory VALUES(%s,'eco-prismatico',3),(%s,'sonda',3),(%s,'enjambre',40),(%s,'portador',2),(%s,'caza',5),(%s,'lanza-luz',4)",(v["planet_id"],v["planet_id"],k["planet_id"],k["planet_id"],k["planet_id"],v["planet_id"]))
            c.execute("INSERT INTO nova.research VALUES(%s,'espionaje',1),(%s,'propulsion',1),(%s,'armamento',1),(%s,'propulsion',1)",(v["empire_id"],v["empire_id"],k["empire_id"],k["empire_id"]))
            c.execute("INSERT INTO nova.buildings VALUES(%s,'astillero',2) ON CONFLICT(planet_id,building_id) DO UPDATE SET level=2",(v["planet_id"],))
            c.execute("INSERT INTO nova.research VALUES(%s,'armamento',1)",(v["empire_id"],))
            c.execute("UPDATE nova.empires SET protection_until=now()-interval '1 day' WHERE id IN (%s,%s)",(v["empire_id"],k["empire_id"]))
        vp=f"/v1/empires/{v['empire_id']}/commands"; kp=f"/v1/empires/{k['empire_id']}/commands"
        # Ataque Khar'Zul con Enjambres y Portadores; las naves de otra raza no se admiten.
        with patch.dict(os.environ,{"NOVA_PVP_ENABLED":"1"}):
            self.assertNotEqual(request("POST",kp,"load-92",{"kind":"attack","requestId":str(uuid.uuid4()),"planetId":str(k["planet_id"]),"targetId":str(v["planet_id"]),"fleet":{"caza":5}})[0],200)
            atk={"kind":"attack","requestId":str(uuid.uuid4()),"planetId":str(k["planet_id"]),"targetId":str(v["planet_id"]),"fleet":{"enjambre":40,"portador":2}}
            status,data=request("POST",kp,"load-92",atk)
            self.assertEqual(status,200,data)
        with psycopg.connect(URL) as c:
            # Se adelanta el reloj de la prueba: la economía del defensor se ancla antes de la llegada.
            c.execute("UPDATE nova.economy SET calculated_at=now()-interval '10 seconds' WHERE planet_id=%s",(v["planet_id"],))
            c.execute("UPDATE nova.attacks SET arrive_at=now()-interval '2 seconds',return_at=now()-interval '1 second' WHERE empire_id=%s",(k["empire_id"],))
            c.execute("UPDATE nova.events SET due_at=now()-CASE WHEN kind='attack_arrival' THEN interval '2 seconds' ELSE interval '1 second' END WHERE empire_id=%s AND kind LIKE 'attack%%'",(k["empire_id"],))
        self.assertEqual(process_due(factory),1)
        with psycopg.connect(URL,row_factory=dict_row) as c:
            rep=c.execute("SELECT payload FROM nova.reports WHERE empire_id=%s AND payload->>'kind'='battle'",(k["empire_id"],)).fetchone()["payload"]
        self.assertIn(rep["outcome"],("attacker","defender","draw","mutual_destruction"))
        self.assertTrue(set(rep["attacker"]["survivors"])|set(rep["attacker"].get("losses",{}))<={"enjambre","portador"})
        # Botín limitado por la carga del Portador (1.100) y no por la del carguero Aster.
        loot=rep["loot"]; self.assertLessEqual(loot["metal"]+loot["cristal"]+loot["hidrogeno"],2*1100)
        # Escalera militar: la Madre del abismo (insignia Khar'Zul) exige astillero 12 y es única por imperio.
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.research VALUES(%s,'blindaje',1),(%s,'escudos',1),(%s,'hiperespacio',1),(%s,'ia',1) ON CONFLICT DO NOTHING",(k["empire_id"],)*4)
            c.execute("UPDATE nova.economy SET metal=500000,crystal=500000,hydrogen=500000,calculated_at=now()-interval '60 seconds' WHERE planet_id=%s",(k["planet_id"],))  # anclada antes del regreso adelantado del ataque
        mk=lambda unit,q=1:request("POST",kp,"load-92",{"kind":"manufacture","requestId":str(uuid.uuid4()),"planetId":str(k["planet_id"]),"unitId":unit,"quantity":q})
        status,data=mk("madre-del-abismo"); self.assertEqual(status,409,data)   # astillero insuficiente
        with psycopg.connect(URL) as c:
            c.execute("INSERT INTO nova.buildings VALUES(%s,'astillero',12) ON CONFLICT(planet_id,building_id) DO UPDATE SET level=12",(k["planet_id"],))
        self.assertEqual(mk("madre-del-abismo",2)[0],409)                        # nunca dos
        status,data=mk("madre-del-abismo"); self.assertEqual(status,200,data)
        with psycopg.connect(URL) as c:   # termina la fabricación y se intenta otra
            c.execute("UPDATE nova.events SET due_at=now()-interval '1 second' WHERE empire_id=%s AND kind='manufacture' AND completed_at IS NULL",(k["empire_id"],))
        self.assertEqual(request("GET",f"/v1/empires/{k['empire_id']}/state","load-92")[0],200)
        status,data=mk("madre-del-abismo"); self.assertEqual(status,409,data); self.assertIn("Límite",data["error"])
        with psycopg.connect(URL) as c:  # la batalla pudo destruir las naves de apoyo del defensor
            c.execute("INSERT INTO nova.inventory VALUES(%s,'eco-prismatico',3),(%s,'sonda',3) ON CONFLICT(planet_id,unit_id) DO UPDATE SET quantity=3",(v["planet_id"],v["planet_id"]))
        # Un Veyrathi no puede fabricar naves de otra raza, pero sí las suyas.
        self.assertNotEqual(request("POST",vp,"load-91",{"kind":"manufacture","requestId":str(uuid.uuid4()),"planetId":str(v["planet_id"]),"unitId":"caza","quantity":1})[0],200)
        status,data=request("POST",vp,"load-91",{"kind":"manufacture","requestId":str(uuid.uuid4()),"planetId":str(v["planet_id"]),"unitId":"lanza-luz","quantity":1})
        self.assertEqual(status,200,data)
        # El espionaje Veyrathi usa sus Ecos prismáticos, no sondas Aster.
        status,data=request("POST",vp,"load-91",{"kind":"spy","requestId":str(uuid.uuid4()),"planetId":str(v["planet_id"]),"targetId":str(k["planet_id"]),"quantity":2})
        self.assertEqual(status,200,data)
        with psycopg.connect(URL) as c:
            inv=dict(c.execute("SELECT unit_id,quantity FROM nova.inventory WHERE planet_id=%s",(v["planet_id"],)).fetchall())
        self.assertEqual((inv["eco-prismatico"],inv["sonda"]),(1,3))

if __name__=="__main__":
    unittest.main(verbosity=2)
