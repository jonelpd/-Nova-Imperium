"""Empaqueta la demo de repeticiones en un script clásico para abrir combate.html con doble clic (file://)."""
import os,re
ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..'))
def strip(name):
    src=open(os.path.join(ROOT,'online',name),encoding='utf-8').read()
    src=re.sub(r'^import .*?;\s*$','',src,flags=re.M)
    return re.sub(r'^export (const|function|let|class) ',r'\1 ',src,flags=re.M)
out="// Generado por tools/gen/build_replay_bundle.py · no editar a mano.\n(()=>{\n"+strip('replay.mjs')+"\n"+strip('replay-samples.mjs')+"\n"+strip('replay-demo.mjs')+"\n})();\n"
open(os.path.join(ROOT,'online','replay-demo.bundle.js'),'w',encoding='utf-8').write(out)
print(len(out))
