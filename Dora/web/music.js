// Dora's expressions for music and for exploring. Each one gives targets for a moment `b` of the beat; they are blended, so she moves softly from one to the next.
(()=>{
const P=parts,S=Math.sin,C=Math.cos,PI=Math.PI,calm=matchMedia('(prefers-reduced-motion:reduce)').matches?.3:1;
const beat01=b=>Math.pow(Math.abs(C(PI*b)),3);            // 1 on the beat, 0 between two beats
// a: arms [forward, outward] left and right · roll, pit, yaw: body and head · hop · ear, brow, tilt · look
const X={
 ears:b=>({a:[[-.05,.3],[-.35,2.75+.05*S(b*PI)]],roll:-.13+.015*S(b*PI),pit:.02,yaw:.34,ear:.55,brow:.018,tilt:.1,eye:1.16,blush:.25,notes:.5,smile:.8}),
 bop:b=>({a:[[-.05,.42+.1*beat01(b)],[-.05,.42+.1*beat01(b+.5)]],roll:.035*S(b*PI),pit:-.05+.2*beat01(b),yaw:.12*S(b*PI/2),hop:0,dip:.045*beat01(b),ear:.25*beat01(b),brow:.006,tilt:0,eye:.86,blush:.5,tap:beat01(b),tail:.5,notes:.8,smile:1.3}),
 sway:b=>({a:[[-.05,.55+.25*S(b*PI/2)],[-.05,.55-.25*S(b*PI/2)]],roll:.15*S(b*PI/2),x:.045*S(b*PI/2),pit:.06,yaw:.16*S(b*PI/2+.5),ear:0,brow:.004,tilt:-.3,blush:.9,face:'shut',tail:.4,notes:.7,smile:1.35}),
 dance:b=>{const s=S(b*PI/2)>0?1:-1,q=Math.abs(S(b*PI/2));return{a:[[-.1,s<0?.5+2.1*q:.5+.4*(1-q)],[-.1,s>0?.5+2.1*q:.5+.4*(1-q)]],roll:-.09*s*q,x:.05*s*q,pit:-.04,yaw:.1*s*q,hop:.075*Math.abs(S(b*PI)),dip:.05*beat01(b),ear:.35,brow:.02,tilt:.05,blush:1,face:'happy',open:.75,tail:1,notes:1}},
 hum:b=>({a:[[-1.5,-.42],[-1.5,-.42]],roll:.06*S(b*PI/2),pit:-.07+.03*S(b*PI),yaw:-.14,ear:.1,brow:.014,tilt:-.25,blush:.7,face:'shut',o:.75+.25*S(b*PI),notes:1,fromMouth:1,tail:.25}),
 think:b=>({a:[[-1.95,-.66],[-.05,.3]],roll:.09,pit:-.16+.012*S(b*PI),yaw:-.2,ear:.15,brow:.004,cock:.024,tilt:-.05,eye:1,gaze:[-.35,.55],blush:.1,tap2:beat01(b),notes:.35,smile:.6}),
 found:(b,t)=>{const j=Math.max(0,1-t/2.2);return{a:[[-.1,2.35+.22*S(t*13)],[-.1,2.35-.22*S(t*13)]],roll:.04*S(t*6),pit:-.08,yaw:0,hop:(.05+.13*j)*Math.abs(S(t*6.2)),ear:.5,brow:.03,tilt:.1,blush:1,face:'stars',open:.85,tail:1,notes:1,burst:1}},
 // hat on, magnifying glass to one eye, peeking to one side and then the other on tiptoe
 explore:(b,t)=>{const s=S(t*1.7),q=Math.abs(C(t*1.7));return{a:[[-2.1,-.42+.04*s],[-.25,.75+.12*S(t*3.4)]],roll:-.1*s,x:.06*s,pit:.07-.12*q,yaw:.3*s,hop:.02*q,dip:.03*(1-q),ear:.35,brow:.022,cock:.016,tilt:.05,eye:1.05,gaze:[.6*s,-.1],blush:.45,tail:.7,notes:.4,smile:1.15}},
 eureka:(b,t)=>{const j=Math.max(0,1-t/1.6);return{a:[[-.15,2.3+.2*S(t*13)],[-.15,2.3-.2*S(t*13)]],roll:.04*S(t*6),pit:-.08,hop:(.04+.12*j)*Math.abs(S(t*6.2)),ear:.5,brow:.03,tilt:.1,blush:1,face:'happy',open:.85,tail:1,notes:1,burst:1}},
 missed:b=>({a:[[-.05,.12],[-.55,2.95+.1*S(b*PI*2)]],roll:.09,pit:.13,yaw:-.2,ear:-.75,brow:.006,tilt:-.5,eye:.92,gaze:[-.5,-.45],blush:.8,smile:-.62,notes:0})};
const zero={a:[[0,0],[0,0]],roll:0,x:0,pit:0,yaw:0,hop:0,dip:0,ear:0,brow:0,cock:0,tilt:0,eye:1,blush:0,tail:0,tap:0,tap2:0,smile:1,open:0,o:0,notes:0};
const w={};for(const k in X)w[k]=0;
let now=null,at=0,T=0,flash=0,gaze=[0,0];
// two golden stars for eyes, and notes that float up
const star=P.tex(128,(x,n)=>{x.translate(n/2,n/2);x.beginPath();for(let i=0;i<10;i++){const r=i%2?25:54,a=i*PI/5-PI/2;x[i?'lineTo':'moveTo'](C(a)*r,S(a)*r)}x.closePath();x.lineJoin='round';x.lineWidth=13;x.strokeStyle='#2a1408';x.stroke();x.lineWidth=5;x.strokeStyle=x.fillStyle='#ffd23f';x.fill();x.stroke();x.fillStyle='#fff8d8';x.beginPath();x.arc(-10,-13,8,0,7);x.fill()});
const stars=[-1,1].map(s=>P.put(new P.Mesh(new P.Plane(.1,.1),new P.Paint({map:star,transparent:true,depthWrite:false})),s*.098,.757,P.front(.098,.755)+.05));
const glyph=(g,c)=>P.tex(96,(x,n)=>{x.font='800 74px -apple-system,sans-serif';x.textAlign='center';x.textBaseline='middle';x.lineJoin='round';x.lineWidth=11;x.strokeStyle='#2a2870';x.strokeText(g,n/2,n/2);x.fillStyle=c;x.fillText(g,n/2,n/2)});
const looks=[glyph('♪','#fff'),glyph('♫','#ffd23f'),glyph('♩','#bfe9ff')];
const notes=[...Array(6)].map((_,i)=>{const m=new P.Sprite(new P.SpritePaint({map:looks[i%3],transparent:true,depthWrite:false}));m.life=i/6;P.scene.add(m);return m});
const finds=[glyph('?','#fff'),glyph('★','#ffd23f'),glyph('!','#bfe9ff')];
// the explorer's hat and magnifying glass, both fixed to her head
const ball=P.mouth.geometry,solid=(c,r)=>new P.Solid({color:c,roughness:r||.85}),hat=new P.Group(),part=(c,x,y,z,h)=>{const m=new P.Mesh(ball,solid(c));m.scale.set(x,y,z);m.position.y=h;hat.add(m)};
part(0xd9b98a,.255,.02,.235,0);part(0xe6cba0,.15,.125,.145,.012);part(0x7a4a2b,.156,.03,.151,.03);P.put(hat,0,.985,.03);hat.rotation.x=.13;
const lens=P.put(new P.Mesh(new P.Plane(.34,.34),new P.Paint({transparent:true,depthWrite:false,map:P.tex(256,(x,n)=>{const c=n/2;x.lineCap='round';x.strokeStyle='#5b3420';x.lineWidth=25;x.beginPath();x.moveTo(c-49,c+49);x.lineTo(c-96,c+96);x.stroke();x.strokeStyle='#a5673c';x.lineWidth=15;x.stroke();x.beginPath();x.arc(c,c,62,0,7);x.fillStyle='rgba(205,236,255,.3)';x.fill();x.strokeStyle='#6d4a12';x.lineWidth=19;x.stroke();x.strokeStyle='#ffd23f';x.lineWidth=11;x.stroke();x.strokeStyle='rgba(255,255,255,.85)';x.lineWidth=8;x.beginPath();x.arc(c,c,44,3.5,4.4);x.stroke()})})),-.105,.755,P.front(.105,.755)+.055);
hat.visible=lens.visible=false;
const mix=(a,b,k)=>a+(b-a)*k;
window.music={show(n){if(n===now)return;now=n;at=T;flash=.12;window.musicOn=!!n},get now(){return now},names:Object.keys(X),beat:()=>T*100/60};
window.musicStep=dt=>{
 T+=dt;const b=music.beat(),t=T-at;let W=0;
 for(const k in w){w[k]+=((k===now?1:0)-w[k])*(1-Math.exp(-dt*7));if(w[k]<.002)w[k]=0;W+=w[k]}
 P.smile.rotation.z=0;stars.forEach(s=>s.visible=false);
 if(!W){notes.forEach(n=>n.visible=false);P.feet.forEach(f=>f.rotation.x=0);P.pet.position.x=0;P.pet.scale.setScalar(1);hat.visible=lens.visible=false;return}
 const m=JSON.parse(JSON.stringify(zero));for(const k in m)if(typeof m[k]==='number')m[k]=0;let gx=0,gy=0;
 for(const k in w){if(!w[k])continue;const p={...zero,...X[k](b,t)},q=w[k]/W;for(const i of[0,1])for(const j of[0,1])m.a[i][j]+=p.a[i][j]*q;for(const n in m)if(n!=='a')m[n]+=p[n]*q;const g=p.gaze||[0,0];gx+=g[0]*q;gy+=g[1]*q}
 const K=Math.min(1,W),A=calm;
 P.arms.forEach((a,i)=>{const s=i?1:-1;a.rotation.set(mix(a.rotation.x,m.a[i][0],K),0,s*mix(a.rotation.z*s,m.a[i][1],K))});
 P.pet.rotation.z=mix(P.pet.rotation.z,m.roll*A,K);P.pet.position.x=m.x*A*K;P.pet.position.y+=m.hop*A*K;
 P.squash.scale.y*=1-m.dip*A*K;P.squash.scale.x*=1+m.dip*.7*A*K;
 const h=P.U.head.value,yaw=mix(h.x,m.yaw+gx*.3,K),pit=mix(h.y,m.pit*A-gy*.12,K);h.set(yaw,pit);P.head.rotation.set(pit,yaw,0,'YXZ');
 P.ears.forEach((e,i)=>{const s=i?1:-1;e.rotation.z=mix(e.rotation.z,-s*(.38-.55*m.ear)+.03*S(b*PI+i),K);e.scale.setScalar(1+.16*Math.max(0,m.ear)*K)});
 P.brows.forEach((e,i)=>{const s=i?1:-1;e.position.y+=(m.brow+(i?m.cock:-m.cock*.25))*K;e.rotation.z=mix(e.rotation.z,s*(m.tilt-.05),K);e.visible=true});
 P.U.blush.value=mix(P.U.blush.value,m.blush,K);P.tail.rotation.z=.12+(.1+.3*m.tail)*S(T*(3+9*m.tail));P.tuft.rotation.z=.09*S(b*PI)-yaw*.25;
 P.feet[1].rotation.x=-.45*m.tap*K;P.feet[0].rotation.x=-.35*m.tap2*K;P.feet[1].position.y=.045+.03*m.tap;P.feet[0].position.y=.045+.025*m.tap2;
 P.shade.scale.setScalar(1-m.hop*2);
 // the face; the eyes close for a moment when she changes from one look to the next
 flash-=dt;const f=now&&X[now](b,t).face,sh=flash>0;
 P.eyes.forEach(e=>{e.visible=!f;const y=sh?.12:e.scale.y;e.scale.set(m.eye,y===e.scale.y?y*m.eye:y,1);e.position.x=(e===P.eyes[1]?1:-1)*.098+gx*.016*K;e.position.y=.755-.55+gy*.014*K});
 P.shut.forEach(e=>e.visible=f==='shut');P.happy.forEach(e=>e.visible=f==='happy'||f==='stars'&&t<.14);
 stars.forEach((s,i)=>{s.visible=f==='stars'&&t>=.14;const z=Math.min(1,(t-.14)*7)*(1+.1*S(T*9+i));s.scale.setScalar(Math.max(.01,z));s.rotation.z=.16*S(T*4)*(i?1:-1)});
 const o=m.o>.3,op=m.open>.3;P.mouth.visible=o||op;P.smile.visible=!(o||op);
 if(op)P.mouth.scale.set(.04+.006*m.open,.006+.024*m.open,.012);if(o)P.mouth.scale.set(.011+.006*m.o,.011+.009*m.o,.01);
 P.smile.scale.setScalar(Math.abs(m.smile)||.5);if(m.smile<0)P.smile.rotation.z=PI;
 // hat and glass pop up at the start and leave with her
 const ex=Math.min(1,w.explore+w.eureka),pop=k=>k<.02?0:k*(1+.25*S(k*PI));P.pet.scale.setScalar(1-.1*ex);hat.visible=ex>.02;hat.scale.setScalar(Math.max(.01,pop(ex)));P.tuft.visible=ex<.5;lens.visible=w.explore>.02;lens.scale.setScalar(Math.max(.01,pop(w.explore)));
 if(w.explore>.3&&!f){const e=P.eyes[0];e.scale.x*=1+.6*w.explore;e.scale.y*=1+.6*w.explore}
 const set=ex>.3?finds:looks,won=w.eureka>w.explore;notes.forEach((n,i)=>{const g=set[won&&i%3===0?1:i%3];if(n.material.map!==g){n.material.map=g;n.material.needsUpdate=true}});
 // notes stay inside her own little window
 const hum=w.hum/W>.5,burst=(w.found+w.eureka)/W>.5;
 notes.forEach((n,i)=>{n.life+=dt*(burst?.75:.36);if(n.life>1){n.life-=1;n.side=-(n.side||(i%2?1:-1));n.r=Math.random()}const l=n.life,s=n.side||(i%2?1:-1),r=n.r??i/6;
  n.visible=true;n.material.opacity=S(l*PI)**.7*K*Math.max(0,Math.min(1,(m.notes*6-i)));
  if(hum)n.position.set(-.27-.24*l+.035*S(l*9+i),.7+.56*l,.45);else if(burst)n.position.set(s*(.16+.34*l),.85+.48*Math.sin(l*PI*.62)+.05*r,.4-.7*(i%2));else n.position.set(s*(.36+.1*r)+.04*S(l*8+i),.6+.68*l,.35);
  n.scale.setScalar((burst?.12:.1)+.045*r)});
};
})();
