import test from "node:test";
import assert from "node:assert/strict";
import {configReady,createClient} from "../online/client.mjs";
import config from "../online/config.mjs";
const good={enabled:true,authUrl:"https://auth.example.invalid",apiUrl:"https://api.example.invalid",publishableKey:"sb_publishable_test"};
const eid="00000000-0000-4000-8000-000000000101";
const response=(data,status=200)=>({ok:status>=200&&status<300,status,json:async()=>data});
test("default closed, reject secrets, insecure URL and path",()=>{
 assert.equal(configReady(config),false);
 for(const c of [{...good,authUrl:"http://example.invalid"},{...good,apiUrl:"https://u:p@api.example.invalid"},{...good,publishableKey:"sb_secret_test"},{...good,apiUrl:"https://api.example.invalid/v1"}])assert.equal(configReady(c),false);
 assert.throws(()=>createClient(config));
});
test("login, own empire, foundation, state and logout; separate auth and game credentials",async()=>{
 const calls=[];const c=createClient(good,async(url,opt)=>{calls.push([url,opt]);if(url.includes("/token?"))return response({access_token:"test-access",expires_in:3600,user:{email_confirmed_at:"2026-01-01"}});if(url.includes("/logout"))return response(null,204);return response({empire:{empire_id:eid}});});
 await assert.rejects(c.empires(),e=>e.status===401);
 await c.login("user@example.invalid","test-password");
 assert.equal(c.active(),true);
 await c.empires();await c.universes();await c.races();await c.found(1,"aster","My Empire");await c.state(eid);
 assert.equal(calls[0][1].headers.apikey,good.publishableKey);
 assert.equal(calls[1][1].headers.Authorization,"Bearer test-access");
 assert.equal(calls[1][1].headers.apikey,undefined);
 assert.equal(calls[1][1].credentials,"omit");
 assert.equal(calls[1][1].redirect,"error");
 assert.deepEqual(JSON.parse(calls[4][1].body),{universeId:1,raceId:"aster",name:"My Empire"});
 assert.throws(()=>c.state("../bad"));
 await c.logout();assert.equal(c.active(),false);await assert.rejects(c.state(eid),e=>e.status===401);
});
test("signup never grants session and unverified login is rejected",async()=>{
 const c=createClient(good,async()=>response({access_token:"fake",expires_in:3600,user:{}}));
 await c.signup("user@example.invalid","test-password");assert.equal(c.active(),false);
 await assert.rejects(c.login("user@example.invalid","test-password"),e=>e.status===403);
 assert.equal(c.active(),false);
});
test("401 invalidates session, 409 does not",async()=>{
 let status=409;const c=createClient(good,async url=>url.includes("/token?")?response({access_token:"test",expires_in:60,user:{email_confirmed_at:"yes"}}):response({},status));
 await c.login("a","b");await assert.rejects(c.empires(),e=>e.status===409);assert.equal(c.active(),true);
 status=401;await assert.rejects(c.empires(),e=>e.status===401);assert.equal(c.active(),false);
});

import {buildingCost,catalogCost,canAfford,projectProgress,createPendingOrder,validateOrder} from "../online/management.mjs";
test("building costs exact integer rounding; catalog and progress",()=>{
 assert.deepEqual(buildingCost("metal",1),{metal:465,cristal:186,hidrogeno:0});
 assert.deepEqual(buildingCost("solar",1),{metal:388,cristal:156,hidrogeno:0});
 assert.equal(buildingCost("metal",20),null);
 assert.deepEqual(catalogCost({metal:350,crystal:180,hydrogen:60},2),{metal:700,cristal:360,hidrogeno:120});
 assert.equal(canAfford({metal:"699",cristal:"500",hidrogeno:"500"},{metal:700,cristal:360,hidrogeno:120}),false);
 const job={dueAt:"2026-01-01T00:00:10Z",durationSeconds:10};
 assert.deepEqual(projectProgress(job,"2026-01-01T00:00:00Z",5000),{seconds:5,percent:50});
 assert.deepEqual(projectProgress(job,"2026-01-01T00:00:00Z",15000),{seconds:0,percent:100});
});
test("command retry preserves same id and body after network error",async()=>{
 const calls=[];let fail=true;const c=createClient(good,async(url,opt)=>{
  if(url.includes("/token?"))return response({access_token:"test",expires_in:60,user:{email_confirmed_at:"yes"}});
  if(url.endsWith("/catalog"))return response({technologies:[],units:[]});
  calls.push([url,opt.body]);if(fail){fail=false;throw new Error("network");}return response({construction:{ok:true}});
 });
 await c.login("a","b");await c.catalog();
 const order=createPendingOrder(eid,{kind:"build",planetId:"1",buildingId:"metal"},eid);
 await assert.rejects(c.command(order.empireId,order.body));
 await c.command(order.empireId,order.body);assert.deepEqual(calls[0],calls[1]);
 assert.throws(()=>validateOrder({...order.body,cost:0}));
 assert.throws(()=>validateOrder({kind:"manufacture",planetId:"1",requestId:eid,unitId:"caza",quantity:true}));
 assert.throws(()=>validateOrder({...order.body,planetId:"9223372036854775808"}));
});

