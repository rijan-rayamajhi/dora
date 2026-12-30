// Dora: a small fuzzy creature, modelled and animated in code. One unit = its height.
import * as THREE from 'three';
import {RoundedBoxGeometry} from 'three/examples/jsm/geometries/RoundedBoxGeometry.js';
const COATS={
  midnight:{tip:'#6a6cf0',root:'#1d1b5c',face:'#e6e4ff',rim:'#8fe6ff'},
  snow:{tip:'#f3f5ff',root:'#9aa5d4',face:'#ffe9dc',rim:'#ffffff'},
  coral:{tip:'#ff8d73',root:'#a83248',face:'#ffeadb',rim:'#ffd9a8'}};
const gl=new THREE.WebGLRenderer({canvas:document.getElementById('c'),alpha:true,antialias:true});
gl.setClearColor(0,0);gl.setPixelRatio(Math.min(devicePixelRatio*1.5,4));
const scene=new THREE.Scene(),cam=new THREE.PerspectiveCamera(16,1,.1,50);
scene.add(new THREE.HemisphereLight(0xffffff,0x7078b0,2.2));const sun=new THREE.DirectionalLight(0xffffff,2);sun.position.set(-1,2,3);scene.add(sun);

const U={blush:{value:0},t:{value:0},head:{value:new THREE.Vector2()},screen:{value:0},tip:{value:new THREE.Color()},root:{value:new THREE.Color()},face:{value:new THREE.Color()},rim:{value:new THREE.Color()}};
const vs=`attribute float aH;uniform float t,len,body;uniform vec2 head;varying vec3 vP,vN;varying float vH,vF;varying vec3 wP;
void main(){vec3 p=position,n=normal;vP=p;vH=aH;
 vec2 e=(p.xy-vec2(0.,.735))/vec2(.215,.15);vF=body*step(0.,p.z)*smoothstep(1.15,.8,length(e));
 float L=len*(1.-.86*vF);vec3 q=p+n*L*aH;q.y-=.3*L*aH*aH;q.x+=sin(t*1.7+p.y*7.)*.005*aH*aH*(1.-vF);
 float w=body*smoothstep(.46,.66,p.y);float a=head.x*w,b=head.y*w;q.y-=.55;
 mat3 Y=mat3(cos(a),0,-sin(a),0,1,0,sin(a),0,cos(a)),X=mat3(1,0,0,0,cos(b),sin(b),0,-sin(b),cos(b));q=Y*X*q;n=Y*X*n;q.y+=.55;
 vN=normalize(mat3(modelMatrix)*n);vec4 wp=modelMatrix*vec4(q,1.);wP=wp.xyz;gl_Position=projectionMatrix*viewMatrix*wp;}`;
const fs=`precision highp float;uniform vec3 tip,root,face,rim;uniform float screen,body,kind,blush;varying vec3 wP;varying vec3 vP,vN;varying float vH,vF;
vec3 h3(vec3 p){p=vec3(dot(p,vec3(127.1,311.7,74.7)),dot(p,vec3(269.5,183.3,246.1)),dot(p,vec3(113.5,271.9,124.6)));return fract(sin(p)*43758.5453);}
void main(){vec3 g=vP*74.,id=floor(g),r=h3(id);float d=length(fract(g)-.5-(r-.5)*.5),sl=.55+.45*r.x;
 if(vH>0.&&d>.62*(1.-vH/sl))discard;
 float mot=sin(vP.x*17.+sin(vP.y*13.))*sin(vP.y*19.+vP.z*11.);
 vec3 c=mix(root,tip,.14+.86*vH)*(.84+.26*r.y+.05*mot);c+=(face-c)*.34*smoothstep(.72,1.,vH)*step(.45,r.z);
 vec3 pink=vec3(1.,.6,.72);
 if(kind>1.5&&kind<2.5){float e=smoothstep(1.,.55,length((vP.xy-vec2(0.,.042))/vec2(.044,.048)))*step(0.,vP.z);c=mix(c,pink*(.82+.18*vH),e*.85);}
 if(kind>2.5&&kind<3.5)c=mix(c,face,.6*smoothstep(-.135,-.2,vP.y));
 if(kind>3.5){float f=step(0.,vP.z);c=mix(c,face,.35*smoothstep(.03,.12,vP.z));float t1=length(vP.xy-vec2(0.,.026)),t2=length(vec2(abs(vP.x)-.036,vP.y-.017)),m=length((vP.xy-vec2(0.,-.016))/vec2(1.5,1.));c=mix(c,pink,f*max(max(smoothstep(.016,.009,t1),smoothstep(.016,.009,t2)),smoothstep(.023,.014,m)));}
 float belly=body*step(0.,vP.z)*smoothstep(1.,.3,length((vP.xy-vec2(0.,.27))/vec2(.24,.23)));c=mix(c,mix(c,face,.3),belly);
 c=mix(c,face*(.9+.1*vH),vF);
 vec2 k=vec2(abs(vP.x)-.142,vP.y-.682);c=mix(c,vec3(1.,.47,.6),body*step(0.,vP.z)*(.75+.2*blush)*smoothstep(1.,.25,length(k/(vec2(.052,.036)*(1.+.18*blush)))));
 vec3 N=normalize(vN);float l=.62+.45*max(0.,dot(N,normalize(vec3(-.45,.8,.65))));c*=mix(l,1.04,.75*vF);
 c+=rim*pow(1.-max(0.,N.z),2.6)*.5*(.4+.6*vH);
 c+=screen*vec3(.25,.6,1.)*max(0.,N.z)*.24*exp(-pow((wP.y-.4)*3.4,2.))*exp(-wP.x*wP.x*9.);
 gl_FragColor=vec4(c,1.);}`;
