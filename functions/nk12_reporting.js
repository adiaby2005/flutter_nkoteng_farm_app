'use strict';
// Administrative, read-only dashboard. No totals from legacy records or partial periods.
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const A=['CASH','MOBILE_MONEY','BANK_TRANSFER'];
const G=['SMALL','MEDIUM','LARGE','XL','BROKEN'];
const day=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v+'T00:00:00Z').toISOString().slice(0,10)===v;
const nonneg=v=>Number.isSafeInteger(v)&&v>=0;
const sum=a=>a.reduce((x,y)=>x+y,0);
const bag=v=>typeof v==='number'&&Number.isFinite(v)&&v>=0&&Math.abs(v*1000-Math.round(v*1000))<1e-6;
const positive=['OTHER_RECEIPT','SUBJECT_RECEIPT','WHOLESALE_RECEIPT','ADVANCE_REFUND'];
const negative=['EXPENSE','PURCHASE_PAYMENT','DEBT_PAYMENT','ADVANCE_CREATE'];
function days(from,to,today){if(!day(from)||!day(to)||from>to||to>today||Date.parse(to)-Date.parse(from)>30*86400000)throw Error('Période de 1 à 31 jours, sans date future.');return Array.from({length:(Date.parse(to)-Date.parse(from))/86400000+1},(_,i)=>new Date(Date.parse(from)+i*86400000).toISOString().slice(0,10));}
function daily(day,s){
 const d=s.declaration;
 if(!s.complete)return {date:day,status:'INCOMPLETE',production:null};
 if(!d||d.sourceVersion!==s.version)return {date:day,status:d?'STALE':'UNDECLARED',production:null};
 const v=d.values,rows=s.rows;
 if(!v||!Array.isArray(rows)||rows.length!==3||!['P1','P2','PT'].every(k=>rows.filter(r=>r.code===k).length===1&&nonneg(v.groups?.[k]?.effectif))||rows.some(r=>!nonneg(r.production)||!nonneg(r.spoiled)||!nonneg(r.mortality)||!nonneg(r.waterLiters)||!bag(r.feedBags)||!G.every(g=>nonneg(r.eggs?.[g]))||sum(G.map(g=>r.eggs[g]))+r.spoiled!==r.production)||!G.every(g=>nonneg(v.eggClosing?.[g])&&nonneg(v.eggOut?.[g]))||!bag(v.feedClosing))return {date:day,status:'INCONSISTENT',production:null};
 const production=sum(rows.map(r=>r.production)),effectif=sum(rows.map(r=>v.groups[r.code].effectif));
 return {date:day,status:'OK',production,effectif,mortality:sum(rows.map(r=>r.mortality)),feedBags:sum(rows.map(r=>Math.round(r.feedBags*1000)))/1000,waterLiters:sum(rows.map(r=>r.waterLiters)),broken:sum(rows.map(r=>r.eggs.BROKEN)),spoiled:sum(rows.map(r=>r.spoiled)),eggOut:sum(G.map(g=>v.eggOut[g])),eggClosing:sum(G.map(g=>v.eggClosing[g])),feedClosing:v.feedClosing,rate:effectif?100*production/effectif:null};
}
function cashDelta(j){
 if(!j||!nonneg(j.amount)||j.amount===0||!A.every(k=>nonneg(j.before?.[k])&&nonneg(j.after?.[k])))throw Error('Journal de trésorerie incohérent.');
 const changes=A.map(k=>j.after[k]-j.before[k]),net=sum(changes);if(!Number.isSafeInteger(net)||j.cashEffect!=null&&j.cashEffect!==net)throw Error('Variation de trésorerie incohérente.');
 const a=A.indexOf(j.account),to=A.indexOf(j.toAccount);
 if(positive.includes(j.type)||negative.includes(j.type)){if(a<0||changes.some((n,i)=>n!==(i===a?(positive.includes(j.type)?j.amount:-j.amount):0)))throw Error('Flux de trésorerie incohérent.');}
 else if(j.type==='TRANSFER'){if(a<0||to<0||a===to||changes.some((n,i)=>n!==(i===a?-j.amount:i===to?j.amount:0)))throw Error('Transfert incohérent.');}
 else if(j.type==='ADVANCE_JUSTIFY'){if(changes.some(n=>n!==0))throw Error('Justification incohérente.');}
 else if(j.type==='REVERSE_WHOLESALE'){if(a<0||to>=0||changes.some((n,i)=>n!==(i===a?-j.amount:0)))throw Error('Annulation distributeur incohérente.');}
 else if(j.type==='REVERSE_MANUAL'){if(a<0||Math.abs(changes[a])!==j.amount||(to<0?changes.some((n,i)=>i!==a&&n!==0):to===a||changes.some((n,i)=>n!==(i===a?j.amount:i===to?-j.amount:0))))throw Error('Contrepassation incohérente.');}
 else throw Error('Type de flux inconnu : '+j.type);
 return net;
}
// Corrections are posted as an original/reversal pair on the same accounting day.
// Exclude the pair from effective inflows/outflows only after matching both sides.
function effectiveCashEntries(rows){
 const groups=new Map(),active=[];
 for(const j of rows){const net=cashDelta(j);if(j.correctionExcluded!==true){active.push({j,net});continue;}if(typeof j.correctionId!=='string'||!j.correctionId)throw Error('Correction sans identifiant.');const group=groups.get(j.correctionId)??[];group.push({j,net});groups.set(j.correctionId,group);}
 for(const group of groups.values()){
  const original=group.find(x=>['EXPENSE','WHOLESALE_RECEIPT'].includes(x.j.type)),reversal=group.find(x=>['REVERSE_MANUAL','REVERSE_WHOLESALE'].includes(x.j.type));
  if(group.length!==2||!original||!reversal||reversal.j.type!==(original.j.type==='EXPENSE'?'REVERSE_MANUAL':'REVERSE_WHOLESALE')||reversal.j.source!=='treasury_journal'||reversal.j.sourceId!==original.j.id||reversal.j.date!==original.j.date||reversal.j.amount!==original.j.amount||reversal.j.account!==original.j.account||original.net+reversal.net!==0)throw Error('Paire de correction financière incohérente.');
 }
 return active;
}
function summarize(rows){const valid=rows.filter(r=>r.status==='OK');const complete=valid.length===rows.length;const p=complete?sum(valid.map(r=>r.production)):null,e=complete?sum(valid.map(r=>r.effectif)):null;return {days:rows.length,completeDays:valid.length,complete,production:p,mortality:complete?sum(valid.map(r=>r.mortality)):null,feedBags:complete?sum(valid.map(r=>Math.round(r.feedBags*1000)))/1000:null,waterLiters:complete?sum(valid.map(r=>r.waterLiters)):null,weightedRate:e?100*p/e:null,lastEggClosing:rows.at(-1)?.status==='OK'?rows.at(-1).eggClosing:null,lastFeedClosing:rows.at(-1)?.status==='OK'?rows.at(-1).feedClosing:null};}
module.exports=opts=>{
 const {farm,ref,uid,fail}=core(opts),workspace=require('./daily_report_workspace')(opts);
 async function report(d,c){let dates;try{dates=days(d?.from,d?.to,new Date((opts.nowMs??Date.now)()+3600000).toISOString().slice(0,10));}catch(e){fail('invalid-argument',e.message);}
 return opts.db.runTransaction(async tx=>{
 if(!isAdmin((await tx.get(ref('users',uid(c)))).data(),c))fail('permission-denied','Administrateur actif requis.');
 const phase=(await tx.get(ref('commercial_cutover','current'))).data();
 if(phase?.phase!=='LIVE'||!day(phase.openingDate)||dates[0]<=phase.openingDate)fail('failed-precondition','Période réelle postérieure à la clôture requise.');
 const rows=[];for(const date of dates)rows.push(daily(date,await workspace.read(tx,date,c)));
 const ledger=(await tx.get(ref('treasury_state','current'))).data();
 if(ledger?.source!=='REAL_OPENING'||ledger.openingDate!==phase.openingDate)fail('failed-precondition','Trésorerie non initialisée.');
 const docs=(await tx.get(farm.collection('treasury_journal').where('date','>=',dates[0]).where('date','<=',dates.at(-1)).orderBy('date').limit(1001))).docs;
 if(docs.length>1000)fail('resource-exhausted','Plus de 1000 écritures : réduisez la période.');
 const financial=Object.fromEntries(dates.map(date=>[date,{inflow:0,outflow:0,net:0,entries:0}]));
 let active;try{active=effectiveCashEntries(docs.map(x=>({...x.data(),id:x.id})));}catch(e){fail('failed-precondition',e.message);}
 for(const {j,net} of active){const r=financial[j.date];if(!r)fail('failed-precondition','Date du journal incohérente.');r.inflow+=Math.max(net,0);r.outflow+=Math.max(-net,0);r.net+=net;r.entries++;}
 for(const r of rows)Object.assign(r,financial[r.date]);
 const finance={inflow:sum(rows.map(r=>r.inflow)),outflow:sum(rows.map(r=>r.outflow)),net:sum(rows.map(r=>r.net)),entries:sum(rows.map(r=>r.entries))};
 if(!Object.values(finance).every(Number.isSafeInteger))fail('failed-precondition','Total de trésorerie trop élevé.');
 return {from:dates[0],to:dates.at(-1),phase:'LIVE',rows,production:summarize(rows),finance,readOnly:true};
 });}
 return {report};
};
module.exports.days=days;module.exports.daily=daily;module.exports.cashDelta=cashDelta;module.exports.summarize=summarize;

module.exports.effectiveCashEntries=effectiveCashEntries;
