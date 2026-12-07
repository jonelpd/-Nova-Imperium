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
CATALOG={
    "arca":("ship",0,100,20),
    "sonda":("ship",0,10,0),
    "carguero":("ship",5,80,10),
    "caza":("ship",40,40,10),
    "fragata":("ship",110,160,50),
    "torreta":("defense",45,60,0),
    "generador-escudo":("defense",0,100,150),
}
RACE_SHIELD={
    "aster":100,
    "veyrathi":115,
    "kharzul":95,
    "nexari":100,
}
TECHS=frozenset(("propulsion","energia","ingenieria","impulsos","hiperespacio","espionaje","armamento","escudos","blindaje","ia","terraformacion"))

@dataclass(frozen=True)
class Force:
    units: dict
    race: str
    tech: frozenset=frozenset()

def _prepare(force,attacker):
    if not isinstance(force,Force) or not isinstance(force.race,str) or force.race not in RACE_SHIELD:
        raise ValueError("Invalid force")
    if not isinstance(force.tech,frozenset) or not force.tech<=TECHS or not isinstance(force.units,dict):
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
        a=attack*(110 if "armamento" in force.tech else 100)*100
        h=hull*(110 if "blindaje" in force.tech else 100)*100
        s=shield*(120 if "escudos" in force.tech else 100)*RACE_SHIELD[force.race]
        groups[unit]={"initial":q,"count":q,"attack":a,"hull":h,"shield":s,"remaining_hull":q*h}
    return groups

def _counts(groups):
    return {k:g["count"] for k,g in sorted(groups.items()) if g["count"]}

def _attack(groups):
    return sum(g["attack"]*g["count"] for g in groups.values())

def _damage(groups,damage):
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
        impact=max(0,share-g["shield"]*g["count"])
        g["remaining_hull"]=max(0,g["remaining_hull"]-impact)
        g["count"]=(g["remaining_hull"]+g["hull"]-1)//g["hull"]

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
        _damage(a,d_power)
        _damage(d,a_power)
        history.append({"round":number,"attackerFireTicks":a_power,"defenderFireTicks":d_power,"attackerRemaining":_counts(a),"defenderRemaining":_counts(d)})
        if before_a==sum(g["remaining_hull"] for g in a.values()) and before_d==sum(g["remaining_hull"] for g in d.values()):
            break
    alive_a,alive_d=bool(_counts(a)),bool(_counts(d))
    outcome="attacker" if alive_a and not alive_d else "defender" if alive_d and not alive_a else "mutual_destruction" if not alive_a and not alive_d else "draw"
    return {"ruleset":RULESET,"scale":SCALE,"outcome":outcome,"rounds":history,"attacker":_result(a),"defender":_result(d)}
