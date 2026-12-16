'use strict';
// Local Firestore only; fake HTTP transport cannot reach Google Sheets or IAM.
const assert=require('node:assert/strict');
const project='demo-nkoteng-sheets';
if(!/^(127\.0\.0\.1|localhost):\d+$/.test(process.env.FIRESTORE_EMULATOR_HOST??''))throw Error('Émulateur Firestore local obligatoire.');
for(const p of [process.env.GCLOUD_PROJECT,process.env.GOOGLE_CLOUD_PROJECT])if(p&&p!==project)throw Error('Projet non autorisé.');
if(process.env.FIREBASE_CONFIG){const c=JSON.parse(process.env.FIREBASE_CONFIG);if(c.projectId&&c.projectId!==project)throw Error('Projet non autorisé.');}
const requireFunctions=require('node:module').createRequire(require('node:path').join(__dirname,'../functions/package.json'));
const {initializeApp,deleteApp}=requireFunctions('firebase-admin/app');
const {getFirestore,FieldValue,FieldPath}=requireFunctions('firebase-admin/firestore');
const trial=require('../functions/sheets_scheduled_receipt_trial');
const {createSchedule,DEMO_FARM}=require('../functions/sheets_receipt_schedule_state');
const {COPY}=require('../functions/sheets_technical_probe');
const {mock}=require('../functions/test/scheduled_trial_fake_sheets.cjs');
const app=initializeApp({projectId:project},'nk-scheduled-trial-local-only'),db=getFirestore(app);
const opts={db,farmId:DEMO_FARM,timestamp:()=>FieldValue.serverTimestamp(),documentId:()=>FieldPath.documentId(),HttpsError:class extends Error{constructor(code,msg){super(msg);this.code=code;}},sheetsTestCopyId:COPY,sheetsWorkerTestEnabled:true,sheetsTechnicalReceiptTestEnabled:true,sheetsReceiptBatchTestEnabled:true,sheetsReceiptScheduleTestEnabled:true};
const m=mock(),farm=db.collection('farms').doc(DEMO_FARM),run=()=>createSchedule(opts,trial.syntheticAdapter('secret-writer',m.fetchImpl)).run();
(async()=>{
 assert.equal(await trial.seedFixtures(opts),'SEEDED');assert.equal((await farm.collection('treasury_journal').get()).size,6);console.log('OK : six sources fictives créées atomiquement');
 const a=await run();assert.equal(a.status,'BATCH_COMPLETE');assert.equal(a.processed,5);assert(a.cursor);assert.equal(m.posts,5);console.log('OK : premier passage de cinq écritures et curseur');
 assert.equal(await trial.seedFixtures(opts),'EXISTING');const b=await run();assert.equal(b.status,'BATCH_COMPLETE');assert.equal(b.processed,1);assert.equal(b.cursor,null);assert.equal(m.posts,6);console.log('OK : deuxième passage, sixième écriture et manifeste conservé');
 const c=await run();assert.equal(c.status,'BATCH_COMPLETE');assert.equal(c.processed,0);assert.equal(m.posts,6);assert.equal((await farm.collection('sheets_event_outbox').where('status','==','SYNCED').get()).size,6);console.log('OK : troisième passage sans POST, six opérations SYNCED');
 const keys=m.cells[4].slice(1).map(r=>r[19].userEnteredValue.stringValue);assert.deepEqual(keys.sort(),trial.fixtures().map(f=>f.projection.rowKey).sort());console.log('OK : six marqueurs distincts, aucune autre écriture');
 console.log('5/5 contrôles du consommateur synthétique — Firestore local, HTTP Sheets simulé.');
})().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>deleteApp(app));
