'use strict';
// One manual synthetic receipt only. No Firestore, no scheduler, no caller data.
const {isDeepStrictEqual}=require('node:util');
const {COPY,PRODUCTION,readTransport}=require('./sheets_technical_probe');
const {credential,RUNTIME}=require('./sheets_writer_probe');
const {copyEventAdapter}=require('./sheets_event_worker');
const {projectEvent}=require('./sheets_event_projection');
const {hash}=require('./sheets_daily_projection');
const snapshot=require('./sheets_schema.json');
const cutoff='2026-12-14',date='2026-12-16';
const projection=()=>projectEvent({source:'REAL_OPERATION',kind:'FARM_RECEIPT',id:'NK12B_WRITER_TRIAL_20261216',date,revision:1,data:{amount:12345,note:'TEST API — encaissement fictif identité éditeur NK12B3D2B3C'}},cutoff);
const url=id=>`https://docs.google.com/spreadsheets/d/${id}/edit`;
const base={mode:'MANUAL_SYNTHETIC_WRITER_TRIAL',synthetic:true,productionWriteAllowed:false};
const validHash=x=>typeof x==='string'&&/^[a-f0-9]{64}$/.test(x);
function expectedWrites(p){return [{column:'A',value:(Date.parse(date+'T00:00:00Z')-Date.UTC(1899,11,30))/86400000,date:true},...p.fields,{column:'T',value:p.rowKey}];}
function expectedRequests(p,plan){return expectedWrites(p).map(w=>({updateCells:{start:{sheetId:plan.sheetId,rowIndex:plan.row-1,columnIndex:{A:0,M:12,N:13,T:19}[w.column]},rows:[{values:[{userEnteredValue:typeof w.value==='number'?{numberValue:w.value}:{stringValue:w.value},...(w.date?{userEnteredFormat:{numberFormat:{type:'DATE',pattern:'dd/mm/yyyy'}}}:{})}]}],fields:w.date?'userEnteredValue,userEnteredFormat.numberFormat':'userEnteredValue'}}));}
async function run({enabled=false,request={},fetchImpl=fetch}={}){
 if(enabled!==true)return {...base,status:'DISABLED',writtenCells:0};
 if(!request||typeof request!=='object'||Array.isArray(request)||Object.keys(request).some(k=>!['action','approvalHash'].includes(k))||!['PREVIEW','COMMIT'].includes(request.action)||(request.action==='COMMIT'?!validHash(request.approvalHash):Object.hasOwn(request,'approvalHash')))return {...base,status:'INVALID_REQUEST',writtenCells:0};
 const p=projection();let plan,postStarted=false,stage='IDENTITY';
 try{
  const token=await credential(fetchImpl);stage='READ';
  const transport=(u,o)=>{
   if(o?.method==='GET')return readTransport(fetchImpl)(u,o);
   const x=new URL(u);
   if(request.action!=='COMMIT'||postStarted||!plan||x.href!==`https://sheets.googleapis.com/v4/spreadsheets/${COPY}:batchUpdate`||o?.method!=='POST'||o.redirect!=='error'||!isDeepStrictEqual(JSON.parse(o.body),{requests:expectedRequests(p,plan)}))throw Error('SYNTHETIC_TRANSPORT_BLOCKED');
   postStarted=true;return fetchImpl(u,o);
  };
  const adapter=copyEventAdapter({url:url(COPY),productionUrl:url(PRODUCTION),snapshot,token,fetchImpl:transport});
  plan=await adapter.read(p,cutoff,{});
  const info={...base,rowKey:p.rowKey,date,sheet:p.sheet,row:plan.row??null};
  if(plan.status==='UNCHANGED')return {...info,status:'ALREADY_PRESENT_NO_WRITE',writtenCells:0};
  if(plan.status!=='NEW_ROW_CANDIDATE'||!Number.isSafeInteger(plan.row)||plan.row<2||!Number.isSafeInteger(plan.sheetId)||!isDeepStrictEqual(plan.writes,expectedWrites(p)))return {...info,status:'REVIEW_REQUIRED',planStatus:plan.status,writtenCells:0};
  const approvalHash=hash({target:COPY,projectionHash:p.projectionHash,plan});
  if(request.action==='PREVIEW')return {...info,status:'PREVIEW_READY',approvalHash,writes:plan.writes,writtenCells:0};
  if(request.approvalHash!==approvalHash)return {...info,status:'APPROVAL_CHANGED',writtenCells:0};
  await adapter.write(p,cutoff,{},plan);
  const after=await adapter.read(p,cutoff,{});
  if(after.status!=='UNCHANGED'||after.row!==plan.row||after.sheetId!==plan.sheetId)throw Error('VERIFICATION_FAILED');
  return {...info,status:'TEST_WRITER_VERIFIED',writtenCells:4};
 }catch(e){return {...base,rowKey:p.rowKey,row:plan?.row??null,status:postStarted?'UNCERTAIN_STOP':stage==='IDENTITY'?'IDENTITY_CHECK_FAILED':'READ_OR_PLAN_FAILED',writtenCells:postStarted?null:0};}
}
function manual(functions){return functions.runWith({serviceAccount:RUNTIME,timeoutSeconds:180,maxInstances:1,invoker:'private'}).https.onRequest(async(req,res)=>{
 if(req.method!=='POST'){res.status(405).json({...base,status:'METHOD_NOT_ALLOWED'});return;}
 const result=await run({enabled:process.env.NK_SHEETS_WRITER_TRIAL_ENABLED==='true',request:req.body});
 console.log(JSON.stringify({mode:base.mode,status:result.status,writtenCells:result.writtenCells}));res.status(200).json(result);
});}
module.exports={run,manual,projection};
