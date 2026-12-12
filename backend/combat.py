"""Nova Imperium deterministic, aggregate combat v1. No persistence or public endpoint.

All inputs must eventually come from authoritative server state. This module
does not authenticate, reserve fleets, alter inventories, grant loot or conquer.
Integer fixed point (1 combat point = 10000 ticks). No per-ship loops.
"""
from dataclasses import dataclass

RULESET="combat-v1"
SCALE=10000
MAX_ROUNDS=6
MAX_PER_CLASS=1_000_000
# category, attack, hull, shield; verified against PostgreSQL in integration CI.
from race_catalog import CAT as _CAT,ROLES as _ROLES
# Catálogo de combate derivado de la fuente única race_catalog.py: (categoría, ataque, casco, escudo).
CATALOG={u[0]:("defense" if role.startswith("defensa") else "ship",u[7],u[8],u[9]) for units in _CAT.values() for role,u in zip(_ROLES,units)}
# Mecánicas raciales (Alpha 1.0.9). Penetración Nexari: sus disparos ignoran parte del escudo enemigo
# (en milésimas). Regeneración Khar'Zul: estas clases recuperan casco al final de cada ronda (en milésimas
# del casco máximo de los supervivientes); nunca resucitan unidades destruidas.
RACE_PENETRATION={"nexari":250}
# Defensas anti-escudos de cada raza: el 40 % de su daño ignora escudos (ponderado por su parte del ataque del bando).
UNIT_PENETRATION={u[0]:400 for units in _CAT.values() for role,u in zip(_ROLES,units) if role=="defensa_ionica"}
# Khar'Zul: desde el escalón 4 (nave pesada) y sus escudos vivos regeneran casco al final de cada ronda.
_REGEN_ROLES={"pesada":150,"destructor":140,"crucero":130,"crucero_batalla":120,"acorazado":120,"dreadnought":110,"insignia":100,"defensa_escudo":150,"defensa_escudo_mayor":120,"defensa_fortaleza":100}
REGENERATION={u[0]:_REGEN_ROLES[role] for role,u in zip(_ROLES,_CAT["kharzul"]) if role in _REGEN_ROLES}
RACE_SHIELD={
    "aster":100,
    "veyrathi":115,
    "kharzul":95,
    "nexari":100,
}
TECHS=frozenset(("propulsion","energia","ingenieria","impulsos","hiperespacio","espionaje","armamento","escudos","blindaje","ia","terraformacion"))

MAX_TECH_LEVEL=30

def tech_levels(tech):
    """Niveles de investigación del bando. Acepta el formato antiguo (conjunto de tecnologías = nivel 1)
    o un diccionario {tecnología: nivel}. Efectos (Alpha 1.3): armamento y blindaje +10 % por nivel;
    escudos +20 % en el nivel 1 y +10 % por cada nivel adicional. El nivel 1 equivale a combat-v1."""
    if isinstance(tech,frozenset):
        if not tech<=TECHS:
            raise ValueError("Invalid technology or units")
        return {t:1 for t in tech}
    if isinstance(tech,dict):
        if not set(tech)<=TECHS or any(type(v) is not int or not 0<=v<=MAX_TECH_LEVEL for v in tech.values()):
            raise ValueError("Invalid technology or units")
        return {t:v for t,v in tech.items() if v}
    raise ValueError("Invalid technology or units")

@dataclass(frozen=True)
class Force:
    units: dict
    race: str
    tech: object=frozenset()

