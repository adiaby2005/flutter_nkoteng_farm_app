'use strict';
// Logical removal only. Historical documents and references are never erased.
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const {createHash}=require('node:crypto');
const digest=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
module.exports=opts=>{
 const {db,documentId}=opts,{farm,ref,uid,fail,id,str,timestamp}=core(opts);
 async function guard(tx,c){const a=uid(c),p=(await tx.get(ref('users',a))).data();if(!isAdmin(p,c))fail('permission-denied','Administrateur actif requis.');return a;}
 async function inspect(tx){
  const layout=(await tx.get(ref('farm_layout','current'))).data(),phase=(await tx.get(ref('commercial_cutover','current'))).data();
  const a=layout?.assignments;if(!Array.isArray(a)||a.length!==3||new Set(a.map(x=>x.buildingId)).size!==3||!['P1','P2','PT'].every(k=>a.some(x=>x.code===k)))fail('failed-precondition','Référentiel réel incomplet.');
  const real=new Set(a.map(x=>id(x.buildingId))),docs=(await tx.get(farm.collection('buildings').orderBy(documentId()).limit(101))).docs;
  if(docs.length>100)fail('failed-precondition','Inventaire bâtiments trop volumineux.');
  for(const b of real){const s=docs.find(x=>x.id===b);if(!s||s.data().active===false||s.data().deletedAt!=null)fail('failed-precondition','Bâtiment réel indisponible.');}
  const rows=[];for(const s of docs){if(real.has(s.id))continue;const v=s.data(),p=(await tx.get(ref('building_active_lots',s.id))).data(),q=(await tx.get(ref('stocks_subjects','BUILDING_'+s.id))).data();const archived=v.active===false&&v.trainingArchive===true;
   rows.push({id:s.id,name:String(v.name??s.id),archived,historicalCount:q?.totalOnHand??q?.activeSubjects??q?.currentQty??null,hasLot:p?.active===true,realSource:[v.source,p?.source,q?.source].some(x=>x==='REAL_OPENING'||x==='REAL_OPERATION'),token:digest({id:s.id,data:v,pointer:p??null,stock:q??null,layout:layout.revision,phase:phase??null})});}
  return {phase:phase?.phase??'TRAINING',rows};
 }
 async function state(_d,c){return db.runTransaction(async tx=>{await guard(tx,c);return inspect(tx);});}
 async function archive(d,c){const actor=uid(c),b=id(d?.buildingId),token=str(d?.token,'Version',64),note=str(d?.note,'Motif',500),request=id(d?.requestId,'Référence');if(d?.confirmedTraining!==true||d?.confirmedNoRealSubjects!==true||!/^[a-f0-9]{64}$/.test(token))fail('invalid-argument','Confirmez la nature de formation et l’absence de sujets réels.');
  const key=digest([actor,request]),fp=digest({b,token,note}),receipt=ref('business_requests',key);
  return db.runTransaction(async tx=>{await guard(tx,c);const old=await tx.get(receipt);if(old.exists){if(old.data().operation!=='training.building.archive'||old.data().fingerprint!==fp)fail('already-exists','Référence déjà utilisée.');return old.data().result;}
   const s=await inspect(tx);if(s.phase!=='FROZEN')fail('failed-precondition','Archivage uniquement pendant l’initialisation.');const row=s.rows.find(x=>x.id===b);if(!row||row.archived)fail('failed-precondition','Bâtiment réel, absent ou déjà archivé.');if(row.realSource)fail('failed-precondition','Présence de données réelles : archivage refusé.');if(row.token!==token)fail('aborted','Données modifiées. Actualisez.');
   const before=(await tx.get(ref('buildings',b))).data(),now=timestamp(),result={buildingId:b,archived:true};
   tx.update(ref('buildings',b),{active:false,trainingArchive:true,archivedAt:now,archivedBy:actor,archiveReason:note,updatedAt:now});tx.create(ref('training_building_archive_audit',key),{buildingId:b,before,note,actor,createdAt:now,historicalCount:row.historicalCount});tx.create(receipt,{operation:'training.building.archive',fingerprint:fp,result,actor,createdAt:now});return result;
  });}
 return {state,archive,inspect};
};
