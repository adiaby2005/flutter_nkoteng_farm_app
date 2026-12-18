'use strict';
// Private IAM administrative preview, never writes Firestore or Sheets.
const {day}=require('./sheets_preview');
const {project,hash}=require('./sheets_daily_projection');
const {projectEvent}=require('./sheets_event_projection');
const {read}=require('./nk14h_daily_source');
const A=['CASH','MOBILE_MONEY','BANK_TRANSFER'];
const G=['SMALL','MEDIUM','LARGE','XL','BROKEN'];
const sum=a=>a.reduce((s,x)=>s+x,0);
const key=x=>typeof x==='string'&&/^[a-f0-9]{40,64}$/.test(x);
const base={mode:'LIVE_SOURCE_PREVIEW',writeAllowed:false,productionWriteAllowed:false};
function dates(req,today){
 if(!req||Object.keys(req).sort().join(',')!=='from,to'||typeof req.from!=='string'||typeof req.to!=='string'||day(req.from)!==req.from||day(req.to)!==req.to||req.from>req.to||req.to>today||Date.parse(req.to)-Date.parse(req.from)>6*86400000)throw Error('INVALID_PERIOD_1_TO_7_DAYS');
 return Array.from({length:(Date.parse(req.to)-Date.parse(req.from))/86400000+1},(_,i)=>new Date(Date.parse(req.from)+i*86400000).toISOString().slice(0,10));
}
async function daily(tx,date,cutoff){
 const s=await read(tx,date),d=s.declaration;
 const r={date,groups:Object.fromEntries(s.rows.map(x=>[x.code,x.status])),declarationRevision:d?.revision??null,sourceVersion:s.version};
 if(!d||!s.complete||d.sourceVersion!==s.version)return {...r,status:!d?'NOT_DECLARED':!s.complete?'INCOMPLETE':'STALE_DECLARATION'};
 if(d.date!==date)throw Error('DECLARATION_DATE_MISMATCH');
 const projection=project({date,rows:s.rows,values:d.values,revision:d.revision,sourceVersion:s.version,cutoff});
 const v=d.values,technical={effectifP1:v.groups.P1.effectif,effectifP2:v.groups.P2.effectif,effectifPT:v.groups.PT.effectif,feedIn:v.feedIn??null,feedClosing:v.feedClosing,eggClosing:Object.fromEntries(G.map(g=>[g,v.eggClosing[g]])),eggOut:Object.fromEntries(G.map(g=>[g,v.eggOut[g]])),rodent:v.rodent??null,otherLoss:v.otherLoss??null,traysPacks:v.traysPacks??null,crates:v.crates??null,treatment:v.treatment??null,spoiled:sum(s.rows.map(x=>x.spoiled)),production:sum(s.rows.map(x=>x.production))};
 return {...r,status:'FRESH_DECLARATION',projection,technical,technicalHash:hash(technical)};
}
// Resolve the original operation for corrected replacements; never append under a new identity blindly.
async function lineage(get,j,effective){
 const seen=new Set([j.id]);let child=j;
 while(child.correctionOf!=null){const id=child.correctionOf;if(!key(id)||seen.has(id)||seen.size>=20)throw Error('CORRECTION_LINEAGE_INVALID');seen.add(id);
  const prev=await get('treasury_journal',id),m=await get('treasury_reversals',id);
  if(!prev||prev.correctionExcluded!==true||prev.type!==child.type||prev.account!==child.account||m?.originalId!==id||m.replacementId!==child.id||!key(m.reversalId))throw Error('CORRECTION_LINEAGE_INVALID');
  const rev=await get('treasury_journal',m.reversalId);if(!rev||effective([{...prev,id},{...rev,id:m.reversalId}]).length!==0)throw Error('CORRECTION_PAIR_INVALID');
  child={...prev,id};
 }
 return child.id;
}
async function finance({get,rows,verifyReceipt,verifyOther,effective,cutoff}){
 const active=effective(rows),events=[],excluded=rows.filter(j=>j.correctionExcluded===true).map(j=>({id:j.id,date:j.date,type:j.type})),roots=new Set();
 for(const {j,net} of active){
  const receipt=['OTHER_RECEIPT','SUBJECT_RECEIPT','WHOLESALE_RECEIPT'].includes(j.type),out=['EXPENSE','PURCHASE_PAYMENT','DEBT_PAYMENT','ADVANCE_CREATE'].includes(j.type);
  if(!receipt&&!out){events.push({id:j.id,date:j.date,type:j.type,amount:j.amount,net,status:net===0?'NO_EXTERNAL_FLOW':'REVIEW_UNSUPPORTED_FLOW'});continue;}
  if(!key(j.id))throw Error('JOURNAL_ID_INVALID');
  const kind=receipt?'FARM_RECEIPT':'FARM_DISBURSEMENT',root=await lineage(get,j,effective),stableKey=hash([kind,root]);if(roots.has(stableKey))throw Error('DUPLICATE_ACTIVE_LINEAGE');roots.add(stableKey);
  let data;if(receipt){data={amount:j.amount,note:`${j.type} — ${j.note||j.type} — ${j.sourceId??j.id}`};}else{let beneficiary=null;if(j.type==='ADVANCE_CREATE'&&key(j.sourceId)){beneficiary=(await get('treasury_work_advances',j.sourceId))?.party??null;}data={reason:j.note||j.type,amount:j.amount,account:j.account,beneficiary,actor:j.actor};}
  const e={source:'REAL_OPERATION',kind,id:j.id,date:j.date,revision:1,data};
  const verification=await (receipt?verifyReceipt(e,cutoff):verifyOther(e,cutoff));
  let projection=null;try{projection=projectEvent(e,cutoff);}catch{/* leave blocked */}
  // A cancelled wholesale payment must never be proposed as a current receipt.
  const cancelled=receipt&&j.type==='WHOLESALE_RECEIPT'&&key(j.sourceId)&&(await get('wholesale_payments',j.sourceId))?.cancelled===true;
  const status=!cancelled&&projection&&verification.status==='SOURCE_VERIFIED'?'VERIFIED_CANDIDATE':!cancelled&&projection&&verification.status==='SOURCE_VERIFIED_REVIEW_REQUIRED'?'VERIFIED_REVIEW_REQUIRED':'BLOCKED_REVIEW';
  events.push({id:j.id,rootId:root,stableKey,date:j.date,type:j.type,amount:j.amount,net,status,verification,cancelled,projection,review:[...new Set([...(projection?.review??[]),...(verification.review??[]),...(verification.reason?[verification.reason]:[]),...(root!==j.id?['CORRECTION_LINEAGE_REQUIRES_OWNERSHIP_RECONCILIATION']:[])])]});
 }
 const corrections=[];for(const j of rows.filter(j=>j.correctionExcluded===true&&['EXPENSE','WHOLESALE_RECEIPT'].includes(j.type))){const marker=await get('treasury_reversals',j.id);const reversal=rows.find(x=>x.id===marker?.reversalId);if(marker?.originalId!==j.id||!reversal||reversal.sourceId!==j.id||!Object.hasOwn(marker,'replacementId')||(marker.replacementId!==null&&!key(marker.replacementId)))throw Error('CORRECTION_MARKER_INVALID');const root=await lineage(get,j,effective);const kind=j.type==='EXPENSE'?'FARM_DISBURSEMENT':'FARM_RECEIPT';corrections.push({originalId:j.id,rootId:root,stableKey:hash([kind,root]),replacementId:marker.replacementId,date:j.date,status:marker.replacementId===null?'ANNULLED_RECONCILIATION_REQUIRED':'REPLACED_RECONCILIATION_REQUIRED'});}
 return {events,excluded,corrections,totals:{inflow:sum(active.map(x=>Math.max(0,x.net))),outflow:sum(active.map(x=>Math.max(0,-x.net)))}};
}
async function run(opts,req){
 const today=new Date((opts.nowMs??Date.now)()+3600000).toISOString().slice(0,10),ds=dates(req,today);
 if(opts.farmId!=='farm_nkoteng')throw Error('FARM_REFUSED');
 const farm=opts.db.collection('farms').doc(opts.farmId),ref=(c,k)=>farm.collection(c).doc(k);
 return opts.db.runTransaction(async tx=>{
  const get=async(c,k)=>(await tx.get(ref(c,k))).data();
  const phase=await get('commercial_cutover','current');if(phase?.phase!=='LIVE'||phase.openingDate!=='2026-12-15'||ds[0]<=phase.openingDate)throw Error('PHASE_OR_CUTOFF_REFUSED');
  const cutoff=phase.openingDate, reports=[];for(const date of ds)reports.push(await daily({get:k=>{const [c,i]=k.split('/');return tx.get(ref(c,i));}},date,cutoff));
  const docs=(await tx.get(farm.collection('treasury_journal').where('date','>=',ds[0]).where('date','<=',ds.at(-1)).orderBy('date').limit(1001))).docs;
  if(docs.length>1000)throw Error('LEDGER_LIMIT');
  const rows=docs.map(x=>({...x.data(),id:x.id}));if(rows.some(j=>!ds.includes(j.date)))throw Error('LEDGER_DATE_INVALID');
  const ledger=await get('treasury_state','current');if(ledger?.source!=='REAL_OPENING'||ledger.openingDate!==cutoff)throw Error('TREASURY_OPENING_INVALID');
  const effective=require('./nk12_reporting').effectiveCashEntries;
  const f=await finance({get,rows,effective,cutoff,verifyReceipt:(e,c)=>require('./sheets_source_revalidation').verifyEventSource(opts,tx,e,c),verifyOther:(e,c)=>require('./sheets_other_source_review').verifyOtherSource(opts,tx,e,c)});
  return {...base,status:'SOURCE_PREVIEW_COMPLETE',cutoff,from:ds[0],to:ds.at(-1),reports,finance:f,limitations:['No external writes or ownership claims','Financial candidates must be reconciled with destination and corrections','Feed purchase, logistics and treatments not yet projected by this endpoint']};
 },{readOnly:true});
}
function manual(functions,opts){return functions.runWith({timeoutSeconds:180,maxInstances:1,invoker:'private'}).https.onRequest(async(req,res)=>{
 if(req.method!=='POST')return res.status(405).json({...base,status:'METHOD_NOT_ALLOWED'});
 try{return res.status(200).json(await run(opts(),req.body));}catch(e){const m=String(e.message);return res.status(200).json({...base,status:'SOURCE_PREVIEW_BLOCKED',reason:/^[A-Z0-9_]+$/.test(m)?m:'SOURCE_OR_ACCESS_REVIEW_REQUIRED'});}
 });}
module.exports={run,daily,dates,finance,lineage,manual};
