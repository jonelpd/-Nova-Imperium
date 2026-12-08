import config from "./config.mjs";
import {configReady,createClient} from "./client.mjs";
const $=id=>document.getElementById(id);
const show=(id,v)=>{$(id).hidden=!v;};
const status=t=>{$("status").textContent=t;};
const node=(tag,text,cls)=>{const n=document.createElement(tag);if(text!==undefined)n.textContent=String(text);if(cls)n.className=cls;return n;};
const names={aster:"Terranos de Aster",veyrathi:"Veyrathi",kharzul:"Khar'Zul",nexari:"Nexari"};
const buildings={metal:["Mina de metal","mina-metal"],cristal:["Extractor de cristal","extractor-cristal"],hidrogeno:["Refinería de hidrógeno","refineria-hidrogeno"],solar:["Central solar","central-solar"],laboratorio:["Laboratorio","laboratorio"],astillero:["Astillero","astillero"]};
const units={arca:"Arca",sonda:"Sonda",carguero:"Carguero",caza:"Caza",fragata:"Fragata",torreta:"Torreta","generador-escudo":"Generador de escudo"};
const techs={propulsion:"Propulsión",energia:"Energía",ingenieria:"Ingeniería",impulsos:"Impulsos",hiperespacio:"Hiperespacio",espionaje:"Espionaje",armamento:"Armamento",escudos:"Escudos",blindaje:"Blindaje",ia:"Inteligencia artificial",terraformacion:"Terraformación"};
const planets={"Terrestre":"terrestre","Volcánico":"volcanico","Helado":"helado","Desértico":"desertico","Gaseoso":"gaseoso","Exótico":"exotico"};
let client=null,busy=false,current=null,snapshot=null;
function image(slug,alt){const i=node("img");i.src="assets/hd/"+slug+".webp";i.alt=alt;i.loading="lazy";return i;}
function fmt(value){const n=Number(value);return Number.isFinite(n)?n.toLocaleString("es-ES",{maximumFractionDigits:2}):"—";}
function tile(title,value,art,detail){const n=node("div",undefined,"tile");if(art)n.append(image(art,title));n.append(node("p",title),node("strong",value));if(detail)n.append(node("p",detail,"muted"));return n;}
function tiles(parent,items){const grid=node("div",undefined,"tiles");grid.append(...items);parent.append(grid);}
function reset(){current=null;snapshot=null;show("access",true);show("lobby",false);show("command",false);show("logout",false);for(const id of ["empires","races","universe","world","research","operations","planet"])$(id).replaceChildren();$("empire-title").textContent="";$("empire-meta").textContent="";$("snapshot").textContent="";$("name").value="";}
function lock(v){busy=v;document.querySelectorAll("button").forEach(b=>b.disabled=v||(!client&&["signin","signup"].includes(b.id)));if(!v&&client){$("found-button").disabled=$("universe").options.length===0||!$("races").querySelector("input");}}
async function perform(fn){if(busy||!client)return;lock(true);try{await fn();}catch(e){if(e.status===401||!client.active()&&$("access").hidden){client.clear();reset();status("Sesión finalizada. Inicia sesión de nuevo.");}else status(({400:"Datos no válidos.",401:"Credenciales incorrectas o sesión caducada.",403:"Acceso no autorizado. Comprueba la verificación del correo.",404:"Imperio o universo no disponible.",409:"Conflicto temporal o nombre ocupado. Actualiza e inténtalo de nuevo.",429:"Demasiadas solicitudes. Inténtalo más tarde.",503:"Servidor temporalmente no disponible."})[e.status]||"No se pudo completar la conexión. Comprueba el servicio.");}finally{lock(false);}}
async function lobby(){
  const [u,r,e]=await Promise.all([client.universes(),client.races(),client.empires()]);
  $("empires").replaceChildren();$("universe").replaceChildren();$("races").replaceChildren();
  for(const entry of e.empires){const b=node("button",entry.name+" · "+(names[entry.race_id]||entry.race_id),"empire-button");b.addEventListener("click",()=>perform(()=>openEmpire(entry.empire_id)));$("empires").append(b);}
  if(!e.empires.length)$("empires").append(node("p","Aún no tienes imperios."));
  const used=new Set(e.empires.map(x=>String(x.universe_id)));
  for(const entry of u.universes){if(used.has(String(entry.id)))continue;const op=node("option",entry.name);op.value=String(entry.id);$("universe").append(op);}
  for(const race of r.races){if(!Object.hasOwn(names,race.id))continue;const label=node("label",undefined,"race"),input=node("input");input.type="radio";input.name="race";input.value=race.id;input.required=true;label.append(input,image("race-"+race.id,names[race.id]),node("span",names[race.id]));$("races").append(label);}
  show("access",false);show("lobby",true);show("command",false);show("logout",true);status("Sesión verificada por el servidor. Selecciona tu imperio o funda uno nuevo.");
}
function renderWorld(){
  const p=snapshot?.planets.find(p=>p.planetId===$("planet").value);
  $("world").replaceChildren();if(!p)return;
  const panel=node("section",undefined,"panel"),head=node("div",undefined,"world-head");
  if(Object.hasOwn(planets,p.type))head.append(image("planet-"+planets[p.type],p.type));
  head.append(node("h2",(p.homeworld?"Planeta natal · ":"Colonia · ")+p.type+" ["+p.galaxy+":"+p.system+":"+p.orbit+"]"));panel.append(head);
  tiles(panel,["metal","cristal","hidrogeno"].map(k=>tile(k[0].toUpperCase()+k.slice(1),fmt(p.resources[k]),"resource-"+k,"+"+fmt(p.productionPerHour[k])+" / hora")));
  panel.append(node("p","Energía: "+fmt(p.energy.generated)+" generada / "+fmt(p.energy.demand)+" demandada · Capacidad por recurso: "+fmt(p.storageCapacity)));
  panel.append(node("h2","Instalaciones"));tiles(panel,Object.entries(buildings).map(([id,[label,art]])=>tile(label,"Nivel "+(p.buildings[id]||0),art)));
  panel.append(node("h2","Flotas y defensas"));tiles(panel,Object.entries(units).map(([id,label])=>tile(label,fmt(p.inventory[id]||0),id)));
  for(const [job,label] of [[p.construction,"Construcción"],[p.manufacturing,"Fabricación"]])if(job)panel.append(node("p",label+" pendiente hasta "+String(job.dueAt)));
  $("world").append(panel);
}
async function openEmpire(id){
  const data=await client.state(id);snapshot=data.empire;current=id;
  $("empire-title").textContent=snapshot.name;$("empire-meta").textContent=(names[snapshot.race_id]||snapshot.race_id)+" · Universo "+snapshot.universe_id;
  $("snapshot").textContent="Instantánea del servidor: "+new Date(snapshot.server_time).toLocaleString("es-ES")+" · Actualización manual";
  const old=$("planet").value;$("planet").replaceChildren();
  for(const p of snapshot.planets){const op=node("option",(p.homeworld?"Natal · ":"Colonia · ")+p.type+" ["+p.galaxy+":"+p.system+":"+p.orbit+"]");op.value=p.planetId;$("planet").append(op);}
  if(snapshot.planets.some(p=>p.planetId===old))$("planet").value=old;
  renderWorld();$("research").replaceChildren();tiles($("research"),Object.entries(techs).map(([id,label])=>tile(label,snapshot.research[id]?"Investigada":"Pendiente","tech-"+id)));
  $("operations").replaceChildren();
  for(const [key,label] of [["attacks","Ataques"],["spy_missions","Espionaje"],["colonizations","Colonización"],["transports","Transportes"],["reports","Informes disponibles"]])$("operations").append(node("p",label+": "+(snapshot[key]?.length||0)));
  show("access",false);show("lobby",false);show("command",true);show("logout",true);status("Estado recibido del servidor. Centro de mando de solo lectura en esta versión.");
}
$("login").addEventListener("submit",e=>{e.preventDefault();perform(async()=>{const email=$("email").value.trim(),password=$("password").value;$("password").value="";await client.login(email,password);await lobby();});});
$("signup").addEventListener("click",()=>{if(!$("login").reportValidity())return;if($("password").value.length<12){status("La contraseña de registro debe tener al menos 12 caracteres.");return;}perform(async()=>{const email=$("email").value.trim(),password=$("password").value;$("password").value="";await client.signup(email,password);status("Si el registro está disponible, recibirás instrucciones de verificación. Confirma el correo y después inicia sesión.");});});
$("logout").addEventListener("click",()=>perform(async()=>{await client.logout();reset();status("Sesión cerrada en este navegador.");}));
$("found").addEventListener("submit",e=>{e.preventDefault();perform(async()=>{const race=$("races").querySelector("input:checked");if(!race)return;const data=await client.found(Number($("universe").value),race.value,$("name").value.trim());await openEmpire(data.empire.empire_id);});});
$("refresh").addEventListener("click",()=>perform(()=>openEmpire(current)));
$("back").addEventListener("click",()=>perform(lobby));
$("planet").addEventListener("change",renderWorld);
// A verification redirect may contain a token fragment. Do not retain or use it.
if(location.hash){history.replaceState(null,"",location.pathname+location.search);}
if(configReady(config)){client=createClient(config);lock(false);status("Acceso online preparado. Inicia sesión con una cuenta verificada.");}else{reset();lock(false);status("Universo multijugador aún no conectado. La demostración individual sigue disponible; no se crean cuentas ni imperios desde esta pantalla.");}
