const uuid=v=>typeof v==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
export const socialFields=Object.freeze({
 market_create:["giveResource","giveAmount","wantResource","wantAmount"],market_accept:["offerId"],market_cancel:["offerId"],
 alliance_create:["name","tag"],alliance_apply:["allianceId"],alliance_withdraw:[],alliance_leave:[],alliance_disband:[],
 alliance_accept:["empireId"],alliance_reject:["empireId"],alliance_kick:["empireId"],alliance_promote:["empireId"],alliance_demote:["empireId"],alliance_transfer:["empireId"],
 diplomacy_propose_pact:["allianceId"],diplomacy_propose_peace:["allianceId"],diplomacy_accept:["allianceId"],diplomacy_reject:["allianceId"],diplomacy_withdraw:["allianceId"],diplomacy_war:["allianceId"],diplomacy_end_pact:["allianceId"]
});
const resources=["metal","cristal","hidrogeno"];
export function validateSocial(b){
 const fields=Object.hasOwn(socialFields,b?.kind)?socialFields[b.kind]:null;
 if(!fields||!uuid(b.requestId)||Object.keys(b).sort().join("|")!==["kind","requestId",...fields].sort().join("|"))throw Error("Invalid social order");
 for(const k of fields)if(k.endsWith("Id")&&!uuid(b[k]))throw Error("Invalid identifier");
 if(b.kind==="market_create"&&(!resources.includes(b.giveResource)||!resources.includes(b.wantResource)||b.giveResource===b.wantResource||![b.giveAmount,b.wantAmount].every(n=>Number.isInteger(n)&&n>=1&&n<=100000)))throw Error("Invalid offer");
 if(b.kind==="alliance_create"&&(typeof b.name!=="string"||b.name!==b.name.trim()||Array.from(b.name).length<3||Array.from(b.name).length>40||/[\x00-\x1f\x7f-\x9f]/.test(b.name)||typeof b.tag!=="string"||!/^[A-Z0-9]{2,6}$/.test(b.tag)))throw Error("Invalid alliance");
 return Object.freeze({...b});
}
export function socialPath(scope,id,part){
 if(scope==="universes"){
  const n=String(id);if(!/^[1-9][0-9]{0,18}$/.test(n)||BigInt(n)>9223372036854775807n||!["market","alliances","ranking","alliance-ranking"].includes(part))throw Error("Invalid route");
 }else if(scope!=="empires"||!uuid(id)||!["alliance","diplomacy"].includes(part))throw Error("Invalid route");
 return "/v1/"+scope+"/"+id+"/"+part;
}
export function diplomaticActions(role,enabled,r,serverTime){
 if(role!=="leader"||!enabled)return [];
 if(r?.proposal)return r.proposedByOwn?["diplomacy_withdraw"]:["diplomacy_accept","diplomacy_reject"];
 if(r?.state==="war")return ["diplomacy_propose_peace"];
 if(r?.state==="pact")return Date.parse(serverTime)-Date.parse(r.changedAt)>=86400000?["diplomacy_end_pact"]:[];
 return ["diplomacy_propose_pact","diplomacy_war"];
}
export function memberActions(role,targetRole,self,enabled){
 if(!enabled||self||role!=="leader"||targetRole==="leader")return [];
 return ["alliance_kick",targetRole==="member"?"alliance_promote":"alliance_demote","alliance_transfer"];
}
