'use strict';
// Local-only integration recipe. Real Firestore transactions against emulator;
// Sheets adapter is in memory and cannot make any HTTP request.
const assert=require('node:assert/strict');
const project='demo-nkoteng-sheets';
if(!/^(127\.0\.0\.1|localhost):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Émulateur Firestore local obligatoire.');
for(const p of [process.env.GCLOUD_PROJECT,process.env.GOOGLE_CLOUD_PROJECT])if(p&&p!==project)throw Error('Projet non autorisé.');
if(process.env.FIREBASE_CONFIG){const c=JSON.parse(process.env.FIREBASE_CONFIG);if(c.projectId&&c.projectId!==project)throw Error('Projet non autorisé.');}
const requireFunctions=require('node:module').createRequire(require('node:path').join(__dirname,'../functions/package.json'));
const {initializeApp,deleteApp}=requireFunctions('firebase-admin/app');
const {getFirestore,FieldValue,FieldPath}=requireFunctions('firebase-admin/firestore');
const {createSchedule,DEMO_FARM}=require('../functions/sheets_receipt_schedule_state');
const {COPY}=require('../functions/sheets_technical_probe');
const {projectEvent}=require('../functions/sheets_event_projection');
const {createReceiptRecovery}=require('../functions/sheets_receipt_recovery');
const {createScheduleRecovery}=require('../functions/sheets_schedule_recovery');
const app=initializeApp({projectId:project},'nk-sheets-emulator-only');
const db=getFirestore(app),farm=db.collection('farms').doc(DEMO_FARM),ref=(c,id)=>farm.collection(c).doc(id);
const cutoff='2026-12-14',date='2026-12-15';
const state=ref('sheets_schedule_state','receipts_copy'),lock=ref('sheets_event_locks','copy');
const rows=new Map();let posts=0,failWrite=false;
const adapter={id:COPY,read:async(p,c,o,options)=>rows.has(p.rowKey)?{status:'UNCHANGED',row:rows.get(p.rowKey),sheetId:5,writes:[],...(options?.recoveryEvidence?{evidence:{exact:true,rowHash:p.rowKey}}:{})}:{status:'NEW_ROW_CANDIDATE',row:rows.size+2,sheetId:5,fingerprint:p.rowKey,writes:[{column:'A',value:46371,date:true},...p.fields,{column:'T',value:p.rowKey}]},write:async(p,c,o,report)=>{posts++;if(failWrite)throw Error('Simulation résultat réseau incertain');rows.set(p.rowKey,report.row);}};
const opts={db,farmId:DEMO_FARM,timestamp:()=>FieldValue.serverTimestamp(),documentId:()=>FieldPath.documentId(),HttpsError:class extends Error{constructor(code,msg){super(msg);this.code=code;}},sheetsTestCopyId:COPY,sheetsWorkerTestEnabled:true,sheetsTechnicalReceiptTestEnabled:true,sheetsReceiptBatchTestEnabled:true,sheetsReceiptScheduleTestEnabled:true};
async function seed(n){const id=n.toString(16).padStart(40,'0'),note='FICTIF NK12B — ne pas importer',amount=25000,j={type:'OTHER_RECEIPT',date,amount,account:'CASH',source:null,sourceId:null,note,actor:'demo',before:{CASH:0},after:{CASH:amount}},e={source:'REAL_OPERATION',kind:'FARM_RECEIPT',id,date,revision:1,data:{amount,note:`OTHER_RECEIPT — ${note} — ${id}`}},p=projectEvent(e,cutoff);const b=db.batch();b.create(ref('treasury_journal',id),j);b.create(ref('sheets_event_outbox',p.rowKey),{event:e,projection:p,review:[],status:'PENDING_REVIEW'});await b.commit();return p.rowKey;}
(async()=>{
 assert.equal((await ref('commercial_cutover','current').get()).exists,false,'Démarrer un émulateur neuf, sans import.');
 await ref('commercial_cutover','current').create({phase:'TRAINING'});
 const run=()=>createSchedule(opts,adapter).run();
 assert.equal((await run()).status,'PHASE_BLOCKED');assert.equal(posts,0);console.log('OK : formation bloquée');
 await ref('commercial_cutover','current').set({phase:'LIVE',openingDate:cutoff});
 for(let i=1;i<=6;i++)await seed(i);
 const a=await run();assert.equal(a.status,'BATCH_COMPLETE');assert.equal(a.processed,5);assert(a.cursor);assert.equal((await state.get()).data().cursor,a.cursor);console.log('OK : cinq opérations et curseur persistant');
 const b=await run();assert.equal(b.processed,1);assert.equal(b.cursor,null);assert.equal(posts,6);console.log('OK : sixième opération dans une nouvelle instance');
 assert.equal((await run()).processed,0);assert.equal(posts,6);console.log('OK : rejeu sans nouvelle écriture');
 const key=await seed(7);failWrite=true;const c=await run();assert.equal(c.status,'UNCERTAIN');assert.equal((await ref('sheets_event_delivery',key).get()).data().status,'UNCERTAIN');assert((await lock.get()).data().attempt);console.log('OK : incertitude et verrou conservés');
 assert.equal((await run()).status,'SCHEDULE_RECOVERY_REQUIRED');assert.equal(posts,7);console.log('OK : aucun rejeu automatique après incident');
 await ref('users','demo-admin').create({role:'ADMIN',active:true});
 const ctx={auth:{uid:'demo-admin',token:{auth_time:100}}},recovery=createReceiptRecovery({...opts,sheetsReceiptRecoveryTestEnabled:true},adapter);
 assert.equal((await recovery.preview(ctx)).status,'ROW_NOT_VERIFIED');assert((await lock.get()).data().attempt);console.log('OK : rapprochement sans ligne interdit');
 // Simulate external evidence that the previously uncertain request did apply.
 const d=(await ref('sheets_event_delivery',key).get()).data();rows.set(key,d.intent.row);
 const p=await recovery.preview(ctx);assert.equal(p.status,'RECOVERY_CANDIDATE');
 const r=await recovery.apply({confirm:true,approvalHash:p.approvalHash,reason:'Recette locale, ligne retrouvée'},ctx);assert.equal(r.status,'RECOVERED_SYNCED');assert.equal((await ref('sheets_event_delivery',key).get()).data().status,'SYNCED');assert.equal((await ref('sheets_event_outbox',key).get()).data().status,'SYNCED');assert.equal((await lock.get()).data().attempt,null);assert.equal((await farm.collection('sheets_recovery_audit').get()).size,1);assert.equal(posts,7);assert((await state.get()).data().attempt);assert.equal((await run()).status,'SCHEDULE_RECOVERY_REQUIRED');console.log('OK : rapprochement audité sans POST, réservation du lot conservée');
 const resume=createScheduleRecovery({...opts,sheetsScheduleRecoveryTestEnabled:true});
 const rp=await resume.preview(ctx);assert.equal(rp.status,'SCHEDULE_RECOVERY_CANDIDATE');
 const rr=await resume.apply({confirm:true,approvalHash:rp.approvalHash,reason:'Reprise du lot rapproché'},ctx);assert.equal(rr.status,'SCHEDULE_RESUMED');assert.equal((await state.get()).data().attempt,null);assert.equal((await farm.collection('sheets_recovery_audit').get()).size,2);assert.equal(posts,7);console.log('OK : reprise du lot auditée après rapprochement');
 failWrite=false;await seed(8);assert.equal((await run()).processed,1);assert.equal(posts,8);assert.equal((await run()).processed,0);assert.equal(posts,8);console.log('OK : nouvelle opération traitée sans doublon après reprise');
 console.log('10/10 contrôles intégrés réussis — Firestore local, Sheets simulé.');
})().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>deleteApp(app));
