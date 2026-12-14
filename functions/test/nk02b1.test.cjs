const test = require('node:test');
const assert = require('node:assert/strict');
const accountAdmin = require('../account_admin');
class HttpsError extends Error { constructor(code, msg) {super(msg); this.code = code;} }
const admin = {role:'ADMIN',active:true};
const staff = {role:'FERMIER',active:true,email:'staff@example.invalid',displayName:'Staff', history:'keep'};
function setup({caller=admin, revokeOnCreate=false, failTransaction=false, disabled=false}={}) {
  const docs = new Map([['a',{...caller}],['b',{...staff}]]);
  const accounts = new Map([['b',{uid:'b',email:staff.email,disabled}]]);
  let created = 0;
  const snap = id => ({exists:docs.has(id),data:()=>docs.get(id)});
  const users = {doc:id=>({id,get:async()=>snap(id)})};
  const db = {collection:()=>({doc:()=>({collection:()=>users})}),async runTransaction(fn){
    const writes=[];
    const result = await fn({get:async ref=>snap(ref.id),create:(ref,data)=>writes.push(()=>docs.set(ref.id,data)),update:(ref,data)=>writes.push(()=>docs.set(ref.id,{...docs.get(ref.id),...data}))});
    if(failTransaction) throw Error('failed');
    writes.forEach(f=>f()); return result;
  }};
  const auth = {async createUser(data){
    if([...accounts.values()].some(a=>a.email===data.email)) throw Object.assign(Error('exists'),{code:'auth/email-already-exists'});
    assert.ok(data.password.length>=32); assert.equal(data.emailVerified,false);
    created++; const a={uid:'new'+created,...data}; accounts.set(a.uid,a);
    if(revokeOnCreate) docs.set('a',{role:'ADMIN',active:false});
    return a;
  },async getUser(id){if(!accounts.has(id))throw Error('missing');return accounts.get(id);}};
  const h=accountAdmin({db,auth:()=>auth,HttpsError,timestamp:()=>123,farmId:'farm_nkoteng'});
  return {h,docs,accounts,created:()=>created};
}
const ctx={auth:{uid:'a'}};
const payload={displayName:'Nouvel employé',role:'DEPOT',email:'New@Example.invalid'};
const rejects=(p,code)=>assert.rejects(p,e=>e.code===code);
for(const [name,caller,context,code] of [['anonyme',admin,{},'unauthenticated'],['fermier',staff,ctx,'permission-denied'],['admin inactif',{role:'ADMIN',active:false},ctx,'permission-denied'],['admin supprimé',{...admin,deletedAt:123},ctx,'permission-denied']]){
  test('création : refus '+name,async()=>{const m=setup({caller});await rejects(m.h.create(payload,context),code);assert.equal(m.created(),0);});
  test('modification : refus '+name,async()=>{const m=setup({caller});await rejects(m.h.edit({uid:'b',...payload},context),code);assert.equal(m.docs.get('b').role,'FERMIER');});
}
test('création normalisée : UID Auth conservé, secret absent du profil',async()=>{const m=setup();const r=await m.h.create(payload,ctx);const p=m.docs.get(r.uid);assert.equal(p.email,'new@example.invalid');assert.equal(p.uid,r.uid);assert.equal(p.active,true);assert.equal(p.role,'DEPOT');assert.equal(p.password,undefined);assert.equal(r.password,undefined);});
test('création : rôle invalide',async()=>{const m=setup();await rejects(m.h.create({...payload,role:'ROOT'},ctx),'invalid-argument');assert.equal(m.created(),0);});
test('création : adresse invalide',async()=>{const m=setup();await rejects(m.h.create({...payload,email:'bad'},ctx),'invalid-argument');assert.equal(m.created(),0);});
test('création : doublon Auth sans adoption de compte existant',async()=>{const m=setup();await rejects(m.h.create({...payload,email:staff.email},ctx),'already-exists');assert.equal(m.created(),0);assert.equal(m.docs.get('b').role,'FERMIER');});
test('création : révocation concurrente de l’administrateur, aucun droit attribué',async()=>{const m=setup({revokeOnCreate:true});await rejects(m.h.create(payload,ctx),'failed-precondition');assert.equal(m.docs.has('new1'),false);});
test('création : transaction non confirmée, aucun droit attribué',async()=>{const m=setup({failTransaction:true});await rejects(m.h.create(payload,ctx),'failed-precondition');assert.equal(m.docs.has('new1'),false);});
test('édition : UID, email et historique préservés',async()=>{const m=setup();await m.h.edit({uid:'b',...payload,active:false},ctx);const p=m.docs.get('b');assert.equal(p.role,'DEPOT');assert.equal(p.email,staff.email);assert.equal(p.history,'keep');assert.equal(p.active,true);});
test('désactivation puis réactivation',async()=>{const m=setup();await m.h.setActive({uid:'b',active:false},ctx);assert.equal(m.docs.get('b').active,false);await m.h.setActive({uid:'b',active:true},ctx);assert.equal(m.docs.get('b').active,true);});
test('suppression logique irréversible via écran',async()=>{const m=setup();await m.h.remove({uid:'b'},ctx);const p=m.docs.get('b');assert.equal(p.active,false);assert.equal(p.deletedAt,123);assert.equal(p.history,'keep');assert.equal(m.accounts.has('b'),true);await rejects(m.h.setActive({uid:'b',active:true},ctx),'failed-precondition');await rejects(m.h.edit({uid:'b',...payload},ctx),'failed-precondition');});
test('protection du compte courant',async()=>{const m=setup();await rejects(m.h.remove({uid:'a'},ctx),'failed-precondition');await rejects(m.h.setActive({uid:'a',active:false},ctx),'failed-precondition');await rejects(m.h.edit({uid:'a',...payload},ctx),'failed-precondition');});
test('statut non booléen refusé',async()=>{const m=setup();await rejects(m.h.setActive({uid:'b',active:'true'},ctx),'invalid-argument');});
test('réactivation Auth désactivé refusée',async()=>{const m=setup({disabled:true});await rejects(m.h.setActive({uid:'b',active:true},ctx),'failed-precondition');});
test('UID invalide et profil absent refusés',async()=>{const m=setup();await rejects(m.h.remove({uid:'a/b'},ctx),'invalid-argument');await rejects(m.h.remove({uid:'absent'},ctx),'not-found');});
test('mode temporaire : secret émis une fois, profil bloqué sans secret stocké',async()=>{const m=setup();const r=await m.h.create({...payload,initialPasswordMode:'temporary'},ctx);const p=m.docs.get(r.uid);assert.ok(r.temporaryPassword.startsWith('NkTemp_'));assert.equal(m.accounts.get(r.uid).password,r.temporaryPassword);assert.equal(p.passwordChangeRequired,true);assert.ok(!JSON.stringify(p).includes(r.temporaryPassword));});
test('mode de création inconnu refusé',async()=>{const m=setup();await rejects(m.h.create({...payload,initialPasswordMode:'other'},ctx),'invalid-argument');assert.equal(m.created(),0);});
test('admin en changement obligatoire : création refusée',async()=>{const m=setup({caller:{...admin,passwordChangeRequired:true}});await rejects(m.h.create(payload,ctx),'permission-denied');assert.equal(m.created(),0);});
test('admin avec ancienne session : création refusée',async()=>{const m=setup({caller:{...admin,passwordChangedAfter:100}});await rejects(m.h.create(payload,{auth:{uid:'a',token:{auth_time:100}}}),'permission-denied');});
test('changement de rôle avec profil affecté refusé',async()=>{const m=setup();m.docs.set('b',{...staff,permissionProfileId:'p'});await rejects(m.h.edit({uid:'b',...payload},ctx),'failed-precondition');assert.equal(m.docs.get('b').role,'FERMIER');});
