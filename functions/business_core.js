'use strict';
const {createHash}=require('node:crypto');
const {usable,isAdmin}=require('./access_guard');
const catalog=require('./permission_catalog.json');
const byCode=new Map(catalog.map(p=>[p.code,p]));
const hash=v=>createHash('sha256').update(v).digest('hex');
module.exports=({db,HttpsError,timestamp,farmId})=>{
 const farm=db.collection('farms').doc(farmId), users=farm.collection('users');
 const fail=(code,message)=>{throw new HttpsError(code,message);};
 const uid=c=>{const v=c?.auth?.uid;if(!v)fail('unauthenticated','Connexion obligatoire.');return v;};
 const id=(v,label='Identifiant')=>{if(typeof v!=='string'||!v.trim()||v.length>128||v.includes('/')||v==='.'||v==='..')fail('invalid-argument',label+' invalide.');return v;};
 const str=(v,label,max=120,optional=false)=>{if(typeof v!=='string'||v.trim().length>max||(!optional&&!v.trim()))fail('invalid-argument',label+' invalide.');return v.trim();};
 const integer=(v,label,min=0,max=1000000000)=>{if(!Number.isSafeInteger(v)||v<min||v>max)fail('invalid-argument',label+' invalide.');return v;};
 const ref=(c,i)=>farm.collection(c).doc(i);
 const required=(s,label)=>{if(!s.exists)fail('not-found',label+' introuvable.');return s.data();};
 async function authorize(tx,c,codes,buildings=[],depots=[]){
   const actor=uid(c), snap=await tx.get(users.doc(actor)), p=snap.exists?snap.data():null;
   if(!usable(p,c))fail('permission-denied','Compte non autorisé.');
   if(isAdmin(p,c))return actor;
   if(!['FERMIER','VETERINAIRE','DEPOT'].includes(p.role))fail('permission-denied','Rôle invalide.');
   let allowed;
   if(p.permissionProfileId==null){allowed=new Set(catalog.filter(x=>x.roles.includes(p.role)).map(x=>x.code));
     // Les droits élargis du nouveau module exigent un profil explicite.
     if(p.role==='FERMIER'){allowed.delete('BUILDINGS_CREATE');allowed.delete('BUILDINGS_UPDATE');}
   }else{
     const s=await tx.get(ref('permission_profiles',id(p.permissionProfileId))), q=s.exists?s.data():null;
     if(!q||q.active!==true||q.legacyRole!==p.role||!Array.isArray(q.permissions))fail('permission-denied','Profil non autorisé.');
     allowed=new Set(q.permissions.filter(x=>byCode.get(x)?.roles.includes(p.role)));
   }
   if(codes.some(x=>!allowed.has(x)))fail('permission-denied','Habilitation manquante.');
   for(const [field,ids] of [['buildingScopeIds',buildings],['depotScopeIds',depots]]){
     const scope=p[field];
     if(scope!=null&&(!Array.isArray(scope)||ids.some(x=>!scope.includes(x))))fail('permission-denied','Périmètre non autorisé.');
   }
   return actor;
 }
 async function execute(operation,data,c,codes,buildings,work){
   const actor=uid(c), requestId=id(data.requestId,'Référence de requête');
   const fingerprint=hash(JSON.stringify(data)), receipt=ref('business_requests',hash(actor+'\0'+requestId));
   return db.runTransaction(async tx=>{
     await authorize(tx,c,codes,buildings);
     const old=await tx.get(receipt);
     if(old.exists){const r=old.data();if(r.operation!==operation||r.fingerprint!==fingerprint)fail('already-exists','Référence déjà utilisée pour une autre opération.');return r.result;}
     const result=await work(tx,actor,hash(actor+'\0'+requestId).slice(0,40));
     tx.create(receipt,{operation,fingerprint,result,actor,createdAt:timestamp()});return result;
   });
 }
 return {farm,ref,users,fail,uid,id,str,integer,required,authorize,execute,timestamp};
};
