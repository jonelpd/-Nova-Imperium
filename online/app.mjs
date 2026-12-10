import {renderCommunity} from "./community-ui.mjs";
import {allowedMissions,missionCountdown} from "./operations.mjs";
import config from "./config.mjs";
import {configReady,createClient} from "./client.mjs";
import {buildingCost,catalogCost,canAfford,projectProgress,createPendingOrder,orderJournal} from "./management.mjs";
const $=id=>document.getElementById(id);
const show=(id,v)=>{$(id).hidden=!v;};
const status=t=>{$("status").textContent=t;};
const node=(tag,text,cls)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=String(text);if(cls)n.className=cls;return n;};
const names={aster:"Terranos de Aster",veyrathi:"Veyrathi",kharzul:"Khar'Zul",nexari:"Nexari"};
const buildings={metal:["Mina de metal","mina-metal"],cristal:["Extractor de cristal","extractor-cristal"],hidrogeno:["Refinería de hidrógeno","refineria-hidrogeno"],solar:["Central solar","central-solar"],laboratorio:["Laboratorio","laboratorio"],astillero:["Astillero","astillero"]};
const units={arca:"Arca",sonda:"Sonda",carguero:"Carguero",caza:"Caza",fragata:"Fragata",torreta:"Torreta","generador-escudo":"Generador de escudo"};
const techs={propulsion:"Propulsión",energia:"Energía",ingenieria:"Ingeniería",impulsos:"Impulsos",hiperespacio:"Hiperespacio",espionaje:"Espionaje",armamento:"Armamento",escudos:"Escudos",blindaje:"Blindaje",ia:"Inteligencia artificial",terraformacion:"Terraformación"};
const planets={"Terrestre":"terrestre","Volcánico":"volcanico","Helado":"helado","Desértico":"desertico","Gaseoso":"gaseoso","Exótico":"exotico"};
let client=null,busy=false,current=null,snapshot=null,catalog=null,pending=null,receivedAt=0;
let journal=null,journalBlocked=false;
let uncertain=false,features={pvp:false,conquest:false},sector=null;
function image(slug,alt){const i=node("img");i.src="assets/hd/"+slug+".webp";i.alt=alt;i.loading="lazy";return i;}
function fmt(value){const n=Number(value);return Number.isFinite(n)?n.toLocaleString("es-ES",{maximumFractionDigits:2}):"—";}
function tile(title,value,art,detail){const n=node("div",undefined,"tile");if(art)n.append(image(art,title));n.append(node("p",title),node("strong",value));if(detail)n.append(node("p",detail,"muted"));return n;}
function meter(label,value,limit){const bar=node("meter");bar.min=0;bar.max=Math.max(1,Number(limit)||1);bar.value=Math.max(0,Math.min(bar.max,Number(value)||0));bar.setAttribute("aria-label",label);return bar;}
function tiles(parent,items){const grid=node("div",undefined,"tiles");grid.append(...items);parent.append(grid);}
function reset(){$("community-content").replaceChildren();sector=null;features={pvp:false,conquest:false};$("sector-results").replaceChildren();$("mission-form").replaceChildren();current=null;snapshot=null;catalog=null;pending=null;uncertain=false;journalBlocked=false;show('pending-order',false);show("access",true);show("galaxy-preview",true);show("lobby",false);show("command",false);show("logout",false);for(const id of ["empires","races","universe","world","research","operations","planet"])$(id).replaceChildren();$("empire-title").textContent="";$("empire-meta").textContent="";$("snapshot").textContent="";$("name").value="";}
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
function prerequisites(item,kind,p){if(!item)return false;return (p.buildings[kind==="research"?"laboratorio":"astillero"]||0)>=(kind==="research"?item.lab:item.yard)&&item.prerequisites.every(t=>snapshot.research[t]===1);}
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
function renderResearch(){
 const p=selectedPlanet();$("research").replaceChildren();if(!p||!catalog)return;
 if(snapshot.research_job)$("research").append(jobView(snapshot.research_job,"Investigación en curso: "+(techs[snapshot.research_job.techId]||snapshot.research_job.techId)));
 tiles($("research"),Object.entries(techs).map(([id,label])=>{
  const item=catalog.technologies.find(x=>x.tech_id===id),cost=catalogCost(item),done=!!snapshot.research[id],ready=prerequisites(item,"research",p);
  const card=tile(label,done?"Investigada":"Pendiente","tech-"+id,done?"":costLabel(cost));
  if(!done){if(item)card.append(node("p","Laboratorio "+item.lab+" · "+(item.prerequisites.map(x=>techs[x]).join(", ")||"Sin tecnologías previas"),"muted"));
   card.append(actionButton("Investigar",!ready||!!snapshot.research_job||projectBusy(p)||!canAfford(p.resources,cost),()=>submitOrder({kind:"research",planetId:p.planetId,techId:id})));
  }return card;
 }));
 updateTimers();
}
function renderWorld(){
  const p=snapshot?.planets.find(p=>p.planetId===$("planet").value);
  $("world").replaceChildren();if(!p)return;
  const panel=node("section",undefined,"panel world-panel"),head=node("div",undefined,"world-head");
  if(Object.hasOwn(planets,p.type))head.append(image("planet-"+planets[p.type],p.type));
  const info=node("div",undefined,"world-telemetry");info.append(node("small","TELEMETRÍA ORBITAL"),node("h2",(p.homeworld?"Planeta natal · ":"Colonia · ")+p.type));const coords=node("div",undefined,"orbital-coordinates");for(const [label,value] of [["Galaxia",p.galaxy],["Sistema",p.system],["Órbita",p.orbit]]){const cell=node("div");cell.append(node("small",label),node("strong",fmt(value)));coords.append(cell);}info.append(coords,node("p",p.construction?"Construcción en curso":p.manufacturing?"Fabricación en curso":"Sin construcción ni fabricación activa","muted"));head.append(info);panel.append(head);
  const hud=node("div",undefined,"resource-hud");
  for(const k of ["metal","cristal","hidrogeno"]){const label=k[0].toUpperCase()+k.slice(1),card=tile(label,fmt(p.resources[k]),"resource-"+k,"+"+fmt(p.productionPerHour[k])+" / hora · Máx. "+fmt(p.storageCapacity));card.append(meter("Almacén de "+label,p.resources[k],p.storageCapacity));hud.append(card);}
  const power=tile("Energía",fmt(p.energy.generated-p.energy.demand),"resource-energia",fmt(p.energy.generated)+" generada / "+fmt(p.energy.demand)+" demandada");power.append(meter("Energía utilizada",p.energy.demand,p.energy.generated));hud.append(power);panel.append(hud);
  panel.append(node("small","DESARROLLO PLANETARIO","section-kicker"),node("h2","Instalaciones"));
  if(p.construction)panel.append(jobView(p.construction,"Construcción: "+(buildings[p.construction.buildingId]?.[0]||p.construction.buildingId)));
  const installationGrid=node("div",undefined,"tiles installation-grid");
  const descriptions={metal:"Extracción de metales para la industria.",cristal:"Cristales para infraestructura y tecnología.",hidrogeno:"Combustible para la expansión espacial.",solar:"Suministro energético de la colonia.",laboratorio:"Centro de desarrollo científico.",astillero:"Fabricación de naves y defensas."};
  for(const [id,[label,art]] of Object.entries(buildings)){
    const level=p.buildings[id]||0,cost=buildingCost(id,level),card=node("article",undefined,"tile installation-card");
    const artBox=node("div",undefined,"installation-art");
    artBox.append(image(art,label),node("span","Nivel "+level,"level-tag"));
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
  if(p.manufacturing)panel.append(jobView(p.manufacturing,"Fabricación: "+(units[p.manufacturing.unitId]||p.manufacturing.unitId)+" × "+p.manufacturing.quantity));
  tiles(panel,Object.entries(units).map(([id,label])=>{
    const item=catalog?.units.find(x=>x.unit_id===id),card=tile(label,fmt(p.inventory[id]||0),id);
    const qty=node("input");qty.type="number";qty.min="1";qty.max="100";qty.step="1";qty.value="1";qty.setAttribute("aria-label","Cantidad de "+label);
    const estimate=node("p"),req=node("p",item?"Astillero "+item.yard+" · "+(item.prerequisites.map(x=>techs[x]).join(", ")||"Sin tecnologías previas"):"Catálogo no disponible","muted");
    const b=actionButton("Fabricar",true,()=>submitOrder({kind:"manufacture",planetId:p.planetId,unitId:id,quantity:Number(qty.value)}));
    function quote(){const cost=catalogCost(item,Number(qty.value));estimate.textContent=cost?costLabel(cost)+" · "+fmt(item.seconds*Number(qty.value))+" s":"Cantidad de 1 a 100";const blocked=!!p.manufacturing||!prerequisites(item,"manufacture",p)||!canAfford(p.resources,cost);b.dataset.blocked=String(blocked);b.disabled=busy||blocked;}
    qty.addEventListener("input",quote);quote();card.append(req,qty,estimate,b);return card;
  }));
  $("world").append(panel);renderResearch();updateTimers();
}
async function openEmpire(id){
  $("community-content").replaceChildren(node("p","Selecciona una sección para consultar datos actuales."));
  const data=await client.state(id);if(current!==id){sector=null;$("sector-results").replaceChildren();$("mission-form").replaceChildren();}snapshot=data.empire;current=id;receivedAt=performance.now();
  journalBlocked=false;
  if(!pending){try{if(!journal)throw new Error("Journal unavailable");pending=journal.load(id);uncertain=!!pending;}catch{journalBlocked=true;}}
  updatePending();
  $("empire-title").textContent=snapshot.name;$("empire-meta").textContent=(names[snapshot.race_id]||snapshot.race_id)+" · Universo "+snapshot.universe_id;
  $("snapshot").textContent="Instantánea del servidor: "+new Date(snapshot.server_time).toLocaleString("es-ES")+" · Actualización manual";
  const old=$("planet").value;$("planet").replaceChildren();
  for(const p of snapshot.planets){const op=node("option",(p.homeworld?"Natal · ":"Colonia · ")+p.type+" ["+p.galaxy+":"+p.system+":"+p.orbit+"]");op.value=p.planetId;$("planet").append(op);}
  if(snapshot.planets.some(p=>p.planetId===old))$("planet").value=old;
  renderWorld();
  renderOperations();
  renderSector();
  show("access",false);show("galaxy-preview",false);show("lobby",false);show("command",true);show("logout",true);updateMissionTimers();status(journalBlocked?"Registro local de órdenes no disponible o inválido. Las nuevas órdenes están bloqueadas en esta pestaña.":pending?"Orden recuperada. Reintenta manualmente la misma orden para confirmar su resultado.":"Estado recibido del servidor. Las órdenes y costes definitivos se validan en el servidor.");
}
const missionLabels={colonize:"Colonizar",spy:"Reconocer / espiar",transport:"Transportar",attack:"Atacar",conquer:"Conquistar",unload:"Descargar carga",unload_loot:"Descargar botín"};
const phaseLabels={outbound:"En viaje",returning:"Regresando",holding:"En órbita, pendiente de descarga"};
function numberField(form,label,min,max,value=0){
 const l=node("label",label),i=node("input");i.type="number";i.min=String(min);i.max=String(max);i.step="1";i.value=String(value);i.required=true;l.append(i);form.append(l);return i;
}
async function loadSector(){
 if(!snapshot)return;
 const g=Number($("galaxy").value),s=Number($("system").value);
 if(!Number.isInteger(g)||g<1||g>5||!Number.isInteger(s)||s<1||s>1000){status("Coordenadas inválidas.");return;}
 const data=await client.sector(snapshot.universe_id,g,s);
 sector={galaxy:g,system:s,planets:data.planets};renderSector();status("Sector consultado en el servidor.");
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
 overview.append(image("star-solar","Ilustración de una estrella"),summary);root.append(overview);
 if(!sector.planets.length)root.append(node("p","No hay planetas registrados en este sistema.","muted"));
 const grid=node("div",undefined,"tiles sector-grid");
 for(const target of [...sector.planets].sort((a,b)=>a.orbit-b.orbit)){
  const ownership=({own:"Propio",free:"Libre",occupied:"Ocupado"})[target.status]||"Sin clasificar";
  const card=node("article",undefined,"tile sector-card");
  const art=node("div",undefined,"sector-art");if(Object.hasOwn(planets,target.type))art.append(image("planet-"+planets[target.type],target.type));
  art.append(node("span","Órbita "+target.orbit,"orbit-tag"));card.append(art,node("h3",target.type),node("span",ownership,"ownership ownership-"+(["own","free","occupied"].includes(target.status)?target.status:"unknown")),node("p",target.explored?"Explorado":"Sin reconocimiento","muted"));
  const origin=selectedPlanet(),t={...target,galaxy:sector.galaxy,system:sector.system};
  for(const kind of allowedMissions(origin,t,snapshot.research,features)){
   const b=node("button",missionLabels[kind]);b.type="button";b.disabled=busy;b.addEventListener("click",()=>prepareMission(kind,t));card.append(b);
  }grid.append(card);
 }
 root.append(grid);
}
function prepareMission(kind,target){
 if(busy||!snapshot||pending)return;
 const origin=selectedPlanet();if(!allowedMissions(origin,target,snapshot.research,features).includes(kind))return;
 const root=$("mission-form");root.replaceChildren();
 const form=node("form",undefined,"panel");
 form.append(node("h3",missionLabels[kind]),node("p","Origen ["+origin.galaxy+":"+origin.system+":"+origin.orbit+"] → destino ["+target.galaxy+":"+target.system+":"+target.orbit+"]"),node("p","El servidor valida combustible, protección, requisitos, capacidad y tiempos de viaje.","muted"));
 const body={kind,planetId:origin.planetId,targetId:target.planetId};
 let quantity=null,cargo={},fleet={};
 if(kind==="spy"||kind==="transport")quantity=numberField(form,kind==="spy"?"Sondas":"Cargueros",1,Math.min(kind==="spy"?100:1000,Number(origin.inventory[kind==="spy"?"sonda":"carguero"])),1);
 if(kind==="transport")for(const key of ["metal","cristal","hidrogeno"])cargo[key]=numberField(form,key,0,Math.min(1000000,Math.floor(Number(origin.resources[key]))));
 if(kind==="attack"||kind==="conquer")for(const key of ["caza","fragata","carguero"])fleet[key]=numberField(form,units[key],0,Math.min(1000,Number(origin.inventory[key]||0)),kind==="conquer"&&key==="fragata"?1:0);
 if(kind==="colonize")form.append(node("p","Consume un arca y 150 de hidrógeno si se acepta la expedición."));
 if(kind==="attack"||kind==="conquer")form.append(node("p","Operación militar: pueden perderse las naves. La conquista requiere una fragata superviviente; los planetas natales no se conquistan."));
 const submit=node("button","Confirmar "+missionLabels[kind]);submit.type="submit";
 const cancel=node("button","Cancelar");cancel.type="button";cancel.addEventListener("click",()=>root.replaceChildren());
 form.append(submit,cancel);form.addEventListener("submit",e=>{e.preventDefault();perform(async()=>{
   if(!snapshot||selectedPlanet()?.planetId!==origin.planetId||!allowedMissions(origin,target,snapshot.research,features).includes(kind))return;
   const data={...body};if(quantity)data.quantity=Number(quantity.value);
   if(kind==="transport")data.cargo=Object.fromEntries(Object.entries(cargo).map(([k,i])=>[k,Number(i.value)]));
   if(kind==="attack"||kind==="conquer")data.fleet=Object.fromEntries(Object.entries(fleet).map(([k,i])=>[k,Number(i.value)]).filter(([,n])=>n>0));
   await submitOrder(data);
 });});root.append(form);
}
function renderOperations(){
 const root=$("operations");root.replaceChildren();
 for(const [key,label] of [["attacks","Operaciones militares"],["spy_missions","Reconocimiento"],["colonizations","Colonización"],["transports","Transportes"]]){
  root.append(node("h3",label));
  const missions=snapshot[key]||[];
  if(!missions.length)root.append(node("p","Sin expediciones activas.","muted"));
  for(const m of missions){
   const row=node("div",undefined,"job");
   row.append(node("strong",(m.conquest?"Conquista · ":"")+(phaseLabels[m.phase]||m.phase)),node("p","Origen "+m.origin_id+" → objetivo "+m.target_id),node("p","Llegada: "+new Date(m.arrive_at).toLocaleString("es-ES")+" · Regreso: "+new Date(m.return_at).toLocaleString("es-ES")));
   if(m.fleet)row.append(node("p",Object.entries(m.fleet).map(([k,n])=>(units[k]||k)+": "+fmt(n)).join(" · ")));
   else if(m.ships)row.append(node("p","Naves: "+fmt(m.ships)));
   if(m.phase==="holding"){
    const values=key==="attacks"?[m.loot_metal,m.loot_crystal,m.loot_hydrogen]:[m.metal,m.crystal,m.hydrogen];
    row.append(node("p","Pendiente: "+values.map((n,i)=>fmt(n)+" "+["metal","cristal","hidrogeno"][i]).join(" · ")));
    row.append(actionButton("Intentar descarga",false,()=>submitOrder({kind:key==="attacks"?"unload_loot":"unload",missionId:m.mission_id})));
   }else{const timer=node("p");timer.className="mission-time";timer.dataset.mission=JSON.stringify(m);row.append(timer);}
   root.append(row);
  }
 }
 root.append(node("h3","Informes privados"));
 for(const r of snapshot.reports||[]){
  const details=node("details"),summary=node("summary",(r.payload?.kind||"Informe")+" · "+new Date(r.created_at).toLocaleString("es-ES"));
  details.append(summary,node("pre",JSON.stringify(r.payload,null,2)));root.append(details);
 }
 if(!snapshot.reports?.length)root.append(node("p","Sin informes."));
 updateMissionTimers();
}
function updateMissionTimers(){
 if(!snapshot||$("command").hidden)return;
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
$("signup").addEventListener("click",()=>{if(config.registrationEnabled===false)return;if(!$("login").reportValidity())return;if($("password").value.length<12){status("La contraseña de registro debe tener al menos 12 caracteres.");return;}perform(async()=>{const email=$("email").value.trim(),password=$("password").value;$("password").value="";await client.signup(email,password);status("Si el registro está disponible, recibirás instrucciones de verificación. Confirma el correo y después inicia sesión.");});});
$("logout").addEventListener("click",()=>perform(async()=>{await client.logout();reset();status("Sesión cerrada en este navegador.");}));
$("found").addEventListener("submit",e=>{e.preventDefault();perform(async()=>{const race=$("races").querySelector("input:checked");if(!race)return;const data=await client.found(Number($("universe").value),race.value,$("name").value.trim());await openEmpire(data.empire.empire_id);});});
$("refresh").addEventListener("click",()=>perform(()=>openEmpire(current)));
$("back").addEventListener("click",()=>perform(lobby));
$("planet").addEventListener("change",()=>{renderWorld();renderSector();});
$("retry-order").addEventListener("click",()=>perform(retryOrder));
setInterval(()=>{updateTimers();updateMissionTimers();},1000);
// A verification redirect may contain a token fragment. Do not retain or use it.
if(location.hash&&!["#world","#research-panel","#galactic-panel","#community-panel","#operations-panel"].includes(location.hash)){history.replaceState(null,"",location.pathname+location.search);}
if(config.registrationEnabled===false){$("signup").hidden=true;}
if(configReady(config)){client=createClient(config);try{journal=orderJournal(sessionStorage,config.apiUrl,config.authUrl);}catch{/* Read access remains available. */}lock(false);status("Acceso online preparado. Inicia sesión con una cuenta verificada.");}else{reset();lock(false);status("Universo multijugador aún no conectado. La demostración individual sigue disponible; no se crean cuentas ni imperios desde esta pantalla.");}
