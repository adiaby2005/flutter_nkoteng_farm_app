'use strict';
// Candidate, not exported or scheduled. A trusted server adapter may write ONLY to the test copy.
const {randomUUID}=require('node:crypto');
const {hash}=require('./sheets_daily_projection');
const {day,spreadsheetId,sheetsHttpError}=require('./sheets_preview');
const {preview}=require('./sheets_daily_preview');
const core=require('./business_core');
const same=(a,b)=>a===b;
// Ownership is granted only to values verified after this worker's acknowledged write.
// A value already present before the first write is never automatically owned.
function planCells(report,owned={}){
 const writes=[],conflicts=[],formulas=[];
 for(const c of report.cells){
  if(c.status.startsWith('FORMULA_')){formulas.push(c);continue;}
  if(c.status==='UNCHANGED')continue;
  if(c.status==='EMPTY_CANDIDATE'&&c.proposed==='')continue;
  if(c.proposed===''){conflicts.push(c);continue;}
  if(c.status==='EMPTY_CANDIDATE'&&!Object.hasOwn(owned,c.header))writes.push(c);
  else if(c.status==='EXISTING_VALUE_REVIEW'&&c.literal===true&&Object.hasOwn(owned,c.header)&&same(c.before,owned[c.header]))writes.push(c);
  else conflicts.push(c);
 }
 return {writes,conflicts,formulas,review:report.review??[]};
}
function copyAdapter({url,productionUrl,snapshot,token,fetchImpl=fetch}){
 const id=spreadsheetId(url),prod=spreadsheetId(productionUrl);if(id===prod)throw Error('Copie distincte obligatoire.');
 const read=projection=>preview({url,productionUrl,snapshot,projection,token,fetchImpl,includeInputKind:true});
 async function write(projection,report,cells){
  // Re-read headers, date, cells and formula status immediately before external mutation.
  const fresh=await read(projection);
  if(fresh.row!==report.row||fresh.projectionHash!==report.projectionHash||hash(fresh.cells)!==hash(report.cells))throw Error('Prévisualisation modifiée avant écriture.');
  if(!cells.length||cells.some(c=>!fresh.cells.some(x=>hash(x)===hash(c))||!['EMPTY_CANDIDATE','EXISTING_VALUE_REVIEW'].includes(c.status)))throw Error('Cellules non autorisées.');
  const data=cells.map(c=>({range:`'Rapport Journalier'!${c.cell}`,majorDimension:'ROWS',values:[[c.proposed]]}));
  const r=await fetchImpl(`https://sheets.googleapis.com/v4/spreadsheets/${id}/values:batchUpdate`,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({valueInputOption:'RAW',data}),redirect:'error',signal:AbortSignal.timeout(25000)});
  if(!r.ok)throw await sheetsHttpError(r,'écriture contrôlée',token);
  const result=await r.json();if(result.spreadsheetId!==id||result.totalUpdatedCells!==data.length||result.totalUpdatedSheets!==1)throw Error('Accusé de réception non conforme.');
 }
 return {id,read,write};
}
module.exports={planCells,copyAdapter,createWorker(opts,adapter,readSource){
 const {ref,fail,timestamp}=core(opts),queue=require('./sheets_sync_queue')(opts);
 // No configuration from callable data. Explicit opt-in in trusted server configuration only.
 const allowed=opts.sheetsWorkerTestEnabled===true&&typeof opts.sheetsTestCopyId==='string'&&adapter.id===opts.sheetsTestCopyId;
 async function run(date,c){
  if(!allowed)fail('failed-precondition','Consommateur de recette non activé.');
  if(typeof date!=='string'||day(date)!==date)fail('invalid-argument','Date invalide.');
  const key='DAILY_'+date,stateRef=ref('sheets_sync_delivery',key),jobRef=ref('sheets_sync_outbox',key),lockRef=ref('sheets_event_locks','copy'),attempt=randomUUID();
  const claim=await opts.db.runTransaction(async tx=>{
   const ready=await queue.inspectTx(tx,date,c,readSource),old=(await tx.get(stateRef)).data()??{},lock=(await tx.get(lockRef)).data()??{};
   if(ready.status!=='READY_FOR_PREVIEW')return {status:ready.status};
   if(old.targetId&&old.targetId!==adapter.id)fail('failed-precondition','Destination différente : rapprochement requis.');
   if(lock.attempt||['CLAIMED','ARMED','UNCERTAIN'].includes(old.status))return {status:'MANUAL_RECOVERY_REQUIRED'};
   if(old.status==='SYNCED'&&old.projectionHash===ready.projection.projectionHash)return {status:'ALREADY_SYNCED'};
   const owned=old.owned??{};tx.set(lockRef,{attempt,key,targetId:adapter.id,kind:'DAILY'});tx.set(stateRef,{targetId:adapter.id,status:'CLAIMED',attempt,projectionHash:ready.projection.projectionHash,revision:ready.projection.revision,owned,updatedAt:timestamp()});
   return {status:'CLAIMED',projection:ready.projection,owned};
  });
  if(claim.status!=='CLAIMED')return claim;
  const p=claim.projection;
  // Persist result and update outbox only if the source still corresponds to this revision.
  async function finish(status,details,owned){return opts.db.runTransaction(async tx=>{
   const old=(await tx.get(stateRef)).data(),lock=(await tx.get(lockRef)).data();if(old?.attempt!==attempt||lock?.attempt!==attempt)fail('aborted','Tentative remplacée.');
   let fresh=false;try{const r=await queue.inspectTx(tx,date,c,readSource);fresh=r.status==='READY_FOR_PREVIEW'&&r.projection.projectionHash===p.projectionHash;}catch{/* preserve intent even if authorization or source changed */}
   const finalStatus=status==='UNCERTAIN'?status:!fresh?'STALE_SOURCE':status;
   tx.set(stateRef,{...old,status:finalStatus,owned,details,updatedAt:timestamp()});
   if(fresh)tx.set(jobRef,{status:finalStatus,deliveryUpdatedAt:timestamp()},{merge:true});
   if(finalStatus!=='UNCERTAIN')tx.set(lockRef,{attempt:null,key:null,targetId:adapter.id});
   return {status:finalStatus,...details,writeAllowed:false};
  });}
  let armed=false;
  try{
   const report=await adapter.read(p);const plan=planCells(report,claim.owned);
   if(plan.conflicts.length||plan.review.length)return await finish('NEEDS_REVIEW',{conflicts:plan.conflicts,review:plan.review,formulaChecks:plan.formulas},claim.owned);
   if(!plan.writes.length){const status=plan.formulas.some(x=>x.status!=='FORMULA_MATCH')?'NEEDS_REVIEW':'SYNCED';return await finish(status,{writtenCells:0,formulaChecks:plan.formulas},claim.owned);}
   const intent=await opts.db.runTransaction(async tx=>{
    const ready=await queue.inspectTx(tx,date,c,readSource),old=(await tx.get(stateRef)).data(),lock=(await tx.get(lockRef)).data();
    if(lock?.attempt!==attempt||old?.attempt!==attempt||old.status!=='CLAIMED'||ready.status!=='READY_FOR_PREVIEW'||ready.projection.projectionHash!==p.projectionHash)return false;
    tx.set(stateRef,{...old,status:'ARMED',intent:plan.writes,updatedAt:timestamp()});return true;
   });
   if(!intent)return await finish('STALE_SOURCE',{writtenCells:0},claim.owned);
   armed=true;await adapter.write(p,report,plan.writes);
   const after=await adapter.read(p);
   if(after.row!==report.row||after.projectionHash!==p.projectionHash||plan.writes.some(w=>!after.cells.some(x=>x.header===w.header&&x.cell===w.cell&&x.status==='UNCHANGED'&&x.before===w.proposed)))throw Error('Vérification des cellules écrites non conforme.');
   const owned={...claim.owned};for(const w of plan.writes)owned[w.header]=w.proposed;
   const outstanding=planCells(after,owned),status=outstanding.conflicts.length||outstanding.writes.length||outstanding.review.length||outstanding.formulas.some(x=>x.status!=='FORMULA_MATCH')?'NEEDS_REVIEW':'SYNCED';
   return await finish(status,{writtenCells:plan.writes.length,formulaChecks:outstanding.formulas,conflicts:outstanding.conflicts},owned);
  }catch(e){
   // If write outcome or final transaction is uncertain, do not retry automatically and do not claim ownership.
   // No raw network errors/tokens in persisted records.
   return await finish(armed?'UNCERTAIN':'RETRYABLE_READ_ERROR',{writtenCells:null,reason:armed?'RESULTAT_ECRITURE_A_RAPPROCHER':'LECTURE_A_REESSAYER'},claim.owned);
  }
 }
 return {run};
}};
