import { chromium } from "playwright";
import assert from "node:assert/strict";
// Capa visual inmersiva: sin errores, sin bloquear clics, con degradación limpia sin WebGL.
const browser=await chromium.launch({headless:true,executablePath:process.env.NOVA_TEST_CHROME||undefined,args:["--no-sandbox","--use-gl=swiftshader","--enable-webgl","--ignore-gpu-blocklist"]});
try{
 for(const [width,height,motion] of [[1440,900,"no-preference"],[390,844,"reduce"]]){
  const page=await browser.newPage({viewport:{width,height},reducedMotion:motion});
  const errors=[];page.on("pageerror",e=>errors.push(String(e)));
  const bad=[];page.on("response",r=>{if(r.status()>=400&&!r.url().endsWith("favicon.ico"))bad.push(r.url())});
  for(const path of ["/","/razas.html","/online.html"]){
   await page.goto("http://127.0.0.1:8765"+path,{waitUntil:"load"});
   await page.waitForTimeout(800);
   assert.ok(await page.evaluate(()=>!!window.NovaFX),"NovaFX loaded on "+path);
   assert.equal(await page.locator("button.fx-sound").count(),1);
   const gl=await page.evaluate(()=>!!document.createElement("canvas").getContext("webgl"));
   if(gl)assert.equal(await page.locator("canvas.fx-space").count(),1,"space background on "+path);
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"no horizontal overflow on "+path);
  }
  await page.goto("http://127.0.0.1:8765/",{waitUntil:"load"});await page.waitForTimeout(800);
  const gl=await page.evaluate(()=>!!document.createElement("canvas").getContext("webgl"));
  if(gl){
   assert.equal(await page.locator("canvas.fx-planet").count(),1,"live planet rendered");
   await page.getByRole("button",{name:"Galaxia",exact:true}).first().click();
   await page.evaluate(()=>explore());await page.waitForTimeout(400);
   assert.equal(await page.locator("canvas#solarArt.fx-solar").count(),1,"solar system renderer active");
   assert.ok(await page.locator(".orb canvas.fx-orb").count()>=3,"orbit planets rendered");
   assert.equal(await page.locator(".fx-galaxy canvas.fx-galaxy-gl").count(),1,"3D galaxy view present");
   assert.equal(await page.locator(".fx-galaxy-tabs button").count(),5);
   assert.equal(await page.locator("canvas.fx-orbital").count(),0,"orbital layer only beside the live planet");
  }
  await page.getByRole("button",{name:"Construcción",exact:true}).first().click();
  assert.equal(await page.locator(".structure").count(),6);
  assert.deepEqual(errors,[]);assert.deepEqual(bad,[]);
  await page.screenshot({path:"visual-fx-"+width+".png"});
  await page.close();
 }
}finally{await browser.close();}
console.log("Immersive FX smoke passed");
