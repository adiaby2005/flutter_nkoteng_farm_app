'use strict';
// Candidate outbox. No scheduled consumer, no direct client route, no external writes.
const {project,hash}=require('./sheets_daily_projection');
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
module.exports=opts=>{
 const {ref,fail,uid,timestamp}=core(opts);
 const key=date=>'DAILY_'+date;
 async function prepare(tx,input){
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();
  if(phase?.phase!=='LIVE')fail('failed-precondition','Exploitation réelle requise pour la synchronisation.');
  let p;try{p=project({...input,cutoff:phase.openingDate});}catch(e){fail('failed-precondition',e.message);}
  const target=ref('sheets_sync_outbox',key(p.date)),old=await tx.get(target);
  if(old.exists){const v=old.data();if(v.revision===p.revision&&v.projectionHash===p.projectionHash)return ()=>{};if(!Number.isSafeInteger(v.revision)||v.revision>=p.revision)fail('aborted','Révision de synchronisation non croissante.');}
  return ()=>tx.set(target,{...p,kind:'DAILY_DECLARATION',status:'PENDING_REVIEW',queuedAt:timestamp(),attempts:0});
 }
 // Read transaction verifies phase, admin, current declaration and current group stamps using injected workspace reader.
 async function inspectTx(tx,date,c,read){
  const u=uid(c),s=await tx.get(ref('users',u));if(!isAdmin(s.data(),c))fail('permission-denied','Administrateur actif requis.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();if(phase?.phase!=='LIVE')fail('failed-precondition','Exploitation réelle requise.');
  const q=await tx.get(ref('sheets_sync_outbox',key(date)));if(!q.exists)fail('not-found','Synchronisation absente.');const job=q.data();
  const state=await read(tx,date,c),d=state.declaration;
  if(!state.complete||!d||d.sourceVersion!==state.version||job.sourceVersion!==state.version||d.revision!==job.revision)return {status:'STALE_SOURCE',date,writeAllowed:false};
  const p=project({date,rows:state.rows,values:d.values,revision:d.revision,sourceVersion:state.version,cutoff:phase.openingDate});
  if(p.projectionHash!==job.projectionHash||hash({sheet:job.sheet,date:job.date,revision:job.revision,sourceVersion:job.sourceVersion,fields:job.fields,review:job.review})!==job.projectionHash)fail('failed-precondition','Empreinte de projection incohérente.');
  return {status:'READY_FOR_PREVIEW',projection:p,writeAllowed:false};
 }
 async function inspect(date,c,read){return opts.db.runTransaction(tx=>inspectTx(tx,date,c,read));}
 return {prepare,inspect,inspectTx};
};
