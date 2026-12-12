import sys,json,re
import os; ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..')); sys.path.insert(0,os.path.join(ROOT,'backend'))
from combat import Force,resolve_battle
import race_catalog as rc
def sc(f,k): return {u:max(1,round(n*k)) for u,n in f.items()}
B=[
 dict(title="Asalto a Kharis IV",coords="2:117:6",att=("aster",{"caza":40,"halcon":20,"fragata":14,"destructor":6,"crucero":3,"carguero":10}),
      dfn=("kharzul",sc({"enjambre":30,"acechador":12,"leviatan":6,"escupidor":4,"espina-acida":20,"lanzador-de-esporas":8,"glandula-corrosiva":4,"membrana-viva":1},2)),
      loot={"metal":38400,"cristal":21100,"hidrogeno":6200}),
 dict(title="Emboscada en el Velo",coords="4:233:9",att=("veyrathi",{"lanza-luz":30,"arco-prismatico":16,"guardian-prismatico":10,"espada-del-alba":5,"catedral-de-luz":2,"custodio-celeste":1}),
      dfn=("nexari",sc({"interceptor":30,"vector":14,"centinela":8,"disruptor":4,"torre-punteria":15,"canon-lineal":6,"proyector-de-pulso":3,"campo-contencion":1},1.1)),
      loot={"metal":0,"cristal":0,"hidrogeno":0}),
 dict(title="La Madre despierta",coords="1:42:3",att=("kharzul",{"enjambre":60,"acechador":30,"leviatan":16,"desgarrador":8,"colmena-de-guerra":4,"kraken":2,"behemot":1,"madre-del-abismo":1}),
      dfn=("veyrathi",sc({"lanza-luz":40,"guardian-prismatico":14,"catedral-de-luz":4,"obelisco-luz":40,"prisma-ardiente":20,"resonador-de-fase":10,"faro-estelar":6,"lanza-solar":3,"aguja-del-alba":1,"espejo-escudo":1,"boveda-celeste":1},.45)),
      loot={"metal":0,"cristal":0,"hidrogeno":0}),
]
out=[]
for b in B:
    r=resolve_battle(Force(b["att"][1],b["att"][0]),Force(b["dfn"][1],b["dfn"][0]))
    loot=b["loot"] if r["outcome"]=="attacker" else {"metal":0,"cristal":0,"hidrogeno":0}
    r.update(kind="battle",side="attacker",loot=loot,conquest=None,missionId="demo",targetId="demo",arrivedAt="2026-12-11T10:00:00Z",title=b["title"],coords=b["coords"])
    out.append(r)
app=open(os.path.join(ROOT,'online','app.mjs')).read()
art=json.loads('['+re.search(r'const unitArt=new Set\(\[(.*?)\]\)',app).group(1)+']')
cat={}
for race,rows in rc.CAT.items():
    for i,t in enumerate(rows):
        cat[t[0]]=[t[1],rc.ROLES[i],race,1 if t[0] in art else 0]
js="// Batallas de demostración generadas con backend/combat.py (resultado real del motor).\n// Regenerar: python3 tools/gen/replay_samples.py\n"
js+="export const DEMO_CATALOG="+json.dumps(cat,ensure_ascii=False,separators=(',',':'))+";\n"
js+="export const DEMO_BATTLES="+json.dumps(out,ensure_ascii=False,separators=(',',':'))+";\n"
open(os.path.join(ROOT,'online','replay-samples.mjs'),'w').write(js)
print([ (o["title"],o["outcome"],len(o["rounds"])) for o in out], len(cat))
