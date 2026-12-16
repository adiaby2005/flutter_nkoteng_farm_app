'use strict';
// Internal test-copy consumer; no callable/scheduler. Global reservation serializes row allocation.
const {randomUUID}=require('node:crypto');
const {isDeepStrictEqual}=require('node:util');
const {hash}=require('./sheets_daily_projection');
const {day}=require('./sheets_preview');
const {projectEvent}=require('./sheets_event_projection');
const {planEventRow,MARKER}=require('./sheets_event_row_plan');
const {createCopyClient,blocked,col,quote}=require('./sheets_marker_setup');
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const value=c=>c?.userEnteredValue?.stringValue??c?.userEnteredValue?.numberValue??c?.userEnteredValue?.boolValue??null;
const blank=c=>c?.userEnteredValue==null&&c?.effectiveValue==null&&c?.note===undefined&&c?.dataValidation===undefined;
const idx=c=>[...c].reduce((n,x)=>n*26+x.charCodeAt(0)-64,0)-1;
const serial=d=>(Date.parse(d+'T00:00:00Z')-Date.UTC(1899,11,30))/86400000;
function copyEventAdapter(opts){
 const client=createCopyClient(opts);const {id,expected}=client;
 async function read(p,cutoff,owned={},options={}){
  const meta=await client.inspect();if(!meta.readyForSetup||meta.pending)throw Error('Marqueurs techniques non initialisés.');
  const t=meta.columns.find(c=>c.sheet===p.sheet),h=expected.find(s=>s.name===p.sheet)?.headers;if(!t||!h||!Number.isSafeInteger(t.columnCount)||t.columnCount>100)throw Error('Feuille non admissible.');
  const b=await client.grid([`${quote(t.sheet)}!A1:${col(t.columnCount)}${t.rowCount}`]),s=b.sheets?.[0],g=s?.data?.[0];
  if(b.sheets?.length!==1||s?.properties?.sheetId!==t.sheetId||s.properties.title!==t.sheet||s.properties.sheetType!=='GRID'||s.properties.gridProperties?.rowCount!==t.rowCount||s.properties.gridProperties?.columnCount!==t.columnCount||s.data?.length!==1||(g.startRow??0)!==0||(g.startColumn??0)!==0||(g.rowData?.length??0)>t.rowCount)throw Error('Grille événement incohérente.');
  const rs=g.rowData??[],headers=[...h,MARKER];if(headers.some((x,i)=>x!==value(rs[0]?.values?.[i])))throw Error('En-têtes modifiés.');
  const rows=Array.from({length:t.rowCount-1},(_,i)=>({row:i+2,cells:(rs[i+1]?.values??[]).slice(0,headers.length)}));
  // Never reuse an old gap or row with notes, validation, formulas or values in OTHER columns.
  let last=1;for(let i=1;i<rs.length;i++)if((rs[i].values??[]).some(c=>!blank(c)))last=i+1;
  for(const r of rows)if(r.row<=last&&r.cells.every(c=>c?.userEnteredValue==null&&c?.effectiveValue==null))r.cells=[{userEnteredValue:{stringValue:'[RESERVED_HISTORY]'}}];
  const plan=planEventRow({snapshot:opts.snapshot,projection:p,headers,rows,cutoff,owned});
  let writes=[];if(plan.status==='NEW_ROW_CANDIDATE')writes=[{column:'A',value:serial(p.date),date:true},...plan.fields,{column:t.column,value:p.rowKey}];else if(plan.status==='UPDATE_CANDIDATE')writes=plan.writes;
  if(writes.length&&writes.some(w=>{const c=idx(w.column),cell=rs[plan.row-1]?.values?.[c];return blocked(s,plan.row-1,plan.row,c,c+1)||cell?.note!==undefined||cell?.dataValidation!==undefined;}))return {status:'NEEDS_REVIEW',reason:'TARGET_PROTECTED',writes:[]};
  // Optional server-only evidence for recovery of a new receipt row. No full row is returned.
  let evidence;
  if(options.recoveryEvidence===true&&plan.status==='UNCHANGED'&&p.kind==='FARM_RECEIPT'){
   const expected=[{column:'A',value:serial(p.date)},...p.fields,{column:t.column,value:p.rowKey}];
   const cells=rs[plan.row-1]?.values??[],allowed=new Set(expected.map(w=>idx(w.column)));
   const exact=expected.every(w=>{const c=cells[idx(w.column)],v=typeof w.value==='number'?{numberValue:w.value}:{stringValue:w.value};return isDeepStrictEqual(c?.userEnteredValue,v)&&isDeepStrictEqual(c?.effectiveValue,v)&&c?.note===undefined&&c?.dataValidation===undefined&&!blocked(s,plan.row-1,plan.row,idx(w.column),idx(w.column)+1);});
   // A new receipt should not carry other entered/effective values, notes or validations.
   // Even a newly inserted formula outside the intended cells requires manual review.
   evidence={exact:exact&&cells.every((c,i)=>allowed.has(i)||blank(c)),rowHash:hash(cells)};
  }
  return {status:plan.status,row:plan.row??null,sheetId:t.sheetId,...(evidence?{evidence}:{}),capacity:{rowCount:t.rowCount,lastOccupiedRow:last,tailRows:t.rowCount-last,columnCount:t.columnCount},writes,conflicts:plan.conflicts??[],review:plan.review??[],fingerprint:hash({plan,writes,target:rs[(plan.row??1)-1]?.values??[],sheetId:t.sheetId})};
 }
 async function write(p,cutoff,owned,report){const fresh=await read(p,cutoff,owned);if(!report.writes.length||fresh.fingerprint!==report.fingerprint||fresh.status!==report.status)throw Error('Plan événement modifié.');
  const requests=fresh.writes.map(w=>{const n=idx(w.column),v=typeof w.value==='number'?{numberValue:w.value}:{stringValue:w.value};return {updateCells:{start:{sheetId:fresh.sheetId,rowIndex:fresh.row-1,columnIndex:n},rows:[{values:[{userEnteredValue:v,...(w.date?{userEnteredFormat:{numberFormat:{type:'DATE',pattern:'dd/mm/yyyy'}}}:{})}]}],fields:w.date?'userEnteredValue,userEnteredFormat.numberFormat':'userEnteredValue'}};});
  const r=await client.call(':batchUpdate','POST',{requests});if(r.replies?.length!==requests.length)throw Error('Accusé événement non conforme.');
 }
 // Only a genuinely exhausted grid is eligible. No extension on a protected target,
 // missing marker, bad projection or historical conflict. No shrink or insertion in history.
 async function extend(p,cutoff,owned,report){
  const fresh=await read(p,cutoff,owned);const cap=fresh.capacity;
  if(report.fingerprint!==fresh.fingerprint||JSON.stringify(report.capacity)!==JSON.stringify(cap)||fresh.status!=='NO_EMPTY_ROW'||!cap||cap.tailRows!==0||cap.rowCount+100>10000)throw Error('Extension non admissible ou plan modifié.');
  const r=await client.call(':batchUpdate','POST',{requests:[{appendDimension:{sheetId:fresh.sheetId,dimension:'ROWS',length:100}}]});
  if(r.replies?.length!==1)throw Error('Accusé extension non conforme.');
  const after=await read(p,cutoff,owned);if(after.capacity?.rowCount!==cap.rowCount+100||after.sheetId!==fresh.sheetId||after.status!=='NEW_ROW_CANDIDATE')throw Error('Extension non vérifiée : rapprochement requis.');
  return {oldRows:cap.rowCount,newRows:after.capacity.rowCount};
 }
 return {id,read,write,extend};
}
function createEventWorker(opts,adapter){
 const {ref,fail,uid,timestamp}=core(opts);const technical=opts.sheetsTechnicalCapability;const enabled=opts.sheetsWorkerTestEnabled===true&&opts.sheetsTestCopyId===adapter.id&&typeof adapter.id==='string';
 async function run(key,c){
  if(!enabled)fail('failed-precondition','Consommateur de recette non activé.');if(typeof key!=='string'||! /^[a-f0-9]{64}$/.test(key))fail('invalid-argument','Clé invalide.');
  const jobRef=ref('sheets_event_outbox',key),deliveryRef=ref('sheets_event_delivery',key),lockRef=ref('sheets_event_locks','copy'),attempt=randomUUID();
  async function inspect(tx){if(!technical||c!==technical){const user=(await tx.get(ref('users',uid(c)))).data();if(!isAdmin(user,c))fail('permission-denied','Administrateur actif requis.');}const phase=(await tx.get(ref('commercial_cutover','current'))).data();if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate)fail('failed-precondition','Exploitation réelle requise.');const j=(await tx.get(jobRef)).data();if(!j||hash([j.event?.kind,j.event?.id])!==key||j.event?.date<=phase.openingDate)fail('failed-precondition','Source événement invalide.');if(!Array.isArray(j.review))fail('failed-precondition','Contrôles source absents.');if(j.review.length||!j.projection)return {blocked:true};const p=projectEvent(j.event,phase.openingDate);if(!isDeepStrictEqual(p,j.projection)||p.rowKey!==key||p.review.length)fail('failed-precondition','Projection modifiée.');if(opts.sheetsStrictSourceCheck===true||technical){const source=await require('./sheets_source_revalidation').verifyEventSource(opts,tx,j.event,phase.openingDate);if(source.status!=='SOURCE_VERIFIED')return {blocked:true,reason:source.reason};}return {p,cutoff:phase.openingDate};}
  const managed=!!technical&&c===technical;
  const selectable=j=>['PENDING_REVIEW','RETRYABLE_READ_ERROR'].includes(j?.status);
  const claim=await opts.db.runTransaction(async tx=>{
   const r=await inspect(tx),old=(await tx.get(deliveryRef)).data()??{},lock=(await tx.get(lockRef)).data()??{},job=managed?(await tx.get(jobRef)).data():null;
   if(old.targetId&&old.targetId!==adapter.id)fail('failed-precondition','Destination différente.');
   if(lock.attempt||['CLAIMED','ARMED','UNCERTAIN'].includes(old.status))return {status:'MANUAL_RECOVERY_REQUIRED'};
   const review=reason=>{if(managed&&selectable(job))tx.set(jobRef,{status:'NEEDS_REVIEW',lastSyncReason:reason},{merge:true});return {status:'NEEDS_REVIEW',reason};};
   if(r.blocked)return review(r.reason??'SOURCE_REVIEW_REQUIRED');
   if(old.status==='SYNCED'&&old.projectionHash===r.p.projectionHash){if(managed&&selectable(job))tx.set(jobRef,{status:'SYNCED'},{merge:true});return {status:'ALREADY_SYNCED'};}
   if(old.projectionHash&&old.projectionHash!==r.p.projectionHash)return review('PROJECTION_CHANGED');
   if(managed&&!selectable(job))return {status:'NEEDS_REVIEW',reason:'QUEUE_NOT_ELIGIBLE'};
   const attempts=managed?(job.attempts??0):0;
   if(managed&&(!Number.isSafeInteger(attempts)||attempts<0||attempts>=3))return review('RETRY_LIMIT_REACHED');
   const owned=old.owned??{};
   tx.set(lockRef,{attempt,key,targetId:adapter.id,kind:'EVENT'});
   tx.set(deliveryRef,{attempt,targetId:adapter.id,status:'CLAIMED',projectionHash:r.p.projectionHash,owned,updatedAt:timestamp()});
   if(managed)tx.set(jobRef,{attempts:attempts+1},{merge:true});
   return {...r,owned,status:'CLAIMED',attempts:attempts+1};
  });
  if(claim.status!=='CLAIMED')return claim;const {p,cutoff,owned}=claim;let armed=false,extension=null;
  async function finish(status,detail,ownedNow){if(extension)detail={...detail,extension};return opts.db.runTransaction(async tx=>{
   const old=(await tx.get(deliveryRef)).data(),lock=(await tx.get(lockRef)).data(),job=managed?(await tx.get(jobRef)).data():null;
   if(old?.attempt!==attempt||lock?.attempt!==attempt)fail('aborted','Réservation remplacée.');
   let fresh=false;try{const r=await inspect(tx);fresh=!r.blocked&&r.p.projectionHash===p.projectionHash&&r.cutoff===cutoff;}catch{}
   let final=status==='UNCERTAIN'?status:!fresh?'STALE_SOURCE':status;
   // A source changed after arming may have already been written. Do not release.
   if(managed&&armed&&!fresh){final='UNCERTAIN';detail={...detail,reason:'SOURCE_CHANGED_AFTER_ARM'};}
   if(managed&&final==='RETRYABLE_READ_ERROR'&&claim.attempts>=3){final='NEEDS_REVIEW';detail={...detail,reason:'RETRY_LIMIT_REACHED'};}
   tx.set(deliveryRef,{...old,status:final,details:detail,owned:ownedNow,updatedAt:timestamp()});
   if(fresh||managed&&selectable(job)&&job.projection?.projectionHash===p.projectionHash)tx.set(jobRef,{status:final,...(managed?{lastSyncReason:detail.reason??null}:{})},{merge:true});
   if(final!=='UNCERTAIN')tx.set(lockRef,{attempt:null,key:null,targetId:adapter.id});return {status:final,...detail};
  });}
  async function arm(report,stage,previous){return opts.db.runTransaction(async tx=>{
   const r=await inspect(tx),old=(await tx.get(deliveryRef)).data(),lock=(await tx.get(lockRef)).data();
   if(r.blocked||r.p.projectionHash!==p.projectionHash||r.cutoff!==cutoff||old?.attempt!==attempt||old.status!==previous||lock?.attempt!==attempt)return false;
   tx.set(deliveryRef,{...old,status:'ARMED',stage,intent:report,...(extension?{extension}:{}),updatedAt:timestamp()});return true;
  });}
  try{let report=await adapter.read(p,cutoff,owned);
   if(report.status==='NO_EMPTY_ROW'&&opts.sheetsAutoExtendTest===true&&report.capacity?.tailRows===0&&Number.isSafeInteger(report.capacity.rowCount)&&report.capacity.rowCount+100<=10000&&typeof adapter.extend==='function'){
    if(!await arm(report,'EXTEND','CLAIMED'))return await finish('STALE_SOURCE',{writtenCells:0},owned);
    armed=true;extension=await adapter.extend(p,cutoff,owned,report);
    if(extension?.oldRows!==report.capacity.rowCount||extension?.newRows!==report.capacity.rowCount+100)throw Error('Extension non vérifiée.');
    report=await adapter.read(p,cutoff,owned);
    if(report.status!=='NEW_ROW_CANDIDATE'||report.capacity?.rowCount!==extension.newRows)throw Error('Grille après extension non vérifiée.');
   }
   if(report.status==='UNCHANGED')return await finish('SYNCED',{writtenCells:0},owned);
   if(!['NEW_ROW_CANDIDATE','UPDATE_CANDIDATE'].includes(report.status))return await finish('NEEDS_REVIEW',{reason:report.status,...(report.capacity?{capacity:report.capacity}:{})},owned);
   if(!await arm(report,'WRITE',extension?'ARMED':'CLAIMED'))return await finish('STALE_SOURCE',{writtenCells:0},owned);
   armed=true;await adapter.write(p,cutoff,owned,report);const after=await adapter.read(p,cutoff,owned);if(after.status!=='UNCHANGED'||after.row!==report.row)throw Error('Écriture non vérifiée.');const own={...owned};for(const w of report.writes)if(w.column!=='A'&&w.value!==p.rowKey)own[w.column]=w.value;return await finish('SYNCED',{writtenCells:report.writes.length,row:after.row},own);
  }catch{ return await finish(armed?'UNCERTAIN':'RETRYABLE_READ_ERROR',{reason:armed?'RESULTAT_A_RAPPROCHER':'LECTURE_A_REESSAYER'},owned); }
 }
 return {run};
}
module.exports={copyEventAdapter,createEventWorker};
