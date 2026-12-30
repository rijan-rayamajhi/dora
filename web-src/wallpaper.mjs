// Makes the landscape on the website: node wallpaper.mjs day|night 21 out.png
import zlib from 'zlib';import fs from 'fs';
const night=process.argv[2]==='night',W=2880,H=1800,N=2048,M=N-1;
let sd=+process.argv[3]||7;const rnd=()=>{sd=(sd*1664525+1013904223)>>>0;return sd/4294967296};
const G=new Float32Array(65536);for(let i=0;i<65536;i++)G[i]=rnd();
const vn=(x,y)=>{const a=Math.floor(x),b=Math.floor(y);let u=x-a,v=y-b;u=u*u*u*(u*(u*6-15)+10);v=v*v*v*(v*(v*6-15)+10);const g=(i,j)=>G[((j&255)<<8)|(i&255)];return (g(a,b)*(1-u)+g(a+1,b)*u)*(1-v)+(g(a,b+1)*(1-u)+g(a+1,b+1)*u)*v};
const ss=(a,b,x)=>{x=Math.min(1,Math.max(0,(x-a)/(b-a)));return x*x*(3-2*x)};
const size=16,h=new Float32Array(N*N);// world 16x16, camera at z=0 looking +z
for(let j=0;j<N;j++)for(let i=0;i<N;i++){const x=i/N*size,z=j/N*size;
 const wx=x+.5*vn(x*.7+9,z*.7),wz=z+.5*vn(x*.7,z*.7+31);let r=0,a=.5,f=.42,p=1;
 for(let o=0;o<9;o++){let n=1-Math.abs(vn(wx*f+o*17,wz*f+o*29)*2-1);n*=n;r+=n*a*p;p=Math.min(1,n*1.5);a*=.52;f*=2.03}
 let s=0;a=.5;f=.9;for(let o=0;o<7;o++){s+=vn(x*f+o*7+50,z*f+o*3)*a;a*=.48;f*=2.1}
 const far=ss(4.5,9,z);h[j*N+i]=s*(.55+.25*ss(1,5,z))*(1-far*.4)+r*far*2.75*(.75+.5*vn(x*.33+4,3.3))-.1}
