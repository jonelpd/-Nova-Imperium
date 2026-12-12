import {renderCommunity} from "./community-ui.mjs";
import {allowedMissions,missionCountdown,raceRoles,MILITARY_ROLES,EXPEDITION_ROLES} from "./operations.mjs";
import {nextRefreshDelay,liveNotices} from "./live.mjs?v=1";
import {fleetFeed,fleetLine,FLEET_KINDS} from "./fleetmap.mjs?v=1";
import {moonView,moonNames,jumpTargets,phalanxLines,drawMoon} from "./moons.mjs?v=1";
import {FOLDERS,MESSAGE_LIMITS,validateDraft,replyDraft,messageNotices,unreadLabel,whenLabel,messageError} from "./messages.mjs?v=1";
import {tutorialView,tutorialNotices,rewardLabel,TUTORIAL_STEPS} from "./tutorial.mjs?v=1";
import {EXPLORE_LEVELS,expeditionStory,expeditionArt,expeditionPhase,phaseProgress,PHASE_LABEL,flightLog,expeditionFuel,deepSpaceDistance} from "./expeditions.mjs?v=1";
import config from "./config.mjs?v=3";
import {configReady,createClient} from "./client.mjs";
import {planBattle,openReplay,outcomeLabel} from "./replay.mjs?v=1";
import {buildingCost,catalogCost,researchStep,canAfford,projectProgress,createPendingOrder,orderJournal} from "./management.mjs";
const $=id=>document.getElementById(id);
const show=(id,v)=>{$(id).hidden=!v;};
const status=t=>{$("status").textContent=t;};
const node=(tag,text,cls)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=String(text);if(cls)n.className=cls;return n;};
const names={aster:"Terranos de Aster",veyrathi:"Veyrathi",kharzul:"Khar'Zul",nexari:"Nexari"};
const buildings={metal:["Mina de metal","mina-metal"],cristal:["Extractor de cristal","extractor-cristal"],hidrogeno:["Refinería de hidrógeno","refineria-hidrogeno"],solar:["Central solar","central-solar"],laboratorio:["Laboratorio","laboratorio"],astillero:["Astillero","astillero"]};
const units={arca:"Arca",sonda:"Sonda",carguero:"Carguero",caza:"Caza",fragata:"Fragata",reciclador:"Reciclador",torreta:"Torreta","generador-escudo":"Generador de escudo"};
const techs={propulsion:"Propulsión",energia:"Energía",ingenieria:"Ingeniería",impulsos:"Impulsos",hiperespacio:"Hiperespacio",espionaje:"Espionaje",armamento:"Armamento",escudos:"Escudos",blindaje:"Blindaje",ia:"Inteligencia artificial",terraformacion:"Terraformación"};
const planets={"Terrestre":"terrestre","Volcánico":"volcanico","Helado":"helado","Desértico":"desertico","Gaseoso":"gaseoso","Exótico":"exotico"};
// Instalaciones propias de cada raza: misma función, distinta arquitectura (Alpha 1.0.9).
const raceBuildings={
 veyrathi:{metal:"Forja mineral",cristal:"Jardín de cristal",hidrogeno:"Condensador de plasma",solar:"Resonador estelar",laboratorio:"Archivo de la luz",astillero:"Santuario de forja"},
 kharzul:{metal:"Excavadora viva",cristal:"Glándula cristalina",hidrogeno:"Saco de gas",solar:"Nodo bioluminiscente",laboratorio:"Cámara genética",astillero:"Criadero"},
 nexari:{metal:"Extractor autónomo",cristal:"Sintetizador de cristal",hidrogeno:"Reactor de fusión",solar:"Red de energía",laboratorio:"Núcleo de cómputo",astillero:"Ensambladora orbital"}};
