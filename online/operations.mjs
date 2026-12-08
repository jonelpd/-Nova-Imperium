// Strict command shapes; no client-supplied costs or timing.
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const planetId=v=>typeof v==="string"&&/^[1-9][0-9]{0,18}$/.test(v)&&BigInt(v)<=9223372036854775807n;
const integer=(n,min,max)=>Number.isInteger(n)&&n>=min&&n<=max;
const exact=(o,keys)=>!!o&&typeof o==="object"&&!Array.isArray(o)&&Object.keys(o).sort().join("|")===keys.slice().sort().join("|");
export const missionKinds=["colonize","spy","transport","attack","conquer","unload","unload_loot"];
export function validateMission(b){
 const fail=()=>{throw new Error("Invalid mission");};
 if(typeof b?.requestId!=="string"||!uuid.test(b.requestId)||!missionKinds.includes(b.kind))fail();
 const common=["kind","requestId"];
 if(["unload","unload_loot"].includes(b.kind)){
  if(!exact(b,[...common,"missionId"])||typeof b.missionId!=="string"||!uuid.test(b.missionId))fail();
  return Object.freeze({...b});
 }
 if(!planetId(b.planetId)||!planetId(b.targetId)||b.planetId===b.targetId)fail();
 common.push("planetId","targetId");
 if(b.kind==="colonize"){if(!exact(b,common))fail();}
 else if(b.kind==="spy"){if(!exact(b,[...common,"quantity"])||!integer(b.quantity,1,100))fail();}
 else if(b.kind==="transport"){
  if(!exact(b,[...common,"quantity","cargo"])||!integer(b.quantity,1,1000)||!exact(b.cargo,["metal","cristal","hidrogeno"])||!Object.values(b.cargo).every(n=>integer(n,0,1000000)))fail();
  const total=Object.values(b.cargo).reduce((x,y)=>x+y,0);if(total<1||total>b.quantity*1000)fail();
  return Object.freeze({...b,cargo:Object.freeze({...b.cargo})});
 }else{
  if(!exact(b,[...common,"fleet"])||!b.fleet||typeof b.fleet!=="object"||Array.isArray(b.fleet))fail();
  const keys=Object.keys(b.fleet);
  if(!keys.every(k=>["caza","fragata","carguero"].includes(k))||!Object.values(b.fleet).every(n=>integer(n,1,1000))||Object.values(b.fleet).reduce((x,y)=>x+y,0)>1000||!(b.fleet.caza||b.fleet.fragata)||(b.kind==="conquer"&&!b.fleet.fragata))fail();
  return Object.freeze({...b,fleet:Object.freeze({...b.fleet})});
 }
 return Object.freeze({...b});
}
export function sectorPath(universe,g,s){
 const u=String(universe);
 if(!planetId(u)||!integer(g,1,5)||!integer(s,1,1000))throw new Error("Invalid sector");
 return "/v1/universes/"+u+"/sectors/"+g+"/"+s;
}
export function allowedMissions(origin,target,research,flags){
 if(!origin||!target||origin.planetId===target.planetId)return [];
 const out=[],inv=origin.inventory||{},cross=origin.galaxy!==target.galaxy;
 if(cross&&!research.propulsion)return out;
 if(target.status==="free"&&target.type!=="Gaseoso"&&research.propulsion&&Number(inv.arca)>=1&&Number(origin.resources.hidrogeno)>=150)out.push("colonize");
 if(research.espionaje&&Number(inv.sonda)>=1)out.push("spy");
 if(target.status==="own"&&research.propulsion&&Number(inv.carguero)>=1)out.push("transport");
 if(target.status==="occupied"&&flags.pvp&&research.armamento&&(Number(inv.caza)>=1||Number(inv.fragata)>=1)){
  out.push("attack");if(flags.conquest&&Number(inv.fragata)>=1)out.push("conquer");
 }
 return out;
}
export function missionCountdown(m,serverTime,elapsed){
 if(m.phase==="holding")return null;
 const due=Date.parse(m.phase==="outbound"?m.arrive_at:m.return_at),now=Date.parse(serverTime)+Math.max(0,elapsed);
 return Number.isFinite(due)&&Number.isFinite(now)?Math.max(0,Math.ceil((due-now)/1000)):null;
}
