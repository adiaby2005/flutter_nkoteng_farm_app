'use strict';
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const {createHash}=require('node:crypto');
const ext=require('./treasury_extensions');
module.exports=opts=>{
 const {db,documentId}=opts,{farm,ref,uid,fail,id,integer}=core(opts);
 async function page(d,c){if(['journal','debts','advances'].includes(d?.kind))return ext(opts).page(d,c);
 const kind=d?.kind;if(!['purchases','subjects'].includes(kind))fail('invalid-argument','Liste inconnue.');
 const col=kind==='purchases'?'purchases':'subjects_movements',limit=integer(d?.limit??40,'Taille',1,100),cursor=d?.cursor==null?null:id(d.cursor,'Curseur');
 return db.runTransaction(async tx=>{const actor=uid(c);if(!isAdmin((await tx.get(ref('users',actor))).data(),c))fail('permission-denied','Administrateur actif requis.');const p=(await tx.get(ref('commercial_cutover','current'))).data();if(p?.phase!=='LIVE')fail('failed-precondition','Exploitation non activée.');let q=farm.collection(col).orderBy(documentId());if(cursor)q=q.startAfter(cursor);const docs=(await tx.get(q.limit(limit+1))).docs,rows=[];
 for(const x of docs.slice(0,limit)){const v=x.data();if(v.source!=='REAL_OPERATION'||(kind==='subjects'&&v.type!=='OUT_SALE'))continue;const n=kind==='purchases'?v.totalAmount:v.saleInfo?.totalAmount,ms=kind==='purchases'?(v.purchaseDate instanceof Date?v.purchaseDate.getTime():v.purchaseDate?.toMillis?.()):null,day=kind==='purchases'?(Number.isFinite(ms)?new Date(ms+3600000).toISOString().slice(0,10):null):v.date;
 const key=createHash('sha256').update(JSON.stringify([col,x.id])).digest('hex'),s=(await tx.get(ref('treasury_source_links',key))).data(),settled=s?.settled??0;
 if(!Number.isSafeInteger(n)||n<=0||!Number.isSafeInteger(settled)||settled<0||settled>n||typeof day!=='string'||day<=p.openingDate)fail('failed-precondition','Pièce réelle incohérente : '+x.id);
 if(n>settled)rows.push({id:x.id,kind:kind==='purchases'?'PURCHASE_PAYMENT':'SUBJECT_RECEIPT',date:day,label:kind==='purchases'?`${v.itemName??'Achat'} — ${v.supplier??'Fournisseur non renseigné'}`:'Vente de volailles',total:n,settled,remaining:n-settled});}
 return {rows,nextCursor:docs.length>limit?docs[limit-1].id:null,order:'DOCUMENT_ID',totalsComplete:false};});}
 return {page};
};
