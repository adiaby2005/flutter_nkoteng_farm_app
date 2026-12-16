'use strict';
// Internal TEST COPY recovery. No Sheets mutation, no timeout takeover, no production route.
const {isDeepStrictEqual}=require('node:util');
const {hash}=require('./sheets_daily_projection');
const {COPY}=require('./sheets_technical_probe');
const {DEMO_FARM}=require('./sheets_receipt_schedule_state');
const {verifyEventSource}=require('./sheets_source_revalidation');
const {projectEvent}=require('./sheets_event_projection');
const {day}=require('./sheets_preview');
const {isAdmin}=require('./access_guard');
const core=require('./business_core');
const hex=v=>typeof v==='string'&&/^[a-f0-9]{64}$/.test(v);
function createReceiptRecovery(opts,adapter){
 if(opts.sheetsReceiptRecoveryTestEnabled!==true||opts.farmId!==DEMO_FARM||opts.sheetsTestCopyId!==COPY||adapter.id!==COPY)throw Error('Rapprochement de recette isolée requis.');
 const {ref,uid,fail,timestamp}=core(opts),lockRef=ref('sheets_event_locks','copy');
 const base={mode:'TEST_COPY_RECEIPT_RECOVERY',sheetsWriteAllowed:false,productionWriteAllowed:false};
 async function inspect(tx,c){
  const actor=uid(c);if(!isAdmin((await tx.get(ref('users',actor))).data(),c))fail('permission-denied','Administrateur actif requis.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();
  if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate)return {status:'PHASE_BLOCKED'};
  const lock=(await tx.get(lockRef)).data();if(!lock?.attempt)return {status:'NO_ACTIVE_LOCK'};
  if(lock.targetId!==COPY||lock.kind!=='EVENT'||!hex(lock.key)||typeof lock.attempt!=='string')return {status:'LOCK_NOT_ELIGIBLE'};
  const deliveryRef=ref('sheets_event_delivery',lock.key),jobRef=ref('sheets_event_outbox',lock.key);
  const d=(await tx.get(deliveryRef)).data(),j=(await tx.get(jobRef)).data();
  if(!d||d.targetId!==COPY||d.attempt!==lock.attempt||d.status!=='UNCERTAIN'||d.stage!=='WRITE'||d.extension!=null||j?.status!=='UNCERTAIN')return {status:'STATE_NOT_ELIGIBLE'};
  if(j.event?.kind!=='FARM_RECEIPT'||!Array.isArray(j.review)||j.review.length||!j.projection)return {status:'SOURCE_REVIEW_REQUIRED'};
  let p;try{p=projectEvent(j.event,phase.openingDate);}catch{return {status:'SOURCE_REVIEW_REQUIRED'};}
  if(p.rowKey!==lock.key||p.review.length||!isDeepStrictEqual(p,j.projection)||d.projectionHash!==p.projectionHash)return {status:'SOURCE_REVIEW_REQUIRED'};
  const verified=await verifyEventSource(opts,tx,j.event,phase.openingDate);if(verified.status!=='SOURCE_VERIFIED')return {status:'SOURCE_REVIEW_REQUIRED'};
  const i=d.intent,expected=[{column:'A',value:(Date.parse(p.date+'T00:00:00Z')-Date.UTC(1899,11,30))/86400000,date:true},...p.fields,{column:'T',value:p.rowKey}];
  if(i?.status!=='NEW_ROW_CANDIDATE'||!Number.isSafeInteger(i.row)||i.row<2||i.row>10000||!Number.isSafeInteger(i.sheetId)||i.sheetId<0||!hex(i.fingerprint)||!isDeepStrictEqual(i.writes,expected)||!isDeepStrictEqual(d.owned,{}))return {status:'INTENT_NOT_ELIGIBLE'};
  return {status:'READY',actor,lock,d,j,p,cutoff:phase.openingDate,deliveryRef,jobRef,stamp:hash({actor,lock,d,j,cutoff:phase.openingDate})};
 }
 async function observe(c){
  const s=await opts.db.runTransaction(tx=>inspect(tx,c));if(s.status!=='READY')return s;
  let r;try{r=await adapter.read(s.p,s.cutoff,{}, {recoveryEvidence:true});}catch{return {status:'READ_FAILED'};}
  if(r?.status!=='UNCHANGED'||r.row!==s.d.intent.row||r.sheetId!==s.d.intent.sheetId||r.evidence?.exact!==true||!hex(r.evidence.rowHash))return {status:'ROW_NOT_VERIFIED'};
  const after=await opts.db.runTransaction(tx=>inspect(tx,c));if(after.status!=='READY'||after.stamp!==s.stamp)return {status:'STATE_CHANGED'};
  return {...after,status:'RECOVERY_CANDIDATE',approvalHash:hash([s.stamp,r.evidence.rowHash,r.row,r.sheetId]),rowHash:r.evidence.rowHash};
 }
 const result=s=>({...base,status:s.status,releaseAllowed:s.status==='RECOVERY_CANDIDATE',...(s.approvalHash?{approvalHash:s.approvalHash,key:s.lock.key,attempt:s.lock.attempt,row:s.d.intent.row}:{})});
 async function preview(c){return result(await observe(c));}
 async function apply(p,c){
  if(p?.confirm!==true||!hex(p.approvalHash)||typeof p.reason!=='string'||!p.reason.trim()||p.reason.trim().length>500)fail('invalid-argument','Confirmation, empreinte et motif requis.');
  const s=await observe(c);if(s.status!=='RECOVERY_CANDIDATE')return result(s);
  if(s.approvalHash!==p.approvalHash)fail('aborted','Empreinte modifiée depuis la prévisualisation.');
  return opts.db.runTransaction(async tx=>{
   const current=await inspect(tx,c);if(current.status!=='READY'||current.stamp!==s.stamp)fail('aborted','État modifié pendant le rapprochement.');
   const auditRef=ref('sheets_recovery_audit',hash([COPY,'EVENT',s.lock.key,s.lock.attempt]));
   if((await tx.get(auditRef)).data())fail('already-exists','Rapprochement déjà journalisé.');
   const owned=Object.fromEntries(s.p.fields.map(w=>[w.column,w.value]));
   tx.create(auditRef,{action:'CONFIRM_EXISTING_RECEIPT',targetId:COPY,key:s.lock.key,kind:'EVENT',attempt:s.lock.attempt,actor:s.actor,reason:p.reason.trim(),projectionHash:s.p.projectionHash,approvalHash:s.approvalHash,rowHash:s.rowHash,row:s.d.intent.row,sheetId:s.d.intent.sheetId,createdAt:timestamp()});
   tx.set(s.deliveryRef,{...s.d,status:'SYNCED',owned,details:{reason:'ADMIN_RECOVERY_EXISTING_ROW',row:s.d.intent.row,writtenCells:0},updatedAt:timestamp()});
   tx.set(s.jobRef,{status:'SYNCED',lastSyncReason:'ADMIN_RECOVERY_EXISTING_ROW'},{merge:true});
   tx.set(lockRef,{attempt:null,key:null,targetId:COPY});
   // Batch reservation is independent; never clear it from a row-only reconciliation.
   return {...base,status:'RECOVERED_SYNCED',releaseAllowed:false,writtenCells:0,row:s.d.intent.row};
  });
 }
 return {preview,apply};
}
module.exports={createReceiptRecovery};
