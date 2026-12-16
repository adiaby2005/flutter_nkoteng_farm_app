'use strict';
// Candidate routes, not exported in index.js. Import requires final frozen cutoff.
const archive=require('./historical_archive');
const {isAdmin}=require('./access_guard');
module.exports=opts=>{
 const {db,HttpsError,farmId}=opts;const fail=(c,m)=>{throw new HttpsError(c,m);};
 function guarded(c,cutoff){return {...opts,db:{collection:db.collection.bind(db),runTransaction:work=>db.runTransaction(async tx=>{
  const uid=c?.auth?.uid;if(!uid)fail('unauthenticated','Connexion obligatoire.');
  const farm=db.collection('farms').doc(farmId);
  if(!isAdmin((await tx.get(farm.collection('users').doc(uid))).data(),c))fail('permission-denied','Administrateur actif requis.');
  const phase=(await tx.get(farm.collection('commercial_cutover').doc('current'))).data();
  const current=(await tx.get(farm.collection('historical_import').doc('current'))).data();
  const expected=cutoff??current?.manifest?.cutoff;
  if(phase?.phase!=='FROZEN'||typeof expected!=='string'||phase.openingDate!==expected)fail('failed-precondition','Archive : gel et date de clôture définitive identique requis.');
  return work(tx);
 })}};}
 return {state:(d,c)=>archive(opts).state(d,c),page:(d,c)=>archive(opts).page(d,c),start:(d,c)=>archive(guarded(c,d?.manifest?.cutoff)).start(d,c),batch:(d,c)=>archive(guarded(c,null)).batch(d,c)};
};