const buildingName=id=>raceBuildings[snapshot?.race_id]?.[id]||buildings[id]?.[0]||id;
// Arte de instalaciones por raza (<raza>-<función>.webp); si falta, se usa la ilustración común.
const raceBuildingArt=new Set(["nexari-metal","nexari-cristal","nexari-hidrogeno","nexari-solar","nexari-laboratorio","nexari-astillero","veyrathi-metal","veyrathi-cristal","kharzul-metal","kharzul-cristal","kharzul-hidrogeno","kharzul-solar","kharzul-laboratorio","kharzul-astillero","veyrathi-hidrogeno","veyrathi-solar","veyrathi-laboratorio","veyrathi-astillero"]);
const buildingArt=(id,fallback)=>{const k=(snapshot?.race_id||"")+"-"+id;return raceBuildingArt.has(k)?k:fallback;};
// Ilustraciones pintadas disponibles; el resto de naves se representan con arte provisional generado por el motor.
const unitArt=new Set(["monada","singularidad","canon-lineal","proyector-de-pulso","bateria-de-precision","rayo-de-particulas","bastion-matriz","matriz-total","vector","centinela","fragmentador","disruptor","ejecutor","paradigma","arconte","desensamblador","torre-punteria","campo-contencion","interceptor","transportador-modular","dron-espia","nucleo-semilla","membrana-viva","espina-acida","devastador-abisal","madre-del-abismo","lanzador-de-esporas","glandula-corrosiva","mortero-de-magma","fauce-de-lava","ciudadela-viviente","gran-caparazon","acechador","escupidor","desgarrador","colmena-de-guerra","kraken","behemot","espora-colonial","larva-exploradora","portador","enjambre","leviatan","devorador","santuario-errante","corona-estelar","prisma-ardiente","resonador-de-fase","faro-estelar","lanza-solar","aguja-del-alba","boveda-celeste","espada-del-alba","catedral-de-luz","custodio-celeste","heraldo-solar","semilla-cristal","eco-prismatico","velo-mercante","cosechador-resonante","lanza-luz","arco-prismatico","guardian-prismatico","lagrima-ardiente","obelisco-luz","espejo-escudo","arca","sonda","carguero","caza","fragata","reciclador","torreta","generador-escudo","halcon","martillo","destructor","crucero","crucero-de-batalla","acorazado-dominio","titan","imperator","canon-de-riel","canon-de-iones","artilleria-orbital","lanzador-de-plasma","fortaleza-bastion","gran-cupula"]);
const unitName=id=>catalog?.units.find(x=>x.unit_id===id)?.name||units[id]||id;
const roles=()=>raceRoles(snapshot?.race_id);
const ROLE_ORDER=["colonizadora","espionaje","carga","reciclaje",...MILITARY_ROLES,"defensa_ataque","defensa_pesada","defensa_ionica","defensa_artilleria","defensa_plasma","defensa_fortaleza","defensa_escudo","defensa_escudo_mayor"];
function raceUnits(){const r=snapshot?.race_id||"aster",list=(catalog?.units||[]).filter(u=>(u.race_id||"aster")===r).sort((a,b)=>ROLE_ORDER.indexOf(a.role)-ROLE_ORDER.indexOf(b.role));return list.length?list.map(u=>[u.unit_id,u.name||units[u.unit_id]||u.unit_id,u]):Object.entries(units).map(([id,label])=>[id,label,null]);}
let client=null,busy=false,current=null,snapshot=null,catalog=null,pending=null,receivedAt=0;
let journal=null,journalBlocked=false;
let uncertain=false,features={pvp:false,conquest:false},sector=null;
function image(slug,alt){const i=node("img");i.src="assets/hd/"+slug+".webp";i.alt=alt;i.loading="lazy";return i;}
function fmt(value){const n=Number(value);return Number.isFinite(n)?n.toLocaleString("es-ES",{maximumFractionDigits:2}):"—";}
function tile(title,value,art,detail){const n=node("div",undefined,"tile");if(art)n.append(image(art,title));n.append(node("p",title),node("strong",value));if(detail)n.append(node("p",detail,"muted"));return n;}
function meter(label,value,limit){const bar=node("meter");bar.min=0;bar.max=Math.max(1,Number(limit)||1);bar.value=Math.max(0,Math.min(bar.max,Number(value)||0));bar.setAttribute("aria-label",label);return bar;}
function tiles(parent,items){const grid=node("div",undefined,"tiles");grid.append(...items);parent.append(grid);}
function reset(){clearTimeout(liveTimer);liveTimer=0;delete document.body.dataset.race;delete document.body.dataset.fxFleets;$("community-content").replaceChildren();sector=null;features={pvp:false,conquest:false};$("sector-results").replaceChildren();$("mission-form").replaceChildren();current=null;snapshot=null;catalog=null;pending=null;uncertain=false;journalBlocked=false;show('pending-order',false);show("access",true);show("galaxy-preview",true);show("lobby",false);show("command",false);show("logout",false);for(const id of ["empires","races","universe","world","research","operations","planet"])$(id).replaceChildren();$("empire-title").textContent="";$("empire-meta").textContent="";$("snapshot").textContent="";$("name").value="";}
function lock(v){busy=v;document.querySelectorAll("button").forEach(b=>b.disabled=v||b.dataset.blocked==="true"||(!client&&["signin","signup"].includes(b.id))||(b.id==="signup"&&config.registrationEnabled===false));if(!v&&client){$("found-button").disabled=$("universe").options.length===0||!$("races").querySelector("input");}}
async function perform(fn){if(busy||!client)return;lock(true);try{await fn();}catch(e){if(e.status===401||!client.active()&&$("access").hidden){client.clear();reset();status("Sesión finalizada. Inicia sesión de nuevo.");}else status(({400:"Datos no válidos.",401:"Credenciales incorrectas o sesión caducada.",403:"Acceso no autorizado. Comprueba la verificación del correo y tu invitación Alpha.",404:"Imperio o universo no disponible.",409:"Conflicto temporal o nombre ocupado. Actualiza e inténtalo de nuevo.",429:"Demasiadas solicitudes. Inténtalo más tarde.",503:"Servidor temporalmente no disponible."})[e.status]||"No se pudo completar la conexión. Comprueba el servicio.");}finally{lock(false);}}
async function lobby(){
  if(pending){status("Resuelve la orden pendiente antes de cambiar de imperio.");return;}
  const [u,r,e,c,f]=await Promise.all([client.universes(),client.races(),client.empires(),client.catalog(),client.features()]);catalog=c;features=f;
  $("empires").replaceChildren();$("universe").replaceChildren();$("races").replaceChildren();
  for(const entry of e.empires){const b=node("button",entry.name+" · "+(names[entry.race_id]||entry.race_id),"empire-button");b.addEventListener("click",()=>perform(()=>openEmpire(entry.empire_id)));$("empires").append(b);}
  if(!e.empires.length)$("empires").append(node("p","Aún no tienes imperios."));
  const used=new Set(e.empires.map(x=>String(x.universe_id)));
  for(const entry of u.universes){if(used.has(String(entry.id)))continue;const op=node("option",entry.name);op.value=String(entry.id);$("universe").append(op);}
  for(const race of r.races){if(!Object.hasOwn(names,race.id))continue;const label=node("label",undefined,"race"),input=node("input");input.type="radio";input.name="race";input.value=race.id;input.required=true;label.append(input,image("race-"+race.id,names[race.id]),node("span",names[race.id]));$("races").append(label);}
  show("access",false);show("galaxy-preview",false);show("lobby",true);show("command",false);show("logout",true);status("Sesión verificada por el servidor. Selecciona tu imperio o funda uno nuevo.");
}
function selectedPlanet(){return snapshot?.planets.find(p=>p.planetId===$("planet").value);}
function costLabel(cost){return cost?["metal","cristal","hidrogeno"].map(k=>fmt(cost[k])+" "+k).join(" · "):"Nivel máximo";}
function actionButton(label,disabled,fn){const b=node("button",label);b.type="button";b.dataset.blocked=String(disabled);b.disabled=busy||disabled;b.addEventListener("click",()=>perform(fn));return b;}
function updatePending(){show("pending-order",!!pending);if(pending)$("pending-text").textContent="Orden sin confirmar: "+pending.body.kind+" · "+pending.body.requestId+". Reintenta la misma orden; no generes otra hasta resolverla.";}
function projectBusy(p){return !!p.construction||snapshot.research_job?.planetId===p.planetId;}
function prerequisites(item,kind,p){if(!item)return false;return (p.buildings[kind==="research"?"laboratorio":"astillero"]||0)>=(kind==="research"?item.lab:item.yard)&&item.prerequisites.every(t=>Number(snapshot.research[t])>=1);}
function jobView(job,label){const row=node("div",undefined,"job");row.append(node("strong",label));const bar=node("progress");bar.max=100;bar.value=0;const time=node("p");row.append(bar,time);row.dataset.job=JSON.stringify(job);return row;}
function updateTimers(){if(!snapshot||$("command").hidden)return;for(const row of document.querySelectorAll(".job[data-job]")){const job=JSON.parse(row.dataset.job),p=projectProgress(job,snapshot.server_time,performance.now()-receivedAt);if(!p)continue;row.querySelector("progress").value=p.percent;row.querySelector("p").textContent=p.seconds?Math.floor(p.seconds/60)+" min "+p.seconds%60+" s restantes":"Tiempo cumplido · actualiza para confirmar con el servidor";}}
async function submitOrder(body){
 if(pending){status("Ya existe una orden sin confirmar. Reinténtala antes de enviar otra.");return;}
 if(journalBlocked||!journal){status("No se pueden guardar órdenes de forma segura en esta pestaña. No se ha enviado ninguna orden.");return;}
 let order;try{order=createPendingOrder(current,body);}catch{status("Orden inválida: comprueba los datos y cantidades.");return;}
 try{journal.save(order);}catch{journalBlocked=true;status("No se pudo registrar la orden de forma segura. No se ha enviado al servidor. Actualiza el panel antes de intentarlo de nuevo.");return;}
 pending=order;uncertain=false;updatePending();await retryOrder();
}
async function retryOrder(){
 if(!pending)return;
 const order=pending;let result;
 try{result=await client.command(order.empireId,order.body);}
 catch(e){
   // A definite first 4xx response means rejection; ambiguous transport/server
   // errors retain the exact UUID and payload. After ambiguity retain on conflict.
   if(!uncertain&&[400,403,404,409].includes(e.status)){
    try{journal.clear(order.empireId,order.body.requestId);pending=null;updatePending();}catch{uncertain=true;}
   }else uncertain=true;
   throw e;
 }
 try{journal.clear(order.empireId,order.body.requestId);}catch{uncertain=true;status("Orden aceptada, pero no se pudo limpiar el registro local. Reintenta la misma orden para confirmar; no se enviará una orden nueva.");return;}
 pending=null;uncertain=false;updatePending();
 // Accepted order is never resubmitted merely because refresh fails.
 try{await openEmpire(order.empireId);status("Orden aceptada por el servidor. Recursos y cola actualizados.");}
 catch(e){if(e.status===401)throw e;status("Orden aceptada. No se pudo actualizar el panel; pulsa Actualizar antes de otra orden.");snapshot=null; $("community-content").replaceChildren(); $("world").replaceChildren();$("research").replaceChildren();$("mission-form").replaceChildren();$("sector-results").replaceChildren();$("operations").replaceChildren();sector=null;}
}
// Identidad económica de la raza (Alpha 1.3): solo las diferencias respecto a la base.
function raceEconomyLine(){
 const r=catalog?.raceEconomy?.find(x=>x.race_id===(snapshot?.race_id||"aster"));if(!r)return "";
 const pct=v=>{const d=Math.round((Number(v)-1)*100);return (d>0?"+":"−")+Math.abs(d)+" %";};
 const parts=[["metal","metal"],["crystal","cristal"],["hydrogen","hidrógeno"],["energy","energía"]].filter(([k])=>Math.abs(Number(r[k])-1)>=.005).map(([k,l])=>l+" "+pct(r[k]));
 if(Math.abs(Number(r.demand)-1)>=.005)parts.push("consumo "+pct(r.demand));
 return parts.length?"Economía racial: "+parts.join(" · "):"";
}
function renderResearch(){
 const p=selectedPlanet();$("research").replaceChildren();if(!p||!catalog)return;
 const job=snapshot.research_job;
 if(job)$("research").append(jobView(job,"Investigación en curso: "+(techs[job.techId]||job.techId)+(job.targetLevel?" · nivel "+job.targetLevel:"")));
 tiles($("research"),Object.entries(techs).map(([id,label])=>{
  const item=catalog.technologies.find(x=>x.tech_id===id),level=Number(snapshot.research[id])||0,step=researchStep(item,level);
  const maxed=!!step&&step.next===null;
  const card=tile(label,maxed?"Nivel "+level+" · máximo":level?"Nivel "+level:"Sin investigar","tech-"+id,step?.cost&&!maxed?"Nivel "+step.next+": "+costLabel(step.cost):"");
  if(item?.effect)card.append(node("p",item.effect,"tech-effect"));
  if(step&&step.max>1){const bar=node("meter","","tech-level");bar.min=0;bar.max=step.max;bar.value=level;bar.setAttribute("aria-label",label+": nivel "+level+" de "+step.max);card.append(bar);}
  if(item&&!maxed){
   const labOk=(p.buildings.laboratorio||0)>=step.lab,preOk=item.prerequisites.every(t=>Number(snapshot.research[t])>=1);
   card.append(node("p","Laboratorio "+step.lab+(item.prerequisites.length?" · "+item.prerequisites.map(x=>techs[x]).join(", "):"")+" · "+fmt(step.seconds)+" s",labOk&&preOk?"muted":"muted tech-blocked"));
   card.append(actionButton(level?"Investigar nivel "+step.next:"Investigar",!labOk||!preOk||!!job||projectBusy(p)||!canAfford(p.resources,step.cost),()=>submitOrder({kind:"research",planetId:p.planetId,techId:id})));
  }
  return card;
 }));
 updateTimers();
}
function renderWorld(){
  const p=snapshot?.planets.find(p=>p.planetId===$("planet").value);
  $("world").replaceChildren();if(!p)return;
  const panel=node("section",undefined,"panel world-panel"),head=node("div",undefined,"world-head");head.dataset.fxType=p.type;head.dataset.fxRace=snapshot.race_id||"aster";head.dataset.fxSeed=p.galaxy+":"+p.system+":"+p.orbit;{const b=p.buildings||{},inv=p.inventory||{};head.dataset.fxDev=JSON.stringify({metal:b.metal||0,cristal:b.cristal||0,hidro:b.hidrogeno||0,solar:b.solar||0,lab:b.laboratorio||0,yard:b.astillero||0,turrets:Object.entries(roles()).filter(([r])=>r.startsWith("defensa_")&&!r.startsWith("defensa_escudo")).reduce((a,[,id])=>a+(Number(inv[id])||0),0),shield:(Number(inv[roles().defensa_escudo])||0)+(Number(inv[roles().defensa_escudo_mayor])||0),ships:Object.entries(inv).filter(([k])=>!Object.entries(roles()).some(([r,id])=>id===k&&r.startsWith("defensa_"))).reduce((a,[,v])=>a+(Number(v)||0),0)});}
  if(Object.hasOwn(planets,p.type))head.append(image("planet-"+planets[p.type],p.type));
  const moon=(snapshot.moons||[]).find(m=>m.planetId===p.planetId);
  if(moon){const c=moonCanvas(moon,96,"world-moon");c.title=moonNames(snapshot.race_id).moon+" · "+fmt(moon.sizeKm)+" km";head.append(c);}
  const info=node("div",undefined,"world-telemetry");info.append(node("small","TELEMETRÍA ORBITAL"),node("h2",(p.homeworld?"Planeta natal · ":"Colonia · ")+p.type));const coords=node("div",undefined,"orbital-coordinates");for(const [label,value] of [["Galaxia",p.galaxy],["Sistema",p.system],["Órbita",p.orbit]]){const cell=node("div");cell.append(node("small",label),node("strong",fmt(value)));coords.append(cell);}info.append(coords,node("p",p.construction?"Construcción en curso":p.manufacturing?"Fabricación en curso":"Sin construcción ni fabricación activa","muted"));const eco=raceEconomyLine();if(eco)info.append(node("p",eco,"race-economy"));head.append(info);panel.append(head);
  const hud=node("div",undefined,"resource-hud");
  for(const k of ["metal","cristal","hidrogeno"]){const label=k[0].toUpperCase()+k.slice(1),card=tile(label,fmt(p.resources[k]),"resource-"+k,"+"+fmt(p.productionPerHour[k])+" / hora · Máx. "+fmt(p.storageCapacity));card.append(meter("Almacén de "+label,p.resources[k],p.storageCapacity));hud.append(card);}
  const power=tile("Energía",fmt(p.energy.generated-p.energy.demand),"resource-energia",fmt(p.energy.generated)+" generada / "+fmt(p.energy.demand)+" demandada");power.append(meter("Energía utilizada",p.energy.demand,p.energy.generated));hud.append(power);panel.append(hud);if(moon)panel.append(moonPanel(p,moon));
  panel.append(node("small","DESARROLLO PLANETARIO","section-kicker"),node("h2","Instalaciones"));
  if(p.construction)panel.append(jobView(p.construction,"Construcción: "+buildingName(p.construction.buildingId)));
  const installationGrid=node("div",undefined,"tiles installation-grid");
  const descriptions={metal:"Extracción de metales para la industria.",cristal:"Cristales para infraestructura y tecnología.",hidrogeno:"Combustible para la expansión espacial.",solar:"Suministro energético de la colonia.",laboratorio:"Centro de desarrollo científico.",astillero:"Fabricación de naves y defensas."};
  for(const [id,[baseLabel,art]] of Object.entries(buildings)){const label=buildingName(id);
    const level=p.buildings[id]||0,cost=buildingCost(id,level),card=node("article",undefined,"tile installation-card");
    const artBox=node("div",undefined,"installation-art");
    const pic=image(buildingArt(id,art),label);if(pic.src.includes("/"+snapshot?.race_id+"-"))pic.classList.add("race-art");artBox.append(pic,node("span","Nivel "+level,"level-tag"));
    const body=node("div",undefined,"installation-body");
    const occupied=projectBusy(p),affordable=canAfford(p.resources,cost);
    const active=p.construction?.buildingId===id;
    const state=active?"En construcción":!cost?"Nivel máximo":occupied?"Cola ocupada":affordable?"Disponible":"Recursos insuficientes";
    const stateLabel=node("span",state,"installation-state "+(active?"is-active":cost&&!occupied&&affordable?"is-ready":"is-blocked"));
    body.append(node("h3",label),node("p",descriptions[id],"muted"),stateLabel);
    if(cost){
      const costs=node("div",undefined,"installation-cost");
      for(const k of ["metal","cristal","hidrogeno"]){
        const entry=node("span",undefined,"cost-item");
        entry.append(image("resource-"+k,k),node("span",fmt(cost[k])));
        if(Number(p.resources[k])<Number(cost[k]))entry.classList.add("cost-short");
        costs.append(entry);
      }
      body.append(node("small","Coste de mejora","section-kicker"),costs);
    }
    body.append(actionButton("Mejorar",occupied||!affordable,()=>submitOrder({kind:"build",planetId:p.planetId,buildingId:id})));
    card.append(artBox,body);installationGrid.append(card);
  }
  panel.append(installationGrid);
  panel.append(node("h2","Flotas y defensas"));
  if(p.manufacturing)panel.append(jobView(p.manufacturing,"Fabricación: "+unitName(p.manufacturing.unitId)+" × "+p.manufacturing.quantity));
  // Astillero agrupado: apoyo, los 10 escalones militares y las 8 defensas de la raza (Alpha 1.1.0).
  const unitCard=([id,label,cat])=>{
    const item=catalog?.units.find(x=>x.unit_id===id),card=tile(label,fmt(p.inventory[id]||0),unitArt.has(id)?id:undefined);if(!unitArt.has(id)){card.dataset.fxUnit=id;card.dataset.fxRole=cat?.role||"";card.dataset.fxRace=snapshot?.race_id||"";}
    const qty=node("input");qty.type="number";qty.min="1";qty.max="100";qty.step="1";qty.value="1";qty.setAttribute("aria-label","Cantidad de "+label);
    const estimate=node("p"),req=node("p",item?"Astillero "+item.yard+" · "+(item.prerequisites.map(x=>techs[x]).join(", ")||"Sin tecnologías previas"):"Catálogo no disponible","muted");
    const b=actionButton("Fabricar",true,()=>submitOrder({kind:"manufacture",planetId:p.planetId,unitId:id,quantity:Number(qty.value)}));
    function quote(){const cost=catalogCost(item,Number(qty.value));estimate.textContent=cost?costLabel(cost)+" · "+fmt(item.seconds*Number(qty.value))+" s":"Cantidad de 1 a 100";const blocked=!!p.manufacturing||!prerequisites(item,"manufacture",p)||!canAfford(p.resources,cost);b.dataset.blocked=String(blocked);b.disabled=busy||blocked;}
    qty.addEventListener("input",quote);quote();card.append(req,qty,estimate,b);return card;
  };
  const groups=[["Apoyo",r=>["colonizadora","espionaje","carga","reciclaje"].includes(r)],["Flota militar · 10 escalones",r=>MILITARY_ROLES.includes(r)],["Defensas planetarias",r=>r.startsWith("defensa_")]];
  const all=raceUnits(),roleOf=([id,,cat])=>cat?.role||({arca:"colonizadora",sonda:"espionaje",carguero:"carga",reciclador:"reciclaje",caza:"ligera",fragata:"pesada",torreta:"defensa_ataque","generador-escudo":"defensa_escudo"})[id]||"";
  for(const [title,test] of groups){const list=all.filter(x=>test(roleOf(x)));if(!list.length)continue;panel.append(node("h3",title,"unit-group-title"));tiles(panel,list.map(x=>{const card=unitCard(x),r=roleOf(x),t=MILITARY_ROLES.indexOf(r);if(t>=0)card.prepend(node("span","Escalón "+(t+1),"tier-tag"));if(x[2]?.max_per_empire)card.append(node("p","Única por imperio","muted"));if(x[2]?.max_per_planet)card.append(node("p","Una por planeta","muted"));return card;}));}
  $("world").append(panel);renderResearch();updateTimers();
}
// Datos de solo lectura para la capa visual (mapa galáctico 3D y alerta de flotas). No envía nada al servidor.
function publishFleets(){
  if(!snapshot)return;
  const serverNow=Date.parse(snapshot.server_time)||Date.now(),offset=serverNow-Date.now();
  const {own,fleets}=fleetFeed(snapshot,Date.now());
  const incoming=(snapshot.incoming||[]).filter(m=>m&&m.arrive_at);
  document.body.dataset.fxFleets=JSON.stringify({offset,own,fleets,incoming});
  renderFleetList();
}
async function openEmpire(id,silent=false){
  if(!silent)$("community-content").replaceChildren(node("p","Selecciona una sección para consultar datos actuales."));
  const data=await client.state(id);if(current!==id){sector=null;$("sector-results").replaceChildren();$("mission-form").replaceChildren();}
  const previous=current===id?snapshot:null;snapshot=data.empire;current=id;receivedAt=performance.now();
  if(previous)announce([...messageNotices(previous,snapshot),...tutorialNotices(previous,snapshot,snapshot.race_id),...liveNotices(previous,snapshot,{...techs,...Object.fromEntries(Object.entries(buildings).map(([k,v])=>[k,v[0]])),...Object.fromEntries(raceUnits().map(([k,l])=>[k,l]))})]);
  journalBlocked=false;
  if(!pending){try{if(!journal)throw new Error("Journal unavailable");pending=journal.load(id);uncertain=!!pending;}catch{journalBlocked=true;}}
  updatePending();
  document.body.dataset.race=snapshot.race_id||"";
  publishFleets();
  $("empire-title").textContent=snapshot.name;$("empire-meta").textContent=(names[snapshot.race_id]||snapshot.race_id)+" · Universo "+snapshot.universe_id;
  $("snapshot").textContent="Instantánea del servidor: "+new Date(snapshot.server_time).toLocaleString("es-ES");
  const old=$("planet").value;$("planet").replaceChildren();
  for(const p of snapshot.planets){const op=node("option",(p.homeworld?"Natal · ":"Colonia · ")+p.type+" ["+p.galaxy+":"+p.system+":"+p.orbit+"]");op.value=p.planetId;$("planet").append(op);}
  if(snapshot.planets.some(p=>p.planetId===old))$("planet").value=old;
  renderWorld();
  renderTutorial();
  syncMessages(previous);
  renderOperations();
  renderSector();
  show("access",false);show("galaxy-preview",false);show("lobby",false);show("command",true);show("logout",true);updateMissionTimers();scheduleLive();if(silent)return;status(journalBlocked?"Registro local de órdenes no disponible o inválido. Las nuevas órdenes están bloqueadas en esta pestaña.":pending?"Orden recuperada. Reintenta manualmente la misma orden para confirmar su resultado.":"Estado recibido del servidor. Las órdenes y costes definitivos se validan en el servidor.");
}
const missionLabels={recycle:"Reciclar escombros",unload_recycle:"Descargar escombros",colonize:"Colonizar",spy:"Reconocer / espiar",transport:"Transportar",attack:"Atacar",conquer:"Conquistar",unload:"Descargar carga",unload_loot:"Descargar botín"};
const phaseLabels={outbound:"En viaje",returning:"Regresando",holding:"En órbita, pendiente de descarga"};
function numberField(form,label,min,max,value=0){
 const l=node("label",label),i=node("input");i.type="number";i.min=String(min);i.max=String(max);i.step="1";i.value=String(value);i.required=true;l.append(i);form.append(l);return i;
}
async function loadSector(){
 if(!snapshot)return;
 const g=Number($("galaxy").value),s=Number($("system").value);
 if(!Number.isInteger(g)||g<1||g>5||!Number.isInteger(s)||s<1||s>1000){status("Coordenadas inválidas.");return;}
 const data=await client.sector(snapshot.universe_id,g,s);
 sector={galaxy:g,system:s,planets:data.planets,debris:Array.isArray(data.debris)?data.debris:[]};renderSector();status("Sector consultado en el servidor.");
}
function renderSector(){
 const root=$("sector-results");root.replaceChildren();$("mission-form").replaceChildren();
 if(!sector||!snapshot)return;
 const overview=node("div",undefined,"sector-overview");
 const summary=node("div",undefined,"sector-summary");
 summary.append(node("small","CARTA DEL SISTEMA","section-kicker"),node("h3","Galaxia "+sector.galaxy+" · Sistema "+sector.system));
 const counts=node("div",undefined,"sector-counts");
 for(const [key,label] of [["own","Propios"],["free","Libres"],["occupied","Ocupados"]]){const cell=node("div");cell.append(node("strong",String(sector.planets.filter(p=>p.status===key).length)),node("small",label));counts.append(cell);}
 summary.append(counts,node("p","Órbitas registradas: "+sector.planets.length+" · Esquema sin escala física","muted"));
 const debrisAt=o=>(sector.debris||[]).find(d=>Number(d.orbit)===Number(o));overview.dataset.fxSystem=JSON.stringify(sector.planets.map(p=>({orbit:p.orbit,type:p.type,status:p.status,debris:debrisAt(p.orbit)?Number(debrisAt(p.orbit).metal)+Number(debrisAt(p.orbit).cristal):0})));overview.dataset.fxSeed=sector.galaxy+":"+sector.system;overview.append(image("star-solar","Ilustración de una estrella"),summary);root.append(overview);
 if(!sector.planets.length)root.append(node("p","No hay planetas registrados en este sistema.","muted"));
 const grid=node("div",undefined,"tiles sector-grid");
 for(const target of [...sector.planets].sort((a,b)=>a.orbit-b.orbit)){
  const ownership=({own:"Propio",free:"Libre",occupied:"Ocupado"})[target.status]||"Sin clasificar";
  const card=node("article",undefined,"tile sector-card");
  const art=node("div",undefined,"sector-art");art.dataset.fxType=target.type;art.dataset.fxSeed=sector.galaxy+":"+sector.system+":"+target.orbit;card.dataset.orbit=target.orbit;if(Object.hasOwn(planets,target.type))art.append(image("planet-"+planets[target.type],target.type));if(target.moonKm){const b=node("span","☾","sector-moon");b.title="Luna · "+fmt(target.moonKm)+" km";art.append(b);}
  art.append(node("span","Órbita "+target.orbit,"orbit-tag"));card.append(art,node("h3",target.type),node("span",ownership,"ownership ownership-"+(["own","free","occupied"].includes(target.status)?target.status:"unknown")),node("p",target.explored?"Explorado":"Sin reconocimiento","muted"));
  const debris=debrisAt(target.orbit);if(debris){const tag=node("p","Escombros: "+fmt(debris.metal)+" metal · "+fmt(debris.cristal)+" cristal","debris-tag");card.append(tag);art.dataset.fxDebris=String(Number(debris.metal)+Number(debris.cristal));}
  const origin=selectedPlanet(),t={...target,galaxy:sector.galaxy,system:sector.system,debris};
  for(const kind of allowedMissions(origin,t,snapshot.research,features,roles())){
   const b=node("button",missionLabels[kind]);b.type="button";b.dataset.mission=kind;b.disabled=busy;b.addEventListener("click",()=>prepareMission(kind,t));card.append(b);
  }grid.append(card);
 }
 root.append(grid);
}
function prepareMission(kind,target){
 if(busy||!snapshot||pending)return;
 const origin=selectedPlanet();if(!allowedMissions(origin,target,snapshot.research,features,roles()).includes(kind))return;
 const root=$("mission-form");root.replaceChildren();
 const form=node("form",undefined,"panel");
 form.append(node("h3",missionLabels[kind]),node("p","Origen ["+origin.galaxy+":"+origin.system+":"+origin.orbit+"] → destino ["+target.galaxy+":"+target.system+":"+target.orbit+"]"),node("p","El servidor valida combustible, protección, requisitos, capacidad y tiempos de viaje.","muted"));
 const body={kind,planetId:origin.planetId,targetId:target.planetId};
 let quantity=null,cargo={},fleet={};
 const R=roles();if(kind==="spy"||kind==="transport"){const id=kind==="spy"?R.espionaje:R.carga;quantity=numberField(form,unitName(id),1,Math.min(kind==="spy"?100:1000,Number(origin.inventory[id]||0)),1);}
 if(kind==="recycle"){const total=(Number(target.debris?.metal)||0)+(Number(target.debris?.cristal)||0);const rid=R.reciclaje,cap=Number(catalog?.units.find(u=>u.unit_id===rid)?.cargo)||2000;quantity=numberField(form,unitName(rid),1,Math.min(1000,Number(origin.inventory[rid]||0)),Math.max(1,Math.min(Number(origin.inventory[rid]||0),Math.ceil(total/cap))));form.append(node("p","Cada "+unitName(rid)+" recoge hasta "+fmt(cap)+" unidades. Escombros: "+fmt(target.debris?.metal)+" metal · "+fmt(target.debris?.cristal)+" cristal."));}
 if(kind==="transport")for(const key of ["metal","cristal","hidrogeno"])cargo[key]=numberField(form,key,0,Math.min(1000000,Math.floor(Number(origin.resources[key]))));
 if(kind==="attack"||kind==="conquer"){const keys=[...MILITARY_ROLES.map(r=>R[r]),R.carga].filter(k=>Number(origin.inventory[k]||0)>0);for(const key of keys)fleet[key]=numberField(form,unitName(key),0,Math.min(1000,Number(origin.inventory[key]||0)),0);if(kind==="conquer")form.append(node("p","La conquista requiere al menos una nave del escalón 3 o superior."));}
 if(kind==="colonize")form.append(node("p","Consume un arca y 150 de hidrógeno si se acepta la expedición."));
 if(kind==="attack"||kind==="conquer")form.append(node("p","Operación militar: pueden perderse las naves. La conquista requiere una fragata superviviente; los planetas natales no se conquistan."));
 const submit=node("button","Confirmar "+missionLabels[kind]);submit.type="submit";
 const cancel=node("button","Cancelar");cancel.type="button";cancel.addEventListener("click",()=>root.replaceChildren());
 form.append(submit,cancel);form.addEventListener("submit",e=>{e.preventDefault();perform(async()=>{
   if(!snapshot||selectedPlanet()?.planetId!==origin.planetId||!allowedMissions(origin,target,snapshot.research,features,roles()).includes(kind))return;
   const data={...body};if(quantity)data.quantity=Number(quantity.value);
   if(kind==="transport")data.cargo=Object.fromEntries(Object.entries(cargo).map(([k,i])=>[k,Number(i.value)]));
   if(kind==="attack"||kind==="conquer")data.fleet=Object.fromEntries(Object.entries(fleet).map(([k,i])=>[k,Number(i.value)]).filter(([,n])=>n>0));
   await submitOrder(data);
 });});root.append(form);
}
function renderOperations(){
 const root=$("operations");root.replaceChildren();
 renderExpeditions(root);
 for(const [key,label] of [["attacks","Operaciones militares"],["spy_missions","Reconocimiento"],["colonizations","Colonización"],["transports","Transportes"],["recycles","Reciclaje"]]){
  root.append(node("h3",label));
  const missions=snapshot[key]||[];
  if(!missions.length)root.append(node("p","Sin expediciones activas.","muted"));
  for(const m of missions){
   const row=node("div",undefined,"job");
   row.append(node("strong",(m.conquest?"Conquista · ":"")+(phaseLabels[m.phase]||m.phase)),node("p","Origen "+m.origin_id+" → objetivo "+m.target_id),node("p","Llegada: "+new Date(m.arrive_at).toLocaleString("es-ES")+" · Regreso: "+new Date(m.return_at).toLocaleString("es-ES")));
   if(m.fleet)row.append(node("p",Object.entries(m.fleet).map(([k,n])=>unitName(k)+": "+fmt(n)).join(" · ")));
   else if(m.ships)row.append(node("p","Naves: "+fmt(m.ships)));
   if(m.phase==="holding"){
    const values=key==="attacks"?[m.loot_metal,m.loot_crystal,m.loot_hydrogen]:[m.metal,m.crystal,m.hydrogen||0];
    row.append(node("p","Pendiente: "+values.map((n,i)=>fmt(n)+" "+["metal","cristal","hidrogeno"][i]).join(" · ")));
    row.append(actionButton("Intentar descarga",false,()=>submitOrder({kind:key==="attacks"?"unload_loot":key==="recycles"?"unload_recycle":"unload",missionId:m.mission_id})));
   }else{const timer=node("p");timer.className="mission-time";timer.dataset.mission=JSON.stringify(m);row.append(timer);}
   root.append(row);
  }
 }
 root.append(node("h3","Informes privados"));
 for(const r of snapshot.reports||[]){
  if(r.payload?.kind==="battle"){root.append(battleReport(r));continue;}
  if(r.payload?.kind==="expedition"){root.append(expeditionReport(r));continue;}
  if(r.payload?.kind==="expedition_return"){root.append(expeditionReturn(r));continue;}
  if(r.payload?.kind==="moon"){root.append(moonReport(r));continue;}
  if(r.payload?.kind==="phalanx"){root.append(phalanxReport(r));continue;}
  const details=node("details"),summary=node("summary",(r.payload?.kind||"Informe")+" · "+new Date(r.created_at).toLocaleString("es-ES"));
  details.append(summary,node("pre",JSON.stringify(r.payload,null,2)));root.append(details);
 }
 if(!snapshot.reports?.length)root.append(node("p","Sin informes."));
 updateMissionTimers();
}
// ---------------------------------------------------------------- Flotas en vuelo (Alpha 1.9)
// Lista bajo el mapa galáctico: cada vuelo con su cuenta atrás; al pulsarlo, el mapa 3D lo enfoca.
let fleetFocus=null;
const FLEET_ICON={attack:"⚔",conquer:"♛",spy:"◉",transport:"⇄",colonize:"✦",recycle:"♻",expedition:"✧",incoming:"⚠",sighted:"◈"};
function fleetClock(sec){const h=Math.floor(sec/3600),m=Math.floor(sec/60)%60,s=sec%60;return (h?h+":"+String(m).padStart(2,"0"):m)+":"+String(s).padStart(2,"0");}
function renderFleetList(){
 const box=$("fleet-list");if(!box)return;
 let data;try{data=JSON.parse(document.body.dataset.fxFleets||"{}");}catch{data={};}
 const now=Date.now()+(data.offset||0),fleets=(data.fleets||[]).filter(f=>fleetLine(f,now).pos.stage!=="done");
 box.replaceChildren();box.hidden=!fleets.length;if(!fleets.length)return;
 const head=node("div",undefined,"fleet-list-head");head.append(node("strong","Flotas en vuelo"),node("span",fleets.length+(fleets.length===1?" vuelo":" vuelos"),"fleet-count"));box.append(head);
 const list=node("ol",undefined,"fleet-rows");
 for(const f of fleets.sort((a,b)=>fleetLine(a,now).left-fleetLine(b,now).left)){
  const l=fleetLine(f,now),li=node("li"),b=node("button",undefined,"fleet-row kind-"+f.kind+(f.own?"":" is-foreign")+(fleetFocus===f.id?" is-focused":""));
  b.type="button";b.dataset.fleet=f.id;b.setAttribute("aria-pressed",String(fleetFocus===f.id));
  const what=node("span",undefined,"fleet-what");what.append(node("span",FLEET_ICON[f.kind]||"•","fleet-icon"),node("span",l.name,"fleet-name"));
  const where=node("span",l.stage+" "+l.where+(l.ships?" · "+fmt(l.ships)+" naves":""),"fleet-where");
  const time=node("time",fleetClock(l.left),"fleet-eta");time.dataset.fleetEta=f.id;
  b.append(what,where,time);b.title=l.route;
  b.addEventListener("click",()=>{fleetFocus=f.id;window.dispatchEvent(new CustomEvent("nova:fleet-focus",{detail:{id:f.id}}));document.querySelector("#galactic-panel .fx-galaxy")?.scrollIntoView({behavior:"smooth",block:"center"});renderFleetList();});
  li.append(b);list.append(li);
 }
 box.append(list);
}
function tickFleetList(){
 const box=$("fleet-list");if(!box||box.hidden)return;
 let data;try{data=JSON.parse(document.body.dataset.fxFleets||"{}");}catch{return;}
 const now=Date.now()+(data.offset||0),byId=new Map((data.fleets||[]).map(f=>[f.id,f]));let gone=false;
 for(const t of box.querySelectorAll("[data-fleet-eta]")){const f=byId.get(t.dataset.fleetEta);if(!f)continue;const l=fleetLine(f,now);if(l.pos.stage==="done"){gone=true;continue;}t.textContent=fleetClock(l.left);const w=t.previousElementSibling;if(w)w.textContent=l.stage+" "+l.where+(l.ships?" · "+fmt(l.ships)+" naves":"");}
 if(gone)renderFleetList();
}
setInterval(tickFleetList,1000);
window.addEventListener("nova:fleet-selected",e=>{fleetFocus=e.detail?.id||null;renderFleetList();});

