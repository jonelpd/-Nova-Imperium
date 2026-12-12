import {socialPath} from "./community.mjs";
import {sectorPath} from "./operations.mjs";
import {validateOrder} from "./management.mjs";
// Alpha 1.0.1. No storage of credentials or tokens; login again after reload.
export function configReady(c){
  if(c?.enabled!==true || typeof c.publishableKey!=="string" || !/^sb_publishable_[A-Za-z0-9_-]+$/.test(c.publishableKey))return false;
  return [c.authUrl,c.apiUrl].every(x=>{try{const u=new URL(x);return u.protocol==="https:"&&!u.username&&!u.password&&!u.search&&!u.hash&&(u.pathname==="/"||u.pathname==="");}catch{return false;}});
}
export class RequestError extends Error{constructor(status){super("Request failed");this.status=status;}}
export function createClient(config,fetcher=globalThis.fetch){
  if(!configReady(config))throw new Error("Online configuration unavailable");
  const auth=new URL(config.authUrl).origin,api=new URL(config.apiUrl).origin;
  let token=null,expires=0,generation=0;
  async function request(url,headers,body){
    const res=await fetcher(url,{method:body===undefined?"GET":"POST",headers:{Accept:"application/json",...headers,...(body===undefined?{}:{"Content-Type":"application/json"})},body:body===undefined?undefined:JSON.stringify(body),cache:"no-store",credentials:"omit",redirect:"error",referrerPolicy:"no-referrer",signal:AbortSignal.timeout(12000)});
    if(!res.ok)throw new RequestError(res.status);
    if(res.status===204)return null;
    return res.json();
  }
  function clear(){generation++;token=null;expires=0;}
  function active(){return typeof token==="string"&&Date.now()<expires;}
  async function login(email,password){
    clear();const g=generation;
    const r=await request(auth+"/auth/v1/token?grant_type=password",{apikey:config.publishableKey},{email,password});
    if(g!==generation)throw new RequestError(401);
    if(typeof r?.access_token!=="string"||!r.access_token||!Number.isFinite(r.expires_in)||r.expires_in<=0||!r.user?.email_confirmed_at||r.user?.is_anonymous)throw new RequestError(403);
    token=r.access_token;expires=Date.now()+r.expires_in*1000;
  }
  async function signup(email,password,returnTo,nickname){
    // Verification is configured in the provider. Never use a signup response as a session.
    // returnTo: page the verification e-mail links back to (must be https, no credentials, no fragment).
    let query="";
    if(returnTo!==undefined){const u=new URL(returnTo);if(u.protocol!=="https:"||u.username||u.password||u.hash)throw new Error("Invalid return URL");query="?redirect_to="+encodeURIComponent(u.href);}
    // NovaRise accounts carry a hero nickname (3–32 chars), required by the shared account platform.
    const body={email,password};
    if(nickname!==undefined){const n=String(nickname).trim();if(Array.from(n).length<3||Array.from(n).length>32||/[\u0000-\u001f\u007f]/.test(n))throw new Error("Invalid nickname");body.data={nickname:n};}
    await request(auth+"/auth/v1/signup"+query,{apikey:config.publishableKey},body);
  }
  async function logout(){
    const t=token;clear();
    if(t)try{await request(auth+"/auth/v1/logout?scope=local",{apikey:config.publishableKey,Authorization:"Bearer "+t},{});}catch{/* Local session is always cleared. */}
  }
  async function call(path,body){
    if(!active()){clear();throw new RequestError(401);}
    const g=generation;
    try{
      const data=await request(api+path,{Authorization:"Bearer "+token},body);
      if(g!==generation)throw new RequestError(401);
      return data;
    }catch(e){if(e.status===401&&g===generation)clear();throw e;}
  }
  const uuid=id=>{if(typeof id!=="string"||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id))throw new Error("Invalid empire");return id;};
  return Object.freeze({login,signup,logout,active,clear,
    universes:()=>call("/v1/universes"),races:()=>call("/v1/races"),empires:()=>call("/v1/me/empires"),
    found:(universeId,raceId,name)=>{if(!Number.isSafeInteger(universeId)||universeId<1||!/^[a-z][a-z0-9_]{1,31}$/.test(raceId)||typeof name!=="string"||Array.from(name).length<3||Array.from(name).length>40)throw new Error("Invalid foundation");return call("/v1/empires",{universeId,raceId,name});},
    state:id=>call("/v1/empires/"+uuid(id)+"/state"),
    catalog:()=>call("/v1/catalog"),
    features:()=>call("/v1/features"),
    market:u=>call(socialPath("universes",u,"market")),
    alliances:u=>call(socialPath("universes",u,"alliances")),
    ranking:u=>call(socialPath("universes",u,"ranking")),
    allianceRanking:u=>call(socialPath("universes",u,"alliance-ranking")),
    ownAlliance:e=>call(socialPath("empires",e,"alliance")),
    diplomacy:e=>call(socialPath("empires",e,"diplomacy")),
    sector:(u,g,s)=>call(sectorPath(u,g,s)),
    messages:(id,folder,before)=>{if(!["inbox","sent","alliance"].includes(folder)||(before!=null&&!/^[1-9][0-9]{0,18}$/.test(before)))throw new Error("Invalid folder");return call("/v1/empires/"+uuid(id)+"/messages?folder="+folder+(before?"&before="+before:""));},
    command:(id,body)=>call("/v1/empires/"+uuid(id)+"/commands",validateOrder(body))
  });
}
