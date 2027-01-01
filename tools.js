/* Swetark InvestorSphere: a small PDF writer for investor statements and a ZIP writer for backups. Both run only in the administrator's browser. */
const TOOLS=(()=>{
/* ---------- ZIP, files stored as they are ---------- */
const CT=Uint32Array.from({length:256},(_,n)=>{for(let k=0;k<8;k++)n=n&1?0xEDB88320^n>>>1:n>>>1;return n>>>0});
const crc=b=>{let c=~0;for(let i=0;i<b.length;i++)c=CT[(c^b[i])&255]^c>>>8;return~c>>>0};
const zip=files=>{const te=new TextEncoder,out=[],dir=[];let at=0;const d=new Date,tm=d.getHours()<<11|d.getMinutes()<<5|d.getSeconds()>>1,dt=(d.getFullYear()-1980)<<9|(d.getMonth()+1)<<5|d.getDate();
for(const f of files){const n=te.encode(f.name),b=f.data,c=crc(b),h=(sig,x)=>{const v=new DataView(new ArrayBuffer(x?46:30));let p=0;const w=(k,z)=>{z==4?v.setUint32(p,k,true):v.setUint16(p,k,true);p+=z};w(sig,4);if(x)w(20,2);w(20,2);w(0x800,2);w(0,2);w(tm,2);w(dt,2);w(c,4);w(b.length,4);w(b.length,4);w(n.length,2);w(0,2);if(x){w(0,2);w(0,2);w(0,2);w(0,4);w(at,4)}return new Uint8Array(v.buffer)};
dir.push(h(0x02014b50,1),n);out.push(h(0x04034b50),n,b);at+=30+n.length+b.length}
const ds=dir.reduce((s,x)=>s+x.length,0),e=new DataView(new ArrayBuffer(22));e.setUint32(0,0x06054b50,true);e.setUint16(8,files.length,true);e.setUint16(10,files.length,true);e.setUint32(12,ds,true);e.setUint32(16,at,true);return new Blob([...out,...dir,new Uint8Array(e.buffer)],{type:'application/zip'})};
/* ---------- PDF, A4 ---------- */
const W1252={'€':128,'‘':145,'’':146,'“':147,'”':148,'•':149,'–':150,'—':151};
const code=s=>[...String(s??'').replace(/₹/g,'INR ').replace(/−/g,'-')].map(c=>{const n=W1252[c]||c.codePointAt(0);return n<256?n:63});
const plain=s=>!code(s).some((n,i)=>n==63&&[...String(s).replace(/₹/g,'INR ').replace(/−/g,'-')][i]!='?');
const PDF=()=>{const pages=[],mc=document.createElement('canvas').getContext('2d');let o;
const wd=(t,z,b)=>{mc.font=`${b?'bold ':''}${z}px Arial,Helvetica,"Liberation Sans",sans-serif`;return mc.measureText(String(t).replace(/₹/g,'INR ').replace(/−/g,'-')).width};
const P={wd,add(){o=[];pages.push(o);return P},text(t,x,y,z=10,{b,c='0.1 0.15 0.3',r}={}){if(r)x-=wd(t,z,b);o.push(`BT /F${b?2:1} ${z} Tf ${c} rg ${x.toFixed(2)} ${(842-y).toFixed(2)} Td (`,...code(t).map(n=>n==40||n==41||n==92?'\\'+String.fromCharCode(n):String.fromCharCode(n)),') Tj ET\n');return P},
rect(x,y,w,h,c){o.push(`${c} rg ${x} ${842-y-h} ${w} ${h} re f\n`);return P},line(x,y,x2,c='0.85 0.88 0.93'){o.push(`${c} RG 0.6 w ${x} ${842-y} m ${x2} ${842-y} l S\n`);return P},
fit(t,w,z,b){t=String(t??'');if(wd(t,z,b)<=w)return t;while(t&&wd(t+'...',z,b)>w)t=t.slice(0,-1);return t+'...'},
wrap(t,w,z){const a=[];let l='';for(const x of String(t).split(' ')){const n=l?l+' '+x:x;if(wd(n,z)>w&&l){a.push(l);l=x}else l=n}a.push(l);return a},
done(title,foot){pages.forEach((p,i)=>{o=p;P.line(48,800,547);P.text(foot,48,814,8,{c:'0.4 0.45 0.55'});P.text(`Page ${i+1} of ${pages.length}`,547,814,8,{c:'0.4 0.45 0.55',r:1})});
const ob=[],N=pages.length,k=5;ob[1]='<</Type/Catalog/Pages 2 0 R/Lang(en-IN)>>';ob[2]=`<</Type/Pages/Count ${N}/Kids[${pages.map((_,i)=>`${k+1+i*2} 0 R`).join(' ')}]>>`;ob[3]='<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>';ob[4]='<</Type/Font/Subtype/Type1/BaseFont/Helvetica-Bold/Encoding/WinAnsiEncoding>>';ob[5]=`<</Title(${code(title).map(n=>n==40||n==41||n==92?'\\'+String.fromCharCode(n):String.fromCharCode(n)).join('')})/Producer(Swetark InvestorSphere)>>`;
pages.forEach((p,i)=>{const s=p.join('');ob[k+1+i*2]=`<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Resources<</Font<</F1 3 0 R/F2 4 0 R>>>>/Contents ${k+2+i*2} 0 R>>`;ob[k+2+i*2]=`<</Length ${s.length}>>\nstream\n${s}\nendstream`});
let t='%PDF-1.4\n%\xE2\xE3\xCF\xD3\n';const at=[];for(let i=1;i<ob.length;i++){at[i]=t.length;t+=`${i} 0 obj\n${ob[i]}\nendobj\n`}const x=t.length;t+=`xref\n0 ${ob.length}\n0000000000 65535 f \n${at.slice(1).map(a=>String(a).padStart(10,'0')+' 00000 n \n').join('')}trailer\n<</Size ${ob.length}/Root 1 0 R/Info 5 0 R>>\nstartxref\n${x}\n%%EOF`;return Uint8Array.from(t,c=>c.charCodeAt(0))}};return P};
/* statement: d = {name,org,email,from,to,hold:[{p,as_of,cur,com,inv,val}],flow:[{d,p,k,cur,a,n}]} with published records only */
const day=s=>new Date(s).toLocaleDateString('en-IN',{day:'numeric',month:'short',year:'numeric',timeZone:'UTC'}),amt=(n,c)=>n==null?'-':`${c} ${(+n).toLocaleString('en-IN',{minimumFractionDigits:2,maximumFractionDigits:2})}`;
const statement=d=>{const P=PDF(),L=48,R=547,title=`Investor statement, ${day(d.from)} to ${day(d.to)}`;let y=0;const q='0.4 0.45 0.55';
const top=()=>{P.add().rect(0,0,595,64,'0.047 0.125 0.314').rect(0,64,595,3,'0.71 0.54 0.235').text('Swetark InvestorSphere',L,39,17,{b:1,c:'1 1 1'}).text('Investor statement',R,39,11,{c:'1 1 1',r:1});y=98},room=h=>{if(y+h>780)top()};
const tab=(H,rows)=>{const hd=()=>{P.rect(L,y-13,R-L,20,'0.945 0.957 0.988');H.forEach(h=>P.text(h[0],h[1],y,8.5,{b:1,r:h[2]}));y+=22};room(50);hd();for(const r of rows){const ln=r.map((c,i)=>H[i][4]?P.wrap(c,H[i][3],9).map(l=>P.fit(l,H[i][3],9)):[P.fit(c,H[i][3],9)]),n=Math.max(...ln.map(a=>a.length))*12-12;if(y+18+n>780){top();hd()}ln.forEach((a,i)=>a.forEach((l,j)=>P.text(l,H[i][1],y+j*12,9,{r:H[i][2]})));y+=n;P.line(L,y+7,R);y+=20}y+=12};
const h2=t=>{room(70);P.text(t,L,y,12.5,{b:1});y+=22};
top();P.text(plain(d.name)?d.name:d.email,L,y+6,18,{b:1});y+=26;if(d.org&&plain(d.org)){P.text(d.org,L,y,10.5,{c:q});y+=16}P.text(`Period: ${day(d.from)} to ${day(d.to)}`,L,y,10.5,{c:q});y+=16;P.text(`Prepared on ${day(d.made)}. All amounts are in crore.`,L,y,10.5,{c:q});y+=34;
h2(`Holdings on ${day(d.to)}`);if(d.hold.length)tab([['Product',56,0,118],['Valuation date',182,0,70],['Committed',330,1,76],['Invested',402,1,70],['Reported value',474,1,70],['Change',541,1,64]],d.hold.map(h=>[h.p,day(h.as_of),amt(h.com,h.cur),amt(h.inv,h.cur),amt(h.val,h.cur),amt(h.val-h.inv,h.cur)]));else{P.text('No valuation was published on or before this date.',L,y,10,{c:q});y+=30}
h2('Cash flows in this period');if(d.flow.length)tab([['Date',56,0,66],['Product',126,0,120],['Type',240,0,70],['Amount',392,1,80],['Note',406,0,136,1]],d.flow.map(f=>[day(f.d),f.p,f.k,amt(f.a,f.cur),f.n||'']));else{P.text('No cash flow was published for this period.',L,y,10,{c:q});y+=30}
h2('About this statement');for(const t of['It lists the records published for you on Swetark InvestorSphere for the dates above.','Reported values are estimates on their valuation date. They are not guaranteed, and may differ from actual exit proceeds.','Values of different products are not added together, because their dates and methods differ.','If something looks wrong, please send a request under Connect with Swetark.'])for(const l of P.wrap(t,R-L,9.5)){room(16);P.text(l,L,y,9.5,{c:q});y+=15}
return{title,data:P.done(title,'Private and confidential. Prepared for the investor named above.')}};
return{zip,statement}})();
