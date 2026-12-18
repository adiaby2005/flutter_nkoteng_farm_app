// Tests isolés du réseau : SDK Firebase simulés.
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
class HttpsError extends Error { constructor(code, message) { super(message); this.code = code; } }
function load(profile) {
  let reads = 0;
  const db = { collection() { reads++; return this; }, doc() { return this; },
    async get() { return reads === 2 ? {exists: !!profile, data: () => profile} : {size: 1, docs: [{data: () => profile}]}; } };
  const functions = {
    firestore: {document: () => ({onWrite: f => f, onUpdate: f => f})},
    auth: {user: () => ({onCreate: f => f, onDelete: f => f})},
    pubsub: {schedule: () => ({onRun: f => f})},
    https: {onCall: f => f, onRequest: f => f, HttpsError},
    runWith: () => ({pubsub: {schedule: () => ({timeZone: () => ({onRun: f => f})})}, https: {onRequest: f => f}}),
  };
  const exports = {};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '..', 'index.js'), 'utf8'), {
    exports, console: {log() {}, error() {}},
    require: name => {
      if (name === './sheets_technical_probe') return require('../sheets_technical_probe');
      if (name === './sheets_writer_probe') return require('../sheets_writer_probe');
      if (name === './sheets_writer_trial') return require('../sheets_writer_trial');
      if (name === './sheets_scheduled_receipt_trial') return require('../sheets_scheduled_receipt_trial');
      if (name === './nk14h_preflight_copy') return require('../nk14h_preflight_copy');
      if (name === './nk14h_pilot_daily') return require('../nk14h_pilot_daily');
      if (name === './nk14h_full_daily') return require('../nk14h_full_daily');
      if (name === './nk14h_live_sources') return require('../nk14h_live_sources');
      if (name === './access_guard') return require('../access_guard');
      if (name === 'firebase-functions/v1') return functions;
      if (name === 'firebase-admin/app') return {initializeApp: () => ({name:'[DEFAULT]'}), getApps: () => []};
      if (name === 'firebase-admin/firestore') return {getFirestore: () => db, FieldValue: {serverTimestamp: () => 'timestamp'}, FieldPath: {documentId: () => '__name__'}};
      if (name === 'firebase-admin/auth') return {getAuth: () => ({})};
      throw Error('Unexpected dependency ' + name);
    },
  });
  return {exports, reads: () => reads};
}
for (const [name, user] of [['compte ordinaire', {uid:'a', email:'a@example.invalid'}], ['compte sans email', {uid:'b'}], ['rejeu du même événement', {uid:'c'}]]) {
  test(name + ' : aucune attribution de droits', async () => {
    const m = load();
    assert.equal(await m.exports.createUserProfile(user), null);
    assert.equal(await m.exports.createUserProfile(user), null);
    assert.equal(m.reads(), 0);
  });
}
for (const [name, profile, auth, code] of [
  ['anonyme', undefined, undefined, 'unauthenticated'],
  ['profil absent', undefined, {uid:'a'}, 'permission-denied'],
  ['admin désactivé', {role:'ADMIN',active:false}, {uid:'a'}, 'permission-denied'],
  ['fermier actif', {role:'FERMIER',active:true}, {uid:'a'}, 'permission-denied'],
  ['admin sans statut', {role:'ADMIN'}, {uid:'a'}, 'permission-denied']]) {
  test('statistiques : refus ' + name, async () => {
    const m = load(profile);
    await assert.rejects(m.exports.getUserStats({}, {auth}), e => e.code === code);
  });
}
test('statistiques : admin actif autorisé', async () => {
  const m = load({role:'ADMIN',active:true});
  const result = await m.exports.getUserStats({}, {auth:{uid:'a'}});
  assert.equal(result.total, 1); assert.equal(result.active, 1);
});
test('les sept exports historiques sont conservés', () => {
  assert.deepEqual(Object.keys(load().exports).filter(name => !name.startsWith('nk')).sort(), ['cleanupExpiredInvites','createUserProfile','deleteUserProfile','getUserStats','healthCheck','syncFarmGlobalOnBuildingUpdate','updateUserProfile'].sort());
});