// ---------------------------------------------------------------- Lunas (Alpha 1.8)
function moonCanvas(moon,size,cls){
 const c=document.createElement("canvas"),dpr=Math.min(2,window.devicePixelRatio||1);c.width=c.height=Math.round(size*dpr);c.className=cls;c.setAttribute("role","img");
 c.setAttribute("aria-label",moonNames(snapshot.race_id).moon);c.style.width=c.style.height=size+"px";
 const ctx=c.getContext("2d");if(ctx)drawMoon(ctx,c.width,Number(moon.planetId)%100003+7,snapshot.race_id,(moon.base||0)+(moon.phalanx||0)+(moon.gate||0)*3);
 return c;
}
const coords=x=>"["+x.galaxy+":"+x.system+":"+x.orbit+"]";
function moonPanel(p,moon){
 const v=moonView(moon,snapshot.race_id,p.resources),N=moonNames(snapshot.race_id);
 const box=node("section",undefined,"moon-panel"),hero=node("div",undefined,"moon-hero");
 const txt=node("div");txt.append(node("small","EN ÓRBITA · "+(p.homeworld?"PLANETA NATAL":"COLONIA"),"section-kicker"),node("h3",v.name+" · "+fmt(v.sizeKm)+" km"),node("p",v.lore,"moon-lore"));
 hero.append(moonCanvas(moon,170,"moon-art"),txt);box.append(hero);
 const grid=node("div",undefined,"moon-facilities");
 for(const f of v.facilities){
  const card=node("article",undefined,"moon-facility"+(f.upgrading?" is-upgrading":""));
  card.append(node("strong",f.name),node("span","Nivel "+f.level+(f.max>1?" / "+f.max:""),"moon-level"),node("p",f.info));
  if(f.upgrading)card.append(node("p","Mejorando · termina "+new Date(v.upgradeDue).toLocaleTimeString("es-ES"),"moon-due"));
  else if(f.next){card.append(node("p","Nivel "+(f.level+1)+": "+fmt(f.next.metal)+" metal · "+fmt(f.next.cristal)+" cristal · "+fmt(f.next.hidrogeno)+" hidrógeno · "+f.next.seconds+" s","moon-cost"));
   const b=actionButton(f.block||"Mejorar",!!f.block,()=>submitOrder({kind:"moon_build",planetId:p.planetId,facility:f.id}));card.append(b);}
  grid.append(card);
 }
 box.append(grid);
 if(v.hasPhalanx){
  const form=node("div",undefined,"moon-tool"),sys=node("input");sys.type="number";sys.min=String(Math.max(1,p.system-v.phalanxRange));sys.max=String(Math.min(1000,p.system+v.phalanxRange));sys.value=String(p.system);sys.setAttribute("aria-label","Sistema a escanear");
  form.append(node("h4",N.phalanx),node("p","Alcance: sistemas "+sys.min+"–"+sys.max+" de la galaxia "+p.galaxy+". Coste: 1.000 hidrógeno."));
  const row=node("div",undefined,"actions");row.append(sys,actionButton("Escanear",false,()=>{const s=Number(sys.value);if(!Number.isInteger(s)||s<Number(sys.min)||s>Number(sys.max))throw new Error("Sistema fuera del alcance del phalanx");return submitOrder({kind:"phalanx",planetId:p.planetId,galaxy:p.galaxy,system:s});}));
  form.append(row);
  const last=(snapshot.reports||[]).find(r=>r.payload?.kind==="phalanx"&&r.payload.from&&r.payload.from.galaxy===p.galaxy&&r.payload.from.system===p.system&&r.payload.from.orbit===p.orbit);
  if(last)form.append(phalanxList(last.payload,last.created_at));
  box.append(form);
 }
 if(v.hasGate){
  const form=node("div",undefined,"moon-tool"),targets=jumpTargets(snapshot.moons,p.planetId);
  form.append(node("h4",N.gate));
  if(v.gateCharging)form.append(node("p","Recargando · disponible a las "+new Date(Date.now()+v.gateCharging).toLocaleTimeString("es-ES"),"moon-due"));
  else if(!targets.length)form.append(node("p",jumpTargets(snapshot.moons,p.planetId,Infinity).length?"Tus otras lunas se están recargando.":"Necesitas otra luna tuya con "+N.gate.toLowerCase()+" para saltar."));
  else{
   const sel=node("select");sel.setAttribute("aria-label","Luna de destino");
   for(const t of targets){const tp=snapshot.planets.find(x=>x.planetId===t.planetId);const o=node("option",(tp?coords({galaxy:tp.galaxy,system:tp.system,orbit:tp.orbit}):t.planetId)+" · "+fmt(t.sizeKm)+" km");o.value=t.planetId;sel.append(o);}
   const ships=Object.entries(p.inventory||{}).filter(([id,n])=>n>0&&catalog?.units.find(u=>u.unit_id===id)?.category==="ship");
   const inputs=[];const list=node("div",undefined,"moon-ships");
   for(const [id,n] of ships){const l=node("label",undefined,"moon-ship"),i=node("input");i.type="number";i.min="0";i.max=String(n);i.value="0";l.append(node("span",unitName(id)+" ("+fmt(n)+")"),i);inputs.push([id,i]);list.append(l);}
   if(!ships.length)form.append(node("p","No hay naves en este planeta."));
   else{form.append(node("p","Las naves estacionadas en este planeta saltan al instante. Las defensas se quedan."),sel,list);
    const row=node("div",undefined,"actions");row.append(actionButton("Saltar",false,()=>{const fleet={};for(const [id,i] of inputs){const q=Math.floor(Number(i.value));if(q>0)fleet[id]=Math.min(q,Number(i.max));}if(!Object.keys(fleet).length)throw new Error("Elige al menos una nave");return submitOrder({kind:"moon_jump",planetId:p.planetId,targetId:sel.value,fleet});}));form.append(row);}
  }
  box.append(form);
 }
 return box;
}
function phalanxList(payload,at){
 const wrap=node("div",undefined,"phalanx-result"),lines=phalanxLines(payload.movements);
 wrap.append(node("small","Escaneo de "+payload.galaxy+":"+payload.system+(at?" · "+new Date(at).toLocaleString("es-ES"):""),"section-kicker"));
 if(!lines.length)wrap.append(node("p","Sin movimientos de flota."));
 for(const l of lines){const row=node("p",undefined,"phalanx-line"+(l.hostile?" is-hostile":""));row.append(node("span",l.text),node("time","llega "+new Date(l.eta).toLocaleString("es-ES")));wrap.append(row);}
 return wrap;
}
function moonReport(r){
 const card=node("article",undefined,"battle-report moon-report"),p=r.payload,N=moonNames(snapshot.race_id),head=node("header");
 head.append(node("h4","☾ Ha nacido una "+N.moon.toLowerCase(),"tone-great"),node("time",new Date(r.created_at).toLocaleString("es-ES")));
 card.append(head,node("p","Los escombros de la batalla sobre "+coords(p.target)+" se han unido en órbita. Diámetro: "+fmt(p.sizeKm)+" km. Construye una "+N.base.toLowerCase()+" para empezar a usarla."));
 return card;
}
function phalanxReport(r){
 const card=node("article",undefined,"battle-report"),head=node("header");
 head.append(node("h4","Escaneo del phalanx · sistema "+r.payload.galaxy+":"+r.payload.system),node("time",new Date(r.created_at).toLocaleString("es-ES")));
 card.append(head,phalanxList(r.payload));return card;
}