const SH=30;
function fur(geo,len,body=0,kind=body){const g=new THREE.InstancedBufferGeometry();g.index=geo.index;g.setAttribute('position',geo.attributes.position);g.setAttribute('normal',geo.attributes.normal);g.instanceCount=SH;
  g.setAttribute('aH',new THREE.InstancedBufferAttribute(new Float32Array(SH).map((_,i)=>i/(SH-1)),1));
  const m=new THREE.Mesh(g,new THREE.ShaderMaterial({vertexShader:vs,fragmentShader:fs,uniforms:{...U,len:{value:len},body:{value:body},kind:{value:kind}}}));m.frustumCulled=false;return m}

const pet=new THREE.Group(),squash=new THREE.Group();scene.add(pet);pet.add(squash);
const SX=1.16,SZ=1;
const prof=new THREE.CatmullRomCurve3([[0,.03],[.16,.035],[.265,.1],[.31,.23],[.3,.38],[.262,.5],[.25,.6],[.268,.72],[.236,.84],[.15,.945],[0,.99]].map(p=>new THREE.Vector3(p[0],p[1],0)),false,'centripetal').getPoints(70);
const lathe=new THREE.LatheGeometry(prof.map(p=>new THREE.Vector2(Math.max(0,p.x),p.y)),72);lathe.scale(SX,1,SZ);lathe.computeVertexNormals();
{// weld the lathe seam so the fur has no visible line
 const n=lathe.attributes.normal,R=71;for(let j=0;j<71;j++){const a=j,b=72*71+j;if(b<n.count){const v=[n.getX(a)+n.getX(b),n.getY(a)+n.getY(b),n.getZ(a)+n.getZ(b)],l=Math.hypot(...v)||1;n.setXYZ(a,v[0]/l,v[1]/l,v[2]/l);n.setXYZ(b,v[0]/l,v[1]/l,v[2]/l)}}}
