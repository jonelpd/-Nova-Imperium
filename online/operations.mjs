// Strict command shapes; no client-supplied costs or timing.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const planetId=v=>typeof v==="string"&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<=9223372036854775807n;
const integer=(n,min,max)=>Number.isInteger(n)&&n>=min&&n<=max;
const exact=(o,keys)=>!!o&&typeof o==="object"&&!Array.isArray(o)&&Object.keys(o).sort().join("|")===keys.slice().sort().join("|");
// Naves por rol de cada raza (Alpha 1.1.0: 10 escalones militares y 8 defensas). Generado desde backend/race_catalog.py.
export const RACE_ROLES=Object.freeze({"aster": {"colonizadora": "arca", "espionaje": "sonda", "carga": "carguero", "reciclaje": "reciclador", "ligera": "caza", "caza_pesado": "halcon", "pesada": "fragata", "bombardero": "martillo", "destructor": "destructor", "crucero": "crucero", "crucero_batalla": "crucero-de-batalla", "acorazado": "acorazado-dominio", "dreadnought": "titan", "insignia": "imperator", "defensa_ataque": "torreta", "defensa_pesada": "canon-de-riel", "defensa_ionica": "canon-de-iones", "defensa_artilleria": "artilleria-orbital", "defensa_plasma": "lanzador-de-plasma", "defensa_fortaleza": "fortaleza-bastion", "defensa_escudo": "generador-escudo", "defensa_escudo_mayor": "gran-cupula"}, "veyrathi": {"colonizadora": "semilla-cristal", "espionaje": "eco-prismatico", "carga": "velo-mercante", "reciclaje": "cosechador-resonante", "ligera": "lanza-luz", "caza_pesado": "arco-prismatico", "pesada": "guardian-prismatico", "bombardero": "lagrima-ardiente", "destructor": "espada-del-alba", "crucero": "catedral-de-luz", "crucero_batalla": "custodio-celeste", "acorazado": "heraldo-solar", "dreadnought": "santuario-errante", "insignia": "corona-estelar", "defensa_ataque": "obelisco-luz", "defensa_pesada": "prisma-ardiente", "defensa_ionica": "resonador-de-fase", "defensa_artilleria": "faro-estelar", "defensa_plasma": "lanza-solar", "defensa_fortaleza": "aguja-del-alba", "defensa_escudo": "espejo-escudo", "defensa_escudo_mayor": "boveda-celeste"}, "kharzul": {"colonizadora": "espora-colonial", "espionaje": "larva-exploradora", "carga": "portador", "reciclaje": "devorador", "ligera": "enjambre", "caza_pesado": "acechador", "pesada": "leviatan", "bombardero": "escupidor", "destructor": "desgarrador", "crucero": "colmena-de-guerra", "crucero_batalla": "kraken", "acorazado": "behemot", "dreadnought": "devastador-abisal", "insignia": "madre-del-abismo", "defensa_ataque": "espina-acida", "defensa_pesada": "lanzador-de-esporas", "defensa_ionica": "glandula-corrosiva", "defensa_artilleria": "mortero-de-magma", "defensa_plasma": "fauce-de-lava", "defensa_fortaleza": "ciudadela-viviente", "defensa_escudo": "membrana-viva", "defensa_escudo_mayor": "gran-caparazon"}, "nexari": {"colonizadora": "nucleo-semilla", "espionaje": "dron-espia", "carga": "transportador-modular", "reciclaje": "desensamblador", "ligera": "interceptor", "caza_pesado": "vector", "pesada": "centinela", "bombardero": "fragmentador", "destructor": "disruptor", "crucero": "ejecutor", "crucero_batalla": "paradigma", "acorazado": "arconte", "dreadnought": "monada", "insignia": "singularidad", "defensa_ataque": "torre-punteria", "defensa_pesada": "canon-lineal", "defensa_ionica": "proyector-de-pulso", "defensa_artilleria": "bateria-de-precision", "defensa_plasma": "rayo-de-particulas", "defensa_fortaleza": "bastion-matriz", "defensa_escudo": "campo-contencion", "defensa_escudo_mayor": "matriz-total"}});
export const MILITARY_ROLES=Object.freeze(["ligera", "caza_pesado", "pesada", "bombardero", "destructor", "crucero", "crucero_batalla", "acorazado", "dreadnought", "insignia"]),HEAVY_ROLES=Object.freeze(["pesada", "bombardero", "destructor", "crucero", "crucero_batalla", "acorazado", "dreadnought", "insignia"]);
const FLEET_IDS=new Set(["acechador", "acorazado-dominio", "arco-prismatico", "arconte", "behemot", "carguero", "catedral-de-luz", "caza", "centinela", "colmena-de-guerra", "corona-estelar", "crucero", "crucero-de-batalla", "custodio-celeste", "desgarrador", "destructor", "devastador-abisal", "disruptor", "ejecutor", "enjambre", "escupidor", "espada-del-alba", "fragata", "fragmentador", "guardian-prismatico", "halcon", "heraldo-solar", "imperator", "interceptor", "kraken", "lagrima-ardiente", "lanza-luz", "leviatan", "madre-del-abismo", "martillo", "monada", "paradigma", "portador", "santuario-errante", "singularidad", "titan", "transportador-modular", "vector", "velo-mercante"]),COMBAT_IDS=new Set(["acechador", "acorazado-dominio", "arco-prismatico", "arconte", "behemot", "catedral-de-luz", "caza", "centinela", "colmena-de-guerra", "corona-estelar", "crucero", "crucero-de-batalla", "custodio-celeste", "desgarrador", "destructor", "devastador-abisal", "disruptor", "ejecutor", "enjambre", "escupidor", "espada-del-alba", "fragata", "fragmentador", "guardian-prismatico", "halcon", "heraldo-solar", "imperator", "interceptor", "kraken", "lagrima-ardiente", "lanza-luz", "leviatan", "madre-del-abismo", "martillo", "monada", "paradigma", "santuario-errante", "singularidad", "titan", "vector"]),HEAVY_IDS=new Set(["acorazado-dominio", "arconte", "behemot", "catedral-de-luz", "centinela", "colmena-de-guerra", "corona-estelar", "crucero", "crucero-de-batalla", "custodio-celeste", "desgarrador", "destructor", "devastador-abisal", "disruptor", "ejecutor", "escupidor", "espada-del-alba", "fragata", "fragmentador", "guardian-prismatico", "heraldo-solar", "imperator", "kraken", "lagrima-ardiente", "leviatan", "madre-del-abismo", "martillo", "monada", "paradigma", "santuario-errante", "singularidad", "titan"]);
export const raceRoles=race=>RACE_ROLES[race]||RACE_ROLES.aster;
export const missionKinds=["colonize","spy","transport","attack","conquer","unload","unload_loot","recycle","unload_recycle","expedition","tutorial_claim","moon_build","phalanx","moon_jump","message_send","message_read","message_delete","message_block"];
// Alpha 1.5: naves que pueden ir de expedición (militares, carga, reciclaje y espionaje de cada raza).
export const EXPEDITION_ROLES=Object.freeze([...MILITARY_ROLES,"carga","reciclaje","espionaje"]);
export const EXPEDITION_IDS=new Set(Object.values(RACE_ROLES).flatMap(r=>EXPEDITION_ROLES.map(k=>r[k])));
export function validateMission(b){
 const fail=()=>{throw new Error("Invalid mission");};
 if(typeof b?.requestId!=="string"||!uuid.test(b.requestId)||!missionKinds.includes(b.kind))fail();
 const common=["kind","requestId"];
 if(["unload","unload_loot","unload_recycle"].includes(b.kind)){
  if(!exact(b,[...common,"missionId"])||typeof b.missionId!=="string"||!uuid.test(b.missionId))fail();
  return Object.freeze({...b});
 }
 if(b.kind==="message_send"){
  const text=v=>typeof v==="string"&&!/[\u0000-\u0009\u000b-\u001f\u007f]/.test(v);
  const ok=typeof b.subject==="string"&&!/[\u0000-\u001f\u007f]/.test(b.subject)&&Array.from(b.subject).length>=1&&Array.from(b.subject).length<=80&&text(b.body)&&Array.from(b.body).length>=1&&Array.from(b.body).length<=2000;
  if(!ok)fail();
  if(b.channel!==undefined){if(!exact(b,[...common,"channel","subject","body"])||b.channel!=="alliance")fail();}
  else if(!exact(b,[...common,"to","subject","body"])||typeof b.to!=="string"||/[\u0000-\u001f\u007f]/.test(b.to)||Array.from(b.to.trim()).length<3||Array.from(b.to.trim()).length>40)fail();
  return Object.freeze({...b});
 }
 if(b.kind==="message_read"){
  if(!exact(b,[...common,"ids"])||!Array.isArray(b.ids)||!b.ids.length||b.ids.length>100||!b.ids.every(planetId))fail();
  return Object.freeze({...b,ids:Object.freeze([...b.ids])});
 }
 if(b.kind==="message_delete"){
  if(!exact(b,[...common,"id"])||!planetId(b.id))fail();
  return Object.freeze({...b});
 }
 if(b.kind==="message_block"){
  if(!exact(b,[...common,"name","blocked"])||typeof b.name!=="string"||/[\u0000-\u001f\u007f]/.test(b.name)||Array.from(b.name.trim()).length<3||Array.from(b.name.trim()).length>40||typeof b.blocked!=="boolean")fail();
  return Object.freeze({...b});
 }
 if(b.kind==="tutorial_claim"){
  if(!exact(b,[...common,"step"])||!integer(b.step,1,12))fail();
  return Object.freeze({...b});
 }
 if(b.kind==="moon_build"){
  if(!exact(b,[...common,"planetId","facility"])||!planetId(b.planetId)||!["base","phalanx","gate"].includes(b.facility))fail();
  return Object.freeze({...b});
 }
 if(b.kind==="phalanx"){
  if(!exact(b,[...common,"planetId","galaxy","system"])||!planetId(b.planetId)||!integer(b.galaxy,1,5)||!integer(b.system,1,1000))fail();
  return Object.freeze({...b});
 }
 if(b.kind==="moon_jump"){
  if(!exact(b,[...common,"planetId","targetId","fleet"])||!planetId(b.planetId)||!planetId(b.targetId)||b.planetId===b.targetId)fail();
  if(!b.fleet||typeof b.fleet!=="object"||Array.isArray(b.fleet))fail();
  const keys=Object.keys(b.fleet);
  if(!keys.length||keys.length>40||!keys.every(k=>/^[a-z0-9-]{2,40}$/.test(k))||!Object.values(b.fleet).every(n=>integer(n,1,100000)))fail();
  return Object.freeze({...b,fleet:Object.freeze({...b.fleet})});
 }
 if(b.kind==="expedition"){
  if(!exact(b,[...common,"planetId","galaxy","system","fleet","explore"])||!planetId(b.planetId)||!integer(b.galaxy,1,99)||!integer(b.system,1,1000)||!integer(b.explore,1,3))fail();
  if(!b.fleet||typeof b.fleet!=="object"||Array.isArray(b.fleet))fail();
  const keys=Object.keys(b.fleet);
  if(!keys.length||!keys.every(k=>EXPEDITION_IDS.has(k))||!Object.values(b.fleet).every(n=>integer(n,1,1000))||Object.values(b.fleet).reduce((x,y)=>x+y,0)>1000)fail();
  return Object.freeze({...b,fleet:Object.freeze({...b.fleet})});
 }
 if(!planetId(b.planetId)||!planetId(b.targetId)||b.planetId===b.targetId)fail();
 common.push("planetId","targetId");
 if(b.kind==="colonize"){if(!exact(b,common))fail();}
 else if(b.kind==="spy"){if(!exact(b,[...common,"quantity"])||!integer(b.quantity,1,100))fail();}
 else if(b.kind==="recycle"){if(!exact(b,[...common,"quantity"])||!integer(b.quantity,1,1000))fail();}
 else if(b.kind==="transport"){
  if(!exact(b,[...common,"quantity","cargo"])||!integer(b.quantity,1,1000)||!exact(b.cargo,["metal","cristal","hidrogeno"])||!Object.values(b.cargo).every(n=>integer(n,0,1000000)))fail();
  const total=Object.values(b.cargo).reduce((x,y)=>x+y,0);if(total<1||total>b.quantity*1000)fail();
  return Object.freeze({...b,cargo:Object.freeze({...b.cargo})});
 }else{
  if(!exact(b,[...common,"fleet"])||!b.fleet||typeof b.fleet!=="object"||Array.isArray(b.fleet))fail();
  const keys=Object.keys(b.fleet);
  if(!keys.every(k=>FLEET_IDS.has(k))||!Object.values(b.fleet).every(n=>integer(n,1,1000))||Object.values(b.fleet).reduce((x,y)=>x+y,0)>1000||!keys.some(k=>COMBAT_IDS.has(k))||(b.kind==="conquer"&&!keys.some(k=>HEAVY_IDS.has(k))))fail();
  return Object.freeze({...b,fleet:Object.freeze({...b.fleet})});
 }
 return Object.freeze({...b});
}
export function sectorPath(universe,g,s){
 const u=String(universe);
 if(!planetId(u)||!integer(g,1,5)||!integer(s,1,1000))throw new Error("Invalid sector");
 return "/v1/universes/"+u+"/sectors/"+g+"/"+s;
}
export function allowedMissions(origin,target,research,flags,roles=RACE_ROLES.aster){
 if(!origin||!target||origin.planetId===target.planetId)return [];
 const out=[],inv=origin.inventory||{},cross=origin.galaxy!==target.galaxy;
 if(cross&&!research.propulsion)return out;
 if(target.status==="free"&&target.type!=="Gaseoso"&&research.propulsion&&Number(inv[roles.colonizadora])>=1&&Number(origin.resources.hidrogeno)>=150)out.push("colonize");
 if(research.espionaje&&Number(inv[roles.espionaje])>=1)out.push("spy");
 if(target.status==="own"&&research.propulsion&&Number(inv[roles.carga])>=1)out.push("transport");
 if(research.propulsion&&Number(inv[roles.reciclaje])>=1&&(Number(target.debris?.metal)||0)+(Number(target.debris?.cristal)||0)>0)out.push("recycle");
 if(target.status==="occupied"&&flags.pvp&&research.armamento&&MILITARY_ROLES.some(r=>Number(inv[roles[r]])>=1)){
  out.push("attack");if(flags.conquest&&HEAVY_ROLES.some(r=>Number(inv[roles[r]])>=1))out.push("conquer");
 }
 return out;
}
export function missionCountdown(m,serverTime,elapsed){
 if(m.phase==="holding")return null;
 const due=Date.parse(m.phase==="outbound"?m.arrive_at:m.return_at),now=Date.parse(serverTime)+Math.max(0,elapsed);
 return Number.isFinite(due)&&Number.isFinite(now)?Math.max(0,Math.ceil((due-now)/1000)):null;
}