// ---------------------------------------------------------------- Tutorial de la primera hora (Alpha 1.7)
// El servidor dice qué misión está cumplida y paga la recompensa; aquí se narra con la voz de cada raza.
let tutorialFolded=false;
try{tutorialFolded=localStorage.getItem("nova-tutorial-folded")==="1";}catch{}
function tutorialArt(v){
 if(v.kind==="building")return buildingArt(v.target,buildings[v.target]?.[1]||"bg-horizon");
 if(v.kind==="role"){const id=raceRoles(snapshot.race_id)[v.target];return id||"bg-blue";}
 if(v.kind==="research")return buildingArt("laboratorio","laboratorio");
 if(v.kind==="expedition")return "bg-purple";
 return "bg-horizon";
}
function renderTutorial(){
 const box=$("tutorial");box.replaceChildren();
 const roles=raceRoles(snapshot?.race_id),unitLabel=role=>{const id=roles[role];return id?unitName(id):null;};
 const v=tutorialView(snapshot?.tutorial,snapshot?.race_id,id=>buildings[id]?buildingName(id):(techs[id]||id),{ligera:unitLabel("ligera"),defensa_ataque:unitLabel("defensa_ataque")});
 if(!v){box.hidden=true;return;}
 box.hidden=false;box.classList.toggle("is-folded",tutorialFolded);box.classList.toggle("is-finished",!!v.finished);box.classList.toggle("is-ready",!!v.done);
 const progress=node("div",undefined,"tutorial-progress");progress.setAttribute("aria-label","Misiones completadas: "+v.claimed+" de "+v.total);
 for(let i=1;i<=v.total;i++){const seg=node("span",undefined,i<=v.claimed?"is-done":i===v.step?"is-current":"");progress.append(seg);}
 const fold=node("button",tutorialFolded?"Mostrar":"Ocultar","tutorial-fold");fold.type="button";fold.setAttribute("aria-expanded",String(!tutorialFolded));
 fold.addEventListener("click",()=>{tutorialFolded=!tutorialFolded;try{localStorage.setItem("nova-tutorial-folded",tutorialFolded?"1":"0");}catch{}renderTutorial();});
 const head=node("div",undefined,"tutorial-head");
 head.append(node("small",v.voice.toUpperCase()+" · "+(v.finished?"COMPLETADO":"MISIÓN "+v.step+" DE "+v.total),"section-kicker"),node("h2",v.title),fold);
 if(tutorialFolded){box.append(head,progress);if(!v.finished)box.append(node("p",(v.done?"✔ ":"")+v.goal,"tutorial-goal-mini"));return;}
 const art=node("div",undefined,"tutorial-art");art.append(image(v.finished?"bg-horizon":tutorialArt(v),""));
 const body=node("div",undefined,"tutorial-body");
 const quote=node("blockquote",undefined,"tutorial-line");quote.append(node("p","«"+v.line+"»"),node("cite","— "+v.captain));
 body.append(head,quote);
 if(!v.finished){
  const goal=node("p",undefined,"tutorial-goal"+(v.done?" is-done":""));goal.append(node("span",v.done?"✔":"◇","tutorial-check"),document.createTextNode(" "+v.goal));
  const reward=node("p","Recompensa: "+(rewardLabel(v.reward)||"—"),"tutorial-reward");
  const actions=node("div",undefined,"actions");
  if(v.done){actions.append(actionButton("Cobrar recompensa",false,()=>submitOrder({kind:"tutorial_claim",step:v.step})));}
  else{const go=node("button","Ir allí","tutorial-go");go.type="button";go.addEventListener("click",()=>{document.querySelector(v.anchor)?.scrollIntoView({behavior:"smooth",block:"start"});});actions.append(go);}
  body.append(goal,reward,actions);
 }
 body.append(progress);
 box.append(art,body);
}

