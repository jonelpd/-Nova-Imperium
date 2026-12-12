import { chromium } from "playwright";
import assert from "node:assert/strict";
const browser=await chromium.launch({headless:true,executablePath:process.env.NOVA_TEST_CHROME||undefined,args:["--no-sandbox"]});
const id="11111111-1111-4111-8111-111111111111";
try{
 for(const [width,height] of [[1440,900],[390,844]]){
  const page=await browser.newPage({viewport:{width,height},reducedMotion:"reduce"});
  const errors=[],bad=[];page.on("pageerror",e=>errors.push(String(e)));page.on("response",r=>{if(r.status()>=400)bad.push(r.url())});
  const url="http://127.0.0.1:8765/online.html";
  await page.goto(url,{waitUntil:"networkidle"});
  // Con la config publicada: alpha cerrada («aún no conectado», acceso bloqueado) o abierta por invitación
  // («Acceso online preparado», inicio de sesión activo). El alta de cuentas nuevas sigue siempre cerrada.
  await page.waitForFunction(()=>/Acceso online preparado|aún no conectado/.test(document.getElementById("status")?.textContent||""));
  const statusText=await page.locator("#status").innerText(),openAlpha=/Acceso online preparado/.test(statusText);
  assert.match(statusText,openAlpha?/Acceso online preparado/:/aún no conectado/);
  assert.equal(await page.locator("#signin").isDisabled(),!openAlpha);
  const registration=(await import("../online/config.mjs")).default.registrationEnabled===true;
  // Registro: visible y activo solo si la config publicada lo abre; nunca sin aceptar las condiciones.
  assert.equal(await page.locator("#signup").isVisible(),registration);
  assert.equal(await page.locator("#terms-row").isVisible(),registration);
  if(registration&&openAlpha){assert.equal(await page.locator("#signup").isDisabled(),false);assert.equal(await page.locator("#terms").isChecked(),false);}
  await page.locator(".access-visual img").evaluate(img=>img.decode());
  assert.equal(await page.locator(".showcase-grid figure").count(),4);
  assert.equal(await page.locator(".galaxy-gallery figure").count(),5);
  // Imágenes diferidas (loading="lazy"): se desplaza hasta cada una, como haría el jugador, antes de decodificarla.
  for(const img of await page.locator(".showcase-grid img, .galaxy-gallery img").all()){await img.scrollIntoViewIfNeeded();await img.evaluate(i=>i.decode());}
  await page.evaluate(()=>scrollTo(0,0));
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await page.screenshot({path:"visual-online-access-"+width+".png",fullPage:true});
  // Only test routes are intercepted. No external service or real credentials.
  await page.route("**/online/config.mjs*",r=>r.fulfill({contentType:"text/javascript",body:'export default {enabled:true,authUrl:"https://auth.example.invalid",apiUrl:"https://api.example.invalid",publishableKey:"sb_publishable_test"};'}));
  const planet={planetId:"1",type:"Terrestre",homeworld:true,galaxy:1,system:1,orbit:3,resources:{metal:5000,cristal:2500,hidrogeno:1000},productionPerHour:{metal:120,cristal:80,hidrogeno:40},storageCapacity:100000,energy:{generated:100,demand:60},buildings:{metal:1,cristal:1,hidrogeno:1,solar:1},inventory:{}};
  const responses={"/v1/universes":{universes:[{id:1,name:"Alpha"}]},"/v1/races":{races:[{id:"aster"}]},"/v1/me/empires":{empires:[{empire_id:id,name:"Imperio de prueba",race_id:"aster",universe_id:1}]},"/v1/catalog":{units:[],technologies:[]},"/v1/features":{pvp:false,conquest:false},"/v1/universes/1/sectors/1/1":{planets:[{planetId:"2",orbit:4,type:"Helado",status:"free",explored:false},{planetId:"1",orbit:3,type:"Terrestre",status:"own",explored:true}]},"/v1/universes/1/sectors/1/2":{planets:[]},["/v1/empires/"+id+"/state"]:{empire:{name:"Imperio de prueba",race_id:"aster",universe_id:1,server_time:new Date().toISOString(),planets:[planet],research:{}}}};
  const sent=[];
  await page.route(/https:\/\/(auth|api)\.example\.invalid\//,async r=>{
   const u=new URL(r.request().url()),headers={"access-control-allow-origin":"*","access-control-allow-headers":"*","access-control-allow-methods":"GET,POST,OPTIONS"};
   if(r.request().method()==="OPTIONS")return r.fulfill({status:204,headers});
   if(u.pathname.endsWith("/commands")){sent.push(r.request().postDataJSON());if(sent.length===1)return r.abort("failed");return r.fulfill({json:{ok:true},headers});}
   if(u.pathname==="/v1/empires/"+id+"/messages"){assert.match(u.search,/^\?folder=(inbox|sent|alliance)$/);return r.fulfill({json:{folder:"inbox",hasAlliance:false,messages:[]},headers});}
   const body=u.hostname==="auth.example.invalid"?{access_token:"test-only-token",expires_in:3600,user:{email_confirmed_at:"2026-01-01"}}:responses[u.pathname];
   assert.ok(body,"unexpected request "+u.pathname);
   await r.fulfill({json:body,headers});
  });
  await page.reload({waitUntil:"networkidle"});
  await page.locator("#email").fill("test@example.invalid");await page.locator("#password").fill("test-password-only");
  await page.locator("#signin").click();
  await page.getByRole("button",{name:"Imperio de prueba · Terranos de Aster"}).click();
  await page.locator("#command").waitFor();
  assert.equal(await page.locator(".resource-hud meter").count(),4);
  assert.equal(await page.getByLabel("Almacén de Metal").evaluate(x=>x.value),5000);
  assert.equal(await page.getByLabel("Energía utilizada").evaluate(x=>x.value),60);
  assert.equal(await page.getByLabel("Energía utilizada").evaluate(x=>x.max),100);
  await page.locator(".world-head img").evaluate(img=>img.decode());
  assert.equal(await page.locator(".installation-card").count(),6);
  assert.equal(await page.locator(".installation-card .level-tag").first().textContent(),"Nivel 1");
  for(const img of await page.locator(".installation-art img").all()){await img.scrollIntoViewIfNeeded();await img.evaluate(i=>i.decode());}
  for(const a of await page.locator(".command-nav a").all()){const href=await a.getAttribute("href");assert.equal(await page.locator(href).count(),1);}
  await page.getByRole("link",{name:"Investigación",exact:true}).click();
  assert.equal(new URL(page.url()).hash,"#research-panel");
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await page.getByRole("button",{name:"Mi sistema",exact:true}).click();
  await page.locator(".sector-card").first().waitFor();
  assert.equal(await page.locator(".sector-card").count(),2);
  assert.equal(await page.locator(".orbit-tag").first().textContent(),"Órbita 3");
  assert.equal(await page.locator(".ownership-own").count(),1);
  assert.equal(await page.locator(".ownership-free").count(),1);
  for(const img of await page.locator(".sector-art img").all()){await img.scrollIntoViewIfNeeded();await img.evaluate(i=>i.decode());}
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1));
  await page.screenshot({path:"visual-online-command-"+width+".png",fullPage:true});
  await page.getByRole("button",{name:"Sistema siguiente"}).click();
  await page.getByText("No hay planetas registrados en este sistema.",{exact:true}).waitFor();
  assert.equal(await page.locator("#system").inputValue(),"2");
  await page.locator("#world").getByRole("button",{name:"Mejorar",exact:true}).first().click();
  await page.locator("#pending-order").waitFor();
  await page.waitForFunction(()=>!document.getElementById("retry-order").disabled);
  assert.equal(sent.length,1);
  await page.reload({waitUntil:"networkidle"});
  await page.locator("#email").fill("test@example.invalid");await page.locator("#password").fill("test-password-only");await page.locator("#signin").click();
  await page.getByRole("button",{name:"Imperio de prueba · Terranos de Aster"}).click();
  await page.locator("#pending-order").waitFor();assert.equal(sent.length,1,"no automatic replay");
  await page.locator("#retry-order").click();await page.locator("#pending-order").waitFor({state:"hidden"});
  assert.equal(sent.length,2);assert.deepEqual(sent[0],sent[1]);
  assert.equal(await page.evaluate(()=>Object.keys(sessionStorage).filter(k=>k.startsWith("nova-imperium-pending-v1:")).length),0);
  assert.deepEqual(errors,[]);assert.deepEqual(bad,[]);
  await page.close();
 }
}finally{await browser.close();}
console.log("Online portal visual checks passed with isolated test responses");
