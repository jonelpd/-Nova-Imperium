/* Nova Imperium · Motor visual inmersivo (Alpha 0.9 "Horizonte Vivo")
 * Capa puramente visual: no modifica la lógica ni el guardado del juego.
 * - Fondo espacial WebGL animado (nebulosa viva, estrellas centelleantes, meteoros, salto hiperespacial)
 * - Planeta en tiempo real con sombreado físico aproximado por tipo (océanos especulares, nubes con sombra,
 *   luces de ciudades, lava emisiva, grietas de hielo, dunas, gigantes gaseosos con anillos, atmósfera dispersiva)
 * - Sistema solar renderizado con iluminación por estrella, estelas orbitales y cinturones de asteroides
 * - Polvo en cabina, barrido de cristal, transiciones cinematográficas, grano fílmico y sonido ambiental opcional
 * Respeta prefers-reduced-motion y degrada sin WebGL a la versión pintada original.
 */
(() => {
  'use strict';
  const MQ = matchMedia('(prefers-reduced-motion: reduce)');
  const reduced = () => MQ.matches;
  const root = document.documentElement;
  const clamp = (x, a, b) => Math.max(a, Math.min(b, x));
  const $ = id => document.getElementById(id);
  const DPR = () => Math.min(window.devicePixelRatio || 1, 2);
  const GAME = () => Array.isArray(window.NOVA_ART) && !!document.getElementById('view');
  const G = name => { if (!GAME()) return undefined; try { return (0, eval)(name); } catch { return undefined; } }; // acceso a globales léxicos del juego (solo en la demo, sin CSP)
  const pointer = { x: 0, y: 0, tx: 0, ty: 0 };
  addEventListener('pointermove', e => { pointer.tx = e.clientX / innerWidth * 2 - 1; pointer.ty = e.clientY / innerHeight * 2 - 1; }, { passive: true });

  // ------------------------------------------------------------------ GLSL
  const NOISE = `
float hash13(vec3 p3){p3=fract(p3*.1031);p3+=dot(p3,p3.zyx+31.32);return fract((p3.x+p3.y)*p3.z);}
float hash12(vec2 p){vec3 p3=fract(vec3(p.xyx)*.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise(vec3 x){vec3 i=floor(x),f=fract(x);f=f*f*(3.-2.*f);
 return mix(mix(mix(hash13(i),hash13(i+vec3(1,0,0)),f.x),mix(hash13(i+vec3(0,1,0)),hash13(i+vec3(1,1,0)),f.x),f.y),
  mix(mix(hash13(i+vec3(0,0,1)),hash13(i+vec3(1,0,1)),f.x),mix(hash13(i+vec3(0,1,1)),hash13(i+vec3(1,1,1)),f.x),f.y),f.z);}
const mat3 M3=mat3(0.00,0.80,0.60,-0.80,0.36,-0.48,-0.60,-0.48,0.64);
float fbm4(vec3 p){float s=0.,a=.5;for(int i=0;i<4;i++){s+=a*noise(p);p=M3*p*2.02;a*=.5;}return s/.9375;}
float fbm5(vec3 p){float s=0.,a=.5;for(int i=0;i<5;i++){s+=a*noise(p);p=M3*p*2.02;a*=.5;}return s/.96875;}
float fbm6(vec3 p){float s=0.,a=.5;for(int i=0;i<6;i++){s+=a*noise(p);p=M3*p*2.02;a*=.5;}return s/.984375;}
float ridge(vec3 p){float s=0.,a=.5;for(int i=0;i<4;i++){float n=1.-abs(noise(p)*2.-1.);s+=a*n*n;p=M3*p*2.03;a*=.5;}return s/.9375;}
vec3 aces(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
`;

  const PLANET_FS = `precision highp float;
uniform vec2 uCenter,uFlarePos;uniform float uR,uTime,uRot,uTilt,uType,uSeed,uRings,uFlare,uHalo,uCloudRot,uExposure,uEdge,uShield;uniform vec3 uSun;uniform vec4 uDev;
${NOISE}
vec3 rotY(vec3 p,float a){float c=cos(a),s=sin(a);return vec3(c*p.x+s*p.z,p.y,-s*p.x+c*p.z);}
vec3 rotX(vec3 p,float a){float c=cos(a),s=sin(a);return vec3(p.x,c*p.y-s*p.z,s*p.y+c*p.z);}
vec3 toObj(vec3 w){return rotY(rotX(w,uTilt),uRot);}
vec3 toWorld(vec3 o){return rotX(rotY(o,-uRot),-uTilt);}
vec3 seedP(vec3 q){return q*1.7+uSeed*vec3(1.,1.31,.73);}
float terrain(vec3 q){vec3 p=seedP(q);
 if(uType<.5){float w=fbm4(p*1.2+7.1);return fbm6(p*1.1+w*1.3);}
 if(uType<1.5){return fbm5(p*1.3)*.65+ridge(p*2.1)*.35;}
 if(uType<2.5){return fbm5(p*1.5)*.6+ridge(p*2.6)*.4;}
 if(uType<3.5){float w=fbm4(p);return fbm5(p*1.15+w*.9)*.75+ridge(p*2.4+w)*.25;}
 if(uType<4.5){return .5;}
 float w=fbm4(p*1.3+3.);return fbm6(p*1.15+w*1.5);}
float seaLevel(){return uType<.5?.535:(uType>4.5?.5:-1.);}
vec3 atmo(){if(uType<.5)return vec3(.3,.58,1.);if(uType<1.5)return vec3(1.,.36,.1);if(uType<2.5)return vec3(.55,.82,1.);if(uType<3.5)return vec3(1.,.64,.36);if(uType<4.5)return vec3(.92,.8,.6);return vec3(.78,.34,1.);}
float atmoK(){if(uType<.5)return 1.;if(uType<1.5)return .55;if(uType<2.5)return .7;if(uType<3.5)return .5;if(uType<4.5)return .5;return 1.;}
void surf(vec3 q,float h,out vec3 alb,out float spec,out vec3 eN,out vec3 eA){
 vec3 p=seedP(q);float lat=abs(q.y);alb=vec3(.5);spec=0.;eN=vec3(0.);eA=vec3(0.);
 if(uType<.5){float sea=.535;float m=fbm4(p*2.3+11.3);
  if(h<sea){float d=clamp((sea-h)/.11,0.,1.);alb=mix(vec3(.025,.16,.22),vec3(.003,.018,.055),sqrt(d));spec=1.;}
  else{float e=h-sea;
   float arid=smoothstep(.47,.62,m)*(1.-smoothstep(.32,.58,lat));
   vec3 gr=mix(vec3(.03,.085,.022),vec3(.085,.14,.04),smoothstep(.3,.7,m));
   vec3 de=mix(vec3(.34,.24,.13),vec3(.6,.43,.25),smoothstep(.5,.75,m));
   alb=mix(gr,de,arid);
   alb=mix(vec3(.45,.4,.28),alb,smoothstep(.0,.01,e));
   alb=mix(alb,vec3(.15,.12,.1),smoothstep(.07,.13,e));
   alb=mix(alb,vec3(.85,.87,.9),smoothstep(.14,.18,e+lat*.07));
   float region=smoothstep(.5,.68,noise(p*5.3+2.))*(1.-arid*.7)*smoothstep(.0,.006,e)*(1.-smoothstep(.08,.12,e));
   float coast=1.+1.5*(1.-smoothstep(.0,.03,e));
   float speck=smoothstep(.74,.93,noise(p*140.))+.35*smoothstep(.62,.9,noise(p*52.));
   eN=vec3(1.,.6,.27)*region*speck*coast*.75;}
  float ice=smoothstep(.8,.86,lat+(noise(p*4.)-.5)*.16);
  alb=mix(alb,vec3(.86,.9,.95),ice);spec*=1.-ice;eN*=1.-ice;
 }else if(uType<1.5){
  alb=mix(vec3(.03,.025,.024),vec3(.15,.11,.09),smoothstep(.35,.7,h));
  float r=ridge(p*3.2);
  float lava=clamp(smoothstep(.8,.95,r)*smoothstep(.68,.46,h)*1.3+smoothstep(.32,.27,h)*.8,0.,1.);
  float pulse=.6+.4*noise(p*7.+vec3(0.,uTime*.25,0.));
  eA=vec3(3.4,.8,.1)*lava*pulse;
  alb=mix(alb,vec3(.1,.02,0.),lava);spec=.18;
 }else if(uType<2.5){
  alb=mix(vec3(.48,.65,.8),vec3(.9,.94,.98),smoothstep(.35,.65,h));
  float cr=smoothstep(.72,.9,ridge(p*4.2));
  alb=mix(alb,vec3(.06,.24,.44),cr*.75);
  alb=mix(alb,vec3(.2,.19,.21),smoothstep(.7,.78,h));spec=.45;
  eA=vec3(.0,.02,.05)*cr;
 }else if(uType<3.5){
  float w=fbm4(p*3.);float dunes=.5+.5*sin(dot(p,vec3(11.,3.,7.))+w*9.);
  alb=mix(vec3(.3,.12,.05),vec3(.66,.4,.2),smoothstep(.35,.68,h));alb*=.72+.28*dunes;
  float cn=smoothstep(.74,.92,ridge(p*2.6+w));alb=mix(alb,vec3(.16,.05,.025),cn);
  alb=mix(alb,vec3(.9,.88,.85),smoothstep(.88,.93,lat));spec=.04;
 }else if(uType<4.5){
  float y=q.y;float tb=fbm5(vec3(q.x*1.6,y*7.,q.z*1.6)+uSeed+vec3(uTime*.015,0.,0.));
  float t=y*8.5+tb*2.4;
  vec3 c1=vec3(.88,.77,.58),c2=vec3(.66,.44,.26),c3=vec3(.4,.23,.13),c4=vec3(.94,.91,.85);
  alb=mix(c1,c2,.5+.5*sin(t*1.3));alb=mix(alb,c3,smoothstep(.55,1.,sin(t*.7+1.3))*.7);
  alb=mix(alb,c4,smoothstep(.7,1.,sin(t*2.1+.4))*.5);
  vec3 sc=normalize(vec3(.62,-.32,.7));float dd=length(q-sc);
  alb=mix(alb,vec3(.75,.3,.15),smoothstep(.2,.04,dd+(tb-.5)*.14));spec=.04;
 }else{
  float sea=.5;float m=fbm4(p*2.4+5.);
  if(h<sea){alb=mix(vec3(.02,.1,.16),vec3(.008,.012,.06),clamp((sea-h)/.12,0.,1.));spec=.9;
   eA=vec3(.05,.85,1.)*smoothstep(.7,.92,noise(p*38.+vec3(uTime*.06)))*smoothstep(.45,.65,noise(p*4.))*.5;}
  else{alb=mix(vec3(.15,.035,.21),vec3(.42,.15,.55),m);eA=vec3(1.,.2,.85)*smoothstep(.86,.95,ridge(p*4.5))*.9;}
 }
 // --- Desarrollo planetario visible: minas, extractores, refinerías y asentamientos crecen con los niveles
 if(uType<3.5||uType>4.5){
  bool water=(uType<.5&&h<.535)||(uType>4.5&&h<.5);
  vec4 L=min(uDev,vec4(12.));
  if(!water){
   float mm=smoothstep(.0,.03,noise(p*13.+33.)-(.84-.016*L.x))*smoothstep(.52,.68,noise(p*2.1+8.))*step(.5,L.x);
   vec3 pit=mix(vec3(.16,.13,.1),vec3(.34,.28,.21),.5+.5*sin(noise(p*30.)*40.));
   alb=mix(alb,pit,mm*.75);eN+=vec3(1.,.42,.1)*mm*smoothstep(.55,.85,noise(p*110.))*.9;
   float cm=smoothstep(.0,.03,noise(p*15.+71.)-(.86-.016*L.y))*smoothstep(.54,.7,noise(p*2.3+19.))*step(.5,L.y);
   float cf=smoothstep(.55,.8,noise(p*70.+3.));
   alb=mix(alb,vec3(.5,.85,.95),cm*.55);eA+=vec3(.12,.85,1.)*cm*cf*.18;eN+=vec3(.12,.85,1.)*cm*cf*.4;
   float devSum=L.x+L.y+L.z+L.w*2.;
   float region=smoothstep(.68-.006*devSum,.8-.005*devSum,noise(p*5.3+2.));
   float speck=smoothstep(.74,.93,noise(p*140.))+.35*smoothstep(.62,.9,noise(p*52.));
   if(uType>.5)eN+=vec3(1.,.66,.35)*region*speck*.8*step(.5,devSum);else eN*=1.+L.w*.12;
  }else{
   float hm=smoothstep(.0,.02,noise(p*55.+5.)-(.91-.006*L.z))*smoothstep(.56,.7,noise(p*3.+9.))*step(.5,L.z);
   eN+=vec3(.45,.75,1.)*hm*.9;eA+=vec3(.55,.82,1.)*hm*.08;
  }
 }
}
float hexd(vec2 q){q=abs(q);return max(dot(q,vec2(.866,.5)),q.y);}
float cloudField(vec3 q){vec3 c=rotY(q,uCloudRot)*2.3+uSeed*.7;float w=fbm4(c*1.4+vec3(0.,uTime*.008,0.));float n=fbm6(c+w*1.25);return n+(noise(c*18.)-.5)*.06;}
float cover(float n){if(uType<.5)return smoothstep(.52,.7,n);if(uType<1.5)return smoothstep(.6,.84,n)*.45;if(uType<2.5)return smoothstep(.55,.78,n)*.45;if(uType<3.5)return smoothstep(.66,.88,n)*.22;if(uType<4.5)return 0.;return smoothstep(.55,.8,n)*.55;}
vec3 cloudCol(){if(uType<.5)return vec3(1.);if(uType<1.5)return vec3(.16,.13,.12);if(uType<2.5)return vec3(.95,.97,1.);if(uType<3.5)return vec3(.85,.64,.44);return vec3(.85,.7,1.);}
float ringBand(float rr){return smoothstep(1.32,1.38,rr)*smoothstep(2.35,2.2,rr);}
void main(){
 vec2 p=(gl_FragCoord.xy-uCenter)/uR;float r2=dot(p,p);float rd=sqrt(r2);float aa=1.6/uR;
 vec3 L=normalize(uSun);vec3 V=vec3(0.,0.,1.);vec3 A=atmo();float ak=atmoK();
 vec3 sunCol=vec3(1.,.95,.88)*2.4;
 vec3 C=vec3(0.);float Al=0.;
 vec3 N=toWorld(vec3(0.,1.,0.));float ringA=0.;vec3 ringC=vec3(0.);float ringZ=-9.;
 if(uRings>.5&&abs(N.z)>.001){vec3 o=vec3(p,4.);float t=dot(o,N)/N.z;vec3 X=o-vec3(0.,0.,t);float rr=length(X);
  float dens=ringBand(rr)*(.45+.55*noise(vec3(rr*38.,uSeed,0.)))*(1.-.85*smoothstep(.035,.0,abs(rr-1.86)))*(.7+.3*noise(vec3(rr*9.,1.,uSeed)));
  vec3 rc=mix(vec3(.78,.68,.52),vec3(.5,.43,.36),noise(vec3(rr*14.,3.,uSeed)));
  float b=dot(X,L),c=dot(X,X)-1.,dsc=b*b-c;float sh=(dsc>0.&&(-b+sqrt(dsc))>0.)?.06:1.;
  ringC=rc*sunCol*.5*(.35+.65*abs(dot(N,L)))*sh;ringA=clamp(dens,0.,1.)*.92;ringZ=X.z;}
 if(rd<1.+aa){
  float z=sqrt(max(0.,1.-r2));vec3 nw=vec3(p,z);vec3 q=toObj(nw);vec3 Lo=toObj(L);vec3 Vo=toObj(V);
  float h=terrain(q);float sea=seaLevel();vec3 n=q;
  if(uType<3.5||uType>4.5){vec3 t1=normalize(cross(q,vec3(.001,1.,.0013)));vec3 t2=cross(q,t1);float e=.004;
   float hx=terrain(normalize(q+t1*e)),hy=terrain(normalize(q+t2*e));
   float k=(h<sea)?0.:(uType<.5?1.:(uType<1.5?.7:.35));
   n=normalize(q-(t1*(hx-h)+t2*(hy-h))/e*k*.045);}
  vec3 alb;float spec;vec3 eN,eA;surf(q,h,alb,spec,eN,eA);
  float ndlg=dot(q,Lo);float ndl=dot(n,Lo);
  float cv=cover(cloudField(q));float cs=cover(cloudField(normalize(q+Lo*.03)));
  vec3 tint=mix(vec3(1.,.4,.16),vec3(1.),smoothstep(-.02,.32,ndlg));
  float lm=smoothstep(-.08,.12,ndlg);
  vec3 col=alb*sunCol*tint*max(0.,ndl)*lm*(1.-cs*.7);
  vec3 Hh=normalize(Lo+Vo);float nh=max(0.,dot(spec>.5?q:n,Hh));
  float fr=.04+.96*pow(1.-max(0.,dot(q,Vo)),5.);
  col+=sunCol*tint*spec*(pow(nh,160.)*3.+pow(nh,20.)*.07)*(1.-cv)*lm*(.55+fr);
  col+=alb*vec3(.006,.009,.016);
  float night=1.-smoothstep(-.2,.06,ndlg);
  col+=eN*night*(1.-cv*.85)+eA*(1.-cv*.7);
  vec3 cc=cloudCol()*sunCol*tint*clamp(ndlg*.85+.15,0.,1.)*smoothstep(-.14,.1,ndlg);
  if(uType>.5&&uType<1.5)cc=cc*.5+vec3(.5,.12,.02)*.05;
  col=mix(col,cc,cv);
  float rim=pow(1.-z,2.2);float lg=smoothstep(-.3,.45,dot(nw,L));
  col=mix(col,col*.85+A*.04*lg,(1.-z)*.35);
  col+=A*ak*(rim*1.5+.04)*lg*1.15;
  if(uRings>.5&&abs(dot(L,N))>.001){float t=-dot(nw,N)/dot(L,N);if(t>0.){col*=1.-.65*ringBand(length(nw+L*t));}}
  float cov=smoothstep(1.+aa,1.-aa,rd);C=col*cov;Al=cov;
  if(ringA>0.&&ringZ>z){C=ringC*ringA+C*(1.-ringA);Al=ringA+Al*(1.-ringA);}
 }
 float d=max(0.,rd-1.);vec2 dir=p/max(rd,1e-4);
 float lit=smoothstep(-.55,.65,dot(dir,normalize(L.xy+1e-4))*length(L.xy)+.1)+max(0.,-L.z)*.8;
 float glw=(exp(-d*15.)*.85+exp(-d*4.)*.17)*smoothstep(1.-aa*3.,1.,rd)*smoothstep(uEdge*.94,uEdge*.6,rd);
 vec3 halo=A*ak*glw*lit*uHalo*1.4;
 C+=halo*(1.-Al);
 if(ringA>0.&&rd>=1.){C=ringC*ringA+C*(1.-ringA);Al=ringA+Al*(1.-ringA);}
 if(uShield>0.){float sr=1.085;float sd=rd-sr;
  float inside=step(rd,sr);float zf=sqrt(max(.04,1.-pow(min(rd/sr,1.),2.)));
  vec2 hq=p/zf*9.;vec2 rr=vec2(1.,1.732),hh=rr*.5;vec2 ha=mod(hq,rr)-hh,hb=mod(hq-hh,rr)-hh;vec2 gv=dot(ha,ha)<dot(hb,hb)?ha:hb;
  float hexl=smoothstep(.07,.0,.5-hexd(gv));
  float wave=.5+.5*sin(uTime*1.3-rd*9.+p.y*4.);
  float fres=pow(min(rd/sr,1.),8.)*inside;
  float rim=exp(-abs(sd)*70.)+exp(-max(sd,0.)*18.)*.25*(1.-inside);
  vec3 sc=vec3(.3,.85,1.)*(fres*.16+rim*.28+hexl*inside*(.015+.12*fres)*(.3+.7*wave))*uShield;
  C+=sc;Al=clamp(Al+inside*fres*.12*uShield,0.,1.);}
 if(uFlare>0.){vec2 fp=p-uFlarePos;float fd=length(fp);float ang=atan(fp.y,fp.x);
  float core=exp(-fd*fd*110.)*2.6+exp(-fd*8.)*.35;
  float streak=exp(-abs(fp.y)*75.)*exp(-abs(fp.x)*2.)*.6;
  float rays=pow(max(0.,cos(ang*7.+uTime*.05)),30.)*exp(-fd*4.)*.28+pow(max(0.,cos(ang*11.-1.)),60.)*exp(-fd*3.)*.2;
  float win=smoothstep(uEdge*.99,uEdge*.72,max(abs(p.x),abs(p.y)));
  vec3 fl=vec3(1.,.78,.5)*(core+streak+rays)*uFlare*win;
  C+=fl;Al=clamp(Al+min(1.,(core+streak)*.35)*(1.-Al),0.,1.);}
 C=pow(aces(C*uExposure),vec3(1./2.2));
 C+=(hash12(gl_FragCoord.xy+fract(uTime))-.5)/255.*step(.02,Al);
 C*=step(.002,Al+dot(C,vec3(1.)));
 gl_FragColor=vec4(max(C,0.),Al);
}`;

  const SPACE_FS = `precision highp float;
uniform vec2 uRes,uMouse;uniform float uTime,uWarp,uFade,uHasTex,uTexAspect,uMeteorT,uTexGain;uniform sampler2D uTex;uniform vec4 uMeteor;
${NOISE}
vec3 starLayer(vec2 uv,float sc,float sd,float gain){
 vec2 g=uv*sc;vec2 id=floor(g);vec2 f=fract(g)-.5;
 float h=hash12(id+sd);if(h<.94)return vec3(0.);
 vec2 off=vec2(hash12(id+sd+3.1),hash12(id+sd+9.7))-.5;vec2 d=(f-off*.7)*uRes.y/sc;
 float br=pow((h-.94)/.06,4.);
 float tw=.5+.5*sin(uTime*(.7+hash12(id+4.2)*3.5)+h*70.);tw=mix(1.,tw,.75);
 float core=exp(-dot(d,d)*.8);
 float spk=br>.55?(exp(-abs(d.x)*.9)*exp(-abs(d.y)*.07)+exp(-abs(d.y)*.9)*exp(-abs(d.x)*.07))*.35*(br-.55):0.;
 vec3 tint=mix(vec3(.62,.76,1.),vec3(1.,.8,.58),hash12(id+7.7));
 return tint*(core*(.18+br*2.2)+spk)*tw*gain;}
void main(){
 vec2 fc=gl_FragCoord.xy;vec2 uv=(fc-.5*uRes)/uRes.y;vec2 par=uMouse*vec2(1.,-1.);
 vec3 col=vec3(0.);
 if(uHasTex>.5){vec2 t=fc/uRes;t.y=1.-t.y;float sa=uRes.x/uRes.y;
  vec2 sc=sa>uTexAspect?vec2(1.,uTexAspect/sa):vec2(sa/uTexAspect,1.);
  vec2 tc=(t-.5)*sc/(1.07+uWarp*.5)+.5-par*vec2(.012,-.009);
  vec2 fl=vec2(noise(vec3(tc*4.,uTime*.04)),noise(vec3(tc*4.+7.,uTime*.04)))-.5;
  vec3 tx=texture2D(uTex,tc+fl*.0035).rgb;tx=pow(tx,vec3(2.2));
  float l=dot(tx,vec3(.3,.5,.2));
  float breathe=1.+.18*(fbm4(vec3(tc*3.,uTime*.03))-.5)*smoothstep(.02,.2,l);
  col=tx*breathe*uTexGain;}
 vec2 np=uv*1.25+par*.035+vec2(uTime*.0025,0.);
 float w=fbm4(vec3(np*1.6,uTime*.015));float n=fbm5(vec3(np+w*.9,uTime*.008));
 vec3 neb=mix(vec3(.0,.05,.09),vec3(.13,.03,.19),smoothstep(.35,.75,fbm4(vec3(np*.7+5.,1.))));
 neb*=smoothstep(.42,.85,n)*(uHasTex>.5?.22:.9);
 float dust=smoothstep(.45,.7,fbm4(vec3(np*2.3+11.,2.)));
 col+=neb;col*=1.-dust*.25;
 col+=starLayer(uv+par*.004,110.,1.,.4);
 col+=starLayer(uv+par*.009,55.,7.,.6);
 col+=starLayer(uv+par*.018,24.,13.,.9);
 if(uMeteorT>=0.&&uMeteorT<=1.){vec2 a=uMeteor.xy,dv=uMeteor.zw;vec2 head=a+dv*uMeteorT;vec2 tail=head-normalize(dv)*.28*(1.-uMeteorT*.4);
  vec2 pa=uv-tail,ba=head-tail;float hh=clamp(dot(pa,ba)/dot(ba,ba),0.,1.);float dd=length(pa-ba*hh)*uRes.y;
  float fade=sin(uMeteorT*3.1416);col+=vec3(.75,.88,1.)*exp(-dd*dd*.18)*hh*hh*fade*1.6+vec3(1.)*exp(-length(uv-head)*uRes.y*.25)*fade*.6;}
 if(uWarp>0.){float a=atan(uv.y,uv.x);float r=length(uv);
  for(int k=0;k<2;k++){float cells=150.+float(k)*90.;float s=(a+3.14159)/6.28318*cells;float id=floor(s);float fa=fract(s)-.5;
   float h=hash12(vec2(id,float(k)*17.));float pos=fract(h*7.+uTime*(.35+h*.9));float rp=pos*pos*1.4;float len=.04+uWarp*.6*pos;
   float seg=smoothstep(rp-len,rp,r)*smoothstep(rp+.008,rp,r);float wd=exp(-pow(fa*r*6.28318/cells*uRes.y,2.)*.6);
   col+=mix(vec3(.55,.75,1.),vec3(1.,.9,.8),h)*seg*wd*uWarp*step(.35,h)*2.;}
  col+=vec3(.35,.55,1.)*exp(-r*5.)*uWarp*uWarp*.9;}
 col*=1.-.32*dot(uv*.85,uv*.85);
 col=pow(aces(col*1.15),vec3(1./2.2))*uFade;
 col+=(hash12(fc+fract(uTime*7.))-.5)/255.;
 gl_FragColor=vec4(col,1.);}`;

  // ------------------------------------------------------------------ GL helpers
  function makeGL(canvas, extra) {
    const o = Object.assign({ antialias: false, alpha: true, premultipliedAlpha: true, depth: false, stencil: false, powerPreference: 'high-performance' }, extra);
    return canvas.getContext('webgl', o) || canvas.getContext('experimental-webgl', o);
  }
  function program(gl, fs) {
    const vs = 'attribute vec2 a;void main(){gl_Position=vec4(a,0.,1.);}';
    const sh = (t, src) => { const s = gl.createShader(t); gl.shaderSource(s, src); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); return s; };
    const p = gl.createProgram();
    gl.attachShader(p, sh(gl.VERTEX_SHADER, vs)); gl.attachShader(p, sh(gl.FRAGMENT_SHADER, fs));
    gl.bindAttribLocation(p, 0, 'a'); gl.linkProgram(p);
    if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
    gl.useProgram(p);
    const b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    const U = {}; const n = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS);
    for (let i = 0; i < n; i++) { const u = gl.getActiveUniform(p, i); U[u.name] = gl.getUniformLocation(p, u.name); }
    return U;
  }

  // ------------------------------------------------------------------ Planet renderer
  const TYPE_INDEX = { 'Terrestre': 0, 'Volcánico': 1, 'Helado': 2, 'Desértico': 3, 'Gaseoso': 4, 'Exótico': 5 };
  class PlanetGL {
    constructor(canvas) {
      this.canvas = canvas;
      this.gl = makeGL(canvas);
      if (!this.gl) throw new Error('webgl');
      this.U = program(this.gl, PLANET_FS);
    }
    draw(o) {
      const { gl, U } = this, w = this.canvas.width, h = this.canvas.height;
      gl.viewport(0, 0, w, h); gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT);
      gl.uniform2f(U.uCenter, o.cx * w, o.cy * h);
      gl.uniform1f(U.uR, o.r * Math.min(w, h));
      gl.uniform1f(U.uTime, o.time); gl.uniform1f(U.uRot, o.rot); gl.uniform1f(U.uTilt, o.tilt ?? .32);
      gl.uniform1f(U.uType, o.type); gl.uniform1f(U.uSeed, o.seed); gl.uniform1f(U.uRings, o.rings ? 1 : 0);
      gl.uniform1f(U.uFlare, o.flare || 0); gl.uniform2f(U.uFlarePos, ...(o.flarePos || [.65, .72]));
      gl.uniform1f(U.uHalo, o.halo ?? 1); gl.uniform1f(U.uCloudRot, o.cloudRot || 0); gl.uniform1f(U.uExposure, o.exposure || 1);
      gl.uniform1f(U.uEdge, .5 * Math.min(w, h) / (o.r * Math.min(w, h)));
      const dv = o.dev || {}; gl.uniform4f(U.uDev, dv.metal || 0, dv.cristal || 0, dv.hidro || 0, dv.lab || 0); gl.uniform1f(U.uShield, dv.shield ? 1 : 0);
      const s = o.sun || [.72, .5, .45]; gl.uniform3f(U.uSun, s[0], s[1], s[2]);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
    }
  }

  // Sprite factory (one shared offscreen context) for orbit lists and the solar system.
  let spriteGL = null;
  const spriteCache = new Map();
  function planetSprite(type, seed, size, opts = {}) {
    const key = [type, seed, size, opts.rings ? 1 : 0, opts.rot || 0].join('|');
    if (spriteCache.has(key)) return spriteCache.get(key);
    try {
      if (!spriteGL) { const c = document.createElement('canvas'); spriteGL = new PlanetGL(c); }
    } catch { return null; }
    const c = spriteGL.canvas; c.width = c.height = size;
    const ti = TYPE_INDEX[type] ?? 0, rings = opts.rings && ti === 4;
    spriteGL.draw({ cx: .5, cy: .5, r: rings ? .2 : .4, time: 10, rot: opts.rot || seed, tilt: rings ? .42 : .3, type: ti, seed: seed % 97, rings,
      sun: opts.sun || [.35, .25, .9], halo: opts.halo ?? .8, exposure: .72 });
    const out = document.createElement('canvas'); out.width = out.height = size;
    out.getContext('2d').drawImage(c, 0, 0);
    spriteCache.set(key, out);
    if (spriteCache.size > 160) spriteCache.delete(spriteCache.keys().next().value);
    return out;
  }

  // ------------------------------------------------------------------ Space background
  const Space = {
    canvas: null, gl: null, U: null, tex: null, texAspect: 16 / 9, hasTex: 0, t0: performance.now(), warp: 0, fade: 1,
    meteor: null, nextMeteor: 4000, raf: 0, last: 0, scale: .72, gain: 1,
    init() {
      const c = document.createElement('canvas');
      c.className = 'fx-space'; c.setAttribute('aria-hidden', 'true');
      let gl; try { gl = makeGL(c, { alpha: false, premultipliedAlpha: false }); } catch { gl = null; }
      if (!gl) return false;
      try { this.U = program(gl, SPACE_FS); } catch (e) { console.warn('[nova-fx] space shader', e); return false; }
      this.canvas = c; this.gl = gl;
      root.insertBefore(c, document.body); // fuera de <body>: capa raíz estable bajo todo el contenido
      const bgUrl = (getComputedStyle(document.body).backgroundImage.match(/url\(["']?([^"')]+)["']?\)/g) || []).pop();
      if (!bgUrl && !document.body.classList.contains('reference-active') && !Array.isArray(window.NOVA_ART)) this.gain = .5;
      const src = bgUrl ? bgUrl.replace(/^url\(["']?|["']?\)$/g, '') : new URL('assets/hd/bg-horizon.webp', document.baseURI).href;
      gl.uniform1i(this.U.uTex, 0);
      if (src) {
        const im = new Image();
        im.onload = () => {
          const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
          gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
          // Con file:// el navegador prohíbe usar la imagen como textura: se queda el fondo procedural.
          try { gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, im); } catch { gl.deleteTexture(t); return; }
          gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
          gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
          this.tex = t; this.hasTex = 1; this.texAspect = im.naturalWidth / im.naturalHeight; this.frame(performance.now(), true);
        };
        im.src = src;
      }
      root.classList.add('fx-space-on');
      addEventListener('resize', () => this.resize());
      this.resize();
      document.addEventListener('visibilitychange', () => { if (!document.hidden) this.kick(); });
      MQ.addEventListener?.('change', () => this.kick());
      this.kick();
      return true;
    },
    resize() {
      if (!this.canvas) return;
      const s = Math.min(1, DPR()) * this.scale;
      this.canvas.width = Math.max(2, Math.round(innerWidth * s)); this.canvas.height = Math.max(2, Math.round(innerHeight * s));
      this.frame(performance.now(), true);
    },
    kick() { cancelAnimationFrame(this.raf); this.raf = requestAnimationFrame(t => this.frame(t)); },
    frame(now, once) {
      const { gl, U } = this; if (!gl) return;
      const animate = !reduced() && !document.hidden;
      if (!once && animate) this.raf = requestAnimationFrame(t => this.frame(t));
      if (!once && animate && now - this.last < 1000 / 40) return; // ~40 fps: el espacio se mueve despacio
      const dt = Math.min(100, now - (this.last || now)); this.last = now;
      pointer.x += (pointer.tx - pointer.x) * .04; pointer.y += (pointer.ty - pointer.y) * .04;
      const t = (now - this.t0) / 1000;
      // meteors
      let mt = -1;
      if (animate) {
        if (!this.meteor && now > this.t0 + this.nextMeteor) {
          const asp = innerWidth / innerHeight, x = (Math.random() - .2) * asp, y = .45 + Math.random() * .1;
          const ang = -Math.PI * (.15 + Math.random() * .2) - (x > 0 ? 0 : 0);
          this.meteor = { x, y, dx: Math.cos(ang) * -.9 * Math.sign(x || 1), dy: Math.sin(ang) * .9, start: now, dur: 900 + Math.random() * 600 };
        }
        if (this.meteor) {
          mt = (now - this.meteor.start) / this.meteor.dur;
          if (mt > 1) { this.meteor = null; this.nextMeteor = now - this.t0 + 7000 + Math.random() * 11000; mt = -1; }
        }
      }
      gl.viewport(0, 0, this.canvas.width, this.canvas.height);
      gl.uniform2f(U.uRes, this.canvas.width, this.canvas.height);
      gl.uniform2f(U.uMouse, reduced() ? 0 : pointer.x, reduced() ? 0 : pointer.y);
      gl.uniform1f(U.uTime, reduced() ? 12 : t); gl.uniform1f(U.uWarp, this.warp); gl.uniform1f(U.uFade, this.fade);
      gl.uniform1f(U.uHasTex, this.hasTex); gl.uniform1f(U.uTexAspect, this.texAspect); gl.uniform1f(U.uTexGain, this.gain);
      gl.uniform1f(U.uMeteorT, mt);
      if (this.meteor) gl.uniform4f(U.uMeteor, this.meteor.x, this.meteor.y, this.meteor.dx, this.meteor.dy);
      if (this.tex) { gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.tex); }
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      void dt;
    }
  };

  // ------------------------------------------------------------------ Live main planet
  const Live = {
    gl: null, canvas: null, host: null, mode: '', rot: 1.2, spin: .04, vel: 0, cloudRot: 0, raf: 0, last: 0, quality: 1,
    frames: 0, acc: 0, key: '', drag: null, sunJitter: [0, 0],
    ensure() {
      if (this.gl) return true;
      const c = document.createElement('canvas'); c.className = 'fx-planet'; c.setAttribute('aria-hidden', 'true');
      try { this.gl = new PlanetGL(c); } catch (e) { console.warn('[nova-fx] planet', e); return false; }
      this.canvas = c;
      this.orb = document.createElement('canvas'); this.orb.className = 'fx-orbital'; this.orb.setAttribute('aria-hidden', 'true');
      this.octx = this.orb.getContext('2d');
      c.addEventListener('pointerdown', e => { if (this.mode !== 'panel') return; this.drag = { x: e.clientX, rot: this.rot }; c.setPointerCapture(e.pointerId); this.vel = 0; });
      c.addEventListener('pointermove', e => { if (!this.drag) return; const k = 3 / c.clientWidth; const nr = this.drag.rot - (e.clientX - this.drag.x) * k; this.vel = (nr - this.rot) * 30; this.rot = nr; this.kick(); });
      const end = () => { this.drag = null; };
      c.addEventListener('pointerup', end); c.addEventListener('pointercancel', end);
      new ResizeObserver(() => this.size()).observe(c);
      return true;
    },
    params() {
      const d = this.host && this.host.dataset;
      if (d && d.fxType) {
        if (d.fxDev !== this._devSrc) { this._devSrc = d.fxDev; try { this._dev = JSON.parse(d.fxDev || '{}'); } catch { this._dev = {}; } }
        return { type: TYPE_INDEX[d.fxType] ?? 0, seed: (strHash(d.fxSeed || d.fxType) % 997) / 10, key: d.fxSeed || d.fxType, dev: this._dev };
      }
      const s = G('s'), typeAt = G('typeAt'), hash = G('hash');
      if (!s || !typeAt) return null;
      const [a, b, i] = s.active.split(':').map(Number);
      const w = (s.worlds && s.worlds[s.active]) || {}, B = w.b || [], U = w.units || {}, D = w.defense || {};
      const dev = { metal: B[0] || 0, cristal: B[1] || 0, hidro: B[2] || 0, solar: B[3] || 0, lab: B[4] || 0, yard: B[5] || 0,
        turrets: D[0] || 0, shield: D[1] || 0, ships: (w.ships || 0) + Object.values(U).reduce((x, y) => x + (+y || 0), 0) };
      return { type: TYPE_INDEX[typeAt(a, b, i)] ?? 0, seed: (hash(a, b, i) % 997) / 10, key: s.active, dev };
    },
    attach(host, mode) {
      if (!this.ensure()) return;
      const c = this.canvas;
      if (this.host !== host || c.parentNode !== host) { host.appendChild(c); this.host = host; }
      if (this.orb.parentNode !== host || this.orb.previousSibling !== c) c.after(this.orb);
      this.mode = mode; c.dataset.mode = mode; this.orb.dataset.mode = mode;
      const p = this.params(); if (p && p.key !== this.key) { this.key = p.key; this.rot = 1.2 + p.seed; }
      this.place(); this.kick();
    },
    detach() { if (this.canvas && this.canvas.parentNode) this.canvas.remove(); if (this.orb && this.orb.parentNode) this.orb.remove(); this.host = null; cancelAnimationFrame(this.raf); },
    place() {
      const c = this.canvas, host = this.host; if (!c || !host) return;
      if (this.mode === 'panel') {
        // El lienzo ocupa todo el visor (que recorta) y el planeta se centra sobre la ilustración.
        const img = host.querySelector('img'); if (!img) return;
        c.style.left = c.style.top = '0px'; c.style.width = '100%'; c.style.height = '100%';
        const W = host.clientWidth || 1, H = host.clientHeight || 1;
        this.cx = (img.offsetLeft + img.offsetWidth / 2) / W;
        this.cy = 1 - (img.offsetTop + img.offsetHeight / 2) / H;
        this.r = (img.offsetWidth / 2) * 1.0 / Math.min(W, H); // la máscara del arte (circle = farthest-corner) deja ver el planeta pintado casi hasta el borde
      } else {
        c.style.cssText = '';
        this.r = .5 / 1.42; this.cx = .5; this.cy = .5;
      }
      this.orb.style.cssText = c.style.cssText;
      this.size();
    },
    size() {
      const c = this.canvas; if (!c || !c.isConnected) return;
      const s = DPR() * this.quality;
      const w = Math.max(2, Math.round(c.clientWidth * s)), h = Math.max(2, Math.round(c.clientHeight * s));
      const ow = Math.round(c.clientWidth * DPR()), oh = Math.round(c.clientHeight * DPR());
      if (this.orb && (this.orb.width !== ow || this.orb.height !== oh)) { this.orb.width = ow; this.orb.height = oh; }
      if (c.width !== w || c.height !== h) { c.width = w; c.height = h; this.draw(performance.now()); }
    },
    kick() { cancelAnimationFrame(this.raf); this.raf = requestAnimationFrame(t => this.frame(t)); },
    frame(now) {
      if (!this.canvas || !this.canvas.isConnected) return;
      const animate = !reduced() && !document.hidden;
      const dt = Math.min(.1, (now - (this.last || now)) / 1000); this.last = now;
      if (animate) {
        if (!this.drag) { this.vel *= Math.pow(.05, dt); this.rot += (this.spin + this.vel) * dt; }
        this.cloudRot += .012 * dt;
        this.raf = requestAnimationFrame(t => this.frame(t));
        // adaptive resolution
        this.acc += dt; this.frames++;
        if (this.frames >= 40) {
          const avg = this.acc / this.frames; this.acc = 0; this.frames = 0;
          if (avg > 1 / 38 && this.quality > .5) { this.quality = Math.max(.5, this.quality * .85); this.size(); }
          else if (avg < 1 / 58 && this.quality < 1) { this.quality = Math.min(1, this.quality * 1.08); this.size(); }
        }
      }
      this.draw(now);
    },
    draw(now) {
      const p = this.params(); if (!p || !this.gl || !this.canvas.width) return;
      const t = reduced() ? 20 : now / 1000;
      const cockpit = this.mode === 'cockpit';
      const jx = reduced() ? 0 : pointer.x * .08, jy = reduced() ? 0 : pointer.y * .06;
      this.gl.draw({ cx: this.cx, cy: this.cy, r: this.r, time: t, rot: this.rot, tilt: .38, type: p.type, seed: p.seed,
        rings: p.type === 4, flare: cockpit ? 1 : .8, flarePos: [.66 + jx * .2, .72 - jy * .2], halo: 1, cloudRot: this.cloudRot,
        sun: [.78 + jx, .56 - jy, .3], exposure: 1.05, dev: p.dev });
      if (this.orb && this.orb.width) orbital(this.octx, this.orb.width, this.orb.height, this.cx, this.cy, this.r, t, { ...(p.dev || {}), race: (this.host && this.host.dataset.fxRace) || 'aster' }, p.type === 4);
    }
  };

  // Capa orbital 2D: estación del astillero, espejos solares, anillo defensivo y satélites científicos.
  // Todo escala con los niveles reales; lo que queda detrás del planeta se oculta.
  function orbital(ctx, W, H, cxN, cyN, rN, t, dev, gas) {
    ctx.clearRect(0, 0, W, H);
    const m = Math.min(W, H), R = rN * m, CX = cxN * W, CY = (1 - cyN) * H, TILT = -.32, FL = .26;
    const ext = Math.abs(Math.sin(TILT)) + FL * Math.cos(TILT); // extensión vertical relativa de la órbita inclinada
    const lim = Math.min(Math.min(CX, W - CX) / R, Math.min(CY, H - CY) / (R * ext)); // espacio disponible
    if (gas) return;
    const objs = [];
    const orbitPos = (k, a) => { const ex = Math.cos(a) * k * R, ey = Math.sin(a) * k * R * FL; return { x: CX + ex * Math.cos(TILT) - ey * Math.sin(TILT), y: CY + ex * Math.sin(TILT) + ey * Math.cos(TILT), back: Math.sin(a) < 0 }; };
    const kMax = Math.max(1.2, Math.min(1.75, lim * .94)), kS = Math.min(kMax, 1.42), kT = 1.17;
    const clipFront = () => { ctx.save(); ctx.beginPath(); ctx.rect(0, 0, W, H); ctx.arc(CX, CY, R * 1.01, 0, Math.PI * 2, true); ctx.clip('evenodd'); };
    const ring = (k, col, a) => { ctx.save(); ctx.translate(CX, CY); ctx.rotate(TILT); ctx.strokeStyle = col; ctx.globalAlpha = a; ctx.lineWidth = Math.max(1, m / 900);
      ctx.beginPath(); ctx.ellipse(0, 0, k * R, k * R * FL, 0, 0, Math.PI * 2); ctx.stroke(); ctx.restore(); };
    clipFront();
    const turrets = Math.min(36, (dev.turrets || 0) * 3), solar = Math.min(16, (dev.solar || 0) * 2), lab = Math.min(4, dev.lab || 0), yard = dev.yard || 0;
    if (turrets) ring(kT, '#ff7a6a', .22);
    if (solar) ring(kS, '#ffd27a', .16);
    if (yard) ring(kMax, '#7fd8ff', .2);
    // anillo defensivo
    for (let i = 0; i < turrets; i++) { const o = orbitPos(kT, i / turrets * Math.PI * 2 + t * .05); objs.push({ ...o, kind: 'turret', i }); }
    for (let i = 0; i < solar; i++) { const o = orbitPos(kS, i / solar * Math.PI * 2 - t * .035 + .3); objs.push({ ...o, kind: 'mirror', i }); }
    for (let i = 0; i < lab; i++) { const o = orbitPos(Math.min(kMax, 1.3 + i * .08), i * 2.1 + t * (.09 + i * .02)); objs.push({ ...o, kind: 'sat', i }); }
    if (yard) { const o = orbitPos(kMax, 2.2 + t * .022); objs.push({ ...o, kind: 'station' }); }
    objs.sort((a, b) => a.y - b.y);
    for (const o of objs) {
      if (o.back && Math.hypot(o.x - CX, o.y - CY) < R * 1.02) continue;
      const dim = o.back ? .55 : 1;
      if (o.kind === 'turret') {
        const pulse = .5 + .5 * Math.sin(t * 3 + o.i * 1.7);
        ctx.fillStyle = `rgba(255,${120 + pulse * 60 | 0},100,${(.55 + .45 * pulse) * dim})`; const sz = Math.max(1.5, R / 60);
        ctx.fillRect(o.x - sz / 2, o.y - sz / 2, sz, sz);
      } else if (o.kind === 'mirror') {
        const sz = Math.max(2.5, R / 28), glint = Math.pow(Math.max(0, Math.sin(t * .7 + o.i * 2.3)), 30);
        ctx.save(); ctx.translate(o.x, o.y); ctx.rotate(.6 + o.i);
        ctx.fillStyle = `rgba(90,140,210,${.9 * dim})`; ctx.fillRect(-sz, -sz * .35, sz * 2, sz * .7);
        ctx.fillStyle = `rgba(255,236,190,${(.35 + glint) * dim})`; ctx.fillRect(-sz, -sz * .35, sz * 2, sz * .25); ctx.restore();
        if (glint > .2) { const gr = ctx.createRadialGradient(o.x, o.y, 0, o.x, o.y, sz * 5); gr.addColorStop(0, `rgba(255,240,200,${glint * .8})`); gr.addColorStop(1, 'rgba(255,240,200,0)'); ctx.fillStyle = gr; ctx.fillRect(o.x - sz * 5, o.y - sz * 5, sz * 10, sz * 10); }
      } else if (o.kind === 'sat') {
        const sz = Math.max(1.8, R / 55); ctx.fillStyle = `rgba(210,225,240,${dim})`; ctx.fillRect(o.x - sz, o.y - sz * .5, sz * 2, sz);
        ctx.fillStyle = `rgba(120,200,255,${(.4 + .6 * (Math.sin(t * 4 + o.i) > .6)) * dim})`; ctx.fillRect(o.x - sz * 2.6, o.y - sz * .3, sz * 1.4, sz * .6); ctx.fillRect(o.x + sz * 1.2, o.y - sz * .3, sz * 1.4, sz * .6);
      } else if (o.kind === 'station') drawStation(ctx, o.x, o.y, Math.max(7, R / 9) * (1 + Math.min(yard, 10) * .05), t, yard, dev.ships || 0, dim, dev.race);
    }
    ctx.restore();
  }
  // Estaciones orbitales de otras razas: cristal flotante (Veyrathi), vaina orgánica (Khar'Zul), anillo hexagonal (Nexari)
  function drawRaceStation(ctx, x, y, s, t, level, ships, dim, race) {
    const L = RACE_LOOK[race] || RACE_LOOK.aster; ctx.save(); ctx.translate(x, y); ctx.globalAlpha = dim;
    const g = ctx.createLinearGradient(-s, -s, s, s); g.addColorStop(0, L.hull[0]); g.addColorStop(1, L.hull[1]);
    if (race === 'veyrathi') {
      for (let k = 0; k < 3 + Math.min(level, 4); k++) { const a = k / (3 + Math.min(level, 4)) * Math.PI * 2 + t * .3, r = s * .9; ctx.save(); ctx.translate(Math.cos(a) * r, Math.sin(a) * r * .45); ctx.rotate(a); ctx.fillStyle = g; ctx.beginPath(); ctx.moveTo(0, -s * .35); ctx.lineTo(s * .12, 0); ctx.lineTo(0, s * .35); ctx.lineTo(-s * .12, 0); ctx.fill(); ctx.restore(); }
      ctx.fillStyle = g; ctx.beginPath(); ctx.moveTo(0, -s * .6); ctx.lineTo(s * .25, 0); ctx.lineTo(0, s * .6); ctx.lineTo(-s * .25, 0); ctx.fill();
    } else if (race === 'kharzul') {
      ctx.fillStyle = g; ctx.beginPath(); ctx.ellipse(0, 0, s * .9, s * .5, .3, 0, Math.PI * 2); ctx.fill();
      for (let k = 0; k < 2 + Math.min(level, 5); k++) { const a = k * 1.3 + Math.sin(t + k) * .1; ctx.beginPath(); ctx.ellipse(Math.cos(a) * s * .9, Math.sin(a) * s * .5, s * .28, s * .18, a, 0, Math.PI * 2); ctx.fill(); }
      ctx.fillStyle = L.glow; for (let k = 0; k < 6; k++) { ctx.globalAlpha = dim * (.4 + .6 * (Math.sin(t * 2 + k) * .5 + .5)); ctx.beginPath(); ctx.arc(Math.cos(k) * s * .5, Math.sin(k * 1.7) * s * .25, s * .06, 0, 7); ctx.fill(); }
    } else {
      ctx.strokeStyle = g; ctx.lineWidth = s * .14; ctx.beginPath(); for (let i = 0; i <= 6; i++) { const a = i / 6 * Math.PI * 2 + t * .1; ctx.lineTo(Math.cos(a) * s, Math.sin(a) * s * .42); } ctx.stroke();
      ctx.strokeStyle = L.glow; ctx.lineWidth = s * .04; ctx.stroke();
      ctx.fillStyle = g; ctx.fillRect(-s * .2, -s * .3, s * .4, s * .6);
    }
    ctx.globalCompositeOperation = 'lighter'; const gl = ctx.createRadialGradient(0, 0, 0, 0, 0, s * 1.6); gl.addColorStop(0, L.glow + '55'); gl.addColorStop(1, L.glow + '00'); ctx.fillStyle = gl; ctx.fillRect(-s * 1.6, -s * 1.6, s * 3.2, s * 3.2);
    if (ships) { const ph = (t * .25) % 1, d = ph * s * 9; ctx.strokeStyle = L.engine; ctx.globalAlpha = (1 - ph) * .8; ctx.lineWidth = s * .06; ctx.beginPath(); ctx.moveTo(s * 1.1 + d * .9, -d * .35); ctx.lineTo(s * 1.1 + Math.max(0, d - s * 2) * .9, -Math.max(0, d - s * 2) * .35); ctx.stroke(); }
    ctx.restore();
  }
  function drawStation(ctx, x, y, s, t, level, ships, dim, race) {
    if (race && race !== 'aster') return drawRaceStation(ctx, x, y, s, t, level, ships, dim, race);
    ctx.save(); ctx.translate(x, y); ctx.globalAlpha = dim;
    // anillo habitado
    ctx.strokeStyle = '#9fb6c9'; ctx.lineWidth = s * .16; ctx.beginPath(); ctx.ellipse(0, 0, s, s * .42, 0, 0, Math.PI * 2); ctx.stroke();
    ctx.strokeStyle = '#ffffffaa'; ctx.lineWidth = s * .05; ctx.beginPath(); ctx.ellipse(0, -s * .03, s, s * .42, 0, Math.PI * 1.05, Math.PI * 1.95); ctx.stroke();
    // radios y núcleo
    ctx.strokeStyle = '#6f8597'; ctx.lineWidth = s * .07;
    for (let k = 0; k < 4; k++) { const a = k * Math.PI / 2 + t * .2; ctx.beginPath(); ctx.moveTo(0, 0); ctx.lineTo(Math.cos(a) * s, Math.sin(a) * s * .42); ctx.stroke(); }
    const core = ctx.createLinearGradient(-s * .3, -s * .3, s * .3, s * .3); core.addColorStop(0, '#e8eef5'); core.addColorStop(1, '#3d4c5a');
    ctx.fillStyle = core; ctx.fillRect(-s * .18, -s * .55, s * .36, s * 1.1);
    // gradas de construcción: una por nivel (máx. 6)
    for (let k = 0; k < Math.min(6, level); k++) { ctx.fillStyle = '#56697a'; ctx.fillRect(s * .22 + k * s * .2, -s * .08, s * .14, s * .16); }
    // luces de navegación
    const blink = (Math.sin(t * 5) > .7);
    ctx.fillStyle = blink ? '#ff4d4d' : '#5a1f1f'; ctx.beginPath(); ctx.arc(-s, 0, s * .07, 0, 7); ctx.fill();
    ctx.fillStyle = !blink ? '#4dff9a' : '#1f5a35'; ctx.beginPath(); ctx.arc(s, 0, s * .07, 0, 7); ctx.fill();
    ctx.globalCompositeOperation = 'lighter';
    const gl = ctx.createRadialGradient(0, 0, 0, 0, 0, s * 1.6); gl.addColorStop(0, 'rgba(130,210,255,.35)'); gl.addColorStop(1, 'rgba(130,210,255,0)');
    ctx.fillStyle = gl; ctx.fillRect(-s * 1.6, -s * 1.6, s * 3.2, s * 3.2);
    // naves acopladas y lanzamientos periódicos
    const n = Math.min(8, ships);
    for (let k = 0; k < n; k++) { const a = k / Math.max(1, n) * Math.PI * 2 + t * .2; ctx.fillStyle = '#cfe7ff'; ctx.beginPath(); const px = Math.cos(a) * s * 1.35, py = Math.sin(a) * s * .6; ctx.moveTo(px + s * .12, py); ctx.lineTo(px - s * .08, py - s * .06); ctx.lineTo(px - s * .08, py + s * .06); ctx.fill(); }
    if (ships) { const ph = (t * .25) % 1; const d = ph * s * 9; ctx.strokeStyle = `rgba(150,220,255,${(1 - ph) * .8})`; ctx.lineWidth = s * .06;
      ctx.beginPath(); ctx.moveTo(s * 1.1 + d * .9, -d * .35); ctx.lineTo(s * 1.1 + Math.max(0, d - s * 2) * .9, -Math.max(0, d - s * 2) * .35); ctx.stroke(); }
    ctx.restore();
  }

  // ------------------------------------------------------------------ Solar system (replaces the flat 2D renderer)
  // Campo de escombros: fragmentos metálicos en órbita con destellos (densidad según cantidad)
  function drawDebris(ctx, x, y, r, t, amount, seed, scale = 1) {
    const n = Math.min(90, 14 + Math.round(Math.log10(1 + amount) * 14)), rnd = mulberry(seed * 977 + 13);
    ctx.save();
    for (let k = 0; k < n; k++) {
      const a = rnd() * 6.283 + t * (.15 + rnd() * .2), d = r * (1.35 + rnd() * .55), e = .35 + rnd() * .2;
      const px = x + Math.cos(a) * d, py = y + Math.sin(a) * d * e, s = (.5 + rnd() * rnd() * 2.2) * scale;
      if (Math.sin(a) < 0 && Math.hypot(px - x, py - y) < r) continue;
      ctx.fillStyle = `rgba(${170 + rnd() * 60 | 0},${175 + rnd() * 50 | 0},${185 + rnd() * 40 | 0},${.55 + rnd() * .45})`;
      ctx.fillRect(px - s / 2, py - s / 2, s, s * (.6 + rnd()));
      if (rnd() < .12) { const g = .5 + .5 * Math.sin(t * 6 + k); ctx.fillStyle = `rgba(255,200,130,${g})`; ctx.fillRect(px - .5, py - .5, 1.5 * scale, 1.5 * scale); }
    }
    ctx.restore();
  }

  // Demo: sustituye el lienzo 2D plano del sistema solar
  function solarSystem(old) {
    const hash = G('hash'), planetType = G('planetType'), artURL = G('artURL');
    const g = G('g'), sys = G('sys');
    if (!hash || !planetType || g === undefined) return;
    const cv = document.createElement('canvas');
    cv.id = 'solarArt'; cv.className = old.className + ' fx-solar'; cv.setAttribute('aria-label', old.getAttribute('aria-label') || 'Órbitas planetarias');
    old.replaceWith(cv); // el bucle original se detiene: su lienzo ya no está conectado
    const seed = hash(g, sys, 0), count = 3 + seed % 15;
    orrery(cv, {
      fixed: [720, 420], seed: k => (hash(g, sys, 1000 + k) % 10000) / 10000,
      bg: artURL(['bg-blue', 'bg-purple', 'bg-asteroids'][seed % 3]), star: artURL('star-solar'),
      planets: Array.from({ length: count }, (_, i) => ({ type: planetType(i), seed: hash(g, sys, i) % 997, label: String(i + 1), slot: i, slots: count }))
    });
  }
  function strHash(str) { let h = 2166136261; for (const ch of String(str)) { h ^= ch.codePointAt(0); h = Math.imul(h, 16777619); } return h >>> 0; }

  // Planetario animado genérico. cfg: {planets:[{type,seed,label,slot,slots,status}], bg, star, seed(k), fixed:[w,h]|null, cx, onPick}
  function orrery(cv, cfg) {
    const ctx = cv.getContext('2d');
    let W = 720, H = 420, CX = 360, CY = 210, R0 = 58, SPAN = 315, TILT = .42;
    const resize = () => {
      const [w, h] = cfg.fixed || [Math.max(200, cv.clientWidth), Math.max(160, cv.clientHeight)];
      const k = cfg.fixed ? 2 : DPR();
      W = w; H = h; cv.width = Math.round(w * k); cv.height = Math.round(h * k); ctx.setTransform(k, 0, 0, k, 0, 0);
      const narrow = !cfg.fixed && W < 640 && cfg.narrow;
      const L = narrow ? cfg.narrow : cfg;
      CX = W * (L.cx ?? .5); CY = H * (L.cy ?? .5);
      TILT = L.tilt ?? .42; R0 = Math.min(W, H / TILT) * .045 + 26;
      SPAN = Math.min((L.span ?? .44) * W, (H * (L.vspan ?? .47)) / TILT) - R0;
    };
    resize();
    if (!cfg.fixed) new ResizeObserver(resize).observe(cv);
    const rnd = cfg.seed || (k => (strHash('o' + k) % 10000) / 10000);
    const load = u => { if (!u) return null; const im = new Image(); im.src = u; return im; };
    const bg = load(cfg.bg), star = load(cfg.star);
    const planets = cfg.planets.map((q, i) => {
      const gas = q.type === 'Gaseoso';
      return { i, label: q.label, type: q.type, gas, status: q.status, debris: +q.debris || 0, slot: q.slot ?? i, slots: q.slots ?? cfg.planets.length,
        jitter: rnd(i) * 6, size: (gas ? 11 + rnd(i + 50) * 5 : 5 + rnd(i + 70) * 4.5) * (cfg.scale || 1),
        phase: i * 2.4 + rnd(i + 90) * 3, speed: .28 / Math.pow(1 + (q.slot ?? i) * .45, 1.5),
        sprite: planetSprite(q.type, q.seed, gas ? 128 : 64, { rings: gas }), atm: ATM[q.type] || '#6cf', x: 0, y: 0, r: 0 };
    });
    const orbitR = p => R0 + (p.slots > 1 ? p.slot / (p.slots - 1) : 0) * SPAN + p.jitter;
    const beltK = planets.length > 5 ? 3.5 : -1;
    const beltRocks = beltK > 0 ? Array.from({ length: 260 }, (_, k) => ({ a: rnd(k + 300) * Math.PI * 2, d: (rnd(k + 700) - .5) * 14, s: .4 + rnd(k + 900) * 1.1, sp: .02 + rnd(k + 1100) * .02 })) : [];
    const t0 = performance.now();
    let hover = null;
    if (cfg.onPick) {
      const pick = e => { const r = cv.getBoundingClientRect(), x = (e.clientX - r.left) * W / r.width, y = (e.clientY - r.top) * H / r.height;
        return planets.find(p => Math.hypot(p.x - x, p.y - y) < Math.max(10, p.r * 1.6)) || null; };
      cv.addEventListener('pointermove', e => { hover = pick(e); cv.style.cursor = hover ? 'pointer' : ''; });
      cv.addEventListener('pointerleave', () => { hover = null; });
      cv.addEventListener('click', e => { const p = pick(e); if (p) cfg.onPick(p); });
    }
    function cover(im, alpha) {
      if (!im || !im.complete || !im.naturalWidth) return false;
      const sc = Math.max(W / im.naturalWidth, H / im.naturalHeight) * 1.06, a = im.naturalWidth * sc, b = im.naturalHeight * sc;
      ctx.globalAlpha = alpha; ctx.drawImage(im, (W - a) / 2 - pointer.x * 8, (H - b) / 2 - pointer.y * 6, a, b); ctx.globalAlpha = 1; return true;
    }
    function drawStar(t) {
      ctx.save(); ctx.globalCompositeOperation = 'lighter';
      const pulse = 1 + Math.sin(t * 1.3) * .03;
      for (const [r, c] of [[150, 'rgba(255,150,60,.10)'], [80, 'rgba(255,190,110,.22)'], [40, 'rgba(255,225,170,.55)']]) {
        const gr = ctx.createRadialGradient(CX, CY, 0, CX, CY, r * pulse); gr.addColorStop(0, c); gr.addColorStop(1, 'rgba(0,0,0,0)');
        ctx.fillStyle = gr; ctx.fillRect(CX - r * 1.1, CY - r * 1.1, r * 2.2, r * 2.2);
      }
      ctx.translate(CX, CY);
      for (let k = 0; k < 18; k++) {
        const a = k / 18 * Math.PI * 2 + t * .05 * (k % 2 ? 1 : -1), len = 48 + ((k * 37) % 23) + Math.sin(t * .9 + k) * 6;
        ctx.rotate(a); const gr = ctx.createLinearGradient(0, 0, len, 0); gr.addColorStop(0, 'rgba(255,220,160,.35)'); gr.addColorStop(1, 'rgba(255,160,80,0)');
        ctx.fillStyle = gr; ctx.beginPath(); ctx.moveTo(10, -1.6); ctx.lineTo(len, 0); ctx.lineTo(10, 1.6); ctx.fill(); ctx.rotate(-a);
      }
      // anamorphic streak
      const st = ctx.createLinearGradient(-200, 0, 200, 0); st.addColorStop(0, 'rgba(120,170,255,0)'); st.addColorStop(.5, 'rgba(255,230,190,.45)'); st.addColorStop(1, 'rgba(120,170,255,0)');
      ctx.fillStyle = st; ctx.fillRect(-200, -1.2, 400, 2.4);
      ctx.globalCompositeOperation = 'source-over';
      ctx.beginPath(); ctx.arc(0, 0, 21, 0, Math.PI * 2); ctx.save(); ctx.clip();
      if (star && star.complete && star.naturalWidth) { ctx.rotate(t * .03); ctx.drawImage(star, -24, -24, 48, 48); }
      else { const c = ctx.createRadialGradient(0, 0, 0, 0, 0, 21); c.addColorStop(0, '#fff'); c.addColorStop(1, '#ffb347'); ctx.fillStyle = c; ctx.fill(); }
      ctx.restore();
      ctx.globalCompositeOperation = 'lighter';
      const core = ctx.createRadialGradient(0, 0, 0, 0, 0, 26); core.addColorStop(0, 'rgba(255,255,240,.9)'); core.addColorStop(.6, 'rgba(255,210,140,.25)'); core.addColorStop(1, 'rgba(255,160,60,0)');
      ctx.fillStyle = core; ctx.beginPath(); ctx.arc(0, 0, 26, 0, Math.PI * 2); ctx.fill();
      ctx.restore();
    }
    function drawPlanet(p, t) {
      const rx = orbitR(p), ry = rx * TILT;
      const a = p.phase + t * p.speed, x = CX + Math.cos(a) * rx, y = CY + Math.sin(a) * ry;
      const depth = .82 + .18 * (Math.sin(a) * .5 + .5), r = p.size * depth;
      // orbital trail
      ctx.save(); ctx.globalCompositeOperation = 'lighter';
      for (let k = 0; k < 26; k++) {
        const a0 = a - (k + 1) * .035, a1 = a - k * .035;
        ctx.strokeStyle = `rgba(120,200,255,${(.32 * (1 - k / 26)).toFixed(3)})`; ctx.lineWidth = 1.2;
        ctx.beginPath(); ctx.ellipse(CX, CY, rx, ry, 0, a0, a1); ctx.stroke();
      }
      ctx.restore();
      const ang = Math.atan2(CY - y, CX - x);
      if (p.sprite) {
        const k = p.gas ? 2.5 : 1.25; // sprite radius ratio (rings need room)
        ctx.drawImage(p.sprite, x - r * k, y - r * k, r * k * 2, r * k * 2);
      } else { ctx.fillStyle = p.atm; ctx.beginPath(); ctx.arc(x, y, r, 0, Math.PI * 2); ctx.fill(); }
      // terminator: shadow on the side away from the star
      ctx.save(); ctx.beginPath(); ctx.arc(x, y, r * 1.02, 0, Math.PI * 2); ctx.clip();
      const gx = Math.cos(ang) * r, gy = Math.sin(ang) * r;
      const sh = ctx.createLinearGradient(x + gx, y + gy, x - gx, y - gy);
      sh.addColorStop(0, 'rgba(0,0,8,0)'); sh.addColorStop(.45, 'rgba(0,0,8,.15)'); sh.addColorStop(.62, 'rgba(0,2,10,.82)'); sh.addColorStop(1, 'rgba(0,2,10,.96)');
      ctx.fillStyle = sh; ctx.fillRect(x - r * 1.1, y - r * 1.1, r * 2.2, r * 2.2); ctx.restore();
      // lit rim
      ctx.save(); ctx.globalCompositeOperation = 'lighter'; ctx.strokeStyle = p.atm; ctx.globalAlpha = .75; ctx.lineWidth = 1.1;
      ctx.beginPath(); ctx.arc(x, y, r + .6, ang - 1.2, ang + 1.2); ctx.stroke(); ctx.restore();
      // estado de propiedad (online): anillo dorado propio, rojo ocupado
      if (p.status === 'own' || p.status === 'occupied' || hover === p) {
        const col = hover === p ? '#ffffff' : p.status === 'own' ? '#ffd27a' : '#ff6a5a';
        ctx.save(); ctx.strokeStyle = col; ctx.globalAlpha = .9; ctx.lineWidth = 1.2; ctx.setLineDash(p.status === 'occupied' ? [3, 3] : []);
        ctx.beginPath(); ctx.arc(x, y, r * (p.gas ? 2.6 : 1.7) + 3 + Math.sin(t * 2.4) * .8, 0, Math.PI * 2); ctx.stroke(); ctx.restore();
      }
      if (p.debris > 0) drawDebris(ctx, x, y, r, t, p.debris, p.i);
      p.x = x; p.y = y; p.r = r * (p.gas ? 2.2 : 1.2);
      ctx.font = '600 10px system-ui'; ctx.fillStyle = 'rgba(220,236,255,.88)'; ctx.shadowColor = '#000'; ctx.shadowBlur = 4;
      ctx.fillText(p.label, x + r + 4, y - r - 1); ctx.shadowBlur = 0;
      return Math.sin(a);
    }
    function frame(now) {
      if (!cv.isConnected) return;
      const t = reduced() ? 0 : (now - t0) / 1000;
      ctx.fillStyle = '#02050c'; ctx.fillRect(0, 0, W, H);
      cover(bg, .78);
      const vg = ctx.createRadialGradient(CX, CY, 60, CX, CY, 460); vg.addColorStop(0, 'rgba(2,5,12,0)'); vg.addColorStop(1, 'rgba(2,5,12,.75)');
      ctx.fillStyle = vg; ctx.fillRect(0, 0, W, H);
      // orbits
      ctx.lineWidth = .8;
      for (const p of planets) { const rx = orbitR(p); ctx.strokeStyle = p.status === 'own' ? 'rgba(255,210,122,.32)' : 'rgba(110,165,210,.16)'; ctx.beginPath(); ctx.ellipse(CX, CY, rx, rx * TILT, 0, 0, Math.PI * 2); ctx.stroke(); }
      // belt
      if (beltRocks.length) {
        const belt = R0 + (beltK / Math.max(1, planets[0].slots - 1)) * SPAN;
        ctx.fillStyle = 'rgba(190,175,160,.55)';
        for (const b of beltRocks) { const a = b.a + t * b.sp; const x = CX + Math.cos(a) * (belt + b.d), y = CY + Math.sin(a) * (belt + b.d) * TILT; ctx.globalAlpha = .25 + .5 * (Math.sin(a) * .5 + .5); ctx.fillRect(x, y, b.s, b.s); }
        ctx.globalAlpha = 1;
      }
      const back = planets.filter(p => Math.sin(p.phase + t * p.speed) < 0), front = planets.filter(p => Math.sin(p.phase + t * p.speed) >= 0);
      back.sort((a, b) => Math.sin(a.phase + t * a.speed) - Math.sin(b.phase + t * b.speed)).forEach(p => drawPlanet(p, t));
      drawStar(t);
      front.sort((a, b) => Math.sin(a.phase + t * a.speed) - Math.sin(b.phase + t * b.speed)).forEach(p => drawPlanet(p, t));
      if (!reduced()) requestAnimationFrame(frame);
    }
    requestAnimationFrame(frame);
    if (reduced()) for (const im of [bg, star]) im && im.addEventListener('load', () => requestAnimationFrame(frame), { once: true });
  }
  const ATM = { 'Terrestre': '#7fc4ff', 'Volcánico': '#ff7a3d', 'Helado': '#a9e2ff', 'Desértico': '#ffbe7a', 'Gaseoso': '#f2d6a0', 'Exótico': '#d68cff' };

  // ------------------------------------------------------------------ Cliente online: planeta vivo, cartas y planetario del sistema
  function onlineEnhance() {
    const head = document.querySelector('#world .world-head[data-fx-type]');
    if (head && head.offsetWidth && !($('reference-cockpit') && !$('reference-cockpit').hidden)) Live.attach(head, 'panel');
    else if (!document.querySelector('#view .planetHD') && !($('reference-cockpit') && !$('reference-cockpit').hidden)) Live.detach();
    document.querySelectorAll('.sector-art[data-fx-type]:not([data-fx])').forEach(art => {
      art.dataset.fx = '1';
      const sp = planetSprite(art.dataset.fxType, strHash(art.dataset.fxSeed) % 997, 192, { sun: [.6, .45, .65], rot: strHash(art.dataset.fxSeed) % 7, rings: art.dataset.fxType === 'Gaseoso' });
      if (!sp) return;
      const c = document.createElement('canvas'); c.width = c.height = 192; c.className = 'fx-sector-planet'; c.setAttribute('aria-hidden', 'true');
      if (art.dataset.fxType === 'Gaseoso') c.classList.add('fx-ringed');
      const cx2 = c.getContext('2d'); cx2.drawImage(sp, 0, 0);
      if (+art.dataset.fxDebris > 0) { drawDebris(cx2, 96, 96, 70, 0, +art.dataset.fxDebris, 3, 1.6); art.classList.add('fx-has-debris'); }
      art.append(c); art.classList.add('fx-live');
    });
    document.querySelectorAll('.sector-overview[data-fx-system]:not([data-fx])').forEach(ov => {
      ov.dataset.fx = '1';
      let list = []; try { list = JSON.parse(ov.dataset.fxSystem) || []; } catch { }
      const cv = document.createElement('canvas'); cv.className = 'fx-orrery';
      cv.setAttribute('role', 'img'); cv.setAttribute('aria-label', 'Planetario animado del sistema: ' + list.length + ' órbitas registradas');
      ov.prepend(cv); ov.classList.add('fx-live');
      const seed = strHash(ov.dataset.fxSeed || '');
      const slots = Math.max(15, ...list.map(p => +p.orbit || 0));
      orrery(cv, {
        cx: .26, cy: .52, span: .62, tilt: .3, scale: 1.5, narrow: { cx: .5, cy: .3, span: .47, tilt: .62, vspan: .5 }, seed: k => (strHash(ov.dataset.fxSeed + ':' + k) % 10000) / 10000,
        bg: 'assets/hd/' + ['bg-purple', 'bg-blue', 'bg-asteroids'][seed % 3] + '.webp', star: 'assets/hd/star-solar.webp',
        planets: [...list].sort((a, b) => a.orbit - b.orbit).map(p => ({ type: p.type, seed: strHash(ov.dataset.fxSeed + ':' + p.orbit) % 997, label: String(p.orbit), slot: (+p.orbit || 1) - 1, slots, status: p.status, debris: p.debris })),
        onPick: p => {
          const card = document.querySelector('.sector-card[data-orbit="' + p.label + '"]'); if (!card) return;
          card.scrollIntoView({ behavior: reduced() ? 'auto' : 'smooth', block: 'center' });
          card.classList.remove('fx-flash'); void card.offsetWidth; card.classList.add('fx-flash');
        }
      });
    });
  }

  // ------------------------------------------------------------------ Arte provisional de naves por raza (Alpha 0.9.5)
  // Silueta iluminada según la estética de cada raza y el rol de la unidad, sobre fondo espacial.
  const RACE_LOOK = {
    aster: { hull: ['#e4e9ee', '#3c444c'], glow: '#ffd27a', engine: '#7fc4ff' },
    veyrathi: { hull: ['#f2fbff', '#5f8fb0'], glow: '#9ef3ff', engine: '#d9b8ff' },
    kharzul: { hull: ['#7a4a34', '#1c0f0b'], glow: '#ff8a3d', engine: '#c9ff6a' },
    nexari: { hull: ['#d7e3ea', '#1f2a30'], glow: '#7dffcf', engine: '#29ffb0' }
  };
  function drawUnit(cv, race, role, seed) {
    const ctx = cv.getContext('2d'), W = cv.width, H = cv.height, L = RACE_LOOK[race] || RACE_LOOK.aster, rnd = mulberry(strHash(race + role + seed));
    const bg = ctx.createRadialGradient(W * .6, H * .4, 10, W * .5, H * .5, W * .8); bg.addColorStop(0, '#0b1b2e'); bg.addColorStop(1, '#010309');
    ctx.fillStyle = bg; ctx.fillRect(0, 0, W, H);
    for (let i = 0; i < 160; i++) { ctx.fillStyle = `rgba(200,220,255,${rnd() * .7})`; const s = rnd() < .05 ? 2 : 1; ctx.fillRect(rnd() * W, rnd() * H, s, s); }
    const neb = ctx.createRadialGradient(W * .2, H * .8, 0, W * .2, H * .8, W * .6); neb.addColorStop(0, L.glow + '33'); neb.addColorStop(1, '#0000'); ctx.fillStyle = neb; ctx.fillRect(0, 0, W, H);
    const defense = role.startsWith('defensa');
    const TIER = ['ligera', 'caza_pesado', 'pesada', 'bombardero', 'destructor', 'crucero', 'crucero_batalla', 'acorazado', 'dreadnought', 'insignia'].indexOf(role);
    const size = TIER >= 0 ? .34 + TIER * .062 : ({ colonizadora: .62, espionaje: .3, carga: .55, reciclaje: .64, defensa_ataque: .5, defensa_pesada: .56, defensa_ionica: .55, defensa_artilleria: .62, defensa_plasma: .62, defensa_fortaleza: .8, defensa_escudo: .55, defensa_escudo_mayor: .78 }[role] || .5);
    ctx.save(); ctx.translate(W * .5, H * (defense ? .62 : .5)); ctx.rotate(defense ? 0 : -.18); const S = W * size / 2;
    const grad = (x0, y0, x1, y1) => { const g = ctx.createLinearGradient(x0, y0, x1, y1); g.addColorStop(0, L.hull[0]); g.addColorStop(1, L.hull[1]); return g; };
    ctx.shadowColor = L.glow; ctx.shadowBlur = 18;
    if (defense) {
      // base planetaria
      ctx.fillStyle = grad(0, -S * .2, 0, S * .5); ctx.beginPath(); ctx.ellipse(0, S * .35, S * 1.1, S * .28, 0, 0, Math.PI * 2); ctx.fill();
      if (role === 'defensa_fortaleza') { // fortaleza: bloque con varias torres
        ctx.fillStyle = grad(-S, -S, S, S); ctx.fillRect(-S * .9, -S * .35, S * 1.8, S * .7);
        for (const x of [-.7, -.25, .25, .7]) { ctx.fillRect(S * x - S * .12, -S * .9, S * .24, S * .6); ctx.fillStyle = L.glow; ctx.fillRect(S * x - S * .04, -S * 1.05, S * .08, S * .15); ctx.fillStyle = grad(-S, -S, S, S); }
      } else if (role === 'defensa_ionica') { // emisor anti-escudos: antena parabólica con descarga
        ctx.fillStyle = grad(-S, -S, S, S); ctx.fillRect(-S * .12, -S * .5, S * .24, S * .8);
        ctx.beginPath(); ctx.ellipse(0, -S * .6, S * .55, S * .22, -.4, 0, Math.PI * 2); ctx.fill();
        ctx.strokeStyle = L.glow; ctx.lineWidth = 2; ctx.beginPath(); for (let i = 0; i < 6; i++) ctx.lineTo(S * (.3 + i * .12), -S * (.9 + (i % 2) * .15 + i * .08)); ctx.stroke();
      } else if (role === 'defensa_plasma') { // orbe de plasma sostenido por tres brazos
        ctx.fillStyle = grad(-S, -S, S, S); for (const k of [-1, 0, 1]) { ctx.save(); ctx.rotate(k * .5); ctx.fillRect(-S * .06, -S * .9, S * .12, S * .9); ctx.restore(); }
        const o = ctx.createRadialGradient(0, -S * .95, 0, 0, -S * .95, S * .4); o.addColorStop(0, '#fff'); o.addColorStop(.4, L.glow); o.addColorStop(1, L.glow + '00'); ctx.fillStyle = o; ctx.beginPath(); ctx.arc(0, -S * .95, S * .4, 0, 7); ctx.fill();
      } else if (role === 'defensa_artilleria' || role === 'defensa_pesada') { // cañón largo (doble en la pesada)
        ctx.fillStyle = grad(-S * .3, -S, S * .3, S * .2); ctx.fillRect(-S * .35, -S * .45, S * .7, S * .75);
        ctx.save(); ctx.rotate(-.55); const n = role === 'defensa_pesada' ? 2 : 1, len = role === 'defensa_artilleria' ? 1.7 : 1.1;
        for (let i = 0; i < n; i++) ctx.fillRect(-S * .08 + (i - (n - 1) / 2) * S * .2, -S * len, S * .16, S * len * .85); ctx.restore();
      } else if (role.startsWith('defensa_escudo')) { const big = role === 'defensa_escudo_mayor'; ctx.globalAlpha = big ? 1 : 1; const R2 = S * (big ? 1.25 : 1); const dome = ctx.createRadialGradient(0, S * .1, R2 * .2, 0, S * .1, R2 * 1.05); dome.addColorStop(0, L.glow + '10'); dome.addColorStop(.85, L.glow + '55'); dome.addColorStop(1, L.glow + '00'); ctx.fillStyle = dome; ctx.beginPath(); ctx.arc(0, S * .3, R2, Math.PI, 0); ctx.fill(); ctx.strokeStyle = L.glow; ctx.lineWidth = big ? 3 : 2; ctx.beginPath(); ctx.arc(0, S * .3, R2, Math.PI, 0); ctx.stroke(); }
      else if (role === 'defensa_escudo') { const dome = ctx.createRadialGradient(0, S * .1, S * .2, 0, S * .1, S * 1.05); dome.addColorStop(0, L.glow + '10'); dome.addColorStop(.85, L.glow + '55'); dome.addColorStop(1, L.glow + '00'); ctx.fillStyle = dome; ctx.beginPath(); ctx.arc(0, S * .3, S, Math.PI, 0); ctx.fill(); ctx.strokeStyle = L.glow; ctx.lineWidth = 2; ctx.beginPath(); ctx.arc(0, S * .3, S, Math.PI, 0); ctx.stroke(); }
      else { ctx.fillStyle = grad(-S * .3, -S, S * .3, S * .2); ctx.fillRect(-S * .25, -S * .4, S * .5, S * .7); ctx.save(); ctx.rotate(-.5); ctx.fillRect(-S * .08, -S * 1.2, S * .16, S * .9); ctx.restore(); ctx.fillStyle = L.glow; ctx.beginPath(); ctx.arc(-S * .62, -S * .95, S * .07, 0, 7); ctx.fill(); }
    } else if (race === 'veyrathi') {
      // casco de cristal facetado
      ctx.fillStyle = grad(-S, -S, S, S);
      ctx.beginPath(); ctx.moveTo(S * 1.2, 0); ctx.lineTo(S * .1, -S * .45); ctx.lineTo(-S * .9, -S * .2); ctx.lineTo(-S * .7, 0); ctx.lineTo(-S * .9, S * .2); ctx.lineTo(S * .1, S * .45); ctx.closePath(); ctx.fill();
      ctx.globalAlpha = .55; ctx.fillStyle = L.glow; ctx.beginPath(); ctx.moveTo(S * 1.2, 0); ctx.lineTo(S * .1, -S * .45); ctx.lineTo(0, 0); ctx.fill(); ctx.globalAlpha = 1;
      for (const k of [-1, 1]) { ctx.fillStyle = grad(0, 0, S, S); ctx.beginPath(); ctx.moveTo(-S * .1, k * S * .3); ctx.lineTo(-S * .6, k * S * (.9 + size)); ctx.lineTo(-S * .35, k * S * .35); ctx.fill(); }
    } else if (race === 'kharzul') {
      // caparazón orgánico segmentado
      ctx.fillStyle = grad(-S, -S, S, S);
      ctx.beginPath(); ctx.moveTo(S * 1.1, 0); ctx.bezierCurveTo(S * .6, -S * .7, -S * .8, -S * .6, -S, -S * .1); ctx.bezierCurveTo(-S * .7, 0, -S * .7, 0, -S, S * .1); ctx.bezierCurveTo(-S * .8, S * .6, S * .6, S * .7, S * 1.1, 0); ctx.fill();
      ctx.strokeStyle = '#00000088'; ctx.lineWidth = 2; for (let i = -3; i <= 3; i++) { ctx.beginPath(); ctx.arc(S * i * .22, 0, S * .5, -1.1, 1.1); ctx.stroke(); }
      ctx.shadowBlur = 10; for (let i = 0; i < 9; i++) { ctx.fillStyle = L.glow; ctx.beginPath(); ctx.arc(S * (rnd() * 1.4 - .7), S * (rnd() * .6 - .3), S * .035, 0, 7); ctx.fill(); }
      ctx.strokeStyle = grad(0, 0, S, 0); ctx.lineWidth = 4; for (const k of [-1, 1]) { ctx.beginPath(); ctx.moveTo(S * .9, k * S * .15); ctx.quadraticCurveTo(S * 1.4, k * S * .5, S * 1.25, k * S * .8); ctx.stroke(); }
    } else if (race === 'nexari') {
      // geometría hexagonal con anillo
      ctx.fillStyle = grad(-S, -S, S, S); ctx.beginPath();
      for (let i = 0; i < 6; i++) { const a = i / 6 * Math.PI * 2; ctx.lineTo(Math.cos(a) * S * .55, Math.sin(a) * S * .55); } ctx.closePath(); ctx.fill();
      ctx.strokeStyle = L.glow; ctx.lineWidth = 2.5; ctx.beginPath(); ctx.ellipse(0, 0, S * 1.15, S * .38, 0, 0, Math.PI * 2); ctx.stroke();
      ctx.fillStyle = grad(0, -S, 0, S); ctx.fillRect(S * .4, -S * .12, S * .8, S * .24); ctx.fillRect(-S * 1.1, -S * .1, S * .6, S * .2);
      ctx.shadowBlur = 8; ctx.strokeStyle = L.glow; ctx.lineWidth = 1.2; ctx.beginPath(); ctx.moveTo(-S * .3, 0); ctx.lineTo(S * .3, 0); ctx.moveTo(0, -S * .3); ctx.lineTo(0, S * .3); ctx.stroke();
    } else {
      ctx.fillStyle = grad(0, -S, 0, S); ctx.fillRect(-S, -S * .25, S * 1.8, S * .5); ctx.beginPath(); ctx.moveTo(S * .8, -S * .25); ctx.lineTo(S * 1.2, 0); ctx.lineTo(S * .8, S * .25); ctx.fill();
      ctx.fillRect(-S * .6, -S * .45, S * .9, S * .2); ctx.fillRect(-S * .6, S * .25, S * .9, S * .2);
    }
    if (TIER >= 5) { // naves capitales: luces de casco por escalón y escoltas pequeñas
      ctx.shadowBlur = 6; for (let i = 0; i < 6 + TIER * 3; i++) { ctx.fillStyle = i % 3 ? L.glow : '#ffffff'; ctx.fillRect(S * (rnd() * 1.6 - .9), S * (rnd() * .5 - .25), 2, 2); }
      ctx.shadowBlur = 0; ctx.fillStyle = L.hull[0]; for (let i = 0; i < TIER - 4; i++) { const ex = S * (.4 + rnd() * .8), ey = S * (rnd() < .5 ? -1 : 1) * (.7 + rnd() * .3); ctx.beginPath(); ctx.moveTo(ex + 6, ey); ctx.lineTo(ex - 4, ey - 3); ctx.lineTo(ex - 4, ey + 3); ctx.fill(); }
    }
    if (!defense) { ctx.globalCompositeOperation = 'lighter'; ctx.shadowBlur = 0; const e = ctx.createRadialGradient(-S * 1.02, 0, 0, -S * 1.02, 0, S * .5); e.addColorStop(0, '#ffffff'); e.addColorStop(.3, L.engine); e.addColorStop(1, '#0000'); ctx.fillStyle = e; ctx.fillRect(-S * 1.6, -S * .5, S * 1.1, S); }
    if (role === 'reciclaje' || role === 'carga') { ctx.globalCompositeOperation = 'source-over'; ctx.shadowBlur = 0; ctx.fillStyle = '#ffffff22'; for (let i = 0; i < 4; i++) ctx.fillRect(-S * .5 + i * S * .3, -S * .18, S * .22, S * .36); }
    ctx.restore();
    const v = ctx.createRadialGradient(W / 2, H / 2, W * .3, W / 2, H / 2, W * .75); v.addColorStop(0, '#0000'); v.addColorStop(1, '#000a'); ctx.fillStyle = v; ctx.fillRect(0, 0, W, H);
  }
  function enhanceUnitTiles() {
    document.querySelectorAll('.tile[data-fx-unit]:not([data-fx])').forEach(t => {
      t.dataset.fx = '1';
      const c = document.createElement('canvas'); c.width = 480; c.height = 270; c.className = 'fx-unit-art'; c.setAttribute('role', 'img'); c.setAttribute('aria-label', 'Ilustración de ' + (t.querySelector('p')?.textContent || 'unidad'));
      try { drawUnit(c, t.dataset.fxRace || 'aster', t.dataset.fxRole || 'ligera', t.dataset.fxUnit); } catch { return; }
      const tag = t.querySelector(':scope > .tier-tag'); tag ? tag.after(c) : t.prepend(c);
    });
  }

  // ------------------------------------------------------------------ Orbit list planets
  function enhanceOrbs() {
    const hash = G('hash'), g = G('g'), sys = G('sys');
    if (!hash) return;
    document.querySelectorAll('#view .orb:not([data-fx])').forEach((el, i) => {
      el.dataset.fx = '1';
      const card = el.closest('.panel'), h = card && card.querySelector('h3');
      const idx = h ? (parseInt(h.textContent.replace(/\D+/g, ''), 10) - 1) : i;
      const sp = planetSprite(el.dataset.t, hash(g, sys, idx) % 997, 96, { sun: [.6, .45, .65], rot: idx * 1.7 });
      if (!sp) return;
      const c = document.createElement('canvas'); c.width = c.height = 96; c.className = 'fx-orb'; c.setAttribute('aria-hidden', 'true');
      c.getContext('2d').drawImage(sp, 0, 0); el.append(c);
    });
  }

  // ------------------------------------------------------------------ Map ambience (twinkles + drifting dust)
  function enhanceMaps() {
    document.querySelectorAll('#view .map:not([data-fx])').forEach(map => {
      map.dataset.fx = '1';
      const c = document.createElement('canvas'); c.className = 'fx-map-dust'; c.setAttribute('aria-hidden', 'true');
      map.appendChild(c);
      const ctx = c.getContext('2d'); let W = 0, H = 0;
      const motes = Array.from({ length: 90 }, () => ({ x: Math.random(), y: Math.random(), z: .3 + Math.random() * .7, p: Math.random() * 6.28, s: .2 + Math.random() }));
      const draw = now => {
        if (!c.isConnected) return;
        const w = c.clientWidth, h = c.clientHeight;
        if (w !== W || h !== H) { W = w; H = h; c.width = w * DPR(); c.height = h * DPR(); ctx.setTransform(DPR(), 0, 0, DPR(), 0, 0); }
        ctx.clearRect(0, 0, W, H);
        const t = now / 1000;
        for (const m of motes) {
          const x = ((m.x + t * .004 * m.z) % 1) * W + pointer.x * 14 * m.z, y = m.y * H + pointer.y * 10 * m.z;
          const a = (.35 + .65 * (Math.sin(t * m.s * 1.7 + m.p) * .5 + .5)) * m.z;
          const r = .6 + m.z * 1.1;
          const gr = ctx.createRadialGradient(x, y, 0, x, y, r * 4); gr.addColorStop(0, `rgba(200,230,255,${(a * .9).toFixed(3)})`); gr.addColorStop(1, 'rgba(120,180,255,0)');
          ctx.fillStyle = gr; ctx.fillRect(x - r * 4, y - r * 4, r * 8, r * 8);
        }
        if (!reduced()) requestAnimationFrame(draw);
      };
      requestAnimationFrame(draw);
    });
  }

  // ------------------------------------------------------------------ Cockpit ambience
  function cockpitLayers() {
    const ck = $('reference-cockpit'); if (!ck || ck.dataset.fx) return;
    ck.dataset.fx = '1';
    const ring = document.createElement('div'); ring.className = 'fx-holo-ring'; ring.setAttribute('aria-hidden', 'true');
    const ring2 = document.createElement('div'); ring2.className = 'fx-holo-ring fx-holo-ring--outer'; ring2.setAttribute('aria-hidden', 'true');
    const sweep = document.createElement('div'); sweep.className = 'fx-glass-sweep'; sweep.setAttribute('aria-hidden', 'true');
    const dust = document.createElement('canvas'); dust.className = 'fx-cockpit-dust'; dust.setAttribute('aria-hidden', 'true');
    ck.append(ring, ring2, dust, sweep);
    const ctx = dust.getContext('2d'); let W = 0, H = 0;
    const motes = Array.from({ length: 70 }, () => ({ x: Math.random(), y: Math.random(), z: Math.random(), vx: (Math.random() - .5) * .006, vy: -.002 - Math.random() * .006, p: Math.random() * 6.28 }));
    const draw = now => {
      if (!dust.isConnected) return;
      if (!ck.hidden) {
        const w = dust.clientWidth, h = dust.clientHeight;
        if (w !== W || h !== H) { W = w; H = h; dust.width = w; dust.height = h; }
        ctx.clearRect(0, 0, W, H);
        const t = now / 1000;
        for (const m of motes) {
          m.x = (m.x + m.vx / 60 + 1) % 1; m.y = (m.y + m.vy / 60 + 1) % 1;
          const x = m.x * W + pointer.x * 20 * m.z, y = m.y * H + pointer.y * 14 * m.z, r = .6 + m.z * 2.2;
          const a = (Math.sin(t * .8 + m.p) * .5 + .5) * (.15 + m.z * .35);
          const warm = m.z > .7;
          const gr = ctx.createRadialGradient(x, y, 0, x, y, r * 3);
          gr.addColorStop(0, warm ? `rgba(255,214,150,${a.toFixed(3)})` : `rgba(160,225,255,${a.toFixed(3)})`); gr.addColorStop(1, 'rgba(0,0,0,0)');
          ctx.fillStyle = gr; ctx.fillRect(x - r * 3, y - r * 3, r * 6, r * 6);
        }
      }
      if (!reduced()) requestAnimationFrame(draw);
    };
    requestAnimationFrame(draw);
  }

  // ------------------------------------------------------------------ Cinematic view transitions + card tilt
  function viewTransition() {
    const v = $('view'); if (!v || reduced()) return;
    const tab = G('tab');
    if (tab === Live._lastTab) return; Live._lastTab = tab;
    v.classList.remove('fx-enter'); void v.offsetWidth; v.classList.add('fx-enter');
  }
  function tilt() {
    if (reduced()) return;
    const SEL = '.structure, #view .grid > .panel, .race';
    let cur = null;
    document.addEventListener('pointermove', e => {
      if (e.pointerType === 'touch') return;
      const el = e.target.closest && e.target.closest(SEL);
      if (cur && cur !== el) { cur.style.transform = ''; cur.classList.remove('fx-tilting'); }
      cur = el; if (!el) return;
      const r = el.getBoundingClientRect(), x = (e.clientX - r.left) / r.width, y = (e.clientY - r.top) / r.height;
      el.classList.add('fx-tilting');
      el.style.setProperty('--fx-mx', (x * 100).toFixed(1) + '%'); el.style.setProperty('--fx-my', (y * 100).toFixed(1) + '%');
      el.style.transform = `perspective(900px) rotateX(${((.5 - y) * 5).toFixed(2)}deg) rotateY(${((x - .5) * 7).toFixed(2)}deg) translateZ(0)`;
    }, { passive: true });
    document.addEventListener('pointerleave', () => { if (cur) { cur.style.transform = ''; cur.classList.remove('fx-tilting'); cur = null; } });
  }

  // ------------------------------------------------------------------ Film grain (canvas: compatible con CSP estricta)
  function grain() {
    const c = document.createElement('canvas'); c.width = c.height = 160;
    const ctx = c.getContext('2d'), im = ctx.createImageData(160, 160);
    for (let i = 0; i < im.data.length; i += 4) { const v = Math.random() * 255; im.data[i] = im.data[i + 1] = im.data[i + 2] = v > 127 ? 255 : 0; im.data[i + 3] = Math.abs(v - 127) * .16; }
    ctx.putImageData(im, 0, 0);
    if (!document.querySelector('meta[http-equiv="Content-Security-Policy"]')) {
      const d = document.createElement('div'); d.className = 'fx-grain'; d.setAttribute('aria-hidden', 'true');
      d.style.backgroundImage = 'url(' + c.toDataURL() + ')'; document.body.appendChild(d);
    }
    const vig = document.createElement('div'); vig.className = 'fx-vignette'; vig.setAttribute('aria-hidden', 'true'); document.body.appendChild(vig);
  }

  // ------------------------------------------------------------------ Hyperspace intro (una vez por sesión)
  function intro() {
    let seen = false; try { seen = sessionStorage.getItem('nova-fx-intro') === '1'; sessionStorage.setItem('nova-fx-intro', '1'); } catch { seen = true; }
    if (seen || reduced() || !Space.gl || navigator.webdriver) return;
    const ov = document.createElement('div'); ov.className = 'fx-intro'; ov.setAttribute('aria-hidden', 'true');
    const title = document.createElement('div'); title.className = 'fx-intro-title'; title.textContent = 'NOVA IMPERIUM';
    const sub = document.createElement('div'); sub.className = 'fx-intro-sub'; sub.textContent = 'Saliendo del hiperespacio';
    ov.append(title, sub); document.body.appendChild(ov);
    root.classList.add('fx-intro-run');
    const t0 = performance.now(), D = 2600;
    const step = now => {
      const k = clamp((now - t0) / D, 0, 1), e = 1 - Math.pow(1 - k, 3);
      Space.warp = 1 - e; Space.fade = .35 + .65 * Math.min(1, k * 1.6);
      if (k < 1) requestAnimationFrame(step);
      else { Space.warp = 0; Space.fade = 1; root.classList.remove('fx-intro-run'); ov.classList.add('fx-intro-out'); setTimeout(() => ov.remove(), 900); Sound.whoosh(); }
    };
    requestAnimationFrame(step);
  }

  // ------------------------------------------------------------------ Prólogo cinematográfico (Alpha 1.4)
  // Vídeo de ~1 min con subtítulos en inglés: por qué las cuatro razas abandonaron sus mundos.
  // Se ofrece la primera vez en el juego local; siempre disponible con NovaFX.prologue() o [data-fx-prologue].
  const PROLOGUE = 'assets/video/prologo.mp4', PROLOGUE_POSTER = 'assets/video/prologo-poster.jpg';
  function prologue(force) {
    let seen = false; try { seen = localStorage.getItem('nova-prologue') === '1'; } catch { seen = true; }
    if (!force && (seen || navigator.webdriver)) return false;
    if (document.querySelector('.fx-prologue')) return true;
    const ov = document.createElement('div'); ov.className = 'fx-prologue'; ov.setAttribute('role', 'dialog'); ov.setAttribute('aria-modal', 'true'); ov.setAttribute('aria-label', 'Prólogo de Nova Imperium');
    const v = document.createElement('video'); v.src = PROLOGUE; v.poster = PROLOGUE_POSTER; v.preload = 'auto'; v.playsInline = true; v.className = 'fx-prologue-video';
    v.setAttribute('aria-label', 'Prólogo cinematográfico con subtítulos en inglés');
    const start = document.createElement('div'); start.className = 'fx-prologue-start';
    const kicker = document.createElement('small'); kicker.textContent = 'PRÓLOGO · 1 MIN · SUBTÍTULOS EN INGLÉS';
    const h = document.createElement('h2'); h.textContent = 'El colapso del Sector Nova';
    const play = document.createElement('button'); play.type = 'button'; play.className = 'fx-prologue-play'; play.textContent = '▶ Ver el prólogo';
    const skip = document.createElement('button'); skip.type = 'button'; skip.className = 'fx-prologue-skip'; skip.textContent = 'Saltar';
    start.append(kicker, h, play);
    ov.append(v, start, skip); document.body.appendChild(ov); root.classList.add('fx-prologue-open');
    const prev = document.activeElement;
    const close = () => {
      try { localStorage.setItem('nova-prologue', '1'); } catch { }
      ov.classList.add('fx-prologue-out'); v.pause(); removeEventListener('keydown', key, true);
      setTimeout(() => { ov.remove(); root.classList.remove('fx-prologue-open'); prev?.focus?.(); }, 700);
    };
    const key = e => { if (e.key === 'Escape') { e.preventDefault(); close(); } else if (e.key === ' ' && start.hidden) { e.preventDefault(); v.paused ? v.play() : v.pause(); } };
    addEventListener('keydown', key, true);
    play.addEventListener('click', () => { start.hidden = true; ov.classList.add('fx-prologue-playing'); v.muted = false; v.play().catch(() => { v.muted = true; v.play().catch(() => { }); }); skip.focus(); });
    v.addEventListener('click', () => { if (start.hidden) v.paused ? v.play() : v.pause(); });
    v.addEventListener('ended', close);
    skip.addEventListener('click', close);
    play.focus();
    return true;
  }
  function prologueButton() {
    if (!GAME() || document.querySelector('.fx-prologue-btn')) return;
    const b = document.createElement('button'); b.type = 'button'; b.className = 'fx-prologue-btn'; b.textContent = '🎬';
    b.setAttribute('aria-label', 'Ver el prólogo'); b.title = 'Ver el prólogo'; b.dataset.fxPrologue = '';
    document.body.appendChild(b);
  }
  document.addEventListener('click', e => { const b = e.target.closest?.('[data-fx-prologue]'); if (b) { e.preventDefault(); prologue(true); } });

  // ------------------------------------------------------------------ Generative ambience (WebAudio, opcional)
  const Sound = {
    ctx: null, master: null, on: false,
    pref() { try { return localStorage.getItem('nova-fx-sound') === '1'; } catch { return false; } },
    setPref(v) { try { localStorage.setItem('nova-fx-sound', v ? '1' : '0'); } catch { } },
    build() {
      const AC = window.AudioContext || window.webkitAudioContext; if (!AC) return false;
      const ctx = this.ctx = new AC();
      const master = this.master = ctx.createGain(); master.gain.value = 0;
      const comp = ctx.createDynamicsCompressor(); master.connect(comp); comp.connect(ctx.destination);
      // reverb
      const len = ctx.sampleRate * 3.5, ir = ctx.createBuffer(2, len, ctx.sampleRate);
      for (let ch = 0; ch < 2; ch++) { const d = ir.getChannelData(ch); for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 2.6); }
      const rev = ctx.createConvolver(); rev.buffer = ir; const wet = ctx.createGain(); wet.gain.value = .55; rev.connect(wet); wet.connect(master);
      this.bus = ctx.createGain(); this.bus.connect(master); this.bus.connect(rev);
      // drone
      const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = 320; lp.Q.value = .8;
      const dg = ctx.createGain(); dg.gain.value = .16; lp.connect(dg); dg.connect(this.bus);
      for (const [f, type, gain] of [[43.65, 'sawtooth', .5], [43.9, 'sawtooth', .5], [65.4, 'triangle', .45], [87.3, 'sine', .3], [130.8, 'sine', .08]]) {
        const o = ctx.createOscillator(); o.type = type; o.frequency.value = f; const gn = ctx.createGain(); gn.gain.value = gain; o.connect(gn); gn.connect(lp); o.start();
      }
      const lfo = ctx.createOscillator(); lfo.frequency.value = .045; const lg = ctx.createGain(); lg.gain.value = 140; lfo.connect(lg); lg.connect(lp.frequency); lfo.start();
      // ship air hum (filtered noise)
      const nb = ctx.createBuffer(1, ctx.sampleRate * 2, ctx.sampleRate), nd = nb.getChannelData(0); let last = 0;
      for (let i = 0; i < nd.length; i++) { last = (last + .02 * (Math.random() * 2 - 1)) / 1.02; nd[i] = last * 3.5; }
      const ns = ctx.createBufferSource(); ns.buffer = nb; ns.loop = true;
      const bp = ctx.createBiquadFilter(); bp.type = 'bandpass'; bp.frequency.value = 260; bp.Q.value = .6;
      const ng = ctx.createGain(); ng.gain.value = .35; ns.connect(bp); bp.connect(ng); ng.connect(this.bus); ns.start();
      // distant shimmer
      const sh = ctx.createGain(); sh.gain.value = 0; sh.connect(this.bus);
      for (const f of [523.25, 784, 1046.5]) { const o = ctx.createOscillator(); o.type = 'sine'; o.frequency.value = f; const gg = ctx.createGain(); gg.gain.value = .012; o.connect(gg); gg.connect(sh); o.start(); }
      const sl = ctx.createOscillator(); sl.frequency.value = .07; const sg = ctx.createGain(); sg.gain.value = .5; sl.connect(sg); sg.connect(sh.gain); sl.start();
      return true;
    },
    async toggle(force) {
      const want = force ?? !this.on;
      if (want && !this.ctx && !this.build()) return;
      if (!this.ctx) return;
      if (want) await this.ctx.resume();
      const now = this.ctx.currentTime;
      this.master.gain.cancelScheduledValues(now); this.master.gain.setTargetAtTime(want ? .3 : 0, now, want ? 1.2 : .25);
      this.on = want; this.setPref(want); updateSoundButton();
    },
    blip(freq = 880, dur = .09, vol = .05) {
      if (!this.on || !this.ctx) return;
      const c = this.ctx, o = c.createOscillator(), g = c.createGain(), t = c.currentTime;
      o.type = 'sine'; o.frequency.setValueAtTime(freq, t); o.frequency.exponentialRampToValueAtTime(freq * 1.5, t + dur);
      g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(vol, t + .008); g.gain.exponentialRampToValueAtTime(.0001, t + dur);
      o.connect(g); g.connect(this.bus); o.start(t); o.stop(t + dur + .02);
    },
    alarm() {
      if (!this.on || !this.ctx) return;
      const c = this.ctx, t = c.currentTime;
      for (let k = 0; k < 3; k++) { const o = c.createOscillator(), g = c.createGain(); o.type = 'square'; o.frequency.setValueAtTime(880, t + k * .5); o.frequency.linearRampToValueAtTime(587, t + k * .5 + .35);
        g.gain.setValueAtTime(0, t + k * .5); g.gain.linearRampToValueAtTime(.05, t + k * .5 + .02); g.gain.linearRampToValueAtTime(0, t + k * .5 + .4); o.connect(g); g.connect(this.bus); o.start(t + k * .5); o.stop(t + k * .5 + .45); }
    },
    whoosh() {
      if (!this.on || !this.ctx) return;
      const c = this.ctx, t = c.currentTime, b = c.createBuffer(1, c.sampleRate * 1.6, c.sampleRate), d = b.getChannelData(0);
      for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
      const s = c.createBufferSource(); s.buffer = b; const f = c.createBiquadFilter(); f.type = 'bandpass'; f.Q.value = 2;
      f.frequency.setValueAtTime(2400, t); f.frequency.exponentialRampToValueAtTime(140, t + 1.5);
      const g = c.createGain(); g.gain.setValueAtTime(0, t); g.gain.linearRampToValueAtTime(.18, t + .15); g.gain.exponentialRampToValueAtTime(.001, t + 1.55);
      s.connect(f); f.connect(g); g.connect(this.bus); s.start(t);
    }
  };
  let soundBtn = null;
  function updateSoundButton() {
    if (!soundBtn) return;
    soundBtn.setAttribute('aria-pressed', String(Sound.on));
    soundBtn.setAttribute('aria-label', Sound.on ? 'Silenciar sonido ambiental' : 'Activar sonido ambiental');
    soundBtn.title = soundBtn.getAttribute('aria-label');
  }
  function soundUI() {
    soundBtn = document.createElement('button');
    soundBtn.type = 'button'; soundBtn.className = 'fx-sound';
    soundBtn.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M4 9v6h4l5 4V5L8 9z"/><path class="fx-wave" d="M16 8.5a5 5 0 0 1 0 7M18.5 6a8.5 8.5 0 0 1 0 12"/></svg>';
    soundBtn.addEventListener('click', e => { e.stopPropagation(); Sound.toggle(); });
    document.body.appendChild(soundBtn); updateSoundButton();
    if (Sound.pref()) {
      const arm = () => { removeEventListener('pointerdown', arm, true); removeEventListener('keydown', arm, true); if (!Sound.on) Sound.toggle(true); };
      addEventListener('pointerdown', arm, true); addEventListener('keydown', arm, true);
    }
    document.addEventListener('click', e => {
      const b = e.target.closest && e.target.closest('button, a, .ref-hit');
      if (b && b !== soundBtn) Sound.blip(b.closest('nav, .ref-nav') ? 660 : 990, .1, .045);
    }, true);
  }

  // ------------------------------------------------------------------ Mapa galáctico 3D con flotas en vuelo (Alpha 0.9.3)
  const GAL_NAMES = ['Nova Prime', 'Andrómeda', 'Elysium', 'Titanis', 'Oblivion'];
  const GAL_STYLE = [ // brazos, enrollamiento, tinte de brazos, tinte del núcleo
    { arms: 2, wind: 6.2, arm: [.62, .78, 1], core: [1, .84, .58] },
    { arms: 3, wind: 5.0, arm: [.55, .7, 1], core: [1, .9, .75] },
    { arms: 4, wind: 4.2, arm: [.45, .95, .9], core: [.9, 1, .85] },
    { arms: 2, wind: 7.0, arm: [1, .72, .5], core: [1, .7, .45] },
    { arms: 5, wind: 3.6, arm: [.78, .55, 1], core: [.95, .7, 1] }
  ];
  const MISSION_COL = { recycle: '#b8c6d4', attack: '#ff5a4a', conquer: '#ff2f6a', spy: '#c08cff', transport: '#6dffb0', colonize: '#ffd27a', incoming: '#ff3b30', expedition: '#5ee0ff', sighted: '#ffb347' };
  const MISSION_NAME = { recycle: 'Reciclaje', attack: 'Ataque', conquer: 'Conquista', spy: 'Espionaje', transport: 'Transporte', colonize: 'Colonización', incoming: 'Flota hostil', expedition: 'Expedición', sighted: 'Flota detectada' };
  // Misma lógica que online/fleetmap.mjs › fleetPosition (este archivo no es un módulo).
  function fleetPos(f, t) {
    const hasRet = Number.isFinite(f.ret), depart = Number.isFinite(f.depart) ? f.depart : NaN;
    if (Number.isFinite(depart) && t < f.arrive) return { stage: 'outbound', p: clamp((t - depart) / Math.max(1, f.arrive - depart), 0, 1), left: f.arrive - t };
    const hold = Number.isFinite(f.hold) ? f.hold : f.arrive;
    if (t < hold) return { stage: 'holding', p: 1, left: hold - t };
    if (hasRet && t < f.ret) return { stage: 'returning', p: clamp((t - hold) / Math.max(1, f.ret - hold), 0, 1), left: f.ret - t };
    return { stage: 'done', p: 1, left: 0 };
  }
  // Datos antiguos (demo local): {arrive, ret} sin salida → ida y vuelta simétricas.
  const normFleet = f => f.depart !== undefined ? f : { ...f, depart: f.arrive - Math.max(1000, (f.ret - f.arrive) || 60000), hold: f.arrive };
  function mulberry(a) { return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }
  const gauss = r => { let u = 0, v = 0; while (!u) u = r(); while (!v) v = r(); return Math.sqrt(-2 * Math.log(u)) * Math.cos(2 * Math.PI * v); };
  // Posición determinista del sistema s (1..1000) de la galaxia g (1..5): recorre los brazos de dentro afuera.
  function systemPos(g, s) {
    const st = GAL_STYLE[(g - 1) % 5], u = (Math.max(1, Math.min(1000, s)) - 1) / 1000, arm = Math.floor(u * st.arms), t = u * st.arms - arm;
    const r = .2 + .78 * t, h = strHash(g + ':' + s), j1 = ((h & 1023) / 1023 - .5), j2 = (((h >> 10) & 1023) / 1023 - .5);
    const a = arm * Math.PI * 2 / st.arms + r * st.wind + j1 * .18;
    const rr = r + j2 * .03;
    return [Math.cos(a) * rr, j1 * .03 * (1 - r * .6), Math.sin(a) * rr];
  }
  const GAL_VS = `attribute vec3 aPos;attribute vec4 aCol;uniform vec2 uRot,uRes;uniform float uDist,uF,uTime;varying vec3 vCol;varying float vA;
void main(){vec3 p=aPos;float cy=cos(uRot.x),sy=sin(uRot.x);p=vec3(cy*p.x+sy*p.z,p.y,-sy*p.x+cy*p.z);
float cp=cos(uRot.y),sp=sin(uRot.y);p=vec3(p.x,cp*p.y-sp*p.z,sp*p.y+cp*p.z);float z=p.z+uDist;
gl_Position=vec4(p.x*uF/(z*uRes.x*.5),p.y*uF/(z*uRes.y*.5),0.,1.);if(z<.05)gl_Position.w=-1.;
float tw=.75+.25*sin(uTime*(1.+fract(aCol.w*13.7)*3.)+aPos.x*40.);
gl_PointSize=clamp(aCol.w*uF/(z*170.),1.2,16.);vCol=aCol.rgb*tw;vA=clamp(1.6/z,.25,1.);}`;
  const GAL_FS = `precision mediump float;varying vec3 vCol;varying float vA;void main(){vec2 d=gl_PointCoord-.5;float r=dot(d,d);float a=exp(-r*18.)+exp(-r*90.)*.8;gl_FragColor=vec4(vCol*a*vA,0.);}`;
  function galaxyView(host, cfg) {
    const wrap = document.createElement('div'); wrap.className = 'fx-galaxy';
    const cv = document.createElement('canvas'); cv.className = 'fx-galaxy-gl';
    const ov = document.createElement('canvas'); ov.className = 'fx-galaxy-ov';
    ov.setAttribute('role', 'img'); ov.setAttribute('aria-label', 'Mapa galáctico tridimensional con tus sistemas y flotas en vuelo. Arrastra para girar, rueda para acercar y pulsa un sistema para explorarlo.');
    const hud = document.createElement('div'); hud.className = 'fx-galaxy-hud';
    const tip = document.createElement('div'); tip.className = 'fx-galaxy-tip'; tip.hidden = true;
    const tabs = document.createElement('div'); tabs.className = 'fx-galaxy-tabs';
    wrap.append(cv, ov, hud, tip, tabs); host.append(wrap);
    const gl = makeGL(cv, { alpha: false, premultipliedAlpha: false });
    if (!gl) { wrap.remove(); return null; }
    const sh = (t, src) => { const x = gl.createShader(t); gl.shaderSource(x, src); gl.compileShader(x); if (!gl.getShaderParameter(x, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(x)); return x; };
    const pr = gl.createProgram(); gl.attachShader(pr, sh(gl.VERTEX_SHADER, GAL_VS)); gl.attachShader(pr, sh(gl.FRAGMENT_SHADER, GAL_FS));
    gl.bindAttribLocation(pr, 0, 'aPos'); gl.bindAttribLocation(pr, 1, 'aCol'); gl.linkProgram(pr); gl.useProgram(pr);
    const U = n => gl.getUniformLocation(pr, n), uRot = U('uRot'), uRes = U('uRes'), uDist = U('uDist'), uF = U('uF'), uTime = U('uTime');
    const bPos = gl.createBuffer(), bCol = gl.createBuffer();
    gl.enable(gl.BLEND); gl.blendFunc(gl.ONE, gl.ONE);
    const ctx = ov.getContext('2d');
    const cam = { yaw: .6, pitch: .9, dist: 1.95, tyaw: .6, tpitch: .9, tdist: 1.95 };
    let galaxy = 0, count = 0, W = 0, H = 0, F = 0, drag = null, hover = null, last = performance.now(), idle = 0, hits = [], selected = null, hoverFleet = null;
    function build(g) {
      galaxy = g; const st = GAL_STYLE[(g - 1) % 5], r = mulberry(g * 7919), N = 26000;
      const pos = new Float32Array(N * 3), col = new Float32Array(N * 4);
      for (let i = 0; i < N; i++) {
        let x, y, z, c, size; const k = r();
        if (k < .17) { const rr = Math.abs(gauss(r)) * .13, a = r() * 6.283, e = gauss(r) * .05; x = Math.cos(a) * rr; z = Math.sin(a) * rr; y = e * (1 - rr * 3); c = st.core; size = .9 + r() * 1.4; }
        else if (k < .8) { const arm = Math.floor(r() * st.arms), t = Math.pow(r(), .75), rr = .07 + .97 * t, a = arm * 6.283 / st.arms + rr * st.wind + gauss(r) * .2 * (1 - .45 * t), off = gauss(r) * .035;
          x = Math.cos(a) * (rr + off); z = Math.sin(a) * (rr + off); y = gauss(r) * .018 * (1 - rr * .5);
          const hii = r() < .035, warm = r() < .25; c = hii ? [1, .42, .7] : warm ? [1, .86, .7] : st.arm; size = hii ? 2.2 + r() * 2 : .7 + Math.pow(r(), 4) * 3.2; }
        else { const rr = -Math.log(1 - r() * .95) * .38, a = r() * 6.283; x = Math.cos(a) * rr; z = Math.sin(a) * rr; y = gauss(r) * .04; c = [.7, .75, .9]; size = .5 + r() * .8; }
        const b = .5 + r() * .5;
        pos.set([x, y, z], i * 3); col.set([c[0] * b * .8, c[1] * b * .8, c[2] * b * .8, size], i * 4);
      }
      count = N;
      gl.bindBuffer(gl.ARRAY_BUFFER, bPos); gl.bufferData(gl.ARRAY_BUFFER, pos, gl.STATIC_DRAW); gl.enableVertexAttribArray(0); gl.vertexAttribPointer(0, 3, gl.FLOAT, false, 0, 0);
      gl.bindBuffer(gl.ARRAY_BUFFER, bCol); gl.bufferData(gl.ARRAY_BUFFER, col, gl.STATIC_DRAW); gl.enableVertexAttribArray(1); gl.vertexAttribPointer(1, 4, gl.FLOAT, false, 0, 0);
      tabs.querySelectorAll('button').forEach((b, i) => b.setAttribute('aria-pressed', String(i + 1 === g)));
    }
    GAL_NAMES.forEach((n, i) => { const b = document.createElement('button'); b.type = 'button'; b.textContent = n; b.addEventListener('click', () => { build(i + 1); pinned = i + 1; kick(); }); tabs.append(b); });
    let pinned = 0;
    const project = p => {
      let [x, y, z] = p; const cy = Math.cos(cam.yaw), sy = Math.sin(cam.yaw); [x, z] = [cy * x + sy * z, -sy * x + cy * z];
      const cp = Math.cos(cam.pitch), sp = Math.sin(cam.pitch); [y, z] = [cp * y - sp * z, sp * y + cp * z];
      const d = z + cam.dist; return { x: W / 2 + x * F / d, y: H / 2 - y * F / d, d, ok: d > .05 };
    };
    function resize() {
      const w = wrap.clientWidth, h = wrap.clientHeight, k = Math.min(DPR(), 1.75);
      W = w; H = h; F = Math.min(h * 1.15, w * .62); cv.width = Math.round(w * k); cv.height = Math.round(h * k); ov.width = Math.round(w * DPR()); ov.height = Math.round(h * DPR());
      ctx.setTransform(DPR(), 0, 0, DPR(), 0, 0); kick();
    }
    new ResizeObserver(resize).observe(wrap);
    // interacción
    ov.addEventListener('pointerdown', e => { drag = { x: e.clientX, y: e.clientY, yaw: cam.tyaw, pitch: cam.tpitch, moved: 0 }; ov.setPointerCapture(e.pointerId); idle = 0; });
    ov.addEventListener('pointermove', e => {
      const r = ov.getBoundingClientRect(), mx = e.clientX - r.left, my = e.clientY - r.top;
      if (drag) { const dx = e.clientX - drag.x, dy = e.clientY - drag.y; drag.moved = Math.max(drag.moved, Math.abs(dx) + Math.abs(dy)); cam.tyaw = drag.yaw + dx * .006; cam.tpitch = clamp(drag.pitch + dy * .005, .12, 1.45); kick(); return; }
      hoverFleet = pickFleet(mx, my); hover = hoverFleet ? null : pickSystem(mx, my); ov.style.cursor = hover || hoverFleet ? 'pointer' : 'grab';
      if (hoverFleet) { const f = hoverFleet.f, k = f.kind === 'sighted' ? (MISSION_NAME[f.mission] || 'Flota') + ' de ' + (f.who || 'otro imperio') : MISSION_NAME[f.kind] || f.kind; tip.hidden = false; tip.textContent = k + ' · ' + [f.from.g, f.from.s, f.from.o === 16 ? '∞' : f.from.o].join(':') + ' → ' + [f.to.g, f.to.s, f.to.o === 16 ? '∞' : f.to.o].join(':') + (f.ships ? ' · ' + f.ships + ' naves' : '') + ' · pulsa para seguirla'; tip.style.left = mx + 14 + 'px'; tip.style.top = my + 10 + 'px'; }
      else if (hover) { tip.hidden = false; tip.textContent = GAL_NAMES[galaxy - 1] + ' · Sistema ' + hover.s + (hover.label ? ' · ' + hover.label : ''); tip.style.left = mx + 14 + 'px'; tip.style.top = my + 10 + 'px'; } else tip.hidden = true;
      kick();
    });
    ov.addEventListener('pointerup', e => { const d = drag; drag = null; if (d && d.moved < 5) { const r = ov.getBoundingClientRect(), mx = e.clientX - r.left, my = e.clientY - r.top, fl = pickFleet(mx, my);
      if (fl) { select(selected === fl.id ? null : fl.id); return; }
      const h = pickSystem(mx, my); if (h && cfg.onPick) cfg.onPick(galaxy, h.s); } });
    function pickFleet(mx, my) { let best = null, bd = 196; for (const h of hits) { const d = (h.x - mx) ** 2 + (h.y - my) ** 2; if (d < bd) { bd = d; best = h; } } return best; }
    function select(id, quiet) { selected = id; idle = 0; kick(); if (!quiet) window.dispatchEvent(new CustomEvent('nova:fleet-selected', { detail: { id } })); }
    // La lista «Flotas en vuelo» del portal pide enfocar un vuelo: cambia a su galaxia y lo selecciona.
    window.addEventListener('nova:fleet-focus', e => {
      const id = e.detail && e.detail.id, st = cfg.state(), f = (st.fleets || []).find(x => x.id === id); if (!f) return;
      const pos = fleetPos(normFleet(f), Date.now() + (st.offset || 0)), g = pos.stage === 'returning' ? (f.from.g) : (pos.stage === 'outbound' && pos.p < .5 ? f.from.g : f.to.g);
      pinned = g; if (g !== galaxy) build(g); cam.tdist = Math.max(cam.tdist, 2.35); cam.tpitch = clamp(cam.tpitch, .75, 1.05); select(id, true);
    });
    ov.addEventListener('pointerleave', () => { hover = null; hoverFleet = null; tip.hidden = true; });
    ov.addEventListener('wheel', e => { e.preventDefault(); cam.tdist = clamp(cam.tdist * Math.exp(e.deltaY * .0012), 1.15, 4); idle = 0; kick(); }, { passive: false });
    function pickSystem(mx, my) {
      let best = null, bd = 196;
      const st = cfg.state(); const own = new Map((st.own || []).filter(o => o.g === galaxy).map(o => [o.s, o]));
      for (let s = 1; s <= 1000; s++) { const q = project(systemPos(galaxy, s)); if (!q.ok) continue; const d = (q.x - mx) ** 2 + (q.y - my) ** 2; const w = own.has(s) ? d * .4 : d; if (w < bd) { bd = w; best = { s, label: own.has(s) ? 'Sistema propio' : '' }; } }
      return best;
    }
    let raf = 0; const kick = () => { if (!raf) raf = requestAnimationFrame(frame); };
    function frame(now) {
      raf = 0; if (!wrap.isConnected) return;
      const dt = Math.min(.1, (now - last) / 1000); last = now; idle += dt;
      const st = cfg.state();
      const want = pinned || st.focus || 1; if (want !== galaxy) build(want);
      if (!reduced() && !drag && idle > 4) cam.tyaw += dt * .02;
      const k = reduced() ? 1 : 1 - Math.pow(.001, dt);
      cam.yaw += (cam.tyaw - cam.yaw) * k; cam.pitch += (cam.tpitch - cam.pitch) * k; cam.dist += (cam.tdist - cam.dist) * k;
      gl.viewport(0, 0, cv.width, cv.height); gl.clearColor(.004, .008, .02, 1); gl.clear(gl.COLOR_BUFFER_BIT);
      gl.uniform2f(uRot, cam.yaw, cam.pitch); gl.uniform2f(uRes, W, H); gl.uniform1f(uDist, cam.dist); gl.uniform1f(uF, F); gl.uniform1f(uTime, reduced() ? 0 : now / 1000);
      gl.drawArrays(gl.POINTS, 0, count);
      overlay(st, now / 1000);
      const moving = Math.abs(cam.tyaw - cam.yaw) + Math.abs(cam.tpitch - cam.pitch) + Math.abs(cam.tdist - cam.dist) > 1e-4;
      if (!reduced() && !document.hidden) raf = requestAnimationFrame(frame); else if (moving) raf = requestAnimationFrame(frame);
    }
    function overlay(st, t) {
      ctx.clearRect(0, 0, W, H);
      const nowMs = Date.now() + (st.offset || 0);
      // núcleo luminoso
      const c0 = project([0, 0, 0]); if (c0.ok) { const rr = F / c0.d * .3, g0 = ctx.createRadialGradient(c0.x, c0.y, 0, c0.x, c0.y, rr); const cc = GAL_STYLE[galaxy - 1].core.map(v => v * 255 | 0); g0.addColorStop(0, `rgba(${cc},.55)`); g0.addColorStop(1, `rgba(${cc},0)`); ctx.globalCompositeOperation = 'lighter'; ctx.fillStyle = g0; ctx.fillRect(c0.x - rr, c0.y - rr, rr * 2, rr * 2); ctx.globalCompositeOperation = 'source-over'; }
      // sistema consultado
      if (st.view && st.view.g === galaxy) { const q = project(systemPos(galaxy, st.view.s)); if (q.ok) { ctx.strokeStyle = '#7fe7ff'; ctx.lineWidth = 1.2; const R = 9; ctx.beginPath(); for (const [a, b] of [[-R * 1.8, -R], [R, R * 1.8]]) { ctx.moveTo(q.x + a, q.y); ctx.lineTo(q.x + b, q.y); ctx.moveTo(q.x, q.y + a); ctx.lineTo(q.x, q.y + b); } ctx.stroke(); ctx.beginPath(); ctx.arc(q.x, q.y, R * .6, 0, 7); ctx.stroke(); } }
      // sistemas propios
      for (const o of st.own || []) { if (o.g !== galaxy) continue; const q = project(systemPos(o.g, o.s)); if (!q.ok) continue;
        const pulse = 1 + .15 * Math.sin(t * 2.2 + o.s); ctx.strokeStyle = '#ffd27a'; ctx.lineWidth = 1.5; ctx.beginPath(); ctx.arc(q.x, q.y, 6 * pulse, 0, 7); ctx.stroke();
        ctx.fillStyle = '#fff3d0'; ctx.beginPath(); ctx.arc(q.x, q.y, 2.2, 0, 7); ctx.fill();
        ctx.font = '600 11px system-ui'; ctx.fillStyle = '#ffe2a6'; ctx.shadowColor = '#000'; ctx.shadowBlur = 4; ctx.fillText((o.home ? '★ ' : '') + o.g + ':' + o.s + (o.moon ? ' ☾' : ''), q.x + 9, q.y - 7); ctx.shadowBlur = 0; }
      // flotas
      const labels = []; hits = [];
      const deep = (g, s, o) => { const P = systemPos(g, s); return o === 16 ? [P[0], P[1] + .045, P[2]] : P; };
      // Extremo en otra galaxia: fuera del disco, en la dirección del sistema remoto.
      const rim = P => { const r = Math.hypot(P[0], P[2]) || 1; return [P[0] / r * 1.3, .22, P[2] / r * 1.3]; };
      for (const raw of st.fleets || []) {
        if (!raw.from || !raw.to) continue;
        const f = normFleet(raw), pos = fleetPos(f, nowMs);
        const burstAt = pos.stage === 'done' ? (Number.isFinite(f.ret) ? f.ret : f.arrive) : (pos.stage !== 'outbound' && nowMs - f.arrive < 2500 ? f.arrive : NaN);
        const sameA = f.from.g === galaxy, sameB = f.to.g === galaxy; if (!sameA && !sameB) continue;
        const A = deep(f.from.g, f.from.s, f.from.o), B = deep(f.to.g, f.to.s, f.to.o);
        const P0 = sameA ? A : rim(A), P1 = sameB ? B : rim(B);
        const col = MISSION_COL[f.kind] || '#9fe8ff', hostile = f.kind === 'incoming', sel = selected === f.id;
        // destello de llegada (2,5 s)
        if (Number.isFinite(burstAt) && nowMs - burstAt >= 0 && nowMs - burstAt < 2500) {
          const k = (nowMs - burstAt) / 2500, q = project(pos.stage === 'done' && Number.isFinite(f.ret) ? P0 : P1);
          if (q.ok) { ctx.save(); ctx.globalCompositeOperation = 'lighter'; ctx.strokeStyle = col; ctx.globalAlpha = 1 - k; ctx.lineWidth = 2; ctx.beginPath(); ctx.arc(q.x, q.y, 4 + k * 26, 0, 7); ctx.stroke(); ctx.beginPath(); ctx.arc(q.x, q.y, 2 + k * 12, 0, 7); ctx.stroke(); ctx.restore(); }
        }
        if (pos.stage === 'done') continue;
        const back = pos.stage === 'returning', from = back ? P1 : P0, to = back ? P0 : P1;
        const len = Math.hypot(to[0] - from[0], to[2] - from[2]) + .05;
        const path = u => [from[0] + (to[0] - from[0]) * u, from[1] + (to[1] - from[1]) * u + Math.sin(Math.PI * u) * len * .22, from[2] + (to[2] - from[2]) * u];
        // ruta completa (discontinua)
        ctx.save(); ctx.strokeStyle = col; ctx.globalAlpha = sel ? .7 : .3; ctx.setLineDash([4, 5]); ctx.lineDashOffset = -t * 18; ctx.lineWidth = sel ? 1.8 : 1.1; ctx.beginPath();
        for (let i = 0; i <= 40; i++) { const q = project(path(i / 40)); i ? ctx.lineTo(q.x, q.y) : ctx.moveTo(q.x, q.y); } ctx.stroke(); ctx.restore();
        let h, ang = 0;
        if (pos.stage === 'holding') {
          // en destino: la flota orbita (expedición explorando, combate o descarga)
          const c = project(P1), a = t * 1.6 + (strHash(f.id) % 628) / 100, rx = 13, ry = 6;
          ctx.save(); ctx.strokeStyle = col; ctx.globalAlpha = .45; ctx.lineWidth = 1; ctx.beginPath(); ctx.ellipse(c.x, c.y, rx, ry, 0, 0, 7); ctx.stroke(); ctx.restore();
          h = { x: c.x + Math.cos(a) * rx, y: c.y + Math.sin(a) * ry, ok: c.ok }; ang = a + Math.PI / 2;
          if (f.kind === 'expedition') { ctx.save(); ctx.globalCompositeOperation = 'lighter'; const g2 = ctx.createRadialGradient(c.x, c.y, 0, c.x, c.y, 22); g2.addColorStop(0, 'rgba(94,224,255,.25)'); g2.addColorStop(1, 'rgba(94,224,255,0)'); ctx.fillStyle = g2; ctx.fillRect(c.x - 22, c.y - 22, 44, 44); ctx.restore(); }
        } else {
          const p = pos.p; h = project(path(p)); const q1 = project(path(Math.min(1, p + .01))), q0 = project(path(Math.max(0, p - .01)));
          ang = Math.atan2(q1.y - q0.y, q1.x - q0.x);
          // estela de motores: partículas que se desvanecen detrás de la nave
          ctx.save(); ctx.globalCompositeOperation = 'lighter'; ctx.fillStyle = col;
          for (let i = 1; i <= 14; i++) { const u = p - i * .011; if (u < 0) break; const q = project(path(u)), j = Math.sin(t * 9 + i * 1.7) * 1.4; ctx.globalAlpha = (1 - i / 15) * .75; ctx.beginPath(); ctx.arc(q.x + j, q.y - j, Math.max(.6, 2.4 - i * .13), 0, 7); ctx.fill(); }
          ctx.restore();
        }
        if (!h || !h.ok) continue;
        // halo + nave orientada (tamaño según el número de naves)
        const size = (hostile ? 7.5 : 6) * (1 + Math.min(.8, Math.log10(1 + (f.ships || 1)) * .22)) * (sel ? 1.25 : 1), pulse = 1 + .22 * Math.sin(t * (hostile ? 8 : 3));
        ctx.save(); ctx.globalCompositeOperation = 'lighter';
        const gr = ctx.createRadialGradient(h.x, h.y, 0, h.x, h.y, size * 2.6 * pulse); gr.addColorStop(0, col); gr.addColorStop(1, 'rgba(0,0,0,0)'); ctx.globalAlpha = hostile ? .9 : .6; ctx.fillStyle = gr; ctx.fillRect(h.x - size * 3, h.y - size * 3, size * 6, size * 6); ctx.restore();
        ctx.save(); ctx.translate(h.x, h.y); ctx.rotate(ang); ctx.fillStyle = '#f4fbff'; ctx.strokeStyle = col; ctx.lineWidth = 1.4;
        ctx.beginPath(); ctx.moveTo(size, 0); ctx.lineTo(-size * .75, size * .62); ctx.lineTo(-size * .35, 0); ctx.lineTo(-size * .75, -size * .62); ctx.closePath(); ctx.fill(); ctx.stroke();
        if (f.ships > 9) { ctx.globalAlpha = .7; for (const [dx, dy] of [[-size * 1.4, size * .9], [-size * 1.4, -size * .9]]) { ctx.beginPath(); ctx.moveTo(dx + size * .5, dy); ctx.lineTo(dx - size * .3, dy + size * .3); ctx.lineTo(dx - size * .3, dy - size * .3); ctx.closePath(); ctx.fill(); } }
        ctx.restore();
        if (sel) { ctx.save(); ctx.strokeStyle = '#ffffff'; ctx.globalAlpha = .9; ctx.lineWidth = 1.2; ctx.setLineDash([3, 3]); ctx.lineDashOffset = t * 10; ctx.beginPath(); ctx.arc(h.x, h.y, size * 2.2, 0, 7); ctx.stroke(); ctx.restore(); }
        hits.push({ id: f.id, x: h.x, y: h.y, f, pos });
        const name = f.kind === 'sighted' ? (MISSION_NAME[f.mission] || 'Flota') + ' · ' + (f.who || '?') : (MISSION_NAME[f.kind] || f.kind);
        const arrow = pos.stage === 'holding' ? (f.kind === 'expedition' ? ' ✧ explorando ' : ' ◎ en destino ') : pos.stage === 'returning' ? ' ↩ ' : ' → ';
        labels.push({ x: h.x, y: h.y, col, text: name + arrow + clock(Math.max(0, Math.round(pos.left / 1000))) + (f.ships ? ' · ' + f.ships + ' naves' : '') });
        if (!sameA || !sameB) labels.push({ x: h.x, y: h.y + 14, col: '#9fb6c9', text: '↔ Galaxia ' + (sameA ? f.to.g : f.from.g) });
      }
      ctx.font = '600 11px system-ui'; ctx.lineJoin = 'round';
      const placed = [];
      for (const l of labels.sort((a, b) => a.y - b.y)) {
        let y = l.y + 4; const w = ctx.measureText(l.text).width;
        for (let k = 0; k < 8 && placed.some(p => Math.abs(p.y - y) < 13 && l.x + 10 < p.x + p.w && l.x + 10 + w > p.x); k++) y += 13;
        placed.push({ x: l.x + 10, y, w });
        if (Math.abs(y - l.y - 4) > 2) { ctx.strokeStyle = l.col; ctx.globalAlpha = .5; ctx.beginPath(); ctx.moveTo(l.x, l.y); ctx.lineTo(l.x + 9, y - 4); ctx.stroke(); ctx.globalAlpha = 1; }
        ctx.lineWidth = 3; ctx.strokeStyle = '#000c'; ctx.strokeText(l.text, l.x + 10, y); ctx.fillStyle = l.col; ctx.fillText(l.text, l.x + 10, y);
      }
      ctx.shadowBlur = 0;
      if (hover) { const q = project(systemPos(galaxy, hover.s)); ctx.strokeStyle = '#ffffff'; ctx.lineWidth = 1; ctx.beginPath(); ctx.arc(q.x, q.y, 7, 0, 7); ctx.stroke(); }
      const live = (st.fleets || []).filter(f => fleetPos(normFleet(f), nowMs).stage !== 'done'), nFleets = live.length, nHost = live.filter(f => f.kind === 'incoming').length;
      hud.innerHTML = '';
      const h1 = document.createElement('strong'); h1.textContent = GAL_NAMES[galaxy - 1];
      const p1 = document.createElement('span'); p1.textContent = nFleets ? nFleets + (nFleets === 1 ? ' flota en vuelo' : ' flotas en vuelo') + (nHost ? ' · ' + nHost + ' hostil' + (nHost > 1 ? 'es' : '') : '') : 'Sin flotas en vuelo';
      if (nHost) p1.className = 'fx-hostile';
      hud.append(h1, p1);
      const sf = selected && (st.fleets || []).find(x => x.id === selected);
      if (sf) {
        const f = normFleet(sf), pos = fleetPos(f, nowMs), card = document.createElement('div'); card.className = 'fx-fleet-card'; card.style.borderColor = MISSION_COL[f.kind] || '#9fe8ff';
        const c = x => [x.g, x.s, x.o === 16 ? '∞' : x.o].join(':');
        const title = f.kind === 'sighted' ? (MISSION_NAME[f.mission] || 'Flota') + ' de ' + (f.who || 'otro imperio') : (MISSION_NAME[f.kind] || f.kind);
        const stage = { outbound: 'En camino', holding: f.kind === 'expedition' ? 'Explorando el espacio profundo' : 'En destino', returning: 'Regresando', done: 'Completada' }[pos.stage];
        const t1 = document.createElement('strong'); t1.textContent = title;
        const t2 = document.createElement('span'); t2.textContent = c(f.from) + ' → ' + c(f.to) + (f.ships ? ' · ' + f.ships + ' naves' : '');
        const t3 = document.createElement('span'); t3.textContent = stage + ' · ' + clock(Math.max(0, Math.round(pos.left / 1000)));
        const bar = document.createElement('i'); bar.className = 'fx-fleet-bar'; bar.style.setProperty('--p', String(pos.stage === 'holding' ? 1 : pos.p)); bar.style.background = MISSION_COL[f.kind] || '#9fe8ff';
        card.append(t1, t2, t3, bar); hud.append(card);
      } else if (selected) { selected = null; }
    }
    resize(); build(cfg.state().focus || 1);
    return { kick, wrap, cfg };
  }
  const clock = sec => { const h = Math.floor(sec / 3600), m = Math.floor(sec / 60) % 60, s2 = sec % 60; return (h ? h + ':' + String(m).padStart(2, '0') : m) + ':' + String(s2).padStart(2, '0'); };

  // Alerta de flota hostil entrante (barra fija + viñeta roja + alarma si el sonido está activo)
  const Alert = {
    el: null, list: [], offset: 0, timer: 0, seen: new Set(),
    set(list, offset) {
      this.list = (list || []).filter(x => x && x.arrive_at); this.offset = offset || 0;
      if (!this.list.length) { this.el && this.el.remove(); this.el = null; root.classList.remove('fx-red-alert'); clearInterval(this.timer); this.timer = 0; return; }
      if (!this.el) { this.el = document.createElement('div'); this.el.className = 'fx-alert'; this.el.setAttribute('role', 'alert'); document.body.appendChild(this.el); }
      root.classList.add('fx-red-alert');
      for (const x of this.list) { const k = x.arrive_at + x.target_id; if (!this.seen.has(k)) { this.seen.add(k); Sound.alarm(); } }
      this.tick(); if (!this.timer) this.timer = setInterval(() => this.tick(), 1000);
    },
    tick() {
      if (!this.el) return;
      const now = Date.now() + this.offset, next = [...this.list].sort((a, b) => Date.parse(a.arrive_at) - Date.parse(b.arrive_at))[0];
      const left = Math.max(0, Math.round((Date.parse(next.arrive_at) - now) / 1000)), t = next.target || {}, o = next.origin || {};
      this.el.textContent = '⚠ ' + (next.conquest ? 'Intento de conquista' : 'Flota hostil') + ' en camino · ' + (next.ships ? next.ships + ' naves · ' : '') + 'desde ' + [o.galaxy, o.system, o.orbit].join(':') + ' hacia ' + [t.galaxy, t.system, t.orbit].join(':') + ' · llegada en ' + clock(left) + (this.list.length > 1 ? ' · +' + (this.list.length - 1) + ' más' : '');
    }
  };

  function readFleetState() {
    // Cliente online: datos publicados por app.mjs en data-fx-fleets
    const raw = document.body.dataset.fxFleets;
    if (raw) {
      if (raw !== readFleetState._raw) { readFleetState._raw = raw; try { readFleetState._val = JSON.parse(raw); } catch { readFleetState._val = null; } }
      const d = readFleetState._val || {}; const vg = +($('galaxy') || {}).value, vs = +($('system') || {}).value;
      const home = (d.own || []).find(o => o.home) || (d.own || [])[0];
      return { offset: d.offset || 0, own: d.own || [], fleets: d.fleets || [], view: vg && vs ? { g: vg, s: vs } : null, focus: vg || (home && home.g) || 1 };
    }
    // Demo local
    const s = G('s'); if (!s) return { own: [], fleets: [] };
    const k = key => { const [a, b, c] = String(key).split(':').map(Number); return { g: a + 1, s: b + 1, o: c + 1 }; };
    const own = (s.colonies || []).map((c, i) => ({ ...k(c), home: i === 0 }));
    const fleets = [];
    for (const m of s.missions || []) { if (m.phase === 'done' || !m.from || !m.to) continue; fleets.push({ kind: m.kind, phase: m.phase, from: k(m.from), to: k(m.to), arrive: m.arrive, ret: m.returnAt }); }
    for (const f of s.flights || []) { const dur = Math.max(30000, f.end - (f.start || f.end - 60000)); fleets.push({ kind: 'colonize', phase: 'outbound', from: k(s.colonies[0]), to: k(f.k), arrive: f.end, ret: f.end + dur }); }
    const gg = G('g'), ss = G('sys');
    return { offset: 0, own, fleets, view: gg !== undefined ? { g: gg + 1, s: ss + 1 } : null, focus: gg !== undefined ? gg + 1 : 1 };
  }

  function fleetEnhance() {
    // Online: el mapa va dentro del panel de cartografía; demo: en la pestaña Galaxia
    let host = null, onPick = null;
    const panel = $('galactic-panel');
    if (panel && document.body.dataset.fxFleets && !panel.querySelector('.fx-galaxy')) {
      host = document.createElement('div'); host.className = 'fx-galaxy-host'; panel.querySelector('h2').after(host);
      onPick = (g, s) => { $('galaxy').value = g; $('system').value = s; const f = $('sector-search'); f.requestSubmit ? f.requestSubmit() : f.submit(); };
    }
    const view = $('view');
    if (!host && view && G('tab') === 'Galaxia' && !view.querySelector('.fx-galaxy')) {
      host = document.createElement('section'); host.className = 'panel fx-galaxy-host';
      const h = document.createElement('h3'); h.textContent = 'Vista galáctica · flotas en vuelo'; host.append(h);
      const firstMap = view.querySelector('.map'); (firstMap || view.firstChild) ? view.insertBefore(host, firstMap || view.firstChild.nextSibling) : view.append(host);
      onPick = (g, s) => { try { (0, eval)('g=' + (g - 1) + ';sys=' + (s - 1) + ';resetMap();render()'); } catch { } };
    }
    if (host) {
      const inst = fleetEnhance.inst;
      if (inst) { inst.cfg.onPick = onPick; host.append(inst.wrap); inst.kick(); }
      else fleetEnhance.inst = galaxyView(host, { state: readFleetState, onPick });
    }
    const raw = document.body.dataset.fxFleets;
    if (raw) { const d = readFleetState() && readFleetState._val; Alert.set(d && d.incoming, d && d.offset); }
  }

  // ------------------------------------------------------------------ Orchestration
  let queued = false;
  function sync() {
    queued = false;
    const ck = $('reference-cockpit');
    if (ck && !ck.hidden && ck.offsetWidth) { cockpitLayers(); Live.attach(ck, 'cockpit'); }
    else {
      const hd = document.querySelector('#view .planetHD');
      if (hd && hd.offsetWidth) Live.attach(hd, 'panel'); else Live.detach();
    }
    const solar = $('solarArt'); if (solar && !solar.classList.contains('fx-solar')) solarSystem(solar);
    onlineEnhance();
    try { fleetEnhance(); } catch (e) { console.warn('[nova-fx] galaxy', e); }
    enhanceOrbs(); enhanceMaps(); enhanceUnitTiles(); viewTransition();
  }
  const schedule = () => { if (!queued) { queued = true; queueMicrotask(sync); } };

  function boot() {
    root.classList.add('fx-on');
    const spaceOk = Space.init();
    if (!spaceOk) root.classList.add('fx-nogl');
    grain(); soundUI(); tilt(); prologueButton(); if (!(GAME() && prologue(false))) intro();
    const view = $('view');
    if (view) new MutationObserver(schedule).observe(view, { childList: true });
    new MutationObserver(schedule).observe(document.body, { attributes: true, attributeFilter: ['data-fx-fleets'] });
    for (const id of ['world', 'sector-results']) { const el = $(id); if (el) new MutationObserver(schedule).observe(el, { childList: true }); }
    const ck = $('reference-cockpit');
    if (ck) new MutationObserver(schedule).observe(ck, { attributes: true, attributeFilter: ['hidden'] });
    addEventListener('resize', () => { if (Live.host) Live.place(); schedule(); });
    document.addEventListener('visibilitychange', () => { if (!document.hidden && Live.host) Live.kick(); });
    MQ.addEventListener?.('change', () => { if (Live.host) Live.kick(); });
    // .planetHD images change layout when they decode
    document.addEventListener('load', e => { if (e.target.closest && e.target.closest('.planetHD') && Live.mode === 'panel') Live.place(); }, true);
    schedule();
  }
  window.NovaFX = { Space, Live, Sound, planetSprite, sync: schedule, prologue };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', boot); else boot();
})();