// ---------------------------------------------------------------- Comunicaciones (Alpha 2.0)
// Mensajes privados entre imperios y canal de alianza. No pasan por la cola de órdenes del imperio:
// cada borrador conserva su requestId hasta que el servidor lo acepta, así un reintento nunca duplica el envío.
let msgFolder="inbox",msgList=null,msgMore=false,msgOpen=null,msgDraft=null,msgNote="",msgLoading=false,msgEmpire=null;
function msgBadge(){const b=$("messages-badge");if(!b)return;const t=unreadLabel(snapshot?.messages);b.textContent=t;b.hidden=!t;}
function syncMessages(previous){
 if(msgEmpire!==current){msgEmpire=current;msgFolder="inbox";msgList=null;msgOpen=null;msgDraft=null;msgNote="";}
 msgBadge();
 const changed=!previous||previous.messages?.latest?.id!==snapshot.messages?.latest?.id;
 if(msgList===null||(changed&&msgFolder==="inbox"&&!msgDraft))loadMessages(false);else renderMessages();
}
async function loadMessages(more){
 if(!client||!current||msgLoading)return;
 const id=current,folder=msgFolder,before=more&&msgList?.length?msgList[msgList.length-1].id:null;
 msgLoading=true;renderMessages();
 try{
  const r=await client.messages(id,folder,before);
  if(id!==current||folder!==msgFolder)return;
  const list=Array.isArray(r?.messages)?r.messages:[];
  msgList=more?[...(msgList||[]),...list]:list;msgMore=list.length>=30;
  if(folder==="alliance"&&r?.hasAlliance===false)msgNote="No perteneces a ninguna alianza: el canal se activará cuando te unas a una.";
 }catch(e){if(e?.status===401)throw e;msgNote="No se pudo consultar el correo. Pulsa la carpeta para reintentar.";if(!more)msgList=[];}
 finally{msgLoading=false;renderMessages();}
}
async function messageCall(body){return client.command(current,{...body,requestId:body.requestId||crypto.randomUUID()});}
async function openMessage(m){
 msgOpen=msgOpen===m.id?null:m.id;renderMessages();
 if(msgFolder!=="inbox"||m.read||msgOpen!==m.id)return;
 try{await messageCall({kind:"message_read",ids:[m.id]});m.read=true;if(snapshot?.messages)snapshot.messages.unread=Math.max(0,Number(snapshot.messages.unread)-1);msgBadge();renderMessages();}
 catch{/* Se marcará al volver a abrirlo. */}
}
function compose(draft){msgDraft={to:"",subject:"",body:"",channel:msgFolder==="alliance"?"alliance":undefined,...draft,requestId:crypto.randomUUID(),uncertain:false,error:""};msgOpen=null;renderMessages();const f=$("msg-to")&&!msgDraft.to?$("msg-to"):$("msg-body");f?.focus();if(f?.tagName==="TEXTAREA"){f.setSelectionRange(0,0);f.scrollTop=0;}}
async function sendDraft(){
 const d=msgDraft;if(!d||d.sending)return;
 const v=validateDraft(d,snapshot?.name);if(!v.ok){d.error=v.error;renderMessages();return;}
 d.sending=true;d.error="";renderMessages();
 try{await messageCall({...v.body,requestId:d.requestId});msgDraft=null;msgNote="Mensaje enviado"+(d.channel==="alliance"?" al canal de la alianza.":" a "+v.body.to+".");msgFolder=d.channel==="alliance"?"alliance":"sent";msgOpen=null;await loadMessages(false);}
 catch(e){if(e?.status===401)throw e;d.sending=false;d.uncertain=![400,403,404,409,429].includes(e?.status);d.error=messageError(e?.status);renderMessages();}
}
async function messageAction(body,done){
 try{await messageCall(body);done?.();}catch(e){if(e?.status===401)throw e;msgNote=messageError(e?.status);}
 renderMessages();
}
function draftField(label,id,value,max,multi){
 const l=node("label",label);const f=node(multi?"textarea":"input");f.id=id;f.value=value||"";f.maxLength=max;if(!multi){f.autocomplete="off";f.spellcheck=false;}else{f.rows=7;f.spellcheck=true;}
 f.addEventListener("input",()=>{const key={"msg-to":"to","msg-subject":"subject","msg-body":"body"}[id];msgDraft[key]=f.value;if(!msgDraft.uncertain)msgDraft.requestId=crypto.randomUUID();if(multi)$("msg-count").textContent=Array.from(f.value).length+" / "+max;});
 l.append(f);return l;
}
function renderMessages(){
 const box=$("messages");if(!box)return;box.replaceChildren();
 const tabs=node("div",undefined,"msg-tabs");tabs.setAttribute("role","tablist");
 for(const[k,label]of Object.entries(FOLDERS)){
  const t=node("button",label,"msg-tab"+(k===msgFolder?" is-active":""));t.type="button";t.setAttribute("role","tab");t.setAttribute("aria-selected",String(k===msgFolder));
  if(k==="inbox"&&unreadLabel(snapshot?.messages))t.append(node("span",unreadLabel(snapshot.messages),"msg-count"));
  t.addEventListener("click",()=>{msgFolder=k;msgOpen=null;msgNote="";msgList=null;loadMessages(false);});tabs.append(t);
 }
 const write=node("button",msgFolder==="alliance"?"Escribir a la alianza":"Redactar","msg-compose");write.type="button";write.addEventListener("click",()=>compose({}));tabs.append(write);
 box.append(tabs);
 if(msgNote){const n=node("p",msgNote,"msg-note");n.setAttribute("role","status");box.append(n);}
 if(msgDraft){
  const d=msgDraft,f=node("form",undefined,"msg-draft");f.noValidate=true;
  f.append(node("small",d.channel==="alliance"?"TRANSMISIÓN A LA ALIANZA":"NUEVA TRANSMISIÓN","section-kicker"));
  if(d.channel!=="alliance")f.append(draftField("Para (nombre del imperio)","msg-to",d.to,40));
  f.append(draftField("Asunto","msg-subject",d.subject,MESSAGE_LIMITS.subject),draftField("Mensaje","msg-body",d.body,MESSAGE_LIMITS.body,true));
  const chars=node("small",Array.from(d.body||"").length+" / "+MESSAGE_LIMITS.body,"msg-chars");chars.id="msg-count";f.append(chars);
  if(d.error){const e=node("p",d.error,"msg-error");e.setAttribute("role","alert");f.append(e);}
  const acts=node("div",undefined,"actions");const send=node("button",d.sending?"Transmitiendo…":"Enviar");send.type="submit";send.disabled=!!d.sending;
  const cancel=node("button","Descartar");cancel.type="button";cancel.disabled=!!d.sending;cancel.addEventListener("click",()=>{msgDraft=null;renderMessages();});
  acts.append(send,cancel);f.append(acts);f.addEventListener("submit",ev=>{ev.preventDefault();sendDraft();});
  box.append(f);
 }
 if(msgLoading&&!msgList){box.append(node("p","Sintonizando el canal…","muted"));return;}
 const list=msgList||[];
 if(!list.length&&!msgLoading){box.append(node("p",msgFolder==="inbox"?"Sin transmisiones recibidas. Los imperios vecinos podrán escribirte por tu nombre.":msgFolder==="sent"?"Aún no has enviado ningún mensaje.":"El canal de la alianza está en silencio.","muted msg-empty"));}
 const ul=node("ul",undefined,"msg-list");
 for(const m of list){
  const li=node("li",undefined,"msg-item"+(m.read?"":" is-unread")+(msgOpen===m.id?" is-open":""));
  const head=node("button",undefined,"msg-head");head.type="button";head.setAttribute("aria-expanded",String(msgOpen===m.id));
  const who=msgFolder==="sent"?"Para "+m.to:m.from;
  head.append(node("span",m.read?"":"●","msg-dot"),node("strong",who,"msg-who"),node("span",m.subject,"msg-subject"),node("time",whenLabel(m.createdAt,snapshot?.server_time||new Date().toISOString()),"msg-when"));
  head.addEventListener("click",()=>openMessage(m));li.append(head);
  if(msgOpen===m.id){
   const body=node("div",undefined,"msg-body");body.append(node("p",m.body,"msg-text"));
   const acts=node("div",undefined,"actions");
   if(msgFolder==="inbox"){
    const re=node("button","Responder");re.type="button";re.addEventListener("click",()=>compose(replyDraft(m)));
    const bl=node("button","Bloquear a "+m.from,"msg-danger");bl.type="button";bl.addEventListener("click",()=>messageAction({kind:"message_block",name:m.from,blocked:true},()=>{msgNote=m.from+" bloqueado: sus mensajes ya no te llegarán.";if(snapshot?.messages){snapshot.messages.blocked=[...(snapshot.messages.blocked||[]),m.from];}msgList=(msgList||[]).filter(x=>x.from!==m.from);}));
    acts.append(re,bl);
   }
   if(msgFolder!=="alliance"){const del=node("button","Borrar");del.type="button";del.addEventListener("click",()=>messageAction({kind:"message_delete",id:m.id},()=>{msgList=(msgList||[]).filter(x=>x.id!==m.id);msgOpen=null;}));acts.append(del);}
   body.append(acts);li.append(body);
  }
  ul.append(li);
 }
 box.append(ul);
 if(msgMore){const more=node("button",msgLoading?"Cargando…":"Mensajes anteriores","msg-more");more.type="button";more.disabled=msgLoading;more.addEventListener("click",()=>loadMessages(true));box.append(more);}
 const blocked=snapshot?.messages?.blocked||[];
 if(blocked.length){
  const det=node("details",undefined,"msg-blocked");det.append(node("summary","Imperios bloqueados ("+blocked.length+")"));
  for(const name of blocked){const row=node("div",undefined,"msg-blocked-row");const un=node("button","Desbloquear");un.type="button";un.addEventListener("click",()=>messageAction({kind:"message_block",name,blocked:false},()=>{snapshot.messages.blocked=blocked.filter(x=>x!==name);msgNote=name+" desbloqueado.";}));row.append(node("span",name),un);det.append(row);}
  box.append(det);
 }
}

