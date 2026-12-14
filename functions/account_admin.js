'use strict';
const {randomBytes} = require('node:crypto');
const {isAdmin} = require('./access_guard');

// NK02B.1: legacy roles retained until granular profiles are introduced.
module.exports = function accountAdmin({db, auth, HttpsError, timestamp, farmId}) {
  const roles = new Set(['ADMIN', 'FERMIER', 'VETERINAIRE', 'DEPOT']);
  const users = db.collection('farms').doc(farmId).collection('users');
  const fail = (code, msg) => { throw new HttpsError(code, msg); };
  function actor(context) {
    if (!context || !context.auth || !context.auth.uid) fail('unauthenticated', 'Connexion obligatoire.');
    return context.auth.uid;
  }
  function adminCheck(snap, context) {
    const p = snap.exists && snap.data();
    if (!isAdmin(p, context)) fail('permission-denied', 'Administrateur actif requis.');
  }
  function str(value, max, label) {
    if (typeof value !== 'string' || !value.trim() || value.trim().length > max) fail('invalid-argument', label + ' invalide.');
    return value.trim();
  }
  function fields(data) {
    const displayName = str(data?.displayName, 120, 'Nom');
    if (!roles.has(data?.role)) fail('invalid-argument', 'Rôle invalide.');
    return {displayName, role: data.role};
  }
  function target(data, uid) {
    const id = str(data?.uid, 128, 'UID');
    if (id.includes('/') || id === '.' || id === '..') fail('invalid-argument', 'UID invalide.');
    if (id === uid) fail('failed-precondition', 'Modification de son propre compte interdite ici.');
    return users.doc(id);
  }
  async function mutate(data, context, kind) {
    const uid = actor(context);
    const ref = target(data, uid);
    const patch = kind === 'edit' ? fields(data) : {};
    if (kind === 'status' && typeof data.active !== 'boolean') fail('invalid-argument', 'Statut invalide.');
    return db.runTransaction(async tx => {
      adminCheck(await tx.get(users.doc(uid)), context);
      const snap = await tx.get(ref);
      if (!snap.exists) fail('not-found', 'Profil introuvable.');
      const old = snap.data();
      if (kind === 'edit' && old.permissionProfileId != null && patch.role !== old.role) fail('failed-precondition', 'Retirez explicitement le profil avant de changer le rôle.');
      if (old.deletedAt) fail('failed-precondition', 'Compte supprimé logiquement.');
      // No change to email/UID; do not implicitly reactivate deleted users.
      if (kind === 'status') {
        if (data.active) {
          let account;
          try { account = await auth().getUser(ref.id); }
          catch (_) { fail('failed-precondition', 'Compte Firebase Auth introuvable ou non vérifiable.'); }
          if (account.disabled) fail('failed-precondition', 'Compte Firebase Auth désactivé. Vérifiez la console.');
        }
        patch.active = data.active;
      }
      if (kind === 'delete') Object.assign(patch, {active:false, deletedAt:timestamp(), deletedBy:uid});
      tx.update(ref, {...patch, updatedAt:timestamp(), updatedBy:uid});
      return {uid:ref.id, ok:true};
    });
  }
  return {
    async create(data, context) {
      const uid = actor(context);
      adminCheck(await users.doc(uid).get(), context);
      const p = fields(data);
      const email = str(data?.email, 254, 'Adresse e-mail').toLowerCase();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) fail('invalid-argument', 'Adresse e-mail invalide.');
      const mode = data.initialPasswordMode ?? 'email';
      if (!['email','temporary'].includes(mode)) fail('invalid-argument','Mode de mot de passe invalide.');
      const initialPassword = 'NkTemp_' + randomBytes(24).toString('base64url');
      let account;
      try {
        // The email mode does not return the password; temporary mode returns it once.
        account = await auth().createUser({email, displayName:p.displayName, password:initialPassword, emailVerified:false});
      } catch (e) {
        if (e.code === 'auth/email-already-exists') fail('already-exists', 'Adresse déjà utilisée. Vérifiez la liste des comptes ou la console Firebase Auth.');
        if (e.code === 'auth/invalid-email') fail('invalid-argument', 'Adresse e-mail invalide.');
        fail('internal', 'Création Auth non confirmée. Vérifiez la console avant de réessayer.');
      }
      try {
        await db.runTransaction(async tx => {
          adminCheck(await tx.get(users.doc(uid)), context);
          const ref = users.doc(account.uid);
          const snap = await tx.get(ref);
          if (snap.exists) fail('already-exists', 'Profil déjà existant.');
          tx.create(ref, {...p, email, uid:account.uid, farmId, active:true, ...(mode === 'temporary' ? {passwordChangeRequired:true} : {}), createdAt:timestamp(), createdBy:uid, updatedAt:timestamp(), updatedBy:uid});
        });
      } catch (e) {
        // Never delete an account after an ambiguous commit. An orphan Auth account has no access.
        fail('failed-precondition', 'Création du profil non confirmée. Vérifiez le compte dans Firebase Auth et la liste avant toute nouvelle tentative.');
      }
      return {ok:true, uid:account.uid, email, ...(mode === 'temporary' ? {temporaryPassword:initialPassword} : {})};
    },
    edit: (data, context) => mutate(data, context, 'edit'),
    setActive: (data, context) => mutate(data, context, 'status'),
    remove: (data, context) => mutate(data, context, 'delete'),
  };
};
