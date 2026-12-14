'use strict';
const {randomUUID} = require('node:crypto');
const {isAdmin} = require('./access_guard');
const catalog = require('./permission_catalog.json').filter(p => p.roles.some(r => r !== 'ADMIN'));
const roles = ['FERMIER','VETERINAIRE','DEPOT'];
module.exports = ({db,HttpsError,timestamp,farmId}) => {
  const farm=db.collection('farms').doc(farmId), users=farm.collection('users'), profiles=farm.collection('permission_profiles');
  const fail=(code,msg)=>{throw new HttpsError(code,msg);};
  function caller(context){const uid=context?.auth?.uid;if(!uid)fail('unauthenticated','Connexion obligatoire.');return uid;}
  function check(s,context){if(!s.exists||!isAdmin(s.data(),context))fail('permission-denied','Administrateur actif requis.');}
  function id(v){if(typeof v!=='string'||!v||v.length>128||v.includes('/')||v==='.'||v==='..')fail('invalid-argument','Identifiant invalide.');return v;}
  return {
    async list(data,context){const uid=caller(context);check(await users.doc(uid).get(),context);const snap=await profiles.get();return {catalog,profiles:snap.docs.map(d=>({id:d.id,name:d.data().name,legacyRole:d.data().legacyRole,active:d.data().active===true,permissions:d.data().permissions,revision:d.data().revision}))};},
    async save(data,context){const uid=caller(context); const name=typeof data?.name==='string'?data.name.trim():'';
      if(!name||name.length>100||!roles.includes(data?.legacyRole)||typeof data.active!=='boolean'||!Array.isArray(data.permissions))fail('invalid-argument','Profil invalide.');
      const allowed=new Set(catalog.filter(p=>p.roles.includes(data.legacyRole)).map(p=>p.code));
      if(data.permissions.length>allowed.size||data.permissions.some(p=>typeof p!=='string'||!allowed.has(p))||new Set(data.permissions).size!==data.permissions.length)fail('invalid-argument','Permission inconnue, dupliquée ou incompatible avec le rôle.');
      const ref=profiles.doc(data.id==null?randomUUID():id(data.id));
      return db.runTransaction(async tx=>{check(await tx.get(users.doc(uid)),context);const snap=await tx.get(ref);
        if(data.id!=null&&(!snap.exists||!Number.isSafeInteger(data.revision)||snap.data().revision!==data.revision))fail('aborted','Profil modifié entre-temps. Actualisez.');
        if(data.id==null&&snap.exists)fail('already-exists','Identifiant déjà utilisé.');
        if(snap.exists&&snap.data().legacyRole!==data.legacyRole)fail('failed-precondition','Le rôle de référence est immuable. Créez un autre profil.');
        const revision=snap.exists?snap.data().revision+1:1;
        const patch={name,legacyRole:data.legacyRole,active:data.active,permissions:[...data.permissions].sort(),revision,updatedBy:uid,updatedAt:timestamp()};
        if(snap.exists)tx.update(ref,patch);else tx.create(ref,{...patch,createdBy:uid,createdAt:timestamp()});return {id:ref.id,revision};});},
    async assign(data,context){const uid=caller(context);const target=id(data?.uid);if(target===uid)fail('failed-precondition','Modification de son propre compte interdite.');
      if(!Object.hasOwn(data,'profileId'))fail('invalid-argument','Profil obligatoire (null pour retirer).');
      const profileId=data.profileId===null?null:id(data.profileId);
      return db.runTransaction(async tx=>{check(await tx.get(users.doc(uid)),context);const ref=users.doc(target);const snap=await tx.get(ref);
        if(!snap.exists||snap.data().deletedAt||!roles.includes(snap.data().role))fail('failed-precondition','Compte non admissible (administrateurs exclus).');
        if((snap.data().permissionProfileId??null)!==(data.expectedProfileId??null))fail('aborted','Affectation modifiée entre-temps. Actualisez.');
        if(profileId!==null){const p=await tx.get(profiles.doc(profileId));if(!p.exists||p.data().active!==true||p.data().legacyRole!==snap.data().role)fail('failed-precondition','Profil inactif ou incompatible.');}
        tx.update(ref,{permissionProfileId:profileId,updatedBy:uid,updatedAt:timestamp()});return {ok:true};});}
  };
};