// ---------------------------------------------------------------- Portal en vivo (Alpha 1.6)
// Vuelve a consultar el servidor justo cuando vence algo (construcción, flota, expedición…) y una vez
// por minuto para detectar flotas hostiles. Nunca interrumpe a quien está escribiendo ni una orden pendiente.
let liveTimer=0,liveDue=0,liveFails=0,liveOn=true;
const seenNotices=new Set();
try{liveOn=localStorage.getItem("nova-live")!=="0";}catch{}
function userEditing(){const a=document.activeElement;return !!a&&a.closest?.("#command")&&["INPUT","SELECT","TEXTAREA"].includes(a.tagName);}
function scheduleLive(delay){
 clearTimeout(liveTimer);liveTimer=0;if(!client||!current||!snapshot||!liveOn)return liveStatus();
 const d=delay??nextRefreshDelay(snapshot,serverNow());liveDue=performance.now()+d;liveTimer=setTimeout(liveTick,d);liveStatus();
}
async function liveTick(){
 liveTimer=0;
 if(!client||!current||$("command").hidden||!liveOn)return;
 if(document.hidden){liveDue=0;liveStatus();return;}                       // se reanuda al volver a la pestaña
 if(busy||pending||userEditing()){scheduleLive(5000);return;}
 busy=true;
 try{await openEmpire(current,true);liveFails=0;}
 catch(e){
  if(e?.status===401){busy=false;client.clear();reset();status("Sesión finalizada. Inicia sesión de nuevo.");return;}
  liveFails++;scheduleLive(Math.min(120000,15000*liveFails));
 }finally{busy=false;}
}
function liveStatus(){
 const b=$("live-toggle");if(!b)return;b.setAttribute("aria-pressed",String(liveOn));b.textContent=liveOn?"● En vivo":"○ En vivo (pausado)";
 b.title=liveOn?"El panel se actualiza solo cuando termina algo. Pulsa para pausar.":"Actualización automática en pausa. Pulsa para activarla.";
}
function liveTicker(){
 const b=$("live-toggle");if(!b||!liveOn||!liveDue)return;
 const s=Math.max(0,Math.ceil((liveDue-performance.now())/1000));b.dataset.next=s>0?"próxima comprobación en "+s+" s":"comprobando…";
}
setInterval(liveTicker,1000);
document.addEventListener("visibilitychange",()=>{if(!document.hidden&&client&&current&&snapshot&&liveOn&&!$("command").hidden)scheduleLive(800);});
{const r=$("refresh"),b=node("button","● En vivo","live-toggle");b.id="live-toggle";b.type="button";r.after(b);
 b.addEventListener("click",()=>{liveOn=!liveOn;try{localStorage.setItem("nova-live",liveOn?"1":"0");}catch{}if(liveOn&&"Notification" in window&&Notification.permission==="default")Notification.requestPermission().catch(()=>{});scheduleLive();});}
