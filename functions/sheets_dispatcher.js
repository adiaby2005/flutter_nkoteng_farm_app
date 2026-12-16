'use strict';
// Internal orchestration for test-copy recipe only. No scheduler or callable export.
// Workers still require a genuine administrator context: never manufacture an Auth token.
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const {day}=require('./sheets_preview');
const statuses=['PENDING_REVIEW','RETRYABLE_READ_ERROR'];
const stop=new Set(['UNCERTAIN','MANUAL_RECOVERY_REQUIRED']);
function createDispatcher(opts,{daily,event,targetId}){
 const {farm,ref,uid,fail}=core(opts);
 const enabled=opts.sheetsDispatchTestEnabled===true&&opts.sheetsWorkerTestEnabled===true&&typeof targetId==='string'&&targetId===opts.sheetsTestCopyId;
 async function run(c){
  if(!enabled)fail('failed-precondition','Distribution de recette désactivée.');
  const selected=await opts.db.runTransaction(async tx=>{
   if(!isAdmin((await tx.get(ref('users',uid(c)))).data(),c))fail('permission-denied','Administrateur actif requis.');
   const phase=(await tx.get(ref('commercial_cutover','current'))).data();
   if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate)return {status:'PHASE_BLOCKED',jobs:[]};
   const lock=(await tx.get(ref('sheets_event_locks','copy'))).data();
   if(lock?.attempt)return {status:'MANUAL_RECOVERY_REQUIRED',jobs:[]};
   const jobs=[];
   for(const [kind,collection] of [['daily','sheets_sync_outbox'],['event','sheets_event_outbox']]){
    const q=farm.collection(collection).where('status','in',statuses).orderBy(opts.documentId()).limit(5);
    const docs=(await tx.get(q)).docs;
    for(const doc of docs){const v=doc.data();const key=doc.id;
     if(kind==='daily'&&/^DAILY_\d{4}-\d{2}-\d{2}$/.test(key)&&day(key.slice(6))===key.slice(6)&&v.date===key.slice(6)&&v.date>phase.openingDate)jobs.push({kind,key:key.slice(6)});
     else if(kind==='event'&&/^[a-f0-9]{64}$/.test(key)&&v.event?.source==='REAL_OPERATION'&&typeof v.event.date==='string'&&day(v.event.date)===v.event.date&&v.event.date>phase.openingDate)jobs.push({kind,key});
     else return {status:'INVALID_QUEUE_ENTRY',jobs:[]};
    }
   }
   return {status:'READY',jobs};
  });
  const result={status:selected.status,processed:[],remaining:selected.jobs.length,productionWriteAllowed:false};
  if(selected.status!=='READY')return result;
  for(const job of selected.jobs){
   let r;try{r=await (job.kind==='daily'?daily:event).run(job.key,c);}catch{result.status='DISPATCH_STOPPED';return result;}
   if(typeof r?.status!=='string'){result.status='DISPATCH_STOPPED';return result;}
   result.processed.push({...job,status:r.status});result.remaining--;
   if(stop.has(r.status)){result.status=r.status;return result;}
  }
  result.status='BATCH_COMPLETE';return result;
 }
 return {run};
}
module.exports={createDispatcher};
