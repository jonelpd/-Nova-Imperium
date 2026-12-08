import config from "./config.mjs";
import {configReady,createClient} from "./client.mjs";
import {buildingCost,catalogCost,canAfford,projectProgress,createPendingOrder} from "./management.mjs";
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
let uncertain=false;
function image(slug,alt){const i=node("img");i.src="assets/hd/"+slug+".webp";i.alt=alt;i.loading="lazy";return i;}
function fmt(value){const n=Number(value);return Number.isFinite(n)?n.toLocaleString("es-ES",{maximumFractionDigits:2}):"—";}
function tile(title,value,art,detail){const n=node("div",undefined,"tile");if(art)n.append(image(art,title));n.append(node("p",title),node("strong",value));if(detail)n.append(node("p",detail,"muted"));return n;}
function tiles(parent,items){const grid=node("div",undefined,"tiles");grid.append(...items);parent.append(grid);}
function reset(){current=null;snapshot=null;catalog=null;pending=null;uncertain=false;show('pending-order',false);show("access",true);show("lobby",false);show("command",false);show("logout",false);for(const id of ["empires","races","universe","world","research","operations","planet"])$(id).replaceChildren();$("empire-title").textContent="";$("empire-meta").textContent="";$("snapshot").textContent="";$("name").value="";}
function lock(v){busy=v;document.querySelectorAll("button").forEach(b=>b.disabled=v||b.dataset.blocked==="true"||(!client&&["signin","signup"].includes(b.id)));if(!v&&client){$("found-button").disabled=$("universe").options.length===0||!$("races").querySelector("input");}}
async function perform(fn){if(busy||!client)return;lock(true);try{await fn();}catch(e){if(e.status===401||!client.active()&&$("access").hidden){client.clear();reset();status("Sesión finalizada. Inicia sesión de nuevo.");}else status(({400:"Datos no válidos.",401:"Credenciales incorrectas o sesión caducada.",403:"Acceso no autorizado. Comprueba la verificación del correo.",404:"Imperio o universo no disponible.",409:"Conflicto temporal o nombre ocupado. Actualiza e inténtalo de nuevo.",429:"Demasiadas solicitudes. Inténtalo más tarde.",503:"Servidor temporalmente no disponible."})[e.status]||"No se pudo completar la conexión. Comprueba el servicio.");}finally{lock(false);}}
async function lobby(){
  const [u,r,e,c]=await Promise.all([client.universes(),client.races(),client.empires(),client.catalog()]);catalog=c;
  $("empires").replaceChildren();$("universe").replaceChildren();$("races").replaceChildren();
  for(const entry of e.empires){const b=node("button",entry.name+" · "+(names[entry.race_id]||entry.race_id),"empire-button");b.addEventListener("click",()=>perform(()=>openEmpire(entry.empire_id)));$("empires").append(b);}
  if(!e.empires.length)$("empires").append(node("p","Aún no tienes imperios."));
  const used=new Set(e.empires.map(x=>String(x.universe_id)));
  for(const entry of u.universes){if(used.has(String(entry.id)))continue;const op=node("option",entry.name);op.value=String(entry.id);$("universe").append(op);}
  for(const race of r.races){if(!Object.hasOwn(names,race.id))continue;const label=node("label",undefined,"race"),input=node("input");input.type="radio";input.name="race";input.value=race.id;input.required=true;label.append(input,image("race-"+race.id,names[race.id]),node("span",names[race.id]));$("races").append(label);}
  show("access",false);show("lobby",true);show("command",false);show("logout",true);status("Sesión verificada por el servidor. Selecciona tu imperio o funda uno nuevo.");
}
function selectedPlanet(){return snapshot?.planets.find(p=>p.planetId===$("planet").value);}
function costLabel(cost){return cost?["metal","cristal","hidrogeno"].map(k=>fmt(cost[k])+" "+k).join(" · "):"Nivel máximo";}
function actionButton(label,disabled,fn){const b=node("button",label);b.type="button";b.dataset.blocked=String(disabled);b.disabled=busy||disabled;b.addEventListener("click",()=>perform(fn));return b;}
function updatePending(){show("pending-order",!!pending);if(pending)$("pending-text").textContent="Orden sin confirmar: "+pending.body.kind+" · "+pending.body.requestId+". Reintenta la misma orden; no generes otra hasta resolverla.";}
function projectBusy(p){return !!p.construction||snapshot.research_job?.planetId===p.planetId;}
function prerequisites(item,kind,p){if(!item)return false;return (p.buildings[kind==="research"?"laboratorio":"astillero"]||0)>=(kind==="research"?item.lab:item.yard)&&item.prerequisites.every(t=>snapshot.research[t]===1);}
function jobView(job,label){const row=node("div",undefined,"job");row.append(node("strong",label));const bar=node("progress");bar.max=100;bar.value=0;const time=node("p");row.append(bar,time);row.dataset.job=JSON.stringify(job);return row;}
function updateTimers(){if(!snapshot||$("command").hidden)return;for(const row of document.querySelectorAll(".job")){const job=JSON.parse(row.dataset.job),p=projectProgress(job,snapshot.server_time,performance.now()-receivedAt);if(!p)continue;row.querySelector("progress").value=p.percent;row.querySelector("p").textContent=p.seconds?Math.floor(p.seconds/60)+" min "+p.seconds%60+" s restantes":"Tiempo cumplido · actualiza para confirmar con el servidor";}}
async function submitOrder(body){
 if(pending){status("Ya existe una orden sin confirmar. Reinténtala antes de enviar otra.");return;}
 pending=createPendingOrder(current,body);uncertain=false;updatePending();await retryOrder();
}
async function retryOrder(){
 if(!pending)return;
 const order=pending;let result;
 try{result=await client.command(order.empireId,order.body);}
 catch(e){
   // A definite first 4xx response means rejection; ambiguous transport/server
   // errors retain the exact UUID and payload. After ambiguity retain on conflict.
   if(!uncertain&&[400,403,404,409].includes(e.status)){pending=null;updatePending();}
   else uncertain=true;
   throw e;
 }
 pending=null;uncertain=false;updatePending();
 // Accepted order is never resubmitted merely because refresh fails.
 try{await openEmpire(order.empireId);status("Orden aceptada por el servidor. Recursos y cola actualizados.");}
 catch(e){if(e.status===401)throw e;status("Orden aceptada. No se pudo actualizar el panel; pulsa Actualizar antes de otra orden.");snapshot=null; $("world").replaceChildren();$("research").replaceChildren();}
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
  const panel=node("section",undefined,"panel"),head=node("div",undefined,"world-head");
  if(Object.hasOwn(planets,p.type))head.append(image("planet-"+planets[p.type],p.type));
  head.append(node("h2",(p.homeworld?"Planeta natal · ":"Colonia · ")+p.type+" ["+p.galaxy+":"+p.system+":"+p.orbit+"]"));panel.append(head);
  tiles(panel,["metal","cristal","hidrogeno"].map(k=>tile(k[0].toUpperCase()+k.slice(1),fmt(p.resources[k]),"resource-"+k,"+"+fmt(p.productionPerHour[k])+" / hora")));
  panel.append(node("p","Energía: "+fmt(p.energy.generated)+" generada / "+fmt(p.energy.demand)+" demandada · Capacidad por recurso: "+fmt(p.storageCapacity)));
  panel.append(node("h2","Instalaciones"));
  if(p.construction)panel.append(jobView(p.construction,"Construcción: "+(buildings[p.construction.buildingId]?.[0]||p.construction.buildingId)));
  tiles(panel,Object.entries(buildings).map(([id,[label,art]])=>{
    const level=p.buildings[id]||0,cost=buildingCost(id,level),card=tile(label,"Nivel "+level,art,costLabel(cost));
    card.append(actionButton("Mejorar",projectBusy(p)||!canAfford(p.resources,cost),()=>submitOrder({kind:"build",planetId:p.planetId,buildingId:id})));return card;
  }));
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
  const data=await client.state(id);snapshot=data.empire;current=id;receivedAt=performance.now();
  $("empire-title").textContent=snapshot.name;$("empire-meta").textContent=(names[snapshot.race_id]||snapshot.race_id)+" · Universo "+snapshot.universe_id;
  $("snapshot").textContent="Instantánea del servidor: "+new Date(snapshot.server_time).toLocaleString("es-ES")+" · Actualización manual";
  const old=$("planet").value;$("planet").replaceChildren();
  for(const p of snapshot.planets){const op=node("option",(p.homeworld?"Natal · ":"Colonia · ")+p.type+" ["+p.galaxy+":"+p.system+":"+p.orbit+"]");op.value=p.planetId;$("planet").append(op);}
  if(snapshot.planets.some(p=>p.planetId===old))$("planet").value=old;
  renderWorld();
  $("operations").replaceChildren();
  for(const [key,label] of [["attacks","Ataques"],["spy_missions","Espionaje"],["colonizations","Colonización"],["transports","Transportes"],["reports","Informes disponibles"]])$("operations").append(node("p",label+": "+(snapshot[key]?.length||0)));
  show("access",false);show("lobby",false);show("command",true);show("logout",true);status("Estado recibido del servidor. Las órdenes y costes definitivos se validan en el servidor.");
}
$("login").addEventListener("submit",e=>{e.preventDefault();perform(async()=>{const email=$("email").value.trim(),password=$("password").value;$("password").value="";await client.login(email,password);await lobby();});});
$("signup").addEventListener("click",()=>{if(!$("login").reportValidity())return;if($("password").value.length<12){status("La contraseña de registro debe tener al menos 12 caracteres.");return;}perform(async()=>{const email=$("email").value.trim(),password=$("password").value;$("password").value="";await client.signup(email,password);status("Si el registro está disponible, recibirás instrucciones de verificación. Confirma el correo y después inicia sesión.");});});
$("logout").addEventListener("click",()=>perform(async()=>{await client.logout();reset();status("Sesión cerrada en este navegador.");}));
$("found").addEventListener("submit",e=>{e.preventDefault();perform(async()=>{const race=$("races").querySelector("input:checked");if(!race)return;const data=await client.found(Number($("universe").value),race.value,$("name").value.trim());await openEmpire(data.empire.empire_id);});});
$("refresh").addEventListener("click",()=>perform(()=>openEmpire(current)));
$("back").addEventListener("click",()=>perform(lobby));
$("planet").addEventListener("change",renderWorld);
$("retry-order").addEventListener("click",()=>perform(retryOrder));
setInterval(updateTimers,1000);
// A verification redirect may contain a token fragment. Do not retain or use it.
if(location.hash){history.replaceState(null,"",location.pathname+location.search);}
if(configReady(config)){client=createClient(config);lock(false);status("Acceso online preparado. Inicia sesión con una cuenta verificada.");}else{reset();lock(false);status("Universo multijugador aún no conectado. La demostración individual sigue disponible; no se crean cuentas ni imperios desde esta pantalla.");}
