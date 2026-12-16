'use strict';
// Only a fixed synthetic campaign. Separate project; never use the default Firestore app.
const {isDeepStrictEqual:equal}=require('node:util');
const {COPY,PRODUCTION,readTransport}=require('./sheets_technical_probe');
const {credential,RUNTIME}=require('./sheets_writer_probe');
const {createSchedule,DEMO_FARM}=require('./sheets_receipt_schedule_state');
const {copyEventAdapter}=require('./sheets_event_worker');
const {projectEvent}=require('./sheets_event_projection');
const {hash}=require('./sheets_daily_projection');
const snapshot=require('./sheets_schema.json');
const PROJECT='nkoteng-sheets-recette-2026', CUTOFF='2026-12-14', DATE='2026-12-16';
const CAMPAIGN='NK12B_SCHEDULED_RECEIPTS_V1';
const phase={phase:'LIVE',openingDate:CUTOFF};
const base={mode:'SCHEDULED_SYNTHETIC_RECEIPT_TRIAL',synthetic:true,productionWriteAllowed:false};
function fixtures(){return Array.from({length:6},(_,i)=>{
 const id=hash([CAMPAIGN,i+1]).slice(0,40),amount=10001+i,note=`TEST API — ${CAMPAIGN} — fictif ${i+1}/6`;
 const journal={type:'OTHER_RECEIPT',date:DATE,amount,account:'CASH',source:null,sourceId:null,note,actor:'synthetic-scheduled-trial',before:{CASH:0},after:{CASH:amount}};
 const event={source:'REAL_OPERATION',kind:'FARM_RECEIPT',id,date:DATE,revision:1,data:{amount,note:`OTHER_RECEIPT — ${note} — ${id}`}};
 const projection=projectEvent(event,CUTOFF);return {id,journal,event,projection};
 });}
