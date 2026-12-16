'use strict';
// Internal candidate only: a bounded sweep, using the same strict source worker.
// No callable, scheduler export, production destination or synthetic Auth context.
const core=require('./business_core');
const {COPY}=require('./sheets_technical_probe');
const {day}=require('./sheets_preview');
const {createTechnicalReceiptRunner}=require('./sheets_source_revalidation');
const validKey=k=>typeof k==='string'&&/^[a-f0-9]{64}$/.test(k);
const statuses=['PENDING_REVIEW','RETRYABLE_READ_ERROR'];
function createReceiptBatch(opts,adapter){
 const {farm,ref,fail}=core(opts);
 if(opts.sheetsReceiptBatchTestEnabled!==true||opts.sheetsTestCopyId!==COPY||adapter.id!==COPY)throw Error('Distribution technique de recette non autorisée.');
 // Limit extension to separate explicit tests; a receipt sweep cannot resize a sheet.
 const worker=createTechnicalReceiptRunner({...opts,sheetsAutoExtendTest:false},adapter);
 async function run(cursor=null){
  if(cursor!==null&&!validKey(cursor))fail('invalid-argument','Curseur invalide.');
  const base={mode:'TEST_COPY_RECEIPT_BATCH',productionWriteAllowed:false,processed:[],skipped:0,nextCursor:cursor};
  const selected=await opts.db.runTransaction(async tx=>{
   const phase=(await tx.get(ref('commercial_cutover','current'))).data();
   if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate)return {status:'PHASE_BLOCKED'};
   const lock=(await tx.get(ref('sheets_event_locks','copy'))).data();if(lock?.attempt)return {status:'MANUAL_RECOVERY_REQUIRED'};
   let q=farm.collection('sheets_event_outbox').where('status','in',statuses).orderBy(opts.documentId());
   if(cursor!==null)q=q.startAfter(cursor);
   const docs=(await tx.get(q.limit(26))).docs;
   return {status:'READY',docs:docs.slice(0,25).map(d=>({key:d.id,value:d.data()})),more:docs.length>25,cutoff:phase.openingDate};
  });
  if(selected.status!=='READY')return {...base,status:selected.status};
  const result={...base,status:'BATCH_COMPLETE'};
  for(const {key,value:v} of selected.docs){
   if(!validKey(key)||!v||!statuses.includes(v.status))return {...result,status:'INVALID_QUEUE_ENTRY'};
   // The cursor only advances after a job has a definite result; on interruption retry the page.
   if(v.event?.kind!=='FARM_RECEIPT'){result.skipped++;result.nextCursor=key;continue;}
   if(v.event.source!=='REAL_OPERATION'||day(v.event.date)!==v.event.date||v.event.date<=selected.cutoff)return {...result,status:'INVALID_QUEUE_ENTRY'};
   let r;try{r=await worker.run(key);}catch{return {...result,status:'DISPATCH_STOPPED'};}
   result.processed.push({key,status:r.status,...(r.reason?{reason:r.reason}:{})});
   if(!['SYNCED','ALREADY_SYNCED','NEEDS_REVIEW','RETRYABLE_READ_ERROR','STALE_SOURCE'].includes(r.status))return {...result,status:r.status==='UNCERTAIN'||r.status==='MANUAL_RECOVERY_REQUIRED'?r.status:'DISPATCH_STOPPED'};
   result.nextCursor=key;
   if(result.processed.length===5){result.nextCursor=selected.more||key!==selected.docs.at(-1)?.key?key:null;return result;}
  }
  if(!selected.more)result.nextCursor=null;
  return result;
 }
 return {run};
}
module.exports={createReceiptBatch};
