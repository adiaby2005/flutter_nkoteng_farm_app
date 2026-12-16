'use strict';
// Dedicated write-scope credential recipe; this entry point itself can only GET.
const {COPY,PRODUCTION,readTransport}=require('./sheets_technical_probe');
const {createCopyClient}=require('./sheets_marker_setup');
const snapshot=require('./sheets_schema.json');
const PROJECT='nkoteng-farm-app';
const RUNTIME=`nk-sheets-write-runtime@${PROJECT}.iam.gserviceaccount.com`;
const WRITER=`nk-sheets-writer@${PROJECT}.iam.gserviceaccount.com`;
const SCOPE='https://www.googleapis.com/auth/spreadsheets';
const META='http://metadata.google.internal/computeMetadata/v1/instance/service-accounts/default/';
const url=id=>`https://docs.google.com/spreadsheets/d/${id}/edit`;
async function credential(fetchImpl=fetch){
 const options={method:'GET',headers:{'Metadata-Flavor':'Google'},redirect:'error',signal:AbortSignal.timeout(10000)};
 const identity=await fetchImpl(META+'email',options);
 if(!identity.ok||(await identity.text()).trim()!==RUNTIME)throw Error('RUNTIME_IDENTITY_MISMATCH');
 const response=await fetchImpl(META+'token',options);
 if(!response.ok)throw Error('RUNTIME_TOKEN_UNAVAILABLE');
 const token=(await response.json()).access_token;
 if(typeof token!=='string'||!token.trim())throw Error('RUNTIME_TOKEN_UNAVAILABLE');
 const r=await fetchImpl(`https://iamcredentials.googleapis.com/v1/projects/-/serviceAccounts/${WRITER}:generateAccessToken`,{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({scope:[SCOPE],lifetime:'600s'}),redirect:'error',signal:AbortSignal.timeout(15000)});
 if(!r.ok)throw Error('WRITER_TOKEN_UNAVAILABLE');
 const b=await r.json();if(typeof b.accessToken!=='string'||!b.accessToken.trim()||!Number.isFinite(Date.parse(b.expireTime))||Date.parse(b.expireTime)<=Date.now())throw Error('WRITER_TOKEN_UNAVAILABLE');
 return b.accessToken;
}
async function run({enabled=false,fetchImpl=fetch}={}){
 const base={mode:'SCHEDULED_TEST_WRITER_CREDENTIAL_ONLY',writeAllowed:false,productionWriteAllowed:false};
 if(enabled!==true)return {...base,status:'DISABLED'};
 let stage='IDENTITY';
 try{const token=await credential(fetchImpl);stage='SHEETS';
 const r=await createCopyClient({url:url(COPY),productionUrl:url(PRODUCTION),snapshot,token,fetchImpl:readTransport(fetchImpl)}).inspect();
 return {...base,status:r.readyForSetup&&r.pending===0?'WRITER_CREDENTIAL_READY':'MARKERS_REVIEW_REQUIRED',markers:r.columns.length};
 }catch(e){const known=['RUNTIME_IDENTITY_MISMATCH','RUNTIME_TOKEN_UNAVAILABLE','WRITER_TOKEN_UNAVAILABLE'];return {...base,status:stage==='IDENTITY'&&known.includes(e?.message)?e.message:stage==='IDENTITY'?'IDENTITY_CHECK_FAILED':'SHEETS_CHECK_FAILED'};}
}
function scheduled(functions){return functions.runWith({serviceAccount:RUNTIME,timeoutSeconds:180,maxInstances:1}).pubsub.schedule('every 24 hours').timeZone('Africa/Douala').onRun(async()=>{console.log(JSON.stringify(await run({enabled:process.env.NK_SHEETS_WRITER_PROBE_ENABLED==='true'})));return null;});}
module.exports={run,credential,scheduled,RUNTIME,WRITER,SCOPE};