// Avisos: tarjetas apiladas, sonido (si el sonido está activo) y notificación del sistema si la pestaña está oculta.
function announce(notes){
 const fresh=notes.filter(n=>!seenNotices.has(n.key));if(!fresh.length)return;
 let stack=document.querySelector(".live-toasts");
 if(!stack){stack=node("div",undefined,"live-toasts");stack.setAttribute("role","status");stack.setAttribute("aria-live","polite");document.body.append(stack);}
 for(const n of fresh.slice(0,5)){
  seenNotices.add(n.key);
  const t=node("div",undefined,"live-toast tone-"+n.tone),close=node("button","✕","live-toast-close");close.type="button";close.setAttribute("aria-label","Cerrar aviso");
  t.append(node("strong",n.title),node("p",n.text),close);stack.prepend(t);
  const bye=()=>{t.classList.add("is-out");setTimeout(()=>t.remove(),400);};close.addEventListener("click",bye);setTimeout(bye,n.tone==="danger"||n.tone==="lost"?14000:8000);
 }
 const S=window.NovaFX?.Sound,top=fresh.find(n=>n.sound==="alarm")||fresh[0];
 if(S?.on){try{if(top.sound==="alarm")S.alarm();else if(top.sound==="good"){S.blip(880,.12,.05);setTimeout(()=>S.blip(1320,.18,.05),120);}else S.blip(740,.1,.04);}catch{}}
 if(document.hidden&&"Notification" in window&&Notification.permission==="granted"){try{new Notification("Nova Imperium · "+top.title,{body:top.text,tag:top.key,icon:"assets/ui/nova-icon.svg"});}catch{}}
 if(document.hidden){const base=document.title.replace(/^\(\d+\) /,""),m=document.title.match(/^\((\d+)\) /);document.title="("+((m?Number(m[1]):0)+fresh.length)+") "+base;}
}
document.addEventListener("visibilitychange",()=>{if(!document.hidden)document.title=document.title.replace(/^\(\d+\) /,"");});