import {validateMission,sectorPath,allowedMissions,missionCountdown} from "../online/operations.mjs";
test("strict mission payloads, immutable nested cargo and fleet",()=>{
 const b={requestId:eid,planetId:"9007199254740993",targetId:"2"};
 const tr=validateMission({...b,kind:"transport",quantity:1,cargo:{metal:500,cristal:500,hidrogeno:0}});
 assert.equal(tr.planetId,"9007199254740993");assert.ok(Object.isFrozen(tr.cargo));
 assert.throws(()=>validateMission({...tr,cargo:{metal:1001,cristal:0,hidrogeno:0}}));
 assert.throws(()=>validateMission({...b,kind:"attack",fleet:{torreta:1}}));
 assert.throws(()=>validateMission({...b,kind:"conquer",fleet:{caza:1}}));
 assert.throws(()=>validateMission({...b,kind:"spy",quantity:101}));
 assert.throws(()=>validateMission({...b,kind:"colonize",fuel:0}));
 assert.equal(validateOrder({...b,kind:"attack",fleet:{fragata:1}}).fleet.fragata,1);
 assert.equal(validateMission({kind:"unload_loot",requestId:eid,missionId:eid}).missionId,eid);
});
test("sector boundaries and server flag gating",()=>{
 assert.equal(sectorPath("1",5,1000),"/v1/universes/1/sectors/5/1000");
 assert.throws(()=>sectorPath("1",6,1));assert.throws(()=>sectorPath("../1",1,1));
 const p={planetId:"1",galaxy:1,inventory:{arca:1,carguero:1,fragata:1,sonda:1},resources:{hidrogeno:200}};
 const r={propulsion:1,espionaje:1,armamento:1},q={planetId:"2",galaxy:1,type:"Terrestre",status:"occupied"};
 assert.deepEqual(allowedMissions(p,q,r,{pvp:false,conquest:false}),["spy"]);
 assert.deepEqual(allowedMissions(p,q,r,{pvp:true,conquest:true}),["spy","attack","conquer"]);
 assert.deepEqual(allowedMissions(p,{...q,status:"free"},r,{}),["colonize","spy"]);
 assert.deepEqual(allowedMissions(p,{...q,status:"own"},r,{}),["spy","transport"]);
 assert.equal(missionCountdown({phase:"outbound",arrive_at:"2026-01-01T00:00:10Z"},"2026-01-01T00:00:00Z",5000),5);
 assert.equal(missionCountdown({phase:"holding"},"2026-01-01T00:00:00Z",0),null);
});
test("sector and fleet command use authoritative URL and unchanged UUID",async()=>{
 const calls=[];const c=createClient(good,async(url,opt)=>{if(url.includes("/token?"))return response({access_token:"test",expires_in:60,user:{email_confirmed_at:"yes"}});calls.push([url,opt]);return response({});});
 await c.login("a","b");await c.features();await c.sector("1",2,3);
 const order=createPendingOrder(eid,{kind:"spy",planetId:"1",targetId:"2",quantity:5},eid);
 await c.command(eid,order.body);
 assert.equal(calls[1][0],good.apiUrl+"/v1/universes/1/sectors/2/3");
 assert.deepEqual(JSON.parse(calls[2][1].body),order.body);
});

