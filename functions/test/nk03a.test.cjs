'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const profiles=require('../permission_profiles'),password=require('../password_change'),guard=require('../access_guard'),catalog=require('../permission_catalog.json');
class HttpsError extends Error {constructor(code,message){super(message);this.code=code;}}
const now=1700000000000;
const admin={role:'ADMIN',active:true}, farmer={role:'FERMIER',active:true};
const ctx={auth:{uid:'admin',token:{auth_time:now/1000-10}}};
const employee={auth:{uid:'emp',token:{auth_time:now/1000-10}}};
function setup({caller=admin,user=farmer,authFail=false,revokeFail=false,finalFail=false,onUpdate=null}={}){
  const maps={users:new Map([['admin',{...caller}],['emp',{...user}]]),permission_profiles:new Map()};
  const snap=(c,id)=>({id,exists:maps[c].has(id),data:()=>structuredClone(maps[c].get(id))});
  const collection=c=>({doc:id=>({c,id,get:async()=>snap(c,id)}),get:async()=>({docs:[...maps[c].keys()].map(id=>snap(c,id))})});
  let updates=0,revokes=0,txCount=0;
  const db={collection:()=>({doc:()=>({collection})}),runTransaction:async fn=>{
    const writes=[];const value=await fn({get:async ref=>snap(ref.c,ref.id),create:(ref,data)=>writes.push(()=>maps[ref.c].set(ref.id,structuredClone(data))),update:(ref,data)=>writes.push(()=>maps[ref.c].set(ref.id,{...maps[ref.c].get(ref.id),...structuredClone(data)}))});
    txCount++;if(finalFail&&txCount===2)throw Error('failed');writes.forEach(w=>w());return value;
  }};
  const auth={async updateUser(uid,data){updates++;assert.equal(uid,'emp');assert.equal(typeof data.password,'string');if(onUpdate)await onUpdate(maps);if(authFail)throw Error('Auth unavailable');},async revokeRefreshTokens(uid){revokes++;assert.equal(uid,'emp');if(revokeFail)throw Error('failed');}};
  const opts={db,auth:()=>auth,HttpsError,timestamp:()=>123,farmId:'farm_nkoteng',now:()=>now};
  return {p:profiles(opts),change:password(opts),maps,updates:()=>updates,revokes:()=>revokes};
}
const deny=(promise,code)=>assert.rejects(promise,e=>e.code===code);
const base={name:'Fermier consultation',legacyRole:'FERMIER',active:true,permissions:['BUILDINGS_READ']};
const good={newPassword:'Personal987654!'};
for(const [name,caller,c,code] of [['anonyme',admin,{},'unauthenticated'],['fermier',farmer,ctx,'permission-denied'],['inactif',{...admin,active:false},ctx,'permission-denied'],['mot de passe à changer',{...admin,passwordChangeRequired:true},ctx,'permission-denied']]){
 test('profils : refus '+name,async()=>{const m=setup({caller});await deny(m.p.list({},c),code);await deny(m.p.save(base,c),code);await deny(m.p.assign({uid:'emp',profileId:null},c),code);});
}
test('catalogue exact et sans doublon, permissions filtrées par rôle',async()=>{const m=setup();const r=await m.p.list({},ctx);assert.equal(r.catalog.length,64);assert.equal(new Set(r.catalog.map(p=>p.code)).size,64);assert.equal(r.catalog.some(p=>p.code==='EXPENSES_READ'),false);});
test('création et édition versionnée',async()=>{const m=setup();const r=await m.p.save(base,ctx);assert.equal(r.revision,1);await m.p.save({...base,id:r.id,revision:1,name:'Renommé'},ctx);assert.equal(m.maps.permission_profiles.get(r.id).revision,2);await deny(m.p.save({...base,id:r.id,revision:1},ctx),'aborted');});
test('rôle de référence immuable',async()=>{const m=setup();const r=await m.p.save(base,ctx);await deny(m.p.save({...base,id:r.id,revision:1,legacyRole:'DEPOT',permissions:[]},ctx),'failed-precondition');});
for(const perm of ['EXPENSES_READ','BOGUS','CUSTOMERS_CREATE'])test('permission hors plafond refusée : '+perm,async()=>{const m=setup();await deny(m.p.save({...base,permissions:[perm]},ctx),'invalid-argument');});
test('permissions dupliquées refusées',async()=>{const m=setup();await deny(m.p.save({...base,permissions:['BUILDINGS_READ','BUILDINGS_READ']},ctx),'invalid-argument');});
test('affectation puis retrait explicite',async()=>{const m=setup();const p=await m.p.save(base,ctx);await m.p.assign({uid:'emp',profileId:p.id,expectedProfileId:null},ctx);assert.equal(m.maps.users.get('emp').permissionProfileId,p.id);await deny(m.p.assign({uid:'emp',profileId:null,expectedProfileId:null},ctx),'aborted');await m.p.assign({uid:'emp',profileId:null,expectedProfileId:p.id},ctx);assert.equal(m.maps.users.get('emp').permissionProfileId,null);});
test('profil inactif, absent ou incompatible refusé',async()=>{const m=setup();const a=await m.p.save({...base,active:false},ctx), b=await m.p.save({...base,legacyRole:'DEPOT',permissions:[]},ctx);for(const id of [a.id,b.id,'missing'])await deny(m.p.assign({uid:'emp',profileId:id},ctx),'failed-precondition');});
test('administrateur et compte supprimé non admissibles',async()=>{const m=setup({user:admin});await deny(m.p.assign({uid:'emp',profileId:null},ctx),'failed-precondition');await deny(m.p.assign({uid:'admin',profileId:null},ctx),'failed-precondition');m.maps.users.set('emp',{...farmer,deletedAt:1});await deny(m.p.assign({uid:'emp',profileId:null},ctx),'failed-precondition');});
test('profil et règles : correspondance exacte des codes (contrôle statique)',()=>{const rules=fs.readFileSync(path.join(__dirname,'../../firestore.rules'),'utf8');const codes=[...rules.matchAll(/hasPermission\(farmId, '([A-Z_]+)'\)/g)].map(m=>m[1]);assert.deepEqual([...codes].sort(),catalog.map(p=>p.code).filter(c=>!['BUILDINGS_CREATE','BUILDINGS_UPDATE','BUILDINGS_DELETE','SUBJECTS_MOVEMENTS_CREATE','SUBJECTS_MOVEMENTS_UPDATE','SUBJECTS_MOVEMENTS_DELETE'].includes(c)).sort());assert.match(rules,/passwordChangeRequired.*== false/);assert.match(rules,/request.auth.token.auth_time > userDoc\(farmId\).data.passwordChangedAfter/);assert.match(rules,/match \/permission_profiles\/\{profileId\} \{\s*allow read, write: if false/);});
test('garde serveur : historique, pending, ancienne session, nouvelle session',()=>{assert.equal(guard.isAdmin(admin,ctx),true);assert.equal(guard.isAdmin({...admin,passwordChangeRequired:true},ctx),false);assert.equal(guard.isAdmin({...admin,passwordChangeRequired:'bad'},ctx),false);assert.equal(guard.isAdmin({...admin,passwordChangedAfter:now/1000},ctx),false);assert.equal(guard.isAdmin({...admin,passwordChangedAfter:now/1000-11},ctx),true);assert.equal(guard.isAdmin({...admin,permissionProfileId:'x'},ctx),false);});
const pending={...farmer,passwordChangeRequired:true};
test('changement : non authentifié, session ancienne, mot de passe faible ou temporaire refusés',async()=>{const m=setup({user:pending});await deny(m.change(good,{}),'unauthenticated');await deny(m.change(good,{auth:{uid:'emp',token:{auth_time:now/1000-301}}}),'failed-precondition');for(const newPassword of ['abc','NkTemp_12345678901234567890','abcdefghijklm'])await deny(m.change({newPassword},employee),'invalid-argument');assert.equal(m.updates(),0);});
test('changement : compte non pending, désactivé ou supprimé refusé',async()=>{for(const user of [farmer,{...pending,active:false},{...pending,deletedAt:1}]){const m=setup({user});await deny(m.change(good,employee),'permission-denied');assert.equal(m.updates(),0);}});
test('changement réussi : révocation, cutoff, aucun secret dans Firestore',async()=>{const m=setup({user:pending});assert.deepEqual(await m.change(good,employee),{ok:true});const p=m.maps.users.get('emp');assert.equal(p.passwordChangeRequired,false);assert.equal(p.passwordChangeLock,null);assert.equal(p.passwordChangedAfter,now/1000);assert.equal(m.revokes(),1);assert.ok(!JSON.stringify(p).includes(good.newPassword));assert.equal(guard.usable(p,employee),false);assert.equal(guard.usable(p,{auth:{token:{auth_time:now/1000+1}}}),true);await deny(m.change(good,employee),'permission-denied');});
test('verrou existant : aucun changement concurrent',async()=>{const m=setup({user:{...pending,passwordChangeLock:'locked'}});await deny(m.change(good,employee),'failed-precondition');assert.equal(m.updates(),0);});
for(const opt of [{authFail:true},{revokeFail:true},{finalFail:true}])test('échec interservices maintient le blocage : '+Object.keys(opt)[0],async()=>{const m=setup({user:pending,...opt});await deny(m.change(good,employee),'failed-precondition');const p=m.maps.users.get('emp');assert.equal(p.passwordChangeRequired,true);assert.ok(p.passwordChangeLock);assert.equal(guard.usable(p,employee),false);});
test('désactivation concurrente : pas de levée du blocage',async()=>{const m=setup({user:pending,onUpdate:async maps=>maps.users.set('emp',{...maps.users.get('emp'),active:false})});await deny(m.change(good,employee),'failed-precondition');assert.equal(m.maps.users.get('emp').passwordChangeRequired,true);});
