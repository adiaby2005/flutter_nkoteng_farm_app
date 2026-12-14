'use strict';
const {randomUUID} = require('node:crypto');
// Cross-service operation: fail closed; no automatic lock expiry (prevents concurrent Auth updates).
module.exports=({db,auth,HttpsError,timestamp,farmId,now=()=>Date.now()})=>async(data,context)=>{
  const fail=(code,msg)=>{throw new HttpsError(code,msg);};
  const uid=context?.auth?.uid, authTime=context?.auth?.token?.auth_time;
  if(!uid)fail('unauthenticated','Connexion obligatoire.');
  const t=Math.floor(now()/1000);
  if(!Number.isSafeInteger(authTime)||authTime>t+5||t-authTime>300)fail('failed-precondition','Reconnectez-vous avant de changer le mot de passe.');
  const password=data?.newPassword;
  if(typeof password!=='string'||password.length<12||password.length>128||password.startsWith('NkTemp_')||!/[A-Za-z]/.test(password)||!/[0-9]/.test(password))fail('invalid-argument','12 caractères minimum, avec lettres et chiffres.');
  const ref=db.collection('farms').doc(farmId).collection('users').doc(uid);
  const lock=randomUUID();
  await db.runTransaction(async tx=>{const s=await tx.get(ref),p=s.exists&&s.data();
    if(!p||p.active!==true||p.deletedAt||p.passwordChangeRequired!==true)fail('permission-denied','Changement initial non autorisé.');
    if(p.passwordChangeLock)fail('failed-precondition','Changement en cours ou non confirmé. Contactez l’administrateur.');
    if (Object.hasOwn(p,'passwordChangedAfter') && p.passwordChangedAfter !== 0 && (!Number.isSafeInteger(p.passwordChangedAfter) || authTime <= p.passwordChangedAfter)) fail('failed-precondition','Session antérieure à la réinitialisation. Déconnectez-vous puis utilisez le nouveau mot de passe temporaire.');
    tx.update(ref,{passwordChangeLock:lock,passwordChangeStartedAt:timestamp()});});
  // After the lock, all failure paths keep the account blocked. No passwords are stored or logged.
  try {
    await auth().updateUser(uid,{password});
    await auth().revokeRefreshTokens(uid);
    const cutoff=Math.floor(now()/1000);
    await db.runTransaction(async tx=>{const s=await tx.get(ref),p=s.exists&&s.data();
      if(!p||p.active!==true||p.deletedAt||p.passwordChangeRequired!==true||p.passwordChangeLock!==lock)fail('failed-precondition','Compte modifié durant le changement.');
      tx.update(ref,{passwordChangeRequired:false,passwordChangeLock:null,passwordChangedAfter:cutoff,passwordChangedAt:timestamp(),updatedAt:timestamp()});});
    return {ok:true};
  }catch(_){fail('failed-precondition','Changement non confirmé. Accès métier bloqué. Contactez l’administrateur avant de réessayer.');}
};
