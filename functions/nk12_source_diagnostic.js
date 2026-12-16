'use strict';
// Administrative source revalidation. No Sheets calls, no queue mutation, no write permission.
const core=require('./business_core');const {isAdmin}=require('./access_guard');
const {isDeepStrictEqual:eq}=require('node:util');
const {hash}=require('./sheets_daily_projection');
const {projectEvent}=require('./sheets_event_projection');
const {verifyEventSource}=require('./sheets_source_revalidation');
const {verifyOtherSource}=require('./sheets_other_source_review');
const {day}=require('./sheets_preview');
module.exports=opts=>{
 const {ref,uid,fail}=core(opts);const read=require('./daily_report_workspace')(opts).read;
 async function inspect(d,c){
  const kind=d?.kind,key=d?.id;
  if(kind==='daily'?!(typeof key==='string'&&/^DAILY_\d{4}-\d{2}-\d{2}$/.test(key)):kind!=='events'||typeof key!=='string'||! /^[a-f0-9]{64}$/.test(key))fail('invalid-argument','File ou identifiant invalide.');
  return opts.db.runTransaction(async tx=>{
   if(!isAdmin((await tx.get(ref('users',uid(c)))).data(),c))fail('permission-denied','Administrateur actif requis.');
   const phase=(await tx.get(ref('commercial_cutover','current'))).data();
   if(phase?.phase!=='LIVE'||typeof phase.openingDate!=='string'||day(phase.openingDate)!==phase.openingDate)fail('failed-precondition','Exploitation réelle requise.');
   const result=(status,review=[])=>({status,review,writeAllowed:false,productionWriteAllowed:false});
   if(kind==='daily'){
    const date=key.slice(6);if(day(date)!==date||date<=phase.openingDate)fail('invalid-argument','Date hors exploitation.');
    const r=await require('./sheets_sync_queue')(opts).inspectTx(tx,date,c,read);return result(r.status,r.projection?.review??[]);
   }
   const q=(await tx.get(ref('sheets_event_outbox',key))).data();if(!q)fail('not-found','Événement absent.');
   const e=q.event;if(!e||hash([e.kind,e.id])!==key||q.writeAllowed!==false||!Array.isArray(q.review))return result('NEEDS_REVIEW',['OUTBOX_DIVERGENT']);
   let p=null;try{p=projectEvent(e,phase.openingDate);}catch{}
   if(!eq(p,q.projection)||(!p&&!q.review.includes('PROJECTION_NON_REPRESENTABLE'))||p?.review.some(x=>!q.review.includes(x)))return result('NEEDS_REVIEW',['PROJECTION_DIVERGENT']);
   const check=e.kind==='FARM_RECEIPT'?await verifyEventSource(opts,tx,e,phase.openingDate):await verifyOtherSource(opts,tx,e,phase.openingDate);
   return result(check.status,[...new Set([...q.review,...(check.review??[]),...(check.reason?[check.reason]:[])])]);
  });
 }
 return {inspect};
};
