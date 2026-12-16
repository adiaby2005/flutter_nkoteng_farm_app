'use strict';
// Real Firestore rules test, ONLY against isolated local demo emulators.
const assert=require('node:assert/strict');
const project='demo-nkoteng-cutover',farm='farm_nkoteng';
const loopback=/^(127\.0\.0\.1|localhost):\d+$/;
const firestore=process.env.FIRESTORE_EMULATOR_HOST,auth=process.env.FIREBASE_AUTH_EMULATOR_HOST;
if(!loopback.test(firestore??'')||!loopback.test(auth??''))throw Error('Exécutez avec firebase emulators:exec --only auth,firestore --project demo-nkoteng-cutover. Aucun accès distant autorisé.');
if(process.env.GCLOUD_PROJECT&&process.env.GCLOUD_PROJECT!==project)throw Error('Projet non autorisé.');
if(process.env.FIREBASE_CONFIG){const c=JSON.parse(process.env.FIREBASE_CONFIG);if(c.projectId&&c.projectId!==project)throw Error('Projet non autorisé.');}
const base=`http://${firestore}/v1/projects/${project}/databases/(default)/documents/farms/${farm}/`;
const encode=x=>typeof x==='string'?{stringValue:x}:typeof x==='boolean'?{booleanValue:x}:Number.isInteger(x)?{integerValue:String(x)}:x===null?{nullValue:null}:Array.isArray(x)?{arrayValue:{values:x.map(encode)}}:{mapValue:{fields:Object.fromEntries(Object.entries(x).map(([k,v])=>[k,encode(v)]))}};
let passes=0;
async function doc(method,path,token,data,expected){
 const r=await fetch(base+path,{method,headers:{Authorization:`Bearer ${token}`,'Content-Type':'application/json'},...(data===undefined?{}:{body:JSON.stringify({fields:Object.fromEntries(Object.entries(data).map(([k,v])=>[k,encode(v)]))})})});
 const raw=await r.text();assert.equal(r.status,expected,`${method} ${path}: ${raw.slice(0,400)}`);return raw;
}
async function account(role){const r=await fetch(`http://${auth}/identitytoolkit.googleapis.com/v1/accounts:signUp?key=fake-key`,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({email:`${role.toLowerCase()}-${Date.now()}-${Math.random().toString(16).slice(2)}@example.invalid`,password:'Test-only-Password-12345',returnSecureToken:true})});assert.equal(r.status,200,await r.clone().text());const a=await r.json();await doc('PATCH','users/'+a.localId,'owner',{role,active:true},200);return a.idToken;}
async function check(label,fn){await fn();passes++;console.log('OK : '+label);}
(async()=>{
 const admin=await account('ADMIN'),worker=await account('FERMIER'),depot=await account('DEPOT');
 const stock={goodTotalEggs:30,eggsByGrade:{SMALL:30,MEDIUM:0,LARGE:0,XL:0},brokenTotalEggs:0};
 // This dedicated emulator project must be fresh. No reset or deletion of real data.
 await doc('GET','commercial_cutover/current','owner',undefined,404);
 await check('FORMATION : ancienne écriture autorisée pour administrateur',()=>doc('PATCH','stocks_eggs/DEPOT_d1',admin,stock,200));
 await check('FORMATION : écriture de l’ancien stock fermier autorisée',()=>doc('PATCH','stocks_eggs/BUILDING_b1',worker,stock,200));
 await check('Verrou non créable par un administrateur client',()=>doc('PATCH','commercial_cutover/current',admin,{phase:'FROZEN'},403));
 await doc('PATCH','central_egg_stock/current','owner',{quantities:{SMALL:30}},200);
 await doc('PATCH','stocks_items/feed','owner',{qtyOnHand:70},200);
 await doc('PATCH','daily_entries/old','owner',{date:'2026-12-14'},200);
 await doc('PATCH','retail_sales/s1','owner',{depotId:'d1',balanceDue:10},200);
 await doc('PATCH','commercial_cutover/current','owner',{phase:'FROZEN',openingDate:'2026-12-14',revision:1},200);
 for(const [name,token] of [['admin',admin],['fermier',worker],['dépôt',depot]]){
  await check(`INITIALISATION : écriture directe stock interdite (${name})`,()=>doc('PATCH','stocks_eggs/DEPOT_d1',token,stock,403));
  await check(`INITIALISATION : écriture directe magasin central interdite (${name})`,()=>doc('PATCH','central_egg_stock/current',token,{quantities:{SMALL:99}},403));
 }
 await check('INITIALISATION : ancienne vente interdite',()=>doc('PATCH','depot_sales/s1',depot,{amountDue:10},403));
 await check('INITIALISATION : ancienne dépense interdite',()=>doc('PATCH','expenses/e1',admin,{amount:100},403));
 await check('INITIALISATION : ancien stock confidentiel pour dépôt',()=>doc('GET','stocks_eggs/DEPOT_d1',depot,undefined,403));
 await check('INITIALISATION : nouvelle vente confidentielle en accès direct',()=>doc('GET','retail_sales/s1',depot,undefined,403));
 await check('INITIALISATION : état de phase visible par employé actif',()=>doc('GET','commercial_cutover/current',worker,undefined,200));
 await check('INITIALISATION : bascule client interdite',()=>doc('PATCH','commercial_cutover/current',admin,{phase:'LIVE'},403));
 await doc('PATCH','commercial_cutover/current','owner',{phase:'LIVE',openingDate:'2026-12-14',revision:2},200);
 await check('EXPLOITATION : ancien circuit reste verrouillé',()=>doc('PATCH','stocks_eggs/BUILDING_b1',worker,stock,403));
 await check('EXPLOITATION : accès direct magasin refusé',()=>doc('GET','central_egg_stock/current',admin,undefined,403));
 await check('EXPLOITATION : stock intrant non exposé au dépôt',()=>doc('GET','stocks_items/feed',depot,undefined,403));
 await check('EXPLOITATION : rapport historique non exposé au fermier',()=>doc('GET','daily_entries/old',worker,undefined,403));
 await check('EXPLOITATION : ancien transfert interdit',()=>doc('PATCH','egg_movements/m1',admin,{type:'TRANSFER_FARM_TO_DEPOT'},403));
 console.log(`${passes} contrôles des règles réussis (émulateur local uniquement).`);
})().catch(e=>{console.error(e);process.exitCode=1;});
