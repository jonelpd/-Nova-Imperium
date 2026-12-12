import test from "node:test";
import assert from "node:assert/strict";
import {configReady,createClient} from "../online/client.mjs";
import config from "../online/config.mjs";
const good={enabled:true,authUrl:"https://auth.example.invalid",apiUrl:"https://api.example.invalid",publishableKey:"sb_publishable_test"};
const eid="00000000-0000-4000-8000-000000000101";
const response=(data,status=200)=>({ok:status>=200&&status<300,status,json:async()=>data});
test("published config is safe; reject secrets, insecure URL and path",()=>{
 // Alpha abierta (12-12-2026): config válida, solo datos públicos y registro de cuentas activo.
 assert.equal(configReady(config),config.enabled===true);
 assert.equal(typeof config.registrationEnabled,"boolean");
 assert.doesNotMatch(JSON.stringify(config),/sb_secret_|service_role|postgres(ql)?:\/\//);
 assert.equal(configReady({...config,enabled:false}),false);
 for(const c of [{...good,authUrl:"http://example.invalid"},{...good,apiUrl:"https://u:p@api.example.invalid"},{...good,publishableKey:"sb_secret_test"},{...good,apiUrl:"https://api.example.invalid/v1"}])assert.equal(configReady(c),false);
 assert.throws(()=>createClient({...config,enabled:false}));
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

import {validateMission,sectorPath,allowedMissions,missionCountdown,RACE_ROLES} from "../online/operations.mjs";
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

test("recycle missions: strict shape and availability",()=>{
 const rid="11111111-1111-4111-8111-111111111111";
 assert.equal(validateMission({kind:"recycle",requestId:rid,planetId:"1",targetId:"2",quantity:3}).quantity,3);
 assert.throws(()=>validateMission({kind:"recycle",requestId:rid,planetId:"1",targetId:"2",quantity:0}));
 assert.throws(()=>validateMission({kind:"recycle",requestId:rid,planetId:"1",targetId:"2",quantity:3,cargo:{}}));
 assert.equal(validateMission({kind:"unload_recycle",requestId:rid,missionId:rid}).missionId,rid);
 const origin={planetId:"1",galaxy:1,system:1,orbit:3,inventory:{reciclador:"2"},resources:{hidrogeno:500}};
 const target={planetId:"2",galaxy:1,system:1,orbit:1,status:"occupied",type:"Volcánico"};
 assert.ok(!allowedMissions(origin,target,{propulsion:1},{pvp:false}).includes("recycle"));
 assert.ok(allowedMissions(origin,{...target,debris:{metal:"10",cristal:"0"}},{propulsion:1},{pvp:false}).includes("recycle"));
 assert.ok(!allowedMissions({...origin,inventory:{}},{...target,debris:{metal:"10",cristal:"0"}},{propulsion:1},{pvp:false}).includes("recycle"));
 assert.ok(!allowedMissions(origin,{...target,debris:{metal:"10",cristal:"0"}},{},{pvp:false}).includes("recycle"));
});

test("racial rosters: same 8 roles per race and role-based missions",()=>{
 const rid="11111111-1111-4111-8111-111111111111";
 for(const race of ["aster","veyrathi","kharzul","nexari"]){assert.equal(Object.keys(RACE_ROLES[race]).length,22);for(const r of ["carga","colonizadora","defensa_ataque","defensa_escudo","espionaje","ligera","pesada","reciclaje","insignia","defensa_fortaleza","defensa_escudo_mayor"])assert.ok(RACE_ROLES[race][r],race+" "+r);}
 assert.equal(new Set(Object.values(RACE_ROLES).flatMap(r=>Object.values(r))).size,88);
 assert.equal(validateMission({kind:"attack",requestId:rid,planetId:"1",targetId:"2",fleet:{behemot:2,"colmena-de-guerra":3}}).fleet.behemot,2);
 assert.equal(validateMission({kind:"conquer",requestId:rid,planetId:"1",targetId:"2",fleet:{"madre-del-abismo":1}}).fleet["madre-del-abismo"],1);
 assert.throws(()=>validateMission({kind:"conquer",requestId:rid,planetId:"1",targetId:"2",fleet:{acechador:4,enjambre:2}}));
 const k=RACE_ROLES.kharzul;
 assert.equal(validateMission({kind:"attack",requestId:rid,planetId:"1",targetId:"2",fleet:{enjambre:5,portador:1}}).fleet.enjambre,5);
 assert.throws(()=>validateMission({kind:"attack",requestId:rid,planetId:"1",targetId:"2",fleet:{portador:1}}));
 assert.throws(()=>validateMission({kind:"conquer",requestId:rid,planetId:"1",targetId:"2",fleet:{enjambre:1}}));
 assert.equal(validateMission({kind:"conquer",requestId:rid,planetId:"1",targetId:"2",fleet:{leviatan:1}}).fleet.leviatan,1);
 const origin={planetId:"1",galaxy:1,inventory:{[k.espionaje]:"2",[k.ligera]:"3",sonda:"9"},resources:{hidrogeno:500}};
 const target={planetId:"2",galaxy:1,status:"occupied",type:"Helado"};
 assert.deepEqual(allowedMissions(origin,target,{espionaje:1,armamento:1},{pvp:true},k),["spy","attack"]);
 assert.deepEqual(allowedMissions({...origin,inventory:{sonda:"9",caza:"9"}},target,{espionaje:1,armamento:1},{pvp:true},k),[]);
});
test("battle replay follows the combat report round by round",async()=>{
 const {planBattle,roundSummary,outcomeLabel,spriteBudget,visibleSprites}=await import("../online/replay.mjs");
 const {DEMO_BATTLES,DEMO_CATALOG}=await import("../online/replay-samples.mjs");
 const look=id=>{const c=DEMO_CATALOG[id];return c&&{name:c[0],role:c[1],race:c[2],art:!!c[3]};};
 for(const report of DEMO_BATTLES){
  const plan=planBattle(report,look);
  assert.equal(plan.frames.length,report.rounds.length);
  for(const key of ["attacker","defender"]){
   const side=plan.sides[key],init=side.states[0],last=side.states.at(-1);
   // Initial forces = survivors + losses; final state = reported survivors.
   for(const g of side.groups){assert.equal(init[g.id],(report[key].survivors[g.id]||0)+(report[key].losses[g.id]||0));assert.equal(last[g.id]||0,report[key].survivors[g.id]||0);
    assert.ok(g.k>=1&&g.k<=Math.min(10,g.count0));}
   // Counts never grow between rounds (regeneration heals hull, it does not revive ships).
   for(let i=1;i<side.states.length;i++)for(const g of side.groups)assert.ok((side.states[i][g.id]||0)<=(side.states[i-1][g.id]||0));
  }
  assert.match(roundSummary(plan,0),/^Ronda 1\. Atacante: .+\. Defensor: .+\.$/);
 }
 const races=DEMO_BATTLES.map(r=>planBattle(r,look)).map(p=>p.sides.attacker.race+">"+p.sides.defender.race);
 assert.deepEqual(races,["aster>kharzul","veyrathi>nexari","kharzul>veyrathi"]);
 // Point of view: the same result reads as victory or defeat depending on who reads it.
 const win=planBattle({...DEMO_BATTLES[0],side:"attacker"},look),lose=planBattle({...DEMO_BATTLES[0],side:"defender"},look);
 assert.equal(outcomeLabel(win).title,"Victoria");assert.equal(outcomeLabel(lose).title,"Derrota");
 assert.equal(outcomeLabel(planBattle({...DEMO_BATTLES[0],outcome:"draw"},look)).title,"Empate");
 // Sprite budget: unique units show one sprite and survivors never vanish from the screen.
 assert.equal(spriteBudget(1),1);assert.equal(spriteBudget(0),0);assert.equal(spriteBudget(1000),10);
 assert.equal(visibleSprites(10,1000,1),1);assert.equal(visibleSprites(10,1000,0),0);assert.equal(visibleSprites(10,1000,1000),10);
 // A malformed report must not throw.
 assert.equal(planBattle({},look).frames.length,0);
});
test("research levels follow the server formula",async()=>{
 const {researchStep}=await import("../online/management.mjs");
 const energia={tech_id:"energia",lab:1,metal:350,crystal:250,hydrogen:0,seconds:18,max_level:12,factor:2,time_factor:1.5};
 assert.deepEqual(researchStep(energia,0),{level:0,max:12,next:1,lab:1,seconds:18,cost:{metal:350,cristal:250,hidrogeno:0}});
 assert.deepEqual(researchStep(energia,2).cost,{metal:1400,cristal:1000,hidrogeno:0});
 assert.equal(researchStep(energia,2).lab,2);assert.equal(researchStep(energia,4).lab,3);
 assert.equal(researchStep(energia,12).next,null);
 assert.equal(researchStep({...energia,max_level:1},1).next,null);
 assert.equal(researchStep(null,0),null);
 // Catálogos antiguos sin columnas de nivel: un único nivel.
 assert.equal(researchStep({lab:1,metal:1,crystal:1,hydrogen:0,seconds:1},1).next,null);
});
test("expeditions: validation, flight log and story",async()=>{
 const {validateMission}=await import("../online/operations.mjs");
 const E=await import("../online/expeditions.mjs");
 const ok={kind:"expedition",requestId:"7b0f6f8e-2d4c-4e8a-9a51-0e7d3c6b1a22",planetId:"12",galaxy:2,system:300,fleet:{caza:5,carguero:2,sonda:1},explore:2};
 assert.deepEqual(validateMission(ok).fleet,{caza:5,carguero:2,sonda:1});
 for(const bad of [{...ok,explore:4},{...ok,system:1001},{...ok,fleet:{}},{...ok,fleet:{arca:1}},{...ok,fleet:{caza:1001}},{...ok,targetId:"5"}])assert.throws(()=>validateMission(bad));
 const x={mission_id:"7b0f6f8e-2d4c-4e8a-9a51-0e7d3c6b1a22",explore:2,travel_seconds:40,target:{galaxy:2,system:300,orbit:16},
  arrive_at:"2026-12-12T10:00:40Z",explore_until:"2026-12-12T10:02:10Z",return_at:null,phase:"outbound",fleet:{caza:5}};
 const t=s=>Date.parse(s);
 assert.equal(E.expeditionPhase(x,t("2026-12-12T10:00:10Z")),"outbound");
 assert.equal(E.expeditionPhase(x,t("2026-12-12T10:01:00Z")),"exploring");
 assert.equal(E.expeditionPhase(x,t("2026-12-12T10:03:00Z")),"waiting");
 assert.equal(E.expeditionPhase({...x,phase:"returning",return_at:"2026-12-12T10:03:00Z"},t("2026-12-12T10:02:30Z")),"returning");
 assert.ok(Math.abs(E.phaseProgress(x,t("2026-12-12T10:00:20Z"))-.5)<1e-9);
 // The log grows over time, is deterministic, and is identical whatever the (still unknown) outcome.
 const a=E.flightLog(x,t("2026-12-12T10:01:30Z")),b=E.flightLog({...x,outcome:"pirates"},t("2026-12-12T10:01:30Z"));
 assert.deepEqual(a,b);assert.ok(a.length>=3&&a.length<E.flightLog(x,t("2026-12-12T10:03:00Z")).length);
 assert.match(a[0].text,/\[2:300:16\]/);
 // Story: race voice, outcome title, variant in range; unknown values fall back safely.
 const s=E.expeditionStory({outcome:"relic",variant:6,race:"veyrathi"});
 assert.equal(s.title,"Reliquia de los Antiguos");assert.equal(s.captain,"Custodia Aelith");assert.ok(s.text.length>40);
 assert.equal(E.expeditionStory({outcome:"??",variant:-1}).outcome,"nothing");
 assert.equal(E.expeditionArt({outcome:"ships",found:{halcon:2}},id=>id==="halcon"),"halcon");
 assert.equal(E.expeditionArt({outcome:"blackhole"}),"singularidad");
 assert.equal(E.expeditionFuel(10,E.deepSpaceDistance({galaxy:1,system:5},1,5),2),Math.ceil((8+30/5)*10+2*10*2));
});
test("live portal: refresh timing and notices",async()=>{
 const L=await import("../online/live.mjs");
 const now=Date.parse("2026-12-12T10:00:00Z"),iso=ms=>new Date(now+ms).toISOString();
 const base={empire_id:"e1",planets:[{planetId:"1",galaxy:1,system:2,orbit:3,type:"Terrestre",buildings:{metal:3},inventory:{caza:5}}],reports:[{id:10,payload:{kind:"battle"}}],incoming:[]};
 // Nothing pending: watch for hostile fleets once per minute.
 assert.equal(L.nextRefreshDelay(base,now),L.POLL_IDLE_MS);
 // The nearest due item wins (plus a grace period for the worker), never below the minimum.
 const busy={...base,research_job:{techId:"energia",dueAt:iso(20000)},expeditions:[{phase:"outbound",explore_until:iso(9000)}]};
 assert.equal(L.nextRefreshDelay(busy,now),9000+L.DUE_GRACE_MS);
 assert.equal(L.nextRefreshDelay({...base,research_job:{dueAt:iso(500)}},now),L.MIN_DELAY_MS);
 // Already overdue but not yet processed by the worker: retry soon.
 assert.equal(L.nextRefreshDelay({...base,research_job:{dueAt:iso(-10000)}},now),L.MIN_DELAY_MS*2);
 // First load or another empire: no notices.
 assert.deepEqual(L.liveNotices(null,base),[]);assert.deepEqual(L.liveNotices(base,{...base,empire_id:"e2"}),[]);
 const prev={...base,research_job:{techId:"energia"},planets:[{...base.planets[0],construction:{buildingId:"metal"},manufacturing:{unitId:"caza",quantity:5}}]};
 const next={...base,research:{energia:3},reports:[{id:11,payload:{kind:"expedition",outcome:"relic",resources:{metal:900,cristal:100}}},...base.reports],
  incoming:[{arrive_at:iso(60000),target_id:"1",ships:40,origin:{galaxy:1,system:9,orbit:2},target:{galaxy:1,system:2,orbit:3}}],
  planets:[{...base.planets[0],buildings:{metal:4}}]};
 const n=L.liveNotices(prev,next,{energia:"Energía",metal:"Mina de metal",caza:"Caza"});
 const titles=n.map(x=>x.title);
 assert.ok(titles.includes("¡Reliquia de los Antiguos!"));assert.ok(titles.includes("¡Flota hostil detectada!"));
 assert.ok(titles.includes("Investigación completada"));assert.ok(titles.includes("Construcción terminada"));assert.ok(titles.includes("Producción terminada"));
 assert.match(n.find(x=>x.title==="Investigación completada").text,/Energía · nivel 3/);
 assert.match(n.find(x=>x.title==="Construcción terminada").text,/Mina de metal · nivel 4/);
 assert.equal(n.find(x=>x.title.startsWith("¡Flota")).tone,"danger");
 assert.equal(new Set(n.map(x=>x.key)).size,n.length);
 // Same snapshot again: nothing new.
 assert.deepEqual(L.liveNotices(next,next),[]);
 // A lost planet is reported.
 assert.equal(L.liveNotices(base,{...base,planets:[]})[0].title,"Planeta perdido");
});
test("tutorial: narrated view, order shape and notices",async()=>{
 const T=await import("../online/tutorial.mjs");
 const {validateMission}=await import("../online/operations.mjs");
 const steps=Array.from({length:12},(_,i)=>({step:i+1,goal:i===0?"start":i===9?"role":"building",target:i===9?"ligera":"metal",level:2,reward:{metal:100*(i+1),cristal:50,hidrogeno:0},done:i<2}));
 const tut={claimed:[1],steps};
 const v=T.tutorialView(tut,"veyrathi",id=>({metal:"Mina de metal"})[id]||id,{ligera:"Arco prismático"});
 assert.equal(v.step,2);assert.equal(v.done,true);assert.equal(v.captain,"Custodia Aelith");
 assert.match(v.goal,/mina de metal a nivel 2/);assert.match(v.line,/metal/);assert.equal(v.anchor,"#world");
 assert.equal(T.rewardLabel(v.reward),"+200 metal · +50 cristal");
 // Unknown race falls back to Aster; no tutorial in the snapshot means no panel.
 assert.equal(T.tutorialView(tut,"zzz").captain,"Capitana Ilse Varga");assert.equal(T.tutorialView(null),null);
 const nine={claimed:[1,2,3,4,5,6,7,8,9],steps};
 assert.match(T.tutorialView(nine,"kharzul",x=>x,{ligera:"Enjambre"}).goal,/1 Enjambre/);
 const fin=T.tutorialView({claimed:steps.map(s=>s.step),steps},"nexari");assert.equal(fin.finished,true);assert.match(fin.line,/Protocolo/);
 // Every race has a line for every step.
 for(const r of ["aster","veyrathi","kharzul","nexari"])for(let i=0;i<12;i++){const t={claimed:Array.from({length:i},(_,k)=>k+1),steps};assert.ok(T.tutorialView(t,r).line.length>20,r+i);}
 // Order shape: only {kind, requestId, step 1..12}.
 const rid="11111111-1111-4111-8111-111111111111";
 assert.ok(validateMission({kind:"tutorial_claim",requestId:rid,step:3}));
 for(const bad of [{step:0},{step:13},{step:"3"},{step:3,planetId:"1"}])assert.throws(()=>validateMission({kind:"tutorial_claim",requestId:rid,...bad}));
 // Notices: newly met objective, then reward received; nothing on an identical snapshot.
 const a={empire_id:"e",tutorial:{claimed:[1],steps:steps.map(s=>({...s,done:s.step<2}))}};
 const b={empire_id:"e",tutorial:{claimed:[1],steps}};
 const c={empire_id:"e",tutorial:{claimed:[1,2],steps}};
 assert.deepEqual(T.tutorialNotices(a,b,"aster").map(n=>n.title),["Misión cumplida"]);
 assert.deepEqual(T.tutorialNotices(b,c,"aster").map(n=>n.title),["Recompensa recibida"]);
 assert.deepEqual(T.tutorialNotices(c,c),[]);
 const done11={empire_id:"e",tutorial:{claimed:steps.slice(0,11).map(s=>s.step),steps:steps.map(s=>({...s,done:true}))}};
 const done12={empire_id:"e",tutorial:{claimed:steps.map(s=>s.step),steps:steps.map(s=>({...s,done:true}))}};
 assert.deepEqual(T.tutorialNotices(done11,done12,"kharzul").map(n=>n.title),["Recompensa recibida","Primera hora completada"]);
});
test("moons: view, jump targets, phalanx lines, notices and order shape",async()=>{
 const M=await import("../online/moons.mjs");
 const {validateMission}=await import("../online/operations.mjs");
 const L=await import("../online/live.mjs");
 const now=Date.parse("2026-12-12T10:00:00Z"),iso=ms=>new Date(now+ms).toISOString();
 const nx=(m,c,h,s)=>({metal:m,cristal:c,hidrogeno:h,seconds:s});
 const moon={planetId:"7",sizeKm:5000,base:0,phalanx:0,gate:0,upgrade:null,upgradeDue:null,gateReadyAt:null,phalanxRange:null,next:{base:nx(4000,8000,2000,90),phalanx:nx(4000,8000,4000,120),gate:nx(40000,80000,40000,600)}};
 let v=M.moonView(moon,"kharzul",{metal:1e6,cristal:1e6,hidrogeno:1e6},now);
 assert.equal(v.name,"Nido lunar");assert.deepEqual(v.facilities.map(f=>f.name),["Colmena lunar","Antenas del enjambre","Túnel de esporas"]);
 assert.equal(v.facilities[0].block,null);assert.match(v.facilities[1].block,/Requiere Colmena lunar 1/);assert.match(v.facilities[2].block,/Requiere Colmena lunar 2/);
 assert.equal(M.moonView(moon,"aster",{metal:10,cristal:10,hidrogeno:10},now).facilities[0].block,"Recursos insuficientes");
 v=M.moonView({...moon,base:2,upgrade:"base",upgradeDue:iso(60000)},"aster",{metal:1e6,cristal:1e6,hidrogeno:1e6},now);
 assert.equal(v.busy,true);assert.equal(v.facilities[0].block,"Mejorando");assert.equal(v.facilities[2].block,"Luna ocupada");
 assert.equal(M.moonView({...moon,gate:1,next:{...moon.next,gate:null}},"aster",{},now).facilities[2].block,"Nivel máximo");
 assert.equal(M.moonView(null),null);
 // Jump targets: own moons with a gate that are not recharging.
 const moons=[{planetId:"1",gate:1},{planetId:"2",gate:1},{planetId:"3",gate:0},{planetId:"4",gate:1,gateReadyAt:iso(1000)}];
 assert.deepEqual(M.jumpTargets(moons,"1",now).map(m=>m.planetId),["2"]);
 // Phalanx lines.
 const lines=M.phalanxLines([{kind:"attack",empire:"Kael",phase:"outbound",eta:iso(1),ships:12000,origin:{galaxy:1,system:3,orbit:8},target:{galaxy:1,system:3,orbit:5}},
  {kind:"transport",empire:"Vesta",phase:"returning",eta:iso(2),ships:3,origin:{galaxy:1,system:3,orbit:5},target:{galaxy:1,system:2,orbit:9}}]);
 assert.equal(lines[0].hostile,true);assert.match(lines[0].text,/Ataque de Kael · \[1:3:8\] → \[1:3:5\] · 12\.000 naves/);assert.match(lines[1].text,/←/);
 // Live notices for moon birth and phalanx scans, and the moon upgrade timer.
 const prev={empire_id:"e",race_id:"veyrathi",reports:[{id:1,payload:{kind:"battle",side:"attacker",outcome:"attacker"}}]};
 const next={...prev,reports:[{id:3,payload:{kind:"phalanx",galaxy:1,system:4,movements:[]}},{id:2,payload:{kind:"moon",sizeKm:6200}},...prev.reports]};
 const n=L.liveNotices(prev,next);
 assert.deepEqual(n.map(x=>x.title),["¡Ha nacido una luna cristalina!","Escaneo del phalanx"]);assert.match(n[0].text,/6200 km/);
 assert.equal(L.nextRefreshDelay({moons:[{upgradeDue:iso(20000)}]},now),20000+L.DUE_GRACE_MS);
 // Order shapes.
 const rid="11111111-1111-4111-8111-111111111111";
 assert.ok(validateMission({kind:"moon_build",requestId:rid,planetId:"7",facility:"gate"}));
 assert.ok(validateMission({kind:"phalanx",requestId:rid,planetId:"7",galaxy:2,system:900}));
 assert.ok(validateMission({kind:"moon_jump",requestId:rid,planetId:"7",targetId:"8",fleet:{caza:5}}));
 for(const bad of [{kind:"moon_build",planetId:"7",facility:"torre"},{kind:"phalanx",planetId:"7",galaxy:6,system:1},{kind:"moon_jump",planetId:"7",targetId:"7",fleet:{caza:1}},{kind:"moon_jump",planetId:"7",targetId:"8",fleet:{}}])
  assert.throws(()=>validateMission({requestId:rid,...bad}),undefined,JSON.stringify(bad));
 // drawMoon only uses a 2D context and never throws for any race.
 const calls=[];const ctx=new Proxy({},{get:(t,k)=>k in t?t[k]:(k==="createRadialGradient"||k==="createLinearGradient")?()=>({addColorStop(){}}):(...a)=>calls.push(k),set:(t,k,v)=>(t[k]=v,true)});
 for(const r of ["aster","veyrathi","kharzul","nexari"])M.drawMoon(ctx,128,42,r,5);
 assert.ok(calls.includes("arc"));
});
test("fleet map: feed, timeline and list lines",async()=>{
 const F=await import("../online/fleetmap.mjs");
 const now=Date.parse("2026-12-12T10:00:00Z"),iso=ms=>new Date(now+ms).toISOString(),c=(g,s,o)=>({galaxy:g,system:s,orbit:o});
 const snap={server_time:iso(0),
  planets:[{planetId:"1",galaxy:1,system:2,orbit:3,homeworld:true},{planetId:"9",galaxy:2,system:5,orbit:1,homeworld:false}],
  moons:[{planetId:"9"}],
  attacks:[{mission_id:7,phase:"outbound",origin:c(1,2,3),target:c(1,40,4),arrive_at:iso(60000),return_at:iso(180000),fleet:{caza:10,fragata:2}},
           {mission_id:8,phase:"done",origin:c(1,2,3),target:c(1,40,4),arrive_at:iso(-9e5),return_at:iso(-1e5),fleet:{caza:1}}],
  expeditions:[{mission_id:3,phase:"outbound",origin:c(1,2,3),target:c(2,318,16),travel_seconds:100,arrive_at:iso(-20000),explore_until:iso(70000),return_at:iso(170000),fleet:{caza:12}}],
  incoming:[{arrive_at:iso(300000),target_id:"1",ships:40,origin:c(1,310,2),target:c(1,2,3)}],
  reports:[{id:5,created_at:iso(-60000),payload:{kind:"phalanx",galaxy:1,system:40,movements:[
     {kind:"attack",empire:"Kael",phase:"outbound",eta:iso(840000),ships:212,origin:c(1,41,8),target:c(1,40,5)},
     {kind:"transport",empire:"Vesta",phase:"returning",eta:iso(-5000),ships:3,origin:c(1,40,5),target:c(1,39,9)}]}},
   {id:4,created_at:iso(-9e5),payload:{kind:"phalanx",galaxy:1,system:40,movements:[{kind:"spy",empire:"Old",phase:"outbound",eta:iso(9e6),ships:1,origin:c(1,1,1),target:c(1,40,1)}]}}]};
 const {own,fleets}=F.fleetFeed(snap,now);
 assert.deepEqual(own.map(o=>[o.g,o.s,o.home,o.moon]),[[1,2,true,false],[2,5,false,true]]);
 assert.deepEqual(fleets.map(f=>f.kind).sort(),["attack","expedition","incoming","sighted"]);   // done y movimientos pasados fuera; solo el escaneo más reciente
 const atk=fleets.find(f=>f.kind==="attack");
 assert.equal(atk.ships,12);assert.equal(atk.depart,now-60000);                                   // ida simétrica a la vuelta
 assert.deepEqual(F.fleetPosition(atk,now),{stage:"outbound",p:.5,left:60000});
 assert.equal(F.fleetPosition(atk,now+120000).stage,"returning");
 assert.equal(F.fleetPosition(atk,now+200000).stage,"done");
 const exp=fleets.find(f=>f.kind==="expedition");
 assert.equal(F.fleetPosition(exp,now).stage,"holding");                                          // explorando en el espacio profundo
 const line=F.fleetLine(exp,now);assert.equal(line.stage,"explorando");assert.equal(line.where,"2:318:∞");assert.equal(line.left,70);
 assert.equal(F.fleetPosition(exp,now+120000).stage,"returning");
 const inc=fleets.find(f=>f.kind==="incoming");assert.equal(F.fleetPosition(inc,now+299000).stage,"outbound");assert.equal(F.fleetPosition(inc,now+301000).stage,"done");
 const s=fleets.find(f=>f.kind==="sighted");assert.equal(s.who,"Kael");assert.equal(s.mission,"attack");
 assert.match(F.fleetLine(s,now).name,/Ataque de Kael/);
 assert.deepEqual(F.fleetFeed(null),{own:[],fleets:[]});
});

test("mensajería: borradores, avisos y respuestas", async () => {
  const m = await import("../online/messages.mjs");
  const ok = m.validateDraft({to: " Lyra ", subject: " Tratado ", body: "Hola\r\n\tamigo  \n"}, "Orion");
  assert.deepEqual(ok, {ok: true, body: {kind: "message_send", to: "Lyra", subject: "Tratado", body: "Hola\n  amigo"}});
  assert.equal(m.validateDraft({to: "orion", subject: "x", body: "y"}, "Orion").ok, false);
  assert.equal(m.validateDraft({to: "Ly", subject: "x", body: "y"}).ok, false);
  assert.equal(m.validateDraft({to: "Lyra", subject: "x".repeat(81), body: "y"}).ok, false);
  assert.equal(m.validateDraft({to: "Lyra", subject: "x", body: "y".repeat(2001)}).ok, false);
  assert.equal(m.validateDraft({to: "Lyra", subject: "x", body: "a\u0000b"}).ok, false);
  assert.equal(m.validateDraft({to: "Lyra", subject: "x", body: "   \n "}).ok, false);
  assert.deepEqual(m.validateDraft({channel: "alliance", subject: "Plan", body: "Al alba"}).body, {kind: "message_send", channel: "alliance", subject: "Plan", body: "Al alba"});
  const r = m.replyDraft({from: "Lyra", subject: "Re: Paz", body: "uno\ndos"});
  assert.equal(r.subject, "Re: Paz"); assert.equal(r.to, "Lyra"); assert.match(r.body, /> uno\n> dos/);
  assert.equal(m.replyDraft({from: "A", subject: "x".repeat(80), body: ""}).subject.length, 80);
  const prev = {empire_id: "e", messages: {unread: 0, latest: null}};
  const next = {empire_id: "e", messages: {unread: 3, latest: {id: "9", from: "Lyra", subject: "Hola"}}};
  const n = m.messageNotices(prev, next);
  assert.equal(n.length, 1); assert.equal(n[0].title, "Nuevo mensaje de Lyra"); assert.match(n[0].text, /y 2 más/);
  assert.deepEqual(m.messageNotices(next, next), []);
  assert.deepEqual(m.messageNotices(prev, {...next, empire_id: "otro"}), []);
  assert.deepEqual(m.messageNotices(prev, {empire_id: "e", messages: {unread: 0, latest: {id: "9"}}}), []);
  assert.equal(m.unreadLabel({unread: 150}), "99+"); assert.equal(m.unreadLabel({unread: 0}), "");
  assert.equal(m.whenLabel("2026-01-01T00:00:00Z", "2026-01-01T00:05:10Z"), "hace 5 min");
  assert.equal(m.whenLabel("2026-01-01T00:00:00Z", "2026-01-01T03:00:00Z"), "hace 3 h");
  assert.match(m.messageError(429), /demasiados/);
  const ops = await import("../online/operations.mjs");
  const rid = "11111111-1111-4111-8111-111111111111";
  assert.equal(ops.validateMission({kind: "message_read", requestId: rid, ids: ["12", "13"]}).ids.length, 2);
  assert.throws(() => ops.validateMission({kind: "message_read", requestId: rid, ids: ["0"]}));
  assert.throws(() => ops.validateMission({kind: "message_send", requestId: rid, to: "Lyra", channel: "alliance", subject: "a", body: "b"}));
  assert.throws(() => ops.validateMission({kind: "message_block", requestId: rid, name: "Lyra", blocked: "si"}));
  assert.equal(ops.validateMission({kind: "message_delete", requestId: rid, id: "5"}).id, "5");
});

test("el registro devuelve al juego tras verificar el correo y rechaza destinos inseguros",async()=>{
  const urls=[];const c=createClient(good,async url=>{urls.push(url);return response({});});
  await c.signup("user@example.invalid","test-password-long","https://jonelpd.github.io/-Nova-Imperium/online.html");
  assert.equal(urls[0],"https://auth.example.invalid/auth/v1/signup?redirect_to="+encodeURIComponent("https://jonelpd.github.io/-Nova-Imperium/online.html"));
  await c.signup("user@example.invalid","test-password-long");assert.equal(urls[1],"https://auth.example.invalid/auth/v1/signup");
  for(const bad of ["http://example.invalid/","https://u:p@example.invalid/","https://example.invalid/#x","javascript:alert(1)"])await assert.rejects(c.signup("a@b.invalid","x".repeat(12),bad));
  assert.equal(urls.length,2);
});

test("el registro envía el apodo de NovaRise y valida su longitud",async()=>{
  const bodies=[];const c=createClient(good,async(url,init)=>{bodies.push(JSON.parse(init.body));return response({});});
  await c.signup("user@example.invalid","test-password-long",undefined,"  Comandante Orion ");
  assert.deepEqual(bodies[0].data,{nickname:"Comandante Orion"});
  await c.signup("user@example.invalid","test-password-long");assert.equal(bodies[1].data,undefined);
  for(const bad of ["ab","x".repeat(33),"a\u0000bc"])await assert.rejects(c.signup("a@b.invalid","x".repeat(12),undefined,bad));
  assert.equal(bodies.length,2);
});
