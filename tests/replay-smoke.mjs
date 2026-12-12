import { chromium } from "playwright";
import assert from "node:assert/strict";
// Repetición de batallas: se abre, avanza por rondas, muestra el resultado y se cierra sin errores.
const browser=await chromium.launch({headless:true,executablePath:process.env.NOVA_TEST_CHROME||undefined,args:["--no-sandbox","--use-gl=swiftshader","--enable-webgl","--ignore-gpu-blocklist"]});
try{
 for(const [width,height,motion] of [[1440,900,"no-preference"],[390,844,"reduce"]]){
  const page=await browser.newPage({viewport:{width,height},reducedMotion:motion});
  const errors=[];page.on("pageerror",e=>errors.push(String(e)));page.on("console",m=>{if(m.type()==="error")errors.push(m.text())});
  await page.goto("http://127.0.0.1:8765/combate.html",{waitUntil:"load"});
  assert.equal(await page.locator(".demo-battle").count(),3,"three demo battles");
  for(let i=0;i<3;i++){
   const open=page.getByRole("button",{name:"▶ Ver repetición"}).nth(i);
   await open.click();
   const dialog=page.getByRole("dialog");
   await dialog.waitFor();
   assert.equal(await page.locator(".replay").count(),1);
   await page.waitForTimeout(600);
   // El lienzo pinta algo (no está en negro).
   const lit=await page.evaluate(()=>{const c=document.querySelector(".replay-stage canvas"),x=c.getContext("2d").getImageData(0,0,c.width,c.height).data;let n=0;for(let i=0;i<x.length;i+=4*97)if(x[i]+x[i+1]+x[i+2]>60)n++;return n;});
   assert.ok(lit>20,"replay canvas renders the scene");
   const rounds=await page.locator(".replay-rounds button").count();
   assert.ok(rounds>=2,"round markers plus result");
   await page.getByRole("button",{name:"Ronda siguiente"}).click();
   assert.equal(await page.locator(".replay-rounds button[aria-current]").textContent(),"2");
   await page.getByRole("button",{name:"Ir al resultado"}).click();
   await page.waitForTimeout(300);
   assert.match(await page.locator(".replay-banner").textContent(),/Victoria|Derrota|Empate|Destrucción mutua/);
   assert.match(await page.locator(".replay-live").textContent(),/Victoria|Derrota|Empate|Destrucción mutua/);
   assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"no horizontal overflow");
   await page.keyboard.press("Escape");
   assert.equal(await page.locator(".replay").count(),0,"Escape closes the replay");
   assert.ok(await open.evaluate(b=>b===document.activeElement),"focus returns to the opener");
  }
  assert.deepEqual(errors,[]);
  await page.close();
 }
 console.log("Battle replay smoke passed");
}finally{await browser.close();}