import {validateSocial,socialPath,diplomaticActions,memberActions} from "../online/community.mjs";
test("strict social commands and permission presentation",()=>{
 const b={kind:"market_create",requestId:eid,giveResource:"metal",giveAmount:500,wantResource:"cristal",wantAmount:250};
 assert.deepEqual(validateOrder(b),b);assert.ok(Object.isFrozen(validateSocial(b)));
 assert.throws(()=>validateSocial({...b,giveAmount:true}));
 assert.throws(()=>validateSocial({...b,wantResource:"metal"}));
 assert.throws(()=>validateSocial({...b,price:0}));
 assert.throws(()=>validateSocial({kind:"alliance_create",requestId:eid,name:"Nova",tag:"bad"}));
 assert.deepEqual(diplomaticActions("member",true,null,"2026-01-02"),[]);
 assert.deepEqual(diplomaticActions("leader",true,{proposal:"pact",proposedByOwn:false},"2026-01-02"),["diplomacy_accept","diplomacy_reject"]);
 assert.deepEqual(diplomaticActions("leader",true,{state:"pact",changedAt:"2026-01-01T00:00:00Z"},"2026-01-01T23:59:59Z"),[]);
 assert.deepEqual(diplomaticActions("leader",true,{state:"pact",changedAt:"2026-01-01T00:00:00Z"},"2026-01-02T00:00:00Z"),["diplomacy_end_pact"]);
 assert.deepEqual(memberActions("officer","member",false,true),[]);
 assert.deepEqual(memberActions("leader","member",true,true),[]);
 assert.equal(socialPath("universes","1","alliance-ranking"),"/v1/universes/1/alliance-ranking");
 assert.throws(()=>socialPath("universes","../1","market"));
});
test("community read and command endpoints",async()=>{
 const calls=[];const c=createClient(good,async(url,opt)=>{if(url.includes("/token?"))return response({access_token:"test",expires_in:60,user:{email_confirmed_at:"yes"}});calls.push([url,opt]);return response({});});
 await c.login("a","b");await c.market(1);await c.alliances(1);await c.ownAlliance(eid);await c.diplomacy(eid);await c.ranking(1);await c.allianceRanking(1);
 const order=createPendingOrder(eid,{kind:"alliance_apply",allianceId:eid},eid);
 await c.command(eid,order.body);
 assert.equal(calls.length,7);assert.equal(calls[3][0],good.apiUrl+"/v1/empires/"+eid+"/diplomacy");assert.deepEqual(JSON.parse(calls[6][1].body),order.body);
});

import {orderJournal} from "../online/management.mjs";
test("order journal survives reload, isolates empire and endpoint, and refuses overwrite",()=>{
 const data=new Map(),storage={getItem:k=>data.get(k)??null,setItem:(k,v)=>data.set(k,v),removeItem:k=>data.delete(k)};
 const a=orderJournal(storage,good.apiUrl,good.authUrl),other="00000000-0000-4000-8000-000000000102";
 const order=createPendingOrder(eid,{kind:"build",planetId:"1",buildingId:"metal"},eid);
 a.save(order);const b=orderJournal(storage,good.apiUrl,good.authUrl);
 assert.deepEqual(b.load(eid),order);assert.ok(Object.isFrozen(b.load(eid).body));assert.equal(b.load(other),null);
 assert.equal(orderJournal(storage,"https://other.invalid",good.authUrl).load(eid),null);
 assert.throws(()=>b.save(createPendingOrder(eid,{kind:"build",planetId:"1",buildingId:"solar"},other)));
 assert.throws(()=>b.clear(eid,other));assert.deepEqual(b.load(eid),order);
 b.clear(eid,eid);assert.equal(a.load(eid),null);
});
test("journal rejects tampering and unavailable storage",()=>{
 const data=new Map(),storage={getItem:k=>data.get(k)??null,setItem:(k,v)=>data.set(k,v),removeItem:k=>data.delete(k)};
 const j=orderJournal(storage,good.apiUrl,good.authUrl);
 const order=createPendingOrder(eid,{kind:"build",planetId:"1",buildingId:"metal"},eid);j.save(order);
 const k=[...data.keys()][0];data.set(k,JSON.stringify({...order,body:{...order.body,cost:0}}));assert.throws(()=>j.load(eid));
 const blocked=orderJournal({...storage,setItem(){throw Error("quota");}},good.apiUrl,good.authUrl);
 data.clear();assert.throws(()=>blocked.save(order));
});
