'use strict';
// Internal candidate. Durable cursor and an independent batch reservation.
// Not wired to any cloud entry point: integration must use an isolated test database.
const {randomUUID}=require('node:crypto');
const core=require('./business_core');
const {COPY}=require('./sheets_technical_probe');
const {createReceiptBatch}=require('./sheets_receipt_batch');
const valid=k=>k===null||(typeof k==='string'&&/^[a-f0-9]{64}$/.test(k));
const DEMO_FARM='farm_nkoteng_sync_demo';
function createSchedule(opts,adapter){
 if(opts.sheetsReceiptScheduleTestEnabled!==true||opts.farmId!==DEMO_FARM||opts.sheetsTestCopyId!==COPY||adapter.id!==COPY)throw Error('Recette isolée requise.');
 const {ref,timestamp}=core(opts),state=ref('sheets_schedule_state','receipts_copy');
 const batch=createReceiptBatch(opts,adapter);
 async function run(){
  const attempt=randomUUID();
  const claim=await opts.db.runTransaction(async tx=>{
   const old=(await tx.get(state)).data();
   if(old&&(old.targetId!==COPY||!valid(old.cursor)))return {status:'STATE_INVALID'};
   if(old?.attempt||old?.status==='BLOCKED')return {status:'SCHEDULE_RECOVERY_REQUIRED'};
   const cursor=old?.cursor??null;
   tx.set(state,{targetId:COPY,cursor,attempt,status:'RUNNING',updatedAt:timestamp()});return {status:'CLAIMED',cursor};
  });
  if(claim.status!=='CLAIMED')return claim;
  let result;
  try{result=await batch.run(claim.cursor);}catch{return {status:'SCHEDULE_RECOVERY_REQUIRED'};}
  // A crash or failed commit preserves the batch reservation. No automatic timeout takeover.
  return opts.db.runTransaction(async tx=>{
   const old=(await tx.get(state)).data();if(old?.attempt!==attempt||old.targetId!==COPY||old.cursor!==claim.cursor)return {status:'SCHEDULE_STATE_CHANGED'};
   const complete=result.status==='BATCH_COMPLETE'&&valid(result.nextCursor);
   const safeNoop=result.status==='PHASE_BLOCKED';
   const cursor=complete?result.nextCursor:claim.cursor;
   let blocked=null;
   // Bind the batch interruption to the exact operation attempt, not just its key.
   const last=result.processed?.at(-1);
   if(result.status==='UNCERTAIN'&&last?.status==='UNCERTAIN'&&valid(last.key)&&last.key!==null){
    const lock=(await tx.get(ref('sheets_event_locks','copy'))).data();
    const d=(await tx.get(ref('sheets_event_delivery',last.key))).data();
    if(lock?.kind==='EVENT'&&lock.targetId===COPY&&lock.key===last.key&&typeof lock.attempt==='string'&&lock.attempt&&d?.attempt===lock.attempt&&d.targetId===COPY&&d.status==='UNCERTAIN')blocked={key:last.key,attempt:lock.attempt,projectionHash:d.projectionHash};
   }
   tx.set(state,{targetId:COPY,cursor,attempt:complete||safeNoop?null:attempt,status:complete?'IDLE':safeNoop?'PHASE_BLOCKED':'BLOCKED',lastResult:result.status,blocked,updatedAt:timestamp()});
   return {status:result.status,cursor,processed:result.processed?.length??0,skipped:result.skipped??0,blocked:!complete&&!safeNoop};
  });
 }
 return {run};
}
module.exports={createSchedule,DEMO_FARM};
