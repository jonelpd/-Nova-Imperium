import {socialFields,validateSocial} from "./community.mjs";
import {missionKinds,validateMission} from "./operations.mjs";
// Display-only estimates and immutable request payloads. Server remains authoritative.
export const BUILDINGS=Object.freeze({metal:300,cristal:250,hidrogeno:200,solar:250,laboratorio:500,astillero:700});
export function buildingCost(id,level){
 if(!Object.hasOwn(BUILDINGS,id)||!Number.isInteger(level)||level<0||level>=20)return null;
 const n=BigInt(BUILDINGS[id])*155n**BigInt(level),d=100n**BigInt(level);
 const m=(n+d-1n)/d;return {metal:Number(m),cristal:Number((m*2n+4n)/5n),hidrogeno:0};
}
export function catalogCost(item,quantity=1){
 if(!item||!Number.isInteger(quantity)||quantity<1||quantity>100)return null;
 return {metal:item.metal*quantity,cristal:item.crystal*quantity,hidrogeno:item.hydrogen*quantity};
}
// Alpha 1.3: siguiente nivel de una tecnología (misma fórmula que nova.research_cost en el servidor).
export function researchStep(item,level){
 const lv=Number(level)||0,max=Number(item?.max_level)||1;
 if(!item||!Number.isInteger(lv)||lv<0)return null;
 if(lv>=max)return {level:lv,max,next:null};
 const f=Number(item.factor)||2,tf=Number(item.time_factor)||1.5,k=f**lv;
 return {level:lv,max,next:lv+1,lab:item.lab+Math.floor(lv/2),seconds:Math.round(item.seconds*tf**lv),
  cost:{metal:Math.ceil(item.metal*k),cristal:Math.ceil(item.crystal*k),hidrogeno:Math.ceil(item.hydrogen*k)}};
}
export function canAfford(resources,cost){return !!cost&&Object.keys(cost).every(k=>Number(resources[k])>=cost[k]);}
export function projectProgress(job,serverTime,elapsedMs){
 const due=Date.parse(job?.dueAt),duration=Number(job?.durationSeconds)*1000,now=Date.parse(serverTime)+Math.max(0,elapsedMs);
 if(!Number.isFinite(due)||!Number.isFinite(now)||!Number.isFinite(duration)||duration<=0)return null;
 return {seconds:Math.max(0,Math.ceil((due-now)/1000)),percent:Math.max(0,Math.min(100,100*(1-(due-now)/duration)))};
}
const uuidPattern=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export function validateOrder(body){
 if(Object.hasOwn(socialFields,body?.kind))return validateSocial(body);
 if(missionKinds.includes(body?.kind))return validateMission(body);
 if(!body||typeof body!=="object"||Array.isArray(body)||typeof body.requestId!=="string"||!uuidPattern.test(body.requestId)||typeof body.planetId!=="string"||!/^[1-9][0-9]{0,18}$/.test(body.planetId)||BigInt(body.planetId)>9223372036854775807n)throw new Error("Invalid order");
 const fields={build:"buildingId",research:"techId",manufacture:"unitId"};
 const field=Object.hasOwn(fields,body.kind)?fields[body.kind]:null;
 if(!field||typeof body[field]!=="string"||!/^[a-z][a-z-]{1,39}$/.test(body[field]))throw new Error("Invalid order");
 const keys=["kind","requestId","planetId",field,...(body.kind==="manufacture"?["quantity"]:[])].sort();
 if(Object.keys(body).sort().join("|")!==keys.join("|")||(body.kind==="manufacture"&&(!Number.isInteger(body.quantity)||body.quantity<1||body.quantity>100)))throw new Error("Invalid order");
 return Object.freeze({...body});
}
export function createPendingOrder(empireId,body,requestId=globalThis.crypto.randomUUID()){
 if(typeof empireId!=="string"||!uuidPattern.test(empireId))throw new Error("Invalid empire");
 return Object.freeze({empireId,body:validateOrder({...body,requestId})});
}

// Per-tab recovery only. No account credentials or authentication tokens are persisted.
// Call load only after the authenticated state endpoint confirms access to this empire.
export function orderJournal(storage,apiUrl,authUrl){
 const prefix="nova-imperium-pending-v1:"+new URL(apiUrl).origin+":"+new URL(authUrl).origin+":";
 function key(id){if(typeof id!=="string"||!uuidPattern.test(id))throw new Error("Invalid empire");return prefix+id.toLowerCase();}
 return Object.freeze({
  load(id){const raw=storage.getItem(key(id));if(raw===null)return null;
   if(raw.length>16000)throw new Error("Invalid journal");
   const record=JSON.parse(raw);
   if(!record||Object.keys(record).sort().join("|")!=="body|empireId"||record.empireId!==id)throw new Error("Invalid journal");
   return Object.freeze({empireId:id,body:validateOrder(record.body)});
  },
  save(order){const k=key(order.empireId),body=validateOrder(order.body),value=JSON.stringify({empireId:order.empireId,body});
   const prior=storage.getItem(k);if(prior!==null&&prior!==value)throw new Error("Unresolved order");
   storage.setItem(k,value);if(storage.getItem(k)!==value)throw new Error("Journal unavailable");
  },
  clear(id,requestId){const k=key(id),raw=storage.getItem(k);if(raw===null)return;
   const record=JSON.parse(raw);if(record.empireId!==id||record.body?.requestId!==requestId)throw new Error("Journal conflict");
   storage.removeItem(k);if(storage.getItem(k)!==null)throw new Error("Journal unavailable");
  }
 });
}
