'use strict';
// Only cancel a reservation BEFORE any external write intent. The workers must
// transactionally check both attempt IDs and CLAIMED status before arming.
// ARMED/UNCERTAIN are never released by this component, even if Sheets matches.
const {hash}=require('./sheets_daily_projection');
const {COPY}=require('./sheets_technical_probe');
const {isAdmin}=require('./access_guard');
const {day}=require('./sheets_preview');
const core=require('./business_core');
function createClaimCancel(opts){
 const {ref,uid,fail,timestamp}=core(opts);
 if(opts.sheetsClaimCancelTestEnabled!==true||opts.sheetsTestCopyId!==COPY)throw Error('Annulation de recette non autorisée.');
 const lockRef=ref('sheets_event_locks','copy');
 async function inspect(tx,c){
  const actor=uid(c);if(!isAdmin((await tx.get(ref('users',actor))).data(),c))fail('permission-denied','Administrateur actif requis.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();
  if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate)return {status:'PHASE_BLOCKED'};
  const lock=(await tx.get(lockRef)).data();if(!lock?.attempt)return {status:'NO_ACTIVE_LOCK'};
  if(lock.targetId!==COPY||!['EVENT','DAILY'].includes(lock.kind)||typeof lock.attempt!=='string'||!lock.attempt||typeof lock.key!=='string'||!(lock.kind==='EVENT'?/^[a-f0-9]{64}$/:/^DAILY_\d{4}-\d{2}-\d{2}$/).test(lock.key))return {status:'LOCK_INVALID'};
  const deliveryRef=ref(lock.kind==='EVENT'?'sheets_event_delivery':'sheets_sync_delivery',lock.key),delivery=(await tx.get(deliveryRef)).data();
  if(!delivery||delivery.attempt!==lock.attempt||delivery.targetId!==COPY)return {status:'LOCK_DELIVERY_DIVERGENT'};
  if(delivery.status!=='CLAIMED'||Object.hasOwn(delivery,'intent')||Object.hasOwn(delivery,'stage')||Object.hasOwn(delivery,'extension'))return {status:'INTENT_OR_STATE_REQUIRES_MANUAL_REVIEW'};
  if(typeof delivery.projectionHash!=='string'||! /^[a-f0-9]{64}$/.test(delivery.projectionHash))return {status:'LOCK_DELIVERY_DIVERGENT'};
  const approvalHash=hash({actor,openingDate:phase.openingDate,lock,delivery});
  return {status:'CLAIM_CANCEL_CANDIDATE',actor,lock,delivery,deliveryRef,approvalHash};
 }
 const publicResult=s=>({mode:'TEST_COPY_CANCEL_BEFORE_ARM',status:s.status,releaseAllowed:s.status==='CLAIM_CANCEL_CANDIDATE',productionWriteAllowed:false,...(s.approvalHash?{approvalHash:s.approvalHash,key:s.lock.key,kind:s.lock.kind,attempt:s.lock.attempt}:{})});
 async function preview(c){return opts.db.runTransaction(async tx=>publicResult(await inspect(tx,c)));}
 async function apply(p,c){
  if(p?.confirm!==true||typeof p.approvalHash!=='string'||! /^[a-f0-9]{64}$/.test(p.approvalHash)||typeof p.reason!=='string'||!p.reason.trim()||p.reason.trim().length>500)fail('invalid-argument','Confirmation, empreinte et motif requis.');
  return opts.db.runTransaction(async tx=>{
   const s=await inspect(tx,c);if(s.status!=='CLAIM_CANCEL_CANDIDATE')return publicResult(s);
   if(s.approvalHash!==p.approvalHash)fail('aborted','Réservation modifiée depuis la prévisualisation.');
   const auditRef=ref('sheets_recovery_audit',hash([COPY,s.lock.kind,s.lock.key,s.lock.attempt]));
   if((await tx.get(auditRef)).data())fail('already-exists','Annulation déjà journalisée.');
   tx.create(auditRef,{kind:s.lock.kind,key:s.lock.key,attempt:s.lock.attempt,targetId:COPY,actor:s.actor,reason:p.reason.trim(),approvalHash:s.approvalHash,projectionHash:s.delivery.projectionHash,action:'CANCEL_BEFORE_ARM',createdAt:timestamp()});
   tx.set(s.deliveryRef,{...s.delivery,status:'CANCELLED_BEFORE_ARM',details:{reason:'ADMIN_CANCEL_BEFORE_ARM'},updatedAt:timestamp()});
   tx.set(lockRef,{attempt:null,key:null,targetId:COPY});
   // Outbox and owned cells unchanged. A future attempt revalidates source and plan.
   return {mode:'TEST_COPY_CANCEL_BEFORE_ARM',status:'CANCELLED_BEFORE_ARM',releaseAllowed:false,productionWriteAllowed:false};
  });
 }
 return {preview,apply};
}
module.exports={createClaimCancel};
