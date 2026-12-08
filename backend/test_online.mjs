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