// ---------------------------------------------------------------- Expediciones (Alpha 1.5)
function serverNow(){return Date.parse(snapshot.server_time)+(performance.now()-receivedAt);}
function unitCargo(id){return Number(catalog?.units.find(u=>u.unit_id===id)?.cargo)||0;}
function renderExpeditions(root){
 const box=node("section",undefined,"expedition-hub"),p=selectedPlanet(),list=snapshot.expeditions||[],slots=Number(snapshot.expedition_slots)||1;
 const head=node("div",undefined,"expedition-head");
 head.append(node("h3","Expediciones al espacio profundo"),node("span",list.length+" / "+slots+" flotas en el vacío","expedition-slots"));
 box.append(head,node("p","Envía una flota más allá de la última órbita de un sistema. Puede volver con recursos, reliquias o naves abandonadas… o no volver. Cada nivel de Propulsión múltiplo de 3 añade una flota simultánea.","muted"));
 for(const x of list)box.append(expeditionCard(x));
 if(p&&list.length<slots)box.append(expeditionForm(p));
 else if(p)box.append(node("p","Todas las flotas expedicionarias están en el vacío. Espera su regreso o investiga Propulsión.","muted"));
 root.append(box);
}
const expeditionDrafts=new Map();
function expeditionForm(p){
 const form=node("form",undefined,"expedition-form"),R=roles();
 const ids=EXPEDITION_ROLES.map(r=>R[r]).filter(id=>id&&Number(p.inventory[id]||0)>0);
 const coords=node("div",undefined,"expedition-coords");
 const field=(label,min,max,value)=>{const l=node("label",undefined,"expedition-field"),i=node("input");i.type="number";i.min=String(min);i.max=String(max);i.value=String(value);i.required=true;l.append(node("span",label),i);coords.append(l);return i;};
 const draft=expeditionDrafts.get(p.planetId)||{};
 const g=field("Galaxia",1,5,draft.g??p.galaxy),sy=field("Sistema",1,1000,draft.s??p.system);
 coords.append(node("span","Destino: posición 16, el espacio profundo","muted"));
 const levels=node("fieldset",undefined,"explore-levels");levels.append(node("legend","Duración de la exploración"));
 let explore=draft.explore||1;
 for(const L of EXPLORE_LEVELS){const lab=node("label",undefined,"explore-level"),r=node("input");r.type="radio";r.name="explore-"+p.planetId;r.value=String(L.level);r.checked=L.level===explore;
  r.addEventListener("change",()=>{explore=L.level;estimate();});lab.append(r,node("strong",L.label),node("span",L.detail));levels.append(lab);}
 const fleet=node("div",undefined,"expedition-fleet"),inputs={};
 if(!ids.length)fleet.append(node("p","No hay naves en este planeta que puedan ir de expedición.","muted"));
 for(const id of ids){const row=node("label",undefined,"expedition-ship"),pic=unitArt.has(id)?image(id,""):node("span","","expedition-ship-blank"),i=node("input");i.type="number";i.min="0";i.max=String(Math.min(1000,Number(p.inventory[id])));i.value=String(Math.min(Number(i.max),Number(draft.fleet?.[id])||0));i.addEventListener("input",estimate);
  const all=node("button","Todas");all.type="button";all.addEventListener("click",()=>{i.value=i.max;estimate();});
  row.append(pic,node("span",unitName(id),"expedition-ship-name"),node("span","× "+fmt(p.inventory[id]),"muted"),i,all);fleet.append(row);inputs[id]=i;}
 const est=node("p","","expedition-estimate"),send=node("button","🚀 Lanzar expedición","expedition-launch");send.type="submit";
 function chosen(){return Object.fromEntries(Object.entries(inputs).map(([k,i])=>[k,Math.max(0,Math.min(Number(i.max),Math.floor(Number(i.value)||0)))]).filter(([,n])=>n>0));}
 function estimate(){const f=chosen(),n=Object.values(f).reduce((a,b)=>a+b,0),cargo=Object.entries(f).reduce((a,[k,q])=>a+unitCargo(k)*q,0);
  const fuel=expeditionFuel(n,deepSpaceDistance(p,Number(g.value)||p.galaxy,Number(sy.value)||p.system),explore);
  est.textContent=n?fmt(n)+" naves · bodega "+fmt(cargo)+" · combustible ≈ "+fmt(fuel)+" hidrógeno"+(cargo?"":" · sin bodega: no podrás traer recursos"):"Elige al menos una nave.";
  send.disabled=busy||!n||n>1000||fuel>Number(p.resources.hidrogeno);send.dataset.blocked=String(send.disabled);
  expeditionDrafts.set(p.planetId,{g:Number(g.value)||p.galaxy,s:Number(sy.value)||p.system,explore,fleet:f});}
 g.addEventListener("input",estimate);sy.addEventListener("input",estimate);
 form.append(coords,levels,node("h4","Flota expedicionaria"),fleet,est,send);estimate();
 form.addEventListener("submit",e=>{e.preventDefault();perform(async()=>{
  const f=chosen(),G=Number(g.value),S=Number(sy.value);if(!Object.keys(f).length||!Number.isInteger(G)||!Number.isInteger(S))return;
  expeditionDrafts.delete(p.planetId);
  await submitOrder({kind:"expedition",planetId:p.planetId,galaxy:G,system:S,fleet:f,explore});
 });});
 return form;
}
function expeditionCard(x){
 const card=node("article",undefined,"expedition-live");card.dataset.expedition=JSON.stringify(x);
 const h=node("header");h.append(node("strong","","expedition-phase"),node("span","["+x.target.galaxy+":"+x.target.system+":16] · "+EXPLORE_LEVELS[(x.explore||1)-1].label,"muted"));
 const bar=node("div",undefined,"expedition-track"),dot=node("span");bar.append(dot);
 card.append(h,bar,node("p",Object.entries(x.fleet||{}).filter(([,n])=>n>0).map(([k,n])=>fmt(n)+" × "+unitName(k)).join(" · "),"expedition-fleet-line"),node("p","","expedition-eta"),node("ol",undefined,"expedition-log"));
 return card;
}
function updateExpeditions(){
 if(!snapshot)return;const now=serverNow();
 for(const card of document.querySelectorAll(".expedition-live")){
  const x=JSON.parse(card.dataset.expedition),ph=expeditionPhase(x,now),pr=phaseProgress(x,now);
  card.dataset.phase=ph;card.querySelector(".expedition-phase").textContent=PHASE_LABEL[ph]||ph;
  const pos=ph==="outbound"?pr*.42:ph==="exploring"?.42+pr*.16:ph==="returning"?.58+pr*.42:ph==="waiting"?.58:1;
  card.querySelector(".expedition-track span").style.left=(pos*100).toFixed(1)+"%";
  const target=ph==="outbound"?x.arrive_at:ph==="exploring"?x.explore_until:ph==="returning"?x.return_at:null,left=target?Math.max(0,Math.ceil((Date.parse(target)-now)/1000)):0;
  card.querySelector(".expedition-eta").textContent=target?Math.floor(left/60)+" min "+left%60+" s":"Actualiza desde el servidor para recibir el informe.";
  const log=card.querySelector(".expedition-log"),entries=flightLog(x,now);
  if(log.children.length!==entries.length){log.replaceChildren(...entries.map((e,i)=>{const li=node("li");const t=node("time",new Date(e.at).toLocaleTimeString("es-ES",{hour:"2-digit",minute:"2-digit",second:"2-digit"}));li.append(t,document.createTextNode(" "+e.text));if(i===entries.length-1&&log.children.length)li.className="is-new";return li;}));}
 }
}
function expeditionReport(r){
 const pl=r.payload,story=expeditionStory(pl),card=node("article",undefined,"expedition-report tone-"+story.tone);
 const banner=node("div",undefined,"expedition-banner");banner.append(image(expeditionArt(pl,id=>unitArt.has(id)),""),node("h4",story.title));
 const when=node("time",new Date(r.created_at).toLocaleString("es-ES"));when.dateTime=r.created_at;
 const meta=node("p",story.voice+" · "+story.captain+" · ["+pl.coords.galaxy+":"+pl.coords.system+":16]","expedition-meta");
 card.append(banner,meta,node("p",story.opening,"expedition-opening"),node("p",story.text,"expedition-text"));
 const res=pl.resources||{},total=(Number(res.metal)||0)+(Number(res.cristal)||0)+(Number(res.hidrogeno)||0);
 if(total>0)card.append(node("p","Bodegas: "+fmt(res.metal)+" metal · "+fmt(res.cristal)+" cristal · "+fmt(res.hidrogeno)+" hidrógeno","expedition-gain"));
 else if(["resources","relic"].includes(pl.outcome))card.append(node("p","La flota no llevaba bodega suficiente: el hallazgo se quedó en el vacío. Envía cargueros la próxima vez.","expedition-warn"));
 const found=Object.entries(pl.found||{}).filter(([,n])=>n>0);
 if(found.length){const g=node("div",undefined,"expedition-found");for(const [id,n] of found){const f=node("figure");if(unitArt.has(id))f.append(image(id,unitName(id)));f.append(node("figcaption","+"+fmt(n)+" "+unitName(id)));g.append(f);}card.append(g);}
 if(pl.enemy)card.append(node("p","Enemigo: "+pl.enemy.name+" ("+(names[pl.enemy.race]||pl.enemy.race)+")","expedition-meta"));
 if(pl.returnAt)card.append(node("p","Regreso previsto: "+new Date(pl.returnAt).toLocaleString("es-ES"),"muted"));
 else card.append(node("p","No hay regreso posible para esta flota.","expedition-warn"));
 if(pl.battle){const b=node("button","▶ Ver el combate","replay-open-button");b.type="button";b.addEventListener("click",()=>openReplay(planBattle({...pl.battle,side:"attacker",deepSpace:true},unitLookup)));card.append(b);}
 card.append(when);
 return card;
}
function expeditionReturn(r){
 const pl=r.payload,card=node("article",undefined,"expedition-return"),d=pl.delivered||{},lost=pl.lostCargo||{};
 const ships=Object.values(pl.fleet||{}).reduce((a,b)=>a+Number(b||0),0);
 card.append(node("strong","Flota expedicionaria de vuelta · "+fmt(ships)+" naves en órbita"));
 const got=(Number(d.metal)||0)+(Number(d.cristal)||0)+(Number(d.hidrogeno)||0);
 card.append(node("p",got?"Descargado: "+fmt(d.metal)+" metal · "+fmt(d.cristal)+" cristal · "+fmt(d.hidrogeno)+" hidrógeno":"Sin carga que descargar."));
 const l=(Number(lost.metal)||0)+(Number(lost.cristal)||0)+(Number(lost.hidrogeno)||0);
 if(l)card.append(node("p","Almacenes llenos: se perdieron "+fmt(l)+" unidades.","expedition-warn"));
 const when=node("time",new Date(r.created_at).toLocaleString("es-ES"));when.dateTime=r.created_at;card.append(when);
 return card;
}
// Informe de batalla legible con acceso a la repetición cinematográfica (Alpha 1.2).
function unitLookup(id){const u=catalog?.units.find(x=>x.unit_id===id);return u?{name:u.name||unitName(id),role:u.role,race:u.race_id||"aster",art:unitArt.has(id)}:{name:unitName(id),art:unitArt.has(id)};}
function battleReport(r){
 const plan=planBattle(r.payload,unitLookup),o=outcomeLabel(plan),card=node("article",undefined,"battle-report"),head=node("header");
 const when=node("time",new Date(r.created_at).toLocaleString("es-ES"));when.dateTime=r.created_at;
 head.append(node("h4",(plan.viewer==="attacker"?"Ataque":"Defensa")+" · "+o.title,"tone-"+o.tone),when);
 const sides=node("div",undefined,"battle-sides");
 for(const key of ["attacker","defender"]){const side=plan.sides[key],box=node("div"),last=side.states.at(-1);
  box.append(node("strong",(key==="attacker"?"Atacante":"Defensor")+(plan.viewer===key?" (tú)":"")));
  const lost=side.groups.map(g=>[g,g.count0-(last[g.id]||0)]).filter(([,n])=>n>0);
  box.append(node("p",side.groups.reduce((n,g)=>n+g.count0,0).toLocaleString("es-ES")+" unidades al inicio"));
  box.append(node("p",lost.length?"Bajas: "+lost.map(([g,n])=>n.toLocaleString("es-ES")+" × "+g.name).join(", "):"Sin bajas"));
  sides.append(box);}
 card.append(head,node("p",o.text),sides);
 const loot=r.payload.loot||{},total=(Number(loot.metal)||0)+(Number(loot.cristal)||0)+(Number(loot.hidrogeno)||0);
 if(total>0)card.append(node("p","Botín: "+fmt(loot.metal||0)+" metal · "+fmt(loot.cristal||0)+" cristal · "+fmt(loot.hidrogeno||0)+" hidrógeno","battle-loot"));
 if(r.payload.conquest&&r.payload.conquest!=="military_requirements")card.append(node("p","Planeta conquistado.","battle-loot"));
 const play=node("button",plan.frames.length?"▶ Ver repetición":"Ver resultado","replay-open-button");play.type="button";
 play.addEventListener("click",()=>openReplay(plan));card.append(play);
 const raw=node("details"),sum=node("summary","Datos técnicos");raw.append(sum,node("pre",JSON.stringify(r.payload,null,2)));card.append(raw);
 return card;
}
function updateMissionTimers(){
 if(!snapshot||$("command").hidden)return;
 updateExpeditions();
 for(const n of document.querySelectorAll(".mission-time")){
  const t=missionCountdown(JSON.parse(n.dataset.mission),snapshot.server_time,performance.now()-receivedAt);
  n.textContent=t===null?"":t===0?"Vencimiento alcanzado · actualiza desde el servidor":Math.floor(t/60)+" min "+t%60+" s restantes";
 }
}
for(const b of document.querySelectorAll("[data-community]"))b.addEventListener("click",()=>perform(async()=>{
 if(!snapshot)return;
 try{await renderCommunity(b.dataset.community,{root:$("community-content"),client,empire:snapshot,features,node,fmt,actionButton,submitOrder,perform,names,image});status("Información de comunidad recibida del servidor.");}
 catch(e){$("community-content").replaceChildren(node("p","No se pudo consultar la sección."));throw e;}
}));
$("sector-search").addEventListener("submit",e=>{e.preventDefault();perform(loadSector);});
function navigateSector(direction){
 if(!snapshot||busy)return;
 const p=selectedPlanet();
 let g=Number($("galaxy").value),s=Number($("system").value);
 if(direction===0){if(!p)return;g=p.galaxy;s=p.system;}
 else {if(!Number.isInteger(g)||g<1||g>5||!Number.isInteger(s)||s<1||s>1000){status("Coordenadas inválidas.");return;}s+=direction;if(s<1){if(g===1)return;s=1000;g--;}if(s>1000){if(g===5)return;s=1;g++;}}
 $("galaxy").value=String(g);$("system").value=String(s);perform(loadSector);
}
$("sector-home").addEventListener("click",()=>navigateSector(0));
$("sector-prev").addEventListener("click",()=>navigateSector(-1));
$("sector-next").addEventListener("click",()=>navigateSector(1));
$("login").addEventListener("submit",e=>{e.preventDefault();perform(async()=>{const email=$("email").value.trim(),password=$("password").value;$("password").value="";await client.login(email,password);await lobby();});});
$("signup").addEventListener("click",()=>{if(config.registrationEnabled===false)return;if(!$("login").reportValidity())return;if($("password").value.length<12){status("La contraseña de registro debe tener al menos 12 caracteres.");return;}const nick=$("nickname").value.trim();if(Array.from(nick).length<3||Array.from(nick).length>32||/[\u0000-\u001f\u007f]/.test(nick)){status("Elige un apodo de NovaRise de 3 a 32 caracteres. Será tu nombre de jugador en todos los juegos de NovaRise.");$("nickname").focus();return;}if(!$("terms").checked){status("Para crear la cuenta debes aceptar las condiciones de uso y la política de privacidad.");$("terms").focus();return;}perform(async()=>{const email=$("email").value.trim(),password=$("password").value;$("password").value="";const back=location.protocol==="https:"?location.origin+location.pathname:undefined;try{await client.signup(email,password,back,nick);}catch(e){if(e?.status>=500||e?.status===422){status("No se pudo crear la cuenta. Lo más probable es que ese apodo ya esté ocupado: prueba con otro. Si usas un correo ya registrado en NovaRise, inicia sesión directamente.");return;}throw e;}status("Cuenta solicitada. Te hemos enviado un correo de verificación (revisa también la carpeta de spam). Pulsa el enlace y después inicia sesión aquí.");});});
$("logout").addEventListener("click",()=>perform(async()=>{await client.logout();reset();status("Sesión cerrada en este navegador.");}));
$("found").addEventListener("submit",e=>{e.preventDefault();perform(async()=>{const race=$("races").querySelector("input:checked");if(!race)return;const data=await client.found(Number($("universe").value),race.value,$("name").value.trim());await openEmpire(data.empire.empire_id);});});
$("refresh").addEventListener("click",()=>perform(()=>openEmpire(current)));
$("back").addEventListener("click",()=>perform(lobby));
$("planet").addEventListener("change",()=>{renderWorld();renderSector();});
$("retry-order").addEventListener("click",()=>perform(retryOrder));
setInterval(()=>{updateTimers();updateMissionTimers();},1000);
// A verification redirect may contain a token fragment. Do not retain or use it.
const verifiedReturn=/(^#|&)type=signup(&|$)/.test(location.hash)&&/(^#|&)access_token=/.test(location.hash),verifyError=/(^#|&)error_code=/.test(location.hash);
if(location.hash&&!["#world","#research-panel","#galactic-panel","#community-panel","#operations-panel"].includes(location.hash)){history.replaceState(null,"",location.pathname+location.search);}
if(config.registrationEnabled===false){$("signup").hidden=true;$("terms-row").hidden=true;$("nickname-row").hidden=true;}
if(configReady(config)){client=createClient(config);try{journal=orderJournal(sessionStorage,config.apiUrl,config.authUrl);}catch{/* Read access remains available. */}lock(false);status(verifiedReturn?"Correo verificado. Ya puedes iniciar sesión y fundar tu imperio.":verifyError?"El enlace de verificación ha caducado o no es válido. Vuelve a registrarte para recibir uno nuevo.":config.registrationEnabled?"Acceso online preparado. Inicia sesión o crea tu cuenta para unirte al universo.":"Acceso online preparado. Inicia sesión con una cuenta verificada.");}else{reset();lock(false);status("Universo multijugador aún no conectado. La demostración individual sigue disponible; no se crean cuentas ni imperios desde esta pantalla.");}
