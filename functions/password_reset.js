'use strict';
const {randomBytes, randomUUID} = require('node:crypto');
const {isAdmin} = require('./access_guard');

// Auth and Firestore cannot share a transaction. Acquire a durable lock before
// touching Auth, then release only after the reset and revocation are confirmed.
module.exports = ({db, auth, HttpsError, timestamp, farmId, now=()=>Date.now()}) => async (data, context) => {
  const fail = (code, message) => { throw new HttpsError(code, message); };
  const actor = context?.auth?.uid;
  if (!actor) fail('unauthenticated', 'Connexion obligatoire.');
  const uid = data?.uid;
  if (typeof uid !== 'string' || !uid.trim() || uid !== uid.trim() || uid.length > 128 || uid.includes('/') || uid === '.' || uid === '..') fail('invalid-argument', 'UID invalide.');
  if (uid === actor) fail('failed-precondition', 'Utilisez la procédure de changement de votre propre mot de passe.');
  const users = db.collection('farms').doc(farmId).collection('users');
  const actorRef = users.doc(actor), ref = users.doc(uid);
  const checkAdmin = snap => { if (!snap.exists || !isAdmin(snap.data(), context)) fail('permission-denied', 'Administrateur actif requis.'); };
  const checkTarget = snap => {
    if (!snap.exists) fail('not-found', 'Profil introuvable.');
    const p = snap.data();
    if (p.active !== true || p.deletedAt != null) fail('failed-precondition', 'Le compte doit être actif et non supprimé.');
    return p;
  };
  checkAdmin(await actorRef.get());
  checkTarget(await ref.get());
  let account;
  try { account = await auth().getUser(uid); }
  catch (_) { fail('failed-precondition', 'Compte Firebase Auth non vérifiable.'); }
  if (account.disabled || !account.email) fail('failed-precondition', 'Compte Auth désactivé ou sans e-mail.');
  const lock = randomUUID();
  const secret = 'NkTemp_' + randomBytes(24).toString('base64url');
  await db.runTransaction(async tx => {
    checkAdmin(await tx.get(actorRef));
    const p = checkTarget(await tx.get(ref));
    if (p.passwordChangeLock) fail('failed-precondition', 'Une opération de mot de passe est en cours ou non confirmée. Vérification technique requise.');
    tx.update(ref, {passwordChangeRequired:true, passwordChangeLock:lock,
      passwordChangeStartedAt:timestamp(), passwordResetRequestedAt:timestamp(), passwordResetRequestedBy:actor,
      updatedAt:timestamp(), updatedBy:actor});
  });
  try {
    await auth().updateUser(uid, {password:secret});
    await auth().revokeRefreshTokens(uid);
    const cutoff = Math.floor(now()/1000);
    await db.runTransaction(async tx => {
      checkAdmin(await tx.get(actorRef));
      const p = checkTarget(await tx.get(ref));
      if (p.passwordChangeRequired !== true || p.passwordChangeLock !== lock) fail('failed-precondition', 'Compte modifié pendant la réinitialisation.');
      tx.update(ref, {passwordChangeLock:null, passwordChangedAfter:Math.max(cutoff, Number.isSafeInteger(p.passwordChangedAfter) ? p.passwordChangedAfter : 0),
        passwordResetAt:timestamp(), passwordResetBy:actor, updatedAt:timestamp(), updatedBy:actor});
    });
    return {ok:true, uid, temporaryPassword:secret};
  } catch (_) {
    // Never return the secret on an ambiguous outcome. Leave the account blocked.
    fail('failed-precondition', 'Réinitialisation non confirmée. Accès métier bloqué. Une vérification technique est nécessaire.');
  }
};
