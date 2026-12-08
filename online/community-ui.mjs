import {diplomaticActions,memberActions} from "./community.mjs";
const labels={alliance_kick:"Expulsar",alliance_promote:"Ascender",alliance_demote:"Descender",alliance_transfer:"Transferir liderazgo",diplomacy_propose_pact:"Proponer pacto",diplomacy_propose_peace:"Proponer paz",diplomacy_accept:"Aceptar tratado",diplomacy_reject:"Rechazar tratado",diplomacy_withdraw:"Retirar propuesta",diplomacy_war:"Declarar guerra",diplomacy_end_pact:"Terminar pacto"};
const roles={leader:"Líder",officer:"Oficial",member:"Miembro"},states={neutral:"Neutral",war:"Guerra",pact:"Pacto de no agresión"};
export async function renderCommunity(tab,ctx){
 const {root,client,empire,features,node,fmt,actionButton,submitOrder,perform,names,image}=ctx,u=empire.universe_id,e=empire.empire_id;
 root.replaceChildren(node("p","Consultando servidor…"));
 const heading=t=>root.append(node("h3",t));
 const row=(title,desc)=>{const n=node("div",undefined,"social-row");n.append(node("strong",title),node("p",desc));root.append(n);return n;};
 const act=(parent,label,body,disabled=false,confirm=false)=>{parent.append(actionButton(label,disabled,async()=>{if(confirm&&!globalThis.confirm(label+"?"))return;await submitOrder(body);}));};
 const form=()=>{const f=node("form",undefined,"social-form");root.append(f);return f;};
 const field=(f,label,type,value,attrs={})=>{const l=node("label",label),i=node("input");i.type=type;i.value=value;i.required=true;for(const [k,v] of Object.entries(attrs))i.setAttribute(k,String(v));l.append(i);f.append(l);return i;};
 const select=(f,label)=>{const l=node("label",label),i=node("select");for(const v of ["metal","cristal","hidrogeno"]){const op=node("option",v);op.value=v;i.append(op);}l.append(i);f.append(l);return i;};
 const finish=(f,label,fn)=>{const b=node("button",label);b.type="submit";f.append(b);f.addEventListener("submit",ev=>{ev.preventDefault();perform(fn);});};
 if(tab==="market"){
  const data=await client.market(u);root.replaceChildren();heading("Mercado intergaláctico");
  root.append(node("p","Intercambio entre planetas natales. El servidor reserva los recursos y comprueba el espacio de ambos almacenes.","muted"));
  if(features.market){const f=form(),g=select(f,"Ofreces"),gn=field(f,"Cantidad ofrecida","number","500",{min:1,max:100000,step:1}),v=select(f,"Solicitas"),vn=field(f,"Cantidad solicitada","number","250",{min:1,max:100000,step:1});v.value="cristal";finish(f,"Publicar oferta",()=>submitOrder({kind:"market_create",giveResource:g.value,giveAmount:Number(gn.value),wantResource:v.value,wantAmount:Number(vn.value)}));}
  else root.append(node("p","Publicación y aceptación desactivadas por el servidor."));
  for(const o of data.offers){const r=row(o.seller+(o.own?" · Tu oferta":""),fmt(o.giveAmount)+" "+o.giveResource+" ↔ "+fmt(o.wantAmount)+" "+o.wantResource);r.prepend(image("resource-"+o.giveResource,o.giveResource));act(r,o.own?"Cancelar oferta":"Aceptar intercambio",{kind:o.own?"market_cancel":"market_accept",offerId:o.offerId},!o.own&&!features.market,true);}
  if(!data.offers.length)root.append(node("p","No hay ofertas abiertas."));return;
 }
 if(tab==="ranking"||tab==="alliance-ranking"){
  const data=await (tab==="ranking"?client.ranking(u):client.allianceRanking(u));root.replaceChildren();heading(tab==="ranking"?"Clasificación de imperios":"Clasificación de alianzas");
  if(!data.ready){root.append(node("p","Todavía no hay una instantánea del servidor."));return;}
  root.append(node("p","Instantánea: "+new Date(data.snapshotAt).toLocaleString("es-ES")+" · Hasta 100 puestos","muted"));
  for(const r of data.entries)row("#"+r.position+" · "+r.name,(tab==="ranking"?(names[r.raceId]||r.raceId)+(r.npc?" · IA":" · Jugador"):r.tag+" · "+r.members+" miembros")+" · "+String(r.score)+" puntos");return;
 }
 const [directory,own]=await Promise.all([client.alliances(u),client.ownAlliance(e)]);const al=own.alliance;
 if(tab==="diplomacy"){
  const dip=await client.diplomacy(e);root.replaceChildren();heading("Relaciones diplomáticas");
  if(!al){root.append(node("p","Debes pertenecer a una alianza."));return;}
  const existing=new Map(dip.relations.map(r=>[r.allianceId,r]));
  const others=new Map(directory.alliances.filter(x=>x.allianceId!==al.allianceId).map(x=>[x.allianceId,x]));
  for(const r of dip.relations)others.set(r.allianceId,r);
  for(const other of others.values()){
   const r=existing.get(other.allianceId),card=row(other.tag+" · "+other.name,(states[r?.state||"neutral"]||"Neutral")+(r?.proposal?" · Propuesta: "+(r.proposal==="peace"?"paz":"pacto")+(r.proposedByOwn?" (propia)":" (recibida)"):""));
   for(const kind of diplomaticActions(al.role,features.diplomacy,r,empire.server_time))act(card,labels[kind],{kind,allianceId:other.allianceId},false,true);
  }if(!others.size)root.append(node("p","No hay otras alianzas."));return;
 }
 root.replaceChildren();heading("Alianzas galácticas");
 if(al){
  const card=row(al.tag+" · "+al.name,roles[al.role]+" · "+al.members.length+" miembros");
  if(al.role!=="leader")act(card,"Abandonar alianza",{kind:"alliance_leave"},false,true);
  else if(al.members.length===1)act(card,"Disolver alianza",{kind:"alliance_disband"},false,true);
  for(const m of al.members){const r=row(m.name,(names[m.raceId]||m.raceId)+" · "+roles[m.role]);for(const kind of memberActions(al.role,m.role,m.empireId===e,features.alliance))act(r,labels[kind],{kind,empireId:m.empireId},false,true);}
  if(["leader","officer"].includes(al.role)){heading("Solicitudes de ingreso");for(const m of al.applications){const r=row(m.name,names[m.raceId]||m.raceId);act(r,"Aceptar",{kind:"alliance_accept",empireId:m.empireId},!features.alliance);act(r,"Rechazar",{kind:"alliance_reject",empireId:m.empireId},!features.alliance);}}
 }else if(own.application){const r=row("Solicitud pendiente",own.application.name);act(r,"Retirar solicitud",{kind:"alliance_withdraw"});}
 else if(features.alliance){const f=form(),name=field(f,"Nombre","text","",{minlength:3,maxlength:40}),tag=field(f,"Etiqueta (2–6 mayúsculas o números)","text","",{minlength:2,maxlength:6,pattern:"[A-Z0-9]{2,6}"});finish(f,"Fundar alianza",()=>submitOrder({kind:"alliance_create",name:name.value.trim(),tag:tag.value}));}
 heading("Directorio");
 for(const a of directory.alliances){const r=row(a.tag+" · "+a.name,a.memberCount+" miembros");if(!al&&!own.application&&features.alliance)act(r,"Solicitar ingreso",{kind:"alliance_apply",allianceId:a.allianceId});}
 if(!directory.alliances.length)root.append(node("p","No hay alianzas registradas."));
}
