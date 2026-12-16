'use strict';
// Isolated recipe only. Recover a completed, explicitly blocked batch after the
// exact receipt attempt has been reconciled. Never release RUNNING or unlinked state.
const {hash}=require('./sheets_daily_projection');
const {COPY}=require('./sheets_technical_probe');
const {DEMO_FARM}=require('./sheets_receipt_schedule_state');
const {verifyEventSource}=require('./sheets_source_revalidation');
const {projectEvent}=require('./sheets_event_projection');
const {isDeepStrictEqual}=require('node:util');
const {day}=require('./sheets_preview');
const {isAdmin}=require('./access_guard');
const core=require('./business_core');
const hex=v=>typeof v==='string'&&/^[a-f0-9]{64}$/.test(v);
const attempt=v=>typeof v==='string'&&v.length>0&&v.length<=128;
function createScheduleRecovery(opts){
 if(opts.sheetsScheduleRecoveryTestEnabled!==true||opts.farmId!==DEMO_FARM||opts.sheetsTestCopyId!==COPY)throw Error('Reprise de recette isolée requise.');
 const {ref,uid,fail,timestamp}=core(opts),stateRef=ref('sheets_schedule_state','receipts_copy');
 const base={mode:'TEST_COPY_SCHEDULE_RECOVERY',productionWriteAllowed:false,sheetsWriteAllowed:false};
 async function inspect(tx,c){
  const actor=uid(c);if(!isAdmin((await tx.get(ref('users',actor))).data(),c))fail('permission-denied','Administrateur actif requis.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();
  if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate)return {status:'PHASE_BLOCKED'};
  const s=(await tx.get(stateRef)).data(),b=s?.blocked;
  if(s?.targetId!==COPY||s.status!=='BLOCKED'||s.lastResult!=='UNCERTAIN'||!attempt(s.attempt)||!(s.cursor===null||hex(s.cursor))||!hex(b?.key)||!attempt(b.attempt)||!hex(b.projectionHash))return {status:'SCHEDULE_NOT_ELIGIBLE'};
  const lock=(await tx.get(ref('sheets_event_locks','copy'))).data();
  if(lock?.targetId!==COPY||lock.attempt!==null||lock.key!==null)return {status:'OPERATION_LOCK_NOT_RELEASED'};
  const d=(await tx.get(ref('sheets_event_delivery',b.key))).data(),j=(await tx.get(ref('sheets_event_outbox',b.key))).data();
  const auditId=hash([COPY,'EVENT',b.key,b.attempt]),a=(await tx.get(ref('sheets_recovery_audit',auditId))).data();
  if(d?.targetId!==COPY||d.attempt!==b.attempt||d.status!=='SYNCED'||d.projectionHash!==b.projectionHash||d.details?.reason!=='ADMIN_RECOVERY_EXISTING_ROW'||d.details.writtenCells!==0||d.stage!=='WRITE'||d.extension!=null||j?.status!=='SYNCED'||j.lastSyncReason!=='ADMIN_RECOVERY_EXISTING_ROW'||a?.action!=='CONFIRM_EXISTING_RECEIPT'||a.kind!=='EVENT'||a.targetId!==COPY||a.key!==b.key||a.attempt!==b.attempt||a.projectionHash!==b.projectionHash||!hex(a.approvalHash)||!hex(a.rowHash)||a.row!==d.intent?.row||a.sheetId!==d.intent?.sheetId||a.row!==d.details.row)return {status:'RECOVERY_PROOF_MISSING'};
  let p;try{p=projectEvent(j.event,phase.openingDate);}catch{return {status:'SOURCE_REVIEW_REQUIRED'};}
  if(j.event.kind!=='FARM_RECEIPT'||p.rowKey!==b.key||p.projectionHash!==b.projectionHash||p.review.length||!Array.isArray(j.review)||j.review.length||!isDeepStrictEqual(j.projection,p)||!isDeepStrictEqual(d.owned,Object.fromEntries(p.fields.map(w=>[w.column,w.value]))))return {status:'SOURCE_REVIEW_REQUIRED'};
  if((await verifyEventSource(opts,tx,j.event,phase.openingDate)).status!=='SOURCE_VERIFIED')return {status:'SOURCE_REVIEW_REQUIRED'};
  const approvalHash=hash({actor,cutoff:phase.openingDate,s,lock,d,j,a});
  return {status:'SCHEDULE_RECOVERY_CANDIDATE',actor,s,auditId,approvalHash};
 }
 const result=r=>({...base,status:r.status,releaseAllowed:r.status==='SCHEDULE_RECOVERY_CANDIDATE',...(r.approvalHash?{approvalHash:r.approvalHash,cursor:r.s.cursor,key:r.s.blocked.key,attempt:r.s.attempt}:{})});
 async function preview(c){return opts.db.runTransaction(async tx=>result(await inspect(tx,c)));}
 async function apply(p,c){
  if(p?.confirm!==true||!hex(p.approvalHash)||typeof p.reason!=='string'||!p.reason.trim()||p.reason.trim().length>500)fail('invalid-argument','Confirmation, empreinte et motif requis.');
  return opts.db.runTransaction(async tx=>{
   const r=await inspect(tx,c);if(r.status!=='SCHEDULE_RECOVERY_CANDIDATE')return result(r);
   if(r.approvalHash!==p.approvalHash)fail('aborted','Empreinte modifiée depuis la prévisualisation.');
   const audit=ref('sheets_recovery_audit',hash([COPY,'SCHEDULE',r.s.attempt]));
   if((await tx.get(audit)).data())fail('already-exists','Reprise déjà journalisée.');
   tx.create(audit,{action:'RESUME_RECEIPT_BATCH',targetId:COPY,attempt:r.s.attempt,key:r.s.blocked.key,operationAttempt:r.s.blocked.attempt,receiptRecoveryAuditId:r.auditId,cursor:r.s.cursor,actor:r.actor,reason:p.reason.trim(),approvalHash:r.approvalHash,createdAt:timestamp()});
   tx.set(stateRef,{targetId:COPY,cursor:r.s.cursor,attempt:null,status:'IDLE',lastResult:'ADMIN_RECOVERY_RESUME',blocked:null,updatedAt:timestamp()});
   return {...base,status:'SCHEDULE_RESUMED',releaseAllowed:false,cursor:r.s.cursor};
  });
 }
 return {preview,apply};
}
module.exports={createScheduleRecovery};