squash.add(fur(lathe,.06,1));
const rad=y=>{let b=prof[0];for(const p of prof)if(Math.abs(p.y-y)<Math.abs(b.y-y)&&p.x>.02)b=p;return b.x},front=(x,y)=>SZ*Math.sqrt(Math.max(0,rad(y)**2-(x/SX)**2));
// limbs
const arms=[-1,1].map(s=>{const g=new THREE.Group(),c=new THREE.CapsuleGeometry(.056,.13,10,28);c.translate(0,-.09,0);g.add(fur(c,.045,0,3));g.position.set(s*.285,.47,.05);squash.add(g);return g});
const feet=[-1,1].map(s=>{const c=new THREE.SphereGeometry(1,32,20);c.scale(.1,.06,.13);const m=fur(c,.03,0,4);m.position.set(s*.14,.045,.09);pet.add(m);return m});
// head parts turn with the fur
const head=new THREE.Group();head.position.y=.55;squash.add(head);const at=(o,x,y,z)=>{o.position.set(x,y-.55,z);head.add(o);return o};
const ears=[-1,1].map(s=>{const g=new THREE.Group(),c=new THREE.SphereGeometry(1,28,18);c.scale(.07,.075,.045);c.translate(0,.045,0);g.add(fur(c,.032,0,2));return at(g,s*.195,.885,-.01)});
const tuft=new THREE.Group();for(const [x,a,l] of[[-.02,.5,.07],[.012,-.05,.095],[.035,-.6,.065]]){const c=new THREE.SphereGeometry(1,16,14);c.scale(.021,l*.55,.021);c.translate(0,l*.42,0);const m=fur(c,.011);m.position.x=x;m.rotation.z=a;tuft.add(m)}at(tuft,0,.985,.02);
const tail=(()=>{const c=new THREE.SphereGeometry(.075,26,18),g=new THREE.Group(),m=fur(c,.05);m.position.set(.13,0,0);g.add(m);g.position.set(.27,.13,-.12);squash.add(g);return g})();
const ink=new THREE.MeshStandardMaterial({color:0x120f26,roughness:.25}),white=new THREE.MeshBasicMaterial({color:0xffffff}),line=new THREE.MeshBasicMaterial({color:0x17132e});
const EX=.098,EY=.755,eyes=[-1,1].map(s=>{const g=new THREE.Group(),b=new THREE.Mesh(new THREE.SphereGeometry(.034,28,20),ink);b.scale.set(1,1.18,.6);const h=new THREE.Mesh(new THREE.SphereGeometry(.0115,14,10),white);h.position.set(-.01,.015,.02);const h2=new THREE.Mesh(new THREE.SphereGeometry(.0055,10,8),white);h2.position.set(.012,-.013,.021);const ir=new THREE.Mesh(new THREE.SphereGeometry(.0265,24,16,0,Math.PI*2,Math.PI*.56,Math.PI*.34),new THREE.MeshBasicMaterial({color:0x5c55e8,transparent:true,opacity:.75}));ir.scale.set(1,1.18,.75);ir.position.z=.0035;g.add(b,ir,h,h2);return at(g,s*EX,EY,front(EX,EY)+.012)});
const arc=(r,w,up,a=Math.PI*.8)=>{const m=new THREE.Mesh(new THREE.TorusGeometry(r,w,10,28,a),line);m.rotation.z=(up?0:Math.PI)+(Math.PI-a)/2;const g=new THREE.Group();g.add(m);return g};
const shut=[-1,1].map(s=>at(arc(.03,.0075,false),s*EX,EY+.005,front(EX,EY)+.02)),happy=[-1,1].map(s=>at(arc(.032,.0085,true),s*EX,EY-.012,front(EX,EY)+.02));
const browM=new THREE.MeshBasicMaterial({color:0x3a3578,transparent:true,opacity:.6}),brows=[-1,1].map(s=>{const m=new THREE.Mesh(new THREE.CapsuleGeometry(.0045,.024,6,10),browM);m.rotation.z=Math.PI/2;const g=new THREE.Group();g.add(m);return at(g,s*(EX+.004),EY+.066,front(EX,EY+.06)+.022)});
const smile=at(arc(.027,.0068,false,Math.PI*.75),0,.71,front(0,.69)+.018);
const mouth=at(new THREE.Mesh(new THREE.SphereGeometry(1,24,16),new THREE.MeshBasicMaterial({color:0x5a1838})),0,.69,front(0,.69)+.008);
const tongue=new THREE.Mesh(new THREE.SphereGeometry(.62,18,12),new THREE.MeshBasicMaterial({color:0xff7f9d}));tongue.position.set(0,-.62,.62);tongue.scale.set(1,.7,.5);mouth.add(tongue);
// tiny laptop for work
const lap=new THREE.Group(),shell=new THREE.MeshStandardMaterial({color:0x9aa3c8,roughness:.5,metalness:.1});
const lid=new THREE.Mesh(new RoundedBoxGeometry(.36,.225,.016,4,.007),shell);lid.position.set(0,.125,.07);lid.rotation.x=.22;const base=new THREE.Mesh(new RoundedBoxGeometry(.37,.016,.2,4,.007),shell);base.position.set(0,.012,-.03);
const dot=new THREE.Mesh(new THREE.RingGeometry(.013,.021,30),new THREE.MeshBasicMaterial({color:0x5fe3ff}));dot.position.set(0,0,.009);lid.add(dot);
// soft contact shadow and sleepy z's
const tex=(n,f)=>{const c=document.createElement('canvas');c.width=c.height=n;f(c.getContext('2d'),n);const t=new THREE.CanvasTexture(c);t.colorSpace=THREE.SRGBColorSpace;return t};
const shade=new THREE.Mesh(new THREE.PlaneGeometry(.86,.15),new THREE.MeshBasicMaterial({transparent:true,depthWrite:false,map:tex(128,(x,n)=>{const g=x.createRadialGradient(n/2,n/2,0,n/2,n/2,n/2);g.addColorStop(0,'rgba(8,6,30,.5)');g.addColorStop(1,'rgba(8,6,30,0)');x.fillStyle=g;x.fillRect(0,0,n,n)})}));shade.position.set(0,.005,-.35);scene.add(shade);
const zs=[0,1].map(()=>{const m=new THREE.Sprite(new THREE.SpriteMaterial({transparent:true,depthWrite:false,map:tex(64,(x,n)=>{x.font='800 50px -apple-system,sans-serif';x.textAlign='center';x.textBaseline='middle';x.lineWidth=7;x.strokeStyle='#2a2870';x.strokeText('z',n/2,n/2);x.fillStyle='#e6e4ff';x.fillText('z',n/2,n/2)})}));scene.add(m);return m});
lap.add(lid,base);lap.position.set(0,.085,.36);pet.add(lap);

