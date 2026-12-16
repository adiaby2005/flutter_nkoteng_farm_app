'use strict';
// Diagnostic only: no Firestore or Sheets writes, no release of a possibly active lock.
const {hash}=require('./sheets_daily_projection');
const {isDeepStrictEqual}=require('node:util');
const {projectEvent}=require('./sheets_event_projection');
const {day}=require('./sheets_preview');
const {COPY}=require('./sheets_technical_probe');
const {isAdmin}=require('./access_guard');
const core=require('./business_core');
function classifyEvent(delivery,report){
 const i=delivery.intent;
 if(delivery.status==='CLAIMED'&&!i)return 'CLAIMED_NO_INTENT';
 if(!i||!report)return 'INTENT_NOT_VERIFIABLE';
 if(delivery.stage==='EXTEND'){
  const old=i.capacity?.rowCount,now=report.capacity?.rowCount;
  if(!Number.isSafeInteger(old)||i.capacity.tailRows!==0||i.status!=='NO_EMPTY_ROW'||i.sheetId!==report.sheetId)return 'INTENT_NOT_VERIFIABLE';
  if(now===old+100)return 'EXTENSION_SIZE_MATCHES';
  if(now===old)return 'EXTENSION_SIZE_UNCHANGED';
  return 'EXTENSION_SIZE_DIVERGENT';
 }
 if(delivery.stage!=='WRITE'||!Array.isArray(i.writes)||!i.writes.length||!Number.isSafeInteger(i.row)||i.sheetId!==report.sheetId)return 'INTENT_NOT_VERIFIABLE';
 if(report.status==='UNCHANGED'&&report.row===i.row)return 'ROW_MATCHES_PROJECTION';
 if(report.status===i.status&&report.row===i.row&&report.fingerprint===i.fingerprint)return 'PLAN_STILL_MATCHES';
 return 'ROW_OR_PLAN_DIVERGENT';
}
function classifyDaily(delivery,report){
 if(delivery.status==='CLAIMED'&&!delivery.intent)return 'CLAIMED_NO_INTENT';
 const i=delivery.intent;
 if(!Array.isArray(i)||!i.length||!Array.isArray(report?.cells)||report.projectionHash!==delivery.projectionHash)return 'INTENT_NOT_VERIFIABLE';
 const matches=i.filter(w=>report.cells.some(c=>c.header===w.header&&c.cell===w.cell&&c.proposed===w.proposed&&c.status==='UNCHANGED'&&c.literal===true&&c.before===w.proposed)).length;
 if(matches===i.length)return 'INTENDED_CELLS_MATCH';
 if(matches===0&&i.every(w=>report.cells.some(c=>isDeepStrictEqual(c,w))))return 'PLAN_STILL_MATCHES';
 return 'PARTIAL_OR_DIVERGENT';
}
function createRecoveryPreview(opts,{event,daily,readSource}){
 const {ref,uid,fail}=core(opts);
 if(opts.sheetsRecoveryTestEnabled!==true||opts.sheetsTestCopyId!==COPY||event.id!==COPY||daily.id!==COPY)throw Error('Diagnostic de recette non autorisé.');
 async function snapshot(c){return opts.db.runTransaction(async tx=>{
  if(!isAdmin((await tx.get(ref('users',uid(c)))).data(),c))fail('permission-denied','Administrateur actif requis.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data(),lock=(await tx.get(ref('sheets_event_locks','copy'))).data();
  if(!lock?.attempt)return {status:'NO_ACTIVE_LOCK'};
  if(lock.targetId!==COPY||!['DAILY','EVENT'].includes(lock.kind)||typeof lock.key!=='string'||!(lock.kind==='DAILY'?/^DAILY_\d{4}-\d{2}-\d{2}$/:/^[a-f0-9]{64}$/).test(lock.key))return {status:'LOCK_INVALID'};
  const delivery=(await tx.get(ref(lock.kind==='DAILY'?'sheets_sync_delivery':'sheets_event_delivery',lock.key))).data();
  if(!delivery||delivery.targetId!==COPY||delivery.attempt!==lock.attempt||!['CLAIMED','ARMED','UNCERTAIN'].includes(delivery.status))return {status:'LOCK_DELIVERY_DIVERGENT'};
  if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate)return {status:'PHASE_BLOCKED'};
  let p;
  if(lock.kind==='DAILY'){
   const q=await require('./sheets_sync_queue')(opts).inspectTx(tx,lock.key.slice(6),c,readSource);
   if(q.status!=='READY_FOR_PREVIEW')return {status:'STALE_SOURCE'};p=q.projection;
  }else{
   const j=(await tx.get(ref('sheets_event_outbox',lock.key))).data();
   if(!j||!Array.isArray(j.review)||j.review.length||!j.projection)return {status:'STALE_SOURCE'};
   try{p=projectEvent(j.event,phase.openingDate);if(p.rowKey!==lock.key||p.review.length||!isDeepStrictEqual(p,j.projection))return {status:'STALE_SOURCE'};}catch{return {status:'STALE_SOURCE'};}
   const verified=await require('./sheets_source_revalidation').verifyEventSource(opts,tx,j.event,phase.openingDate);if(verified.status!=='SOURCE_VERIFIED')return {status:'SOURCE_REVIEW_REQUIRED',reason:verified.reason};
  }
  if(delivery.projectionHash!==p.projectionHash)return {status:'STALE_SOURCE'};
  return {status:'READY',lock,delivery,p,cutoff:phase.openingDate,stamp:hash({lock,delivery,p,cutoff:phase.openingDate})};
 });}
 async function run(c){const base={mode:'TEST_COPY_RECOVERY_PREVIEW',writeAllowed:false,releaseAllowed:false,productionWriteAllowed:false};const s=await snapshot(c);if(s.status!=='READY')return {...base,status:s.status,...(s.reason?{reason:s.reason}:{})};let r;
  try{r=s.lock.kind==='EVENT'?await event.read(s.p,s.cutoff,s.delivery.owned??{}):await daily.read(s.p);}catch{return {...base,status:'READ_FAILED'};}
  const after=await snapshot(c);if(after.status!=='READY'||after.stamp!==s.stamp)return {...base,status:'STATE_CHANGED'};
  return {...base,status:s.lock.kind==='EVENT'?classifyEvent(s.delivery,r):classifyDaily(s.delivery,r),kind:s.lock.kind,key:s.lock.key,attempt:s.lock.attempt,deliveryStatus:s.delivery.status};
 }
 return {run};
}
module.exports={classifyEvent,classifyDaily,createRecoveryPreview};
