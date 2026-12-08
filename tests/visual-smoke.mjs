import { chromium } from "playwright";
import assert from "node:assert/strict";
const browser=await chromium.launch({headless:true,executablePath:process.env.NOVA_TEST_CHROME||undefined,args:["--no-sandbox"]});
try{
 for(const [width,height] of [[1440,900],[390,844]]){
  const page=await browser.newPage({viewport:{width,height},reducedMotion:"reduce"});
  const errors=[];page.on("pageerror",e=>errors.push(String(e)));
  const bad=[];page.on("response",r=>{if(r.status()>=400)bad.push(r.url())});
  await page.goto("http://127.0.0.1:8765/",{waitUntil:"networkidle"});
  await page.locator(width>=850?"#reference-cockpit":".command-panel").waitFor();
  if(width>=850){assert.equal(await page.locator("#reference-art").evaluate(x=>x.naturalWidth),1672);assert.ok(await page.locator("#ref-metal").innerText());assert.ok(await page.locator("#reference-cockpit").evaluate(x=>x.getBoundingClientRect().bottom<=innerHeight+1));}
  await page.locator(width>=850?"#reference-art":".planetHD img").evaluate(img=>img.decode());
  assert.equal(await page.locator("#nav button").count(),10);
  assert.equal(await page.locator(".resource-meter").count(),4);
  assert.equal((await page.locator("#hud-metal").innerText()).replace(/[^0-9]/g,""),"5000");
  assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),"page horizontal overflow");
  if(width<850){const rect=await page.locator(".planetHD img").boundingBox();assert.ok(rect.width>190&&rect.height>190);}
  await page.screenshot({path:"visual-"+width+".png",fullPage:true});
  if(width>=850){const actual=await page.locator("#reference-cockpit").boundingBox();assert.ok(actual.width>1000&&actual.height>650);for(const n of ["Planeta","Construcción","Investigación","Astillero","Defensa","Flotas","Informes","Universo","Galaxia","Imperio"]){assert.equal(await page.locator("#reference-cockpit").getByRole("button",{name:n,exact:true}).count(),1);}}
  // Hover the painted artwork without navigating and verify it returns to rest.
  if(width>=850){
   const targets=page.locator("#reference-cockpit .ref-hit");
   assert.equal(await targets.count(),13);
   for(const hit of await targets.all()){
    await hit.hover();
    const style=await hit.evaluate(el=>({shadow:getComputedStyle(el).boxShadow,filter:getComputedStyle(el,"::before").backdropFilter,opacity:getComputedStyle(el,"::before").opacity,gold:el.matches('[data-ref-tab="Planeta"],.ref-primary')}));
    assert.notEqual(style.shadow,"none");
    if(!style.gold){assert.match(style.filter,/hue-rotate/);assert.equal(style.opacity,"1");}
    if(await hit.getAttribute("data-ref-tab")==="Construcción")await page.screenshot({path:"visual-gold-hover.png",fullPage:true});
    await page.mouse.move(0,0);
    assert.equal(await hit.evaluate(el=>getComputedStyle(el,"::before").opacity),"0");
    assert.ok(await page.locator("#reference-cockpit").isVisible());
   }
  }else{
   const hit=page.locator("#nav").getByRole("button",{name:"Construcción",exact:true});
   await hit.hover();
   assert.equal(await hit.evaluate(el=>getComputedStyle(el).borderTopColor),"rgb(255, 206, 114)");
   await page.mouse.move(0,0);
  }
  // Check real clickable hotspots, not just their presence in the DOM.
  if(width>=850){
   for(const name of ["Construcción","Investigación","Astillero","Defensa","Flotas","Informes","Universo","Galaxia","Imperio"]){
    await page.locator("#reference-cockpit").getByRole("button",{name,exact:true}).click();
    await page.locator("#reference-cockpit").waitFor({state:"hidden"});
    assert.equal(await page.locator("#nav button[aria-current=true]").innerText(),name);
    assert.ok(await page.locator("#view").isVisible());
    await page.locator("#nav").getByRole("button",{name:"Planeta",exact:true}).click();
    await page.locator("#reference-cockpit").waitFor({state:"visible"});
   }
   await page.locator("#reference-cockpit").getByRole("button",{name:"Planeta",exact:true}).click();
   await page.locator("#reference-cockpit").waitFor({state:"visible"});
  }
  const development=page.getByRole("button",{name:"Desarrollar planeta",exact:true});
  assert.equal(await development.count(),1,"exactly one accessible development button");
  await development.click();
  assert.equal(await page.locator(".structure").count(),6);
  await page.getByRole("button",{name:"Mejorar",exact:true}).first().click();
  await page.locator("#timer").waitFor();
  assert.ok(await page.evaluate(()=>JSON.parse(localStorage.getItem("nova-imperium-v1")).worlds["0:0:2"].job));
  await page.reload({waitUntil:"networkidle"});
  await page.locator("#timer").waitFor({state:"visible"});
  assert.ok(await page.evaluate(()=>JSON.parse(localStorage.getItem("nova-imperium-v1")).worlds["0:0:2"].job));
  for(const name of ["Investigación","Astillero","Defensa","Flotas","Informes","Universo","Galaxia","Imperio","Planeta"]){await page.getByRole("button",{name,exact:true}).click();if(name!=="Planeta"||width<850)assert.ok(await page.locator("#view").innerText());}
  assert.deepEqual(errors,[]);assert.deepEqual(bad,[]);
  await page.close();
 }
}finally{await browser.close();}
console.log("Desktop and mobile cockpit smoke passed");