let mood='idle',since=0,T=0,level=0,kick=0,talking=false,look=[0,0],eye=[0,0],blink=2;
const w={sleep:0,think:0,work:0,ask:0,done:0,listen:0,wave:0,talk:0};
const f={happy:0,excited:0,playful:0,gentle:0};let feeling='calm',felt=0;
function setFeel(m){if(m!==feeling){feeling=m;felt=T}}
function setMood(m){mood=m;since=T}
function setCoat(n){const c=COATS[n];if(!c)return;for(const k in c)U[k].value.set(c[k]).convertLinearToSRGB();window.webkit?.messageHandlers?.edith?.postMessage('ready:'+n);document.title='ready:'+n}
function fit(){const W=innerWidth,H=innerHeight;gl.setSize(W,H,false);cam.aspect=W/H;const h=1.55,d=h/2/Math.tan(cam.fov*Math.PI/360);cam.position.set(0,.7+.35,d);cam.lookAt(0,.7,0);cam.updateProjectionMatrix()}
addEventListener('resize',fit);fit();
function step(dt){
  T+=dt;U.t.value=T;const k=1-Math.exp(-dt*8),S=Math.sin;
  for(const m in w)w[m]+=((mood===m?1:0)-w[m])*k;
  for(const m in f)f[m]+=((feeling===m?1:0)-f[m])*(1-Math.exp(-dt*5));
  const joy=Math.min(1,f.happy+f.excited+f.playful*.6);U.blush.value=Math.min(1,joy+.4*f.gentle);
  if((mood==='wave'||mood==='done')&&T-since>3)setMood('idle');
  for(const i of[0,1])eye[i]+=(look[i]-eye[i])*k;
  kick*=Math.exp(-dt*7);const syl=Math.abs(S(T*8.3)*S(T*3.1+1))*.75+.15;level+=((talking?Math.min(1,syl+kick*.3):0)-level)*(1-Math.exp(-dt*18));
  U.screen.value=w.work*(.85+.15*S(T*3.3));
  blink-=dt;if(blink<-.12)blink=1.8+Math.random()*3.5;
  const sl=w.sleep,aw=1-sl,wv=Math.max(w.wave,w.ask),hop=Math.max(w.done,f.excited*.45)*Math.abs(S(T*6.5));
  pet.position.y=hop*.16;pet.rotation.z=S(T*1.1)*.02+w.ask*.07-w.listen*.07+w.think*S(T*1.8)*.05+f.gentle*.055-f.playful*(.06+.02*S(T*2.6))+f.happy*.02*S(T*3.2);
  const br=S(T*(sl>.5?1.4:2.3))*(.012+.014*sl)+level*.045-w.done*(1-Math.min(1,hop*3))*.07-sl*.1;squash.scale.set(1-br*.6,1+br,1-br*.6);
  const yaw=(eye[0]*.55*aw)*(1-w.work*.8)+w.think*.3*S(T*.9),pit=(-eye[1]*.28*aw)*(1-w.work)+sl*.2-w.think*.2+w.work*.2+level*.05*S(T*7)+f.gentle*.07;
  U.head.value.set(yaw,pit);head.rotation.set(pit,yaw,0,'YXZ');
  arms.forEach((a,i)=>{const s=i?1:-1,right=i?1:0;let z=.32+.05*S(T*2.3+i),x=-.05;
    z+=level*(.35+.35*S(T*5+i*2));z+=w.done*(2.3+.2*S(T*13)-z);z+=f.excited*(1.1+.25*S(T*11+i*2))+f.happy*.18-f.gentle*.1;if(right)z+=wv*(2.45+.35*S(T*10)-z);
    x+=w.work*(-1.05+.22*S(T*17+i*3));z+=w.work*(-.28-z);if(!right){x-=w.think*1.9;z-=w.think*.95}
    a.rotation.set(x,0,s*z)});
  ears.forEach((e,i)=>{const s=i?1:-1;e.rotation.z=-s*(.38+.25*sl-.3*w.listen)+S(T*9)*.05*w.listen+.04*S(T*1.9+i)-s*level*.12;e.scale.setScalar(1+.15*w.listen)});
  const c=sl>.5,hp=(w.done>.5||(f.excited>.5&&T-felt<1.4))&&!c,wink=!c&&!hp&&f.playful>.5&&(T-felt)%3.4<.55;eyes.forEach(e=>{e.scale.set(1+.1*w.listen+.07*f.excited,blink<0?.1:(1+.1*w.listen+.09*f.excited)*(1-.16*f.happy-.14*f.gentle),1);});eyes.forEach((e,i)=>{e.visible=!c&&!hp&&!(wink&&i===1)});
  shut.forEach(e=>e.visible=c);happy.forEach((e,i)=>e.visible=hp||(wink&&i===1));
  brows.forEach((b,i)=>{const s=i?1:-1;b.visible=!c;b.position.y=EY+.066-.55+.014*w.listen+.012*w.done+(i?.012:-.002)*w.think+.006*level+.01*joy+(i?.012:0)*f.playful;b.rotation.z=s*(-.1+.28*w.ask+.12*w.listen-.16*w.work-.34*f.gentle)});
  tail.rotation.z=.12+.1*S(T*2)+Math.min(1,w.done+w.wave*.6+f.excited*.8+f.happy*.4)*.35*S(T*15);tuft.rotation.z=.07*S(T*2.1)-yaw*.25+level*.1*S(T*9);
  shade.scale.setScalar(1-hop*.35);shade.material.opacity=1-hop*.55;
  zs.forEach((z,i)=>{const f=(T*.32+i*.5)%1;z.material.opacity=sl*Math.sin(f*Math.PI);z.position.set(.34+f*.13+.02*S(T*2+i),.86+f*.36,.3);z.scale.setScalar(.09+f*.07)});
  const op=level>.18;mouth.visible=op;smile.visible=!op;smile.scale.setScalar(1+.22*joy-.12*f.gentle);mouth.scale.set(.02+.008*level,.008+.03*level,.012);
  lap.visible=w.work>.03;lap.scale.setScalar(Math.max(.001,w.work));
  window.musicStep?.(dt); // music.js: her expressions for "what song is this?"
  gl.render(scene,cam);
}
let last=performance.now();// fewer frames when nothing is happening, to save battery
const pace=()=>window.musicOn?14:mood==='sleep'?125:mood==='idle'&&!talking&&feeling==='calm'&&T-since>1.5?(Math.abs(look[0]-eye[0])+Math.abs(look[1]-eye[1])>.02||blink<.06?30:66):14;
const next=()=>{const g=pace();g>40?setTimeout(()=>requestAnimationFrame(loop),g-4):requestAnimationFrame(loop)};
const loop=n=>{const g=pace();if(g<40&&n-last<g){next();return}const dt=Math.min(.16,(n-last)/1000);last=n;step(dt);next()};
// what music.js moves
window.parts={pet:pet,squash:squash,head:head,arms:arms,feet:feet,ears:ears,tuft:tuft,tail:tail,eyes:eyes,shut:shut,happy:happy,brows:brows,smile:smile,mouth:mouth,shade:shade,U:U,scene:scene,front:front,put:at,tex:tex,Group:THREE.Group,Mesh:THREE.Mesh,Paint:THREE.MeshBasicMaterial,Solid:THREE.MeshStandardMaterial,Plane:THREE.PlaneGeometry,Sprite:THREE.Sprite,SpritePaint:THREE.SpriteMaterial};
window.edith={load:setCoat,mood:setMood,feel:setFeel,talk:v=>{talking=v},look:(x,y)=>{look=[x,y]},kick:()=>{kick=1}};
requestAnimationFrame(loop);
if(window.webkit?.messageHandlers?.edith)setCoat('midnight');