const at=(x,z)=>{x=x/size*N;z=z/size*N;const a=Math.floor(x),b=Math.floor(z),u=x-a,v=z-b,q=(i,j)=>h[(Math.min(M,Math.max(0,j))*N)+(i&M)];return (q(a,b)*(1-u)+q(a+1,b)*u)*(1-v)+(q(a,b+1)*(1-u)+q(a+1,b+1)*u)*v};
const nrm=v=>{const l=Math.hypot(...v);return v.map(c=>c/l)},L=nrm(night?[.6,.6,-.35]:[-.78,.40,-.42]);
const sh=new Float32Array(N*N);for(let j=0;j<N;j++)for(let i=0;i<N;i++){let x=i/N*size,z=j/N*size,y=h[j*N+i]+.012,k=1;for(let t=.03;t<2.6;t*=1.17){const d=y+L[1]*t-at(x+L[0]*t,z+L[2]*t);k=Math.min(k,.5+9*d/t);if(k<=0){k=0;break}}sh[j*N+i]=Math.max(0,Math.min(1,k))}
const shd=(x,z)=>sh[Math.min(M,Math.round(z/size*N))*N+(Math.round(x/size*N)&M)];
const mix=(a,b,t)=>[a[0]+(b[0]-a[0])*t,a[1]+(b[1]-a[1])*t,a[2]+(b[2]-a[2])*t];
const P=night?{top:[8,12,38],mid:[30,42,92],hor:[88,96,150],sun:[120,135,190],amb:[26,32,68],fog:[62,74,128]}:{top:[38,98,178],mid:[118,178,226],hor:[255,206,168],sun:[255,214,168],amb:[88,116,176],fog:[198,206,226]};
const im=new Float32Array(W*H*3),hz=H*.56,F=W*1.02,cx=8,cy=1.3;
for(let y=0;y<H;y++){const t=y/hz;let c=t<.6?mix(P.top,P.mid,t/.6):mix(P.mid,P.hor,ss(.6,1.05,t));for(let x=0;x<W;x++){let k=0;const u=x/W*7+vn(x/W*3,y/H*5)*.8,v=y/H*26;k=ss(.55,.95,vn(u,v)*.55+vn(u*2.3,v*2.1)*.3+vn(u*5,v*4)*.15)*ss(.05,.5,t)*(night?.12:.42);const q=mix(c,night?[120,130,180]:[255,244,232],k),i=(y*W+x)*3;im[i]=q[0];im[i+1]=q[1];im[i+2]=q[2]}}
if(night)for(let n=0;n<900;n++){const x=2+Math.floor(rnd()*(W-4)),y=Math.floor(rnd()**1.4*hz*.8),b=60+rnd()**4*195,R=b>170?2:1;for(let a=0;a<=R;a++)for(let c=0;c<=R;c++){const i=((y+a)*W+x+c)*3;for(let k=0;k<3;k++)im[i+k]=Math.min(255,im[i+k]+b)}}
for(let X=0;X<W;X++){const dx=(X-W/2)/F;let ym=H,z=.35;while(z<15.6&&ym>0){const x=cx+dx*z*1.0,y=at(x,z),sy=Math.floor(hz-(y-cy)/z*F*.62);
 if(sy<ym){const e=.006+z*.0012,n=nrm([at(x-e,z)-at(x+e,z),2*e,at(x,z-e)-at(x,z+e)]),d=Math.max(0,n[0]*L[0]+n[1]*L[1]+n[2]*L[2])*shd(x,z);
  const g=vn(x*9,z*9),snow=ss(.95,1.45,y+g*.35)*ss(.24,.46,n[1]+.12*g),forest=mix([34,58,46],[62,84,54],vn(x*22,z*22)),rock=mix([74,72,84],[104,98,104],vn(x*30,z*30));
  let alb=mix(mix(forest,rock,ss(.75,1.25,y+g*.3)),[244,247,255],snow);if(y<1){const q=.72+.5*vn(x*120,z*120);alb=alb.map(c=>c*q)};
  const am=.5+.5*n[1];let c=[0,1,2].map(k=>alb[k]/255*(P.sun[k]*d*1.25+P.amb[k]*am*.95));
  const fg=1-Math.exp(-Math.max(0,z-1)*.085-Math.max(0,z-3)*.22*Math.exp(-Math.max(0,y-.35)*2.6));c=mix(c,mix(P.fog,P.hor,ss(6,15,z)*.35),Math.min(.93,fg));
  const y0=Math.max(0,sy);for(let Y=y0;Y<ym;Y++){const i=(Y*W+X)*3;im[i]=c[0];im[i+1]=c[1];im[i+2]=c[2]}ym=y0}
 z+=.0016+z*.0011}}
const w=W/2,hh=H/2,raw=Buffer.alloc((w*3+1)*hh);for(let y=0;y<hh;y++)for(let x=0;x<w;x++)for(let k=0;k<3;k++){const i=(y*2*W+x*2)*3+k;const v=(im[i]+im[i+3]+im[i+W*3]+im[i+W*3+3])/4;raw[y*(w*3+1)+1+x*3+k]=Math.max(0,Math.min(255,v+(Math.random()-.5)*2))}
const T=[...Array(256)].map((_,n)=>{for(let k=0;k<8;k++)n=n&1?0xedb88320^(n>>>1):n>>>1;return n>>>0}),crc=b=>{let c=~0>>>0;for(const x of b)c=T[(c^x)&255]^(c>>>8);return ~c>>>0};
const ch=(t,d)=>{const b=Buffer.concat([Buffer.from(t),d]),l=Buffer.alloc(4),c=Buffer.alloc(4);l.writeUInt32BE(d.length);c.writeUInt32BE(crc(b));return Buffer.concat([l,b,c])};
const hd=Buffer.alloc(13);hd.writeUInt32BE(w);hd.writeUInt32BE(hh,4);hd[8]=8;hd[9]=2;
fs.writeFileSync(process.argv[4],Buffer.concat([Buffer.from([137,80,78,71,13,10,26,10]),ch('IHDR',hd),ch('IDAT',zlib.deflateSync(raw)),ch('IEND',Buffer.alloc(0))]));
