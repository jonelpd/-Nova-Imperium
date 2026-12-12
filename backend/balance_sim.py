"""Simulador de equilibrio entre razas con el motor de combate real (combat.py), por bandas de escalones.
Enfrenta flotas y defensas de IGUAL coste (metal+cristal+hidrógeno) y mide la eficiencia de intercambio:
valor enemigo destruido / valor propio perdido (1,0 = parejo). Uso: python3 balance_sim.py"""
import itertools
from combat import Force,resolve_battle
from race_catalog import CAT,ROLES
RACES=list(CAT)
UNIT={r:{role:u for role,u in zip(ROLES,CAT[r])} for r in RACES}
VALUE={u[0]:u[3]+u[4]+u[5] for r in RACES for u in CAT[r]}
TECH=frozenset({"armamento","blindaje","escudos"})
BANDS={  # escalones, presupuesto por bando, defensas de la banda
 "inicial":(["ligera","caza_pesado","bombardero"],200_000,["defensa_ataque","defensa_pesada","defensa_ionica","defensa_escudo"]),
 "media":(["pesada","destructor","crucero"],800_000,["defensa_pesada","defensa_ionica","defensa_artilleria","defensa_escudo_mayor"]),
 "avanzada":(["crucero_batalla","acorazado","dreadnought"],4_000_000,["defensa_artilleria","defensa_plasma","defensa_fortaleza","defensa_escudo_mayor"]),
}
def build(race,roles,budget,limits=True):
    out={}; share=budget/len(roles)
    for role in roles:
        u=UNIT[race][role]; n=int(share//VALUE[u[0]])
        if limits and role=="defensa_escudo_mayor": n=min(n,1)
        if n: out[u[0]]=n
    return out
def value(units): return sum(VALUE[k]*n for k,n in units.items())
def battle(a,fa,b,fb):
    r=resolve_battle(Force(fa,a,TECH),Force(fb,b,TECH))
    return value(r["defender"]["losses"]),value(r["attacker"]["losses"])
def band_table(band):
    roles,budget,defs=BANDS[band]
    mixes=[[x] for x in roles]+[roles]
    out={}
    for a in RACES:
        dealt=lost=0
        for b in RACES:
            if a==b: continue
            for ma,mb in itertools.product(mixes,mixes):
                d,l=battle(a,build(a,ma,budget),b,build(b,mb,budget)); dealt+=d; lost+=l
            for ma in mixes:   # atacar defensas enemigas y defender las propias
                d,l=battle(a,build(a,ma,budget),b,build(b,defs,budget)); dealt+=d; lost+=l
                d2,l2=battle(b,build(b,ma,budget),a,build(a,defs,budget)); dealt+=l2; lost+=d2
        out[a]=dealt/max(1,lost)
    return out
def table():
    return {band:band_table(band) for band in BANDS}
def flagship():
    """Cuántas veces su coste en flota avanzada de otra raza hace falta para destruir cada nave insignia (objetivo ≈1,3)."""
    out={}
    for a in RACES:
        u=UNIT[a]["insignia"]; ms=[]
        for b in RACES:
            if a==b: continue
            for m in [x/20 for x in range(10,61)]:
                r=resolve_battle(Force(build(b,BANDS["avanzada"][0],VALUE[u[0]]*m),b,TECH),Force({u[0]:1},a,TECH))
                if not r["defender"]["survivors"]: ms.append(m); break
            else: ms.append(3.0)
        out[a]=sum(ms)/len(ms)
    return out
if __name__=="__main__":
    t=table()
    print("Eficiencia de intercambio por banda (1,0 = parejo):")
    print("           "+" ".join(f"{b:>9s}" for b in BANDS))
    for r in RACES: print(f"  {r:9s}"+" ".join(f"{t[b][r]:9.2f}" for b in BANDS))
    f=flagship()
    print("\nNave insignia: flota avanzada necesaria para destruirla (veces su coste):")
    for r,v in f.items(): print(f"  {r:9s} {v:5.2f}")
