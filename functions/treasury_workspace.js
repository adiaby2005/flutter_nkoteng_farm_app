'use strict';
const {createHash}=require('node:crypto');
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const treasury=require('./treasury_core');
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
module.exports=opts=>{
 const {db,documentId}=opts,{farm,ref,uid,fail}=core(opts),h=treasury(opts);
 // Bounded, explicit full read for V1 receipt. Refuse overflow instead of reporting a false total.
 async function state(d,c){return db.runTransaction(async tx=>{
  const actor=uid(c);if(!isAdmin((await tx.get(ref('users',actor))).data(),c))fail('permission-denied','Administrateur actif requis.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data(),s=await tx.get(ref('treasury_state','current'));
  const result={phase:phase?.phase??'TRAINING',openingDate:phase?.openingDate??null,initialized:s.exists,ledger:s.exists?s.data():null,coverageComplete:false,rows:[],sources:[]};
  if(d?.paged===true){const o=await tx.get(ref('treasury_obligations','opening'));return {...result,obligations:o.exists?o.data():null,paged:true};}
  if(phase?.phase!=='LIVE'||!s.exists)return result;
  const scan=async name=>{const q=await tx.get(farm.collection(name).orderBy(documentId()).limit(501));if(q.docs.length>500)fail('failed-precondition','Historique trop volumineux : pagination nécessaire ('+name+').');return q.docs;};
  const [journal,purchases,subjects,links]=await Promise.all(['treasury_journal','purchases','subjects_movements','treasury_source_links'].map(scan));
  const byId=new Map(links.map(x=>[x.id,x.data()]));
  result.rows=journal.map(x=>{const v=x.data();return {id:x.id,type:v.type,date:v.date,amount:v.amount??null,account:v.account??null,toAccount:v.toAccount??null,note:v.note??'',reference:v.reference??'',category:v.category??null};}).sort((a,b)=>b.date.localeCompare(a.date)||a.id.localeCompare(b.id));
  for(const [name,docs,kind] of [['purchases',purchases,'PURCHASE_PAYMENT'],['subjects_movements',subjects,'SUBJECT_RECEIPT']])for(const x of docs){
   const v=x.data();if(v.source!=='REAL_OPERATION'||(kind==='SUBJECT_RECEIPT'&&v.type!=='OUT_SALE'))continue;
   const n=kind==='PURCHASE_PAYMENT'?v.totalAmount:v.saleInfo?.totalAmount;
   const day=kind==='PURCHASE_PAYMENT'?(()=>{const ms=v.purchaseDate instanceof Date?v.purchaseDate.getTime():v.purchaseDate?.toMillis?.();return Number.isFinite(ms)?new Date(ms+3600000).toISOString().slice(0,10):null;})():v.date;
   const settled=byId.get(hash([name,x.id]))?.settled??0;
   if(!Number.isSafeInteger(n)||n<=0||!Number.isSafeInteger(settled)||settled<0||settled>n||typeof day!=='string'||day<=phase.openingDate)fail('failed-precondition','Pièce réelle incohérente : '+x.id);
   if(n>settled)result.sources.push({id:x.id,kind,date:day,label:kind==='PURCHASE_PAYMENT'?`${v.itemName??'Achat'} — ${v.supplier??'Fournisseur non renseigné'}`:'Vente de volailles',total:n,settled,remaining:n-settled});
  }
  return result;
 });}
 return {state,open:h.open,post:h.post};
};
