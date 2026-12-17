'use strict';
// Read-only, verified projection of the central ledger. No guessed zeros.
const {createHash}=require('node:crypto');
const G=['SMALL','MEDIUM','LARGE','XL','BROKEN'];
const zero=()=>Object.fromEntries(G.map(g=>[g,0]));
const sum=v=>G.reduce((n,g)=>n+v[g],0);
const valid=(v,signed=false)=>v&&G.every(g=>Number.isSafeInteger(v[g])&&Math.abs(v[g])<=100000000&&(signed||v[g]>=0));
const equal=(a,b)=>G.every(g=>a[g]===b[g]);
const date=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v+'T00:00:00Z').toISOString().slice(0,10)===v;
const unavailable=reason=>({available:false,reason});
const LIMIT=2000;
function project(stock,rows,day){
 if(!stock||stock.schemaVersion!==1||!date(day)||!date(stock.openingDate)||day<=stock.openingDate||!valid(stock.quantities)||!Number.isSafeInteger(stock.revision)||stock.revision<1||rows.length!==stock.revision||rows.length>LIMIT)return unavailable('Journal central incomplet ou date hors exploitation.');
 const ordered=[...rows].sort((a,b)=>a.revision-b.revision);let prev=zero(), lastDay=stock.openingDate;const closing=zero(),out=zero(),days=new Map();let rodent=0,otherLoss=0;
 for(const [i,r] of ordered.entries()){
  if(r.revision!==i+1||!date(r.date)||r.date<stock.openingDate||!valid(r.before)||!valid(r.after)||!valid(r.delta,true)||!equal(r.before,prev)||!G.every(g=>r.before[g]+r.delta[g]===r.after[g]))return unavailable('Rupture dans le journal central.');
  if(!['OPENING','COUNT','PRODUCTION_DELTA','WHOLESALE_DISPATCH','LOSS_RODENT','LOSS_OTHER','LOSS_SPOILED'].includes(r.type)||(i===0)!==(r.type==='OPENING')||(i===0&&r.date!==stock.openingDate))return unavailable('Type de mouvement central non reconnu.');
  if((r.type==='COUNT'&&r.date<lastDay)||(!['OPENING','COUNT'].includes(r.type)&&r.date<=stock.openingDate))return unavailable('Chronologie du journal non vérifiable.');
  if(['WHOLESALE_DISPATCH','LOSS_RODENT','LOSS_OTHER','LOSS_SPOILED'].includes(r.type)&&G.some(g=>r.delta[g]>0))return unavailable('Sortie ou perte incohérente.');
  if(r.date>lastDay)lastDay=r.date;
  prev=r.after;
  const d=days.get(r.date)??zero();for(const g of G)d[g]+=r.delta[g];days.set(r.date,d);
  if(r.date<=day)for(const g of G)closing[g]+=r.delta[g];
  if(r.date===day){if(r.type==='WHOLESALE_DISPATCH')for(const g of G)out[g]-=r.delta[g];if(r.type==='LOSS_RODENT')rodent-=sum(r.delta);if(['LOSS_OTHER','LOSS_SPOILED'].includes(r.type))otherLoss-=sum(r.delta);}
 }
 if(!equal(prev,stock.quantities)||lastDay!==stock.lastMovementDate||!valid(closing)||!valid(out))return unavailable('Journal et stock central divergents.');
 const check=zero();for(const k of [...days.keys()].sort()){for(const g of G)check[g]+=days.get(k)[g];if(!valid(check))return unavailable('Stock historique négatif ou hors limite.');}
 const availableBeforeOut=Object.fromEntries(G.map(g=>[g,closing[g]+out[g]]));if(!valid(availableBeforeOut))return unavailable('Quantités hors limite.');
 const values={eggOut:out,eggClosing:closing,rodent,otherLoss};
 const token=createHash('sha256').update(JSON.stringify({day,revision:stock.revision,values,ordered:ordered.map(r=>[r.id,r.revision,r.date,r.type,...['before','after','delta'].map(k=>G.map(g=>r[k][g]))])})).digest('hex');
 return {available:true,token,values,availableBeforeOut};
}
async function read(tx,farm,ref,day,documentId){
 const stock=(await tx.get(ref('central_egg_stock','current'))).data();
 if(!stock||stock.revision>LIMIT)return unavailable('Journal central absent ou limite de lecture atteinte.');
 const docs=(await tx.get(farm.collection('central_egg_journal').orderBy(documentId()).limit(LIMIT+1))).docs;
 // Token uses only stable journal fields; timestamps are not needed for the proof.
 return project(stock,docs.map(s=>{const r=s.data();return {id:s.id,revision:r.revision,date:r.date,type:r.type,before:r.before,after:r.after,delta:r.delta};}),day);
}
module.exports={project,read};