def _prepare(force,attacker):
    if not isinstance(force,Force) or not isinstance(force.race,str) or force.race not in RACE_SHIELD:
        raise ValueError("Invalid force")
    levels=tech_levels(force.tech)
    if not isinstance(force.units,dict):
        raise ValueError("Invalid technology or units")
    groups={}
    for unit,q in force.units.items():
        if not isinstance(unit,str) or unit not in CATALOG or type(q) is not int or not 0<=q<=MAX_PER_CLASS:
            raise ValueError("Invalid unit quantity")
        category,attack,hull,shield=CATALOG[unit]
        if attacker and category!="ship" and q:
            raise ValueError("Planetary defenses cannot travel")
        if not q:
            continue
        a=attack*(100+10*levels.get("armamento",0))*100
        h=hull*(100+10*levels.get("blindaje",0))*100
        s=shield*(110+10*levels["escudos"] if levels.get("escudos") else 100)*RACE_SHIELD[force.race]
        groups[unit]={"initial":q,"count":q,"attack":a,"hull":h,"shield":s,"remaining_hull":q*h}
    return groups

def _counts(groups):
    return {k:g["count"] for k,g in sorted(groups.items()) if g["count"]}

def _attack(groups):
    return sum(g["attack"]*g["count"] for g in groups.values())

def _damage(groups,damage,penetration=0):
    # Allocate by living unit count. Largest remainder, stable class-id tie
    # break. Shields refresh each round; pooled hull damage persists.
    counts=_counts(groups)
    total=sum(counts.values())
    if not total or not damage:
        return
    allocated={k:damage*n//total for k,n in counts.items()}
    remainders=sorted(counts,key=lambda k:(-(damage*counts[k]%total),k))
    for k in remainders[:damage-sum(allocated.values())]:
        allocated[k]+=1
    for k,share in allocated.items():
        g=groups[k]
        impact=max(0,share-g["shield"]*g["count"]*(1000-penetration)//1000)
        g["remaining_hull"]=max(0,g["remaining_hull"]-impact)
        g["count"]=(g["remaining_hull"]+g["hull"]-1)//g["hull"]

def _penetration(groups,race):
    total=_attack(groups)
    weighted=sum(g["attack"]*g["count"]*UNIT_PENETRATION.get(u,0) for u,g in groups.items())//total if total else 0
    return max(RACE_PENETRATION.get(race,0),weighted)

def _regenerate(groups):
    for unit,g in groups.items():
        rate=REGENERATION.get(unit,0)
        if rate and g["count"]:
            g["remaining_hull"]=min(g["count"]*g["hull"],g["remaining_hull"]+g["count"]*g["hull"]*rate//1000)

def _result(groups):
    return {"survivors":_counts(groups),"losses":{k:g["initial"]-g["count"] for k,g in sorted(groups.items()) if g["initial"]>g["count"]}}

def resolve_battle(attacker,defender):
    a,d=_prepare(attacker,True),_prepare(defender,False)
    if not a:
        raise ValueError("Attacking fleet is empty")
    history=[]
    for number in range(1,MAX_ROUNDS+1):
        if not _counts(a) or not _counts(d):
            break
        a_power,d_power=_attack(a),_attack(d)
        before_a=sum(g["remaining_hull"] for g in a.values())
        before_d=sum(g["remaining_hull"] for g in d.values())
        # Both volleys use the pre-round fleet, so dead units fire once
        # during the same round. Neither side gets a first-shot advantage.
        _damage(a,d_power,_penetration(d,defender.race))
        _damage(d,a_power,_penetration(a,attacker.race))
        history.append({"round":number,"attackerFireTicks":a_power,"defenderFireTicks":d_power,"attackerRemaining":_counts(a),"defenderRemaining":_counts(d)})
        if before_a==sum(g["remaining_hull"] for g in a.values()) and before_d==sum(g["remaining_hull"] for g in d.values()):
            break
        _regenerate(a); _regenerate(d)
    alive_a,alive_d=bool(_counts(a)),bool(_counts(d))
    outcome="attacker" if alive_a and not alive_d else "defender" if alive_d and not alive_a else "mutual_destruction" if not alive_a and not alive_d else "draw"
    return {"ruleset":RULESET,"scale":SCALE,"outcome":outcome,"rounds":history,"attacker":_result(a),"defender":_result(d)}