const url=id=>`https://docs.google.com/spreadsheets/d/${id}/edit`;
const manifest=()=>({campaign:CAMPAIGN,targetId:COPY,fixtureHash:hash(fixtures()),count:6});
function writes(p){return [{column:'A',value:46372,date:true},...p.fields,{column:'T',value:p.rowKey}];}
function requests(p,plan){return writes(p).map(w=>({updateCells:{start:{sheetId:plan.sheetId,rowIndex:plan.row-1,columnIndex:{A:0,M:12,N:13,T:19}[w.column]},rows:[{values:[{userEnteredValue:typeof w.value==='number'?{numberValue:w.value}:{stringValue:w.value},...(w.date?{userEnteredFormat:{numberFormat:{type:'DATE',pattern:'dd/mm/yyyy'}}}:{})}]}],fields:w.date?'userEnteredValue,userEnteredFormat.numberFormat':'userEnteredValue'}}));}
function assertFixture(p,cutoff,owned){if(cutoff!==CUTOFF||!equal(owned,{})||!fixtures().some(f=>equal(f.projection,p)))throw Error('FIXTURE_NOT_ALLOWED');}
function syntheticAdapter(token,fetchImpl=fetch){
 let permit=null,postCount=0;
 const transport=(u,o)=>{
  if(o?.method==='GET')return readTransport(fetchImpl)(u,o);
  if(!permit||postCount>=5||o?.method!=='POST'||o.redirect!=='error'||u!==`https://sheets.googleapis.com/v4/spreadsheets/${COPY}:batchUpdate`||!equal(JSON.parse(o.body),{requests:permit}))throw Error('SYNTHETIC_POST_BLOCKED');
  permit=null;postCount++;return fetchImpl(u,o);
 };
 const adapter=copyEventAdapter({url:url(COPY),productionUrl:url(PRODUCTION),snapshot,token,fetchImpl:transport});
 return {id:COPY,get posts(){return postCount;},async read(p,c,o){assertFixture(p,c,o);const r=await adapter.read(p,c,o,{recoveryEvidence:true});if(r.status==='UNCHANGED'&&r.evidence?.exact!==true)throw Error('EXISTING_ROW_DIVERGENT');return r;},async write(p,c,o,r){assertFixture(p,c,o);if(permit||r.status!=='NEW_ROW_CANDIDATE'||!Number.isSafeInteger(r.row)||r.row<2||r.row>10000||!Number.isSafeInteger(r.sheetId)||!equal(r.writes,writes(p)))throw Error('SYNTHETIC_PLAN_BLOCKED');permit=requests(p,r);try{await adapter.write(p,c,o,r);}finally{permit=null;}}};
}
async function seedFixtures(opts){
 if(opts.farmId!==DEMO_FARM)throw Error('ISOLATED_FARM_REQUIRED');
 const farm=opts.db.collection('farms').doc(DEMO_FARM),ref=(c,id)=>farm.collection(c).doc(id), fs=fixtures(),m=manifest();
 return opts.db.runTransaction(async tx=>{
  const mark=(await tx.get(ref('sheets_trial_manifest',CAMPAIGN))).data(), oldPhase=(await tx.get(ref('commercial_cutover','current'))).data();
  const queue=(await tx.get(farm.collection('sheets_event_outbox').limit(7))).docs;
  const journals=(await tx.get(farm.collection('treasury_journal').limit(7))).docs;
  const state=(await tx.get(ref('sheets_schedule_state','receipts_copy'))).data(),lock=(await tx.get(ref('sheets_event_locks','copy'))).data();
  if(!mark){
   if(oldPhase||queue.length||journals.length||state||lock)throw Error('NON_EMPTY_TEST_FARM');
   const deliveries=(await tx.get(farm.collection('sheets_event_delivery').limit(1))).docs;
   if(deliveries.length)throw Error('NON_EMPTY_TEST_FARM');
   tx.create(ref('sheets_trial_manifest',CAMPAIGN),m);tx.create(ref('commercial_cutover','current'),phase);
   for(const f of fs){tx.create(ref('treasury_journal',f.id),f.journal);tx.create(ref('sheets_event_outbox',f.projection.rowKey),{event:f.event,projection:f.projection,review:[],status:'PENDING_REVIEW',attempts:0,writeAllowed:false});}
   return 'SEEDED';
  }
  if(!equal(mark,m)||!equal(oldPhase,phase)||queue.length!==6||journals.length!==6)throw Error('FIXTURE_MANIFEST_DIVERGENT');
  for(const f of fs){const j=journals.find(d=>d.id===f.id)?.data(),q=queue.find(d=>d.id===f.projection.rowKey)?.data();if(!equal(j,f.journal)||!equal(q?.event,f.event)||!equal(q?.projection,f.projection)||!equal(q?.review,[])||q?.writeAllowed!==false)throw Error('FIXTURE_MANIFEST_DIVERGENT');}
  return 'EXISTING';
 });
}
async function run({enabled=false,projectId,openDb,fetchImpl=fetch}={}){
 if(enabled!==true)return {...base,status:'DISABLED',posts:0};
 if(projectId!==PROJECT||typeof openDb!=='function')return {...base,status:'ISOLATED_PROJECT_REQUIRED',posts:0};
 let adapter,stage='IDENTITY';
 try{
  const token=await credential(fetchImpl);stage='FIRESTORE';
  const opts=await openDb();if(opts.projectId!==PROJECT||opts.farmId!==DEMO_FARM)throw Error('ISOLATED_PROJECT_REQUIRED');
  await seedFixtures(opts);stage='BATCH';adapter=syntheticAdapter(token,fetchImpl);
  const result=await createSchedule({...opts,sheetsTestCopyId:COPY,sheetsWorkerTestEnabled:true,sheetsTechnicalReceiptTestEnabled:true,sheetsReceiptBatchTestEnabled:true,sheetsReceiptScheduleTestEnabled:true},adapter).run();
  return {...base,...result,posts:adapter.posts};
 }catch{return {...base,status:stage==='IDENTITY'?'IDENTITY_CHECK_FAILED':stage==='FIRESTORE'?'ISOLATED_DATABASE_REVIEW_REQUIRED':'SCHEDULE_RECOVERY_REQUIRED',posts:adapter?.posts??0};}
}
function scheduled(functions,admin){return functions.runWith({serviceAccount:RUNTIME,timeoutSeconds:540,maxInstances:1}).pubsub.schedule('every 24 hours').timeZone('Africa/Douala').onRun(async()=>{
 const result=await run({enabled:process.env.NK_SHEETS_RECEIPT_TRIAL_ENABLED==='true',projectId:process.env.NK_SHEETS_RECEIPT_TRIAL_PROJECT,openDb:()=>{
  if(process.env.FIRESTORE_EMULATOR_HOST)throw Error('REMOTE_ONLY');
  const name='nk-isolated-sheets-trial';const app=admin.apps.find(a=>a.name===name)??admin.initializeApp({projectId:PROJECT},name);
  if(app.options.projectId!==PROJECT)throw Error('ISOLATED_PROJECT_REQUIRED');
  return {projectId:PROJECT,farmId:DEMO_FARM,db:app.firestore(),timestamp:()=>admin.firestore.FieldValue.serverTimestamp(),documentId:()=>admin.firestore.FieldPath.documentId(),HttpsError:functions.https.HttpsError};
 }});console.log(JSON.stringify(result));return null;
 });}
module.exports={PROJECT,CAMPAIGN,fixtures,seedFixtures,syntheticAdapter,run,scheduled};
