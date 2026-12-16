'use strict';
// Read-only cloud identity recipe. No Firebase Auth context, no Firestore access,
// no data writes, and no caller-supplied spreadsheet ID or account.
const {createCopyClient}=require('./sheets_marker_setup');
const snapshot=require('./sheets_schema.json');
const PROJECT='nkoteng-farm-app';
const RUNTIME=`nk-sheets-runtime@${PROJECT}.iam.gserviceaccount.com`;
const READER=`nk-sheets-reader@${PROJECT}.iam.gserviceaccount.com`;
const COPY='1AeQy9NJO20XuhUqfhXwR-XH4FdHEX5zyvZqp9YtBzRw';
const PRODUCTION='1TOzPda7vre_vhoZxiNb4S_udDijgmO0wQlFRhqdwKDI';
const READ_SCOPE='https://www.googleapis.com/auth/spreadsheets.readonly';
const META='http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/';
const url=id=>`https://docs.google.com/spreadsheets/d/${id}/edit`;
async function credential(fetchImpl=fetch){
 const metaOptions={method:'GET',headers:{'Metadata-Flavor':'Google'},redirect:'error',signal:AbortSignal.timeout(10000)};
 const identity=await fetchImpl(META+'email',metaOptions);
 if(!identity.ok||(await identity.text()).trim()!==RUNTIME)throw Error('RUNTIME_IDENTITY_MISMATCH');
 const access=await fetchImpl(META+'token',metaOptions);
 if(!access.ok)throw Error('RUNTIME_TOKEN_UNAVAILABLE');
 const runtimeToken=(await access.json()).access_token;
 if(typeof runtimeToken!=='string'||!runtimeToken.trim())throw Error('RUNTIME_TOKEN_UNAVAILABLE');
 const r=await fetchImpl(`https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${READER}:generateAccessToken`,{method:'POST',headers:{Authorization:'Bearer '+runtimeToken,'Content-Type':'application/json'},body:JSON.stringify({scope:[READ_SCOPE],lifetime:'600s'}),redirect:'error',signal:AbortSignal.timeout(15000)});
 if(!r.ok)throw Error('READER_TOKEN_UNAVAILABLE');
 const b=await r.json();if(typeof b.accessToken!=='string'||!b.accessToken.trim()||!Number.isFinite(Date.parse(b.expireTime))||Date.parse(b.expireTime)<=Date.now())throw Error('READER_TOKEN_UNAVAILABLE');
 return b.accessToken;
}
// Second independent guard: even if an adapter is changed, this transport permits
// only GET to the exact test-copy spreadsheet resource. No values:batchUpdate.
function readTransport(fetchImpl){return (u,o)=>{const parsed=new URL(u);if(parsed.origin!=='https://sheets.googleapis.com'||parsed.pathname!==`/v4/spreadsheets/${COPY}`||o?.method!=='GET'||o.redirect!=='error')throw Error('READ_ONLY_TRANSPORT');return fetchImpl(u,o);};}
async function run({fetchImpl=fetch,enabled=false}={}){
 const base={mode:'SCHEDULED_TEST_COPY_READ_ONLY',productionWriteAllowed:false,writeAllowed:false};
 if(enabled!==true)return {...base,status:'DISABLED'};
 let stage='IDENTITY';
 try{
  const token=await credential(fetchImpl);stage='SHEETS';
  const report=await createCopyClient({url:url(COPY),productionUrl:url(PRODUCTION),snapshot,token,fetchImpl:readTransport(fetchImpl)}).inspect();
  return {...base,status:report.readyForSetup&&report.pending===0?'TEST_COPY_READY':'MARKERS_REVIEW_REQUIRED',columns:report.columns.map(c=>({sheet:c.sheet,column:c.column,status:c.status,rowCount:c.rowCount,occupied:c.occupied,invalid:c.invalid,duplicates:c.duplicates}))};
 }catch(e){
  const allowed=['RUNTIME_IDENTITY_MISMATCH','RUNTIME_TOKEN_UNAVAILABLE','READER_TOKEN_UNAVAILABLE'];
  // Do not log provider error messages, headers, tokens or stack traces.
  return {...base,status:stage==='IDENTITY'&&allowed.includes(e?.message)?e.message:stage==='IDENTITY'?'IDENTITY_CHECK_FAILED':'SHEETS_CHECK_FAILED'};
 }
}
function scheduled(functions){
 // The environment switch is checked at invocation; no task is activated by applying the patch.
 return functions.runWith({serviceAccount:RUNTIME,timeoutSeconds:180,maxInstances:1}).pubsub.schedule('every 24 hours').timeZone('Africa/Douala').onRun(async()=>{
  const result=await run({enabled:process.env.NK_SHEETS_PROBE_ENABLED==='true'});
  console.log(JSON.stringify(result));
  return null;
 });
}
module.exports={run,credential,readTransport,scheduled,RUNTIME,READER,COPY,PRODUCTION,READ_SCOPE};
