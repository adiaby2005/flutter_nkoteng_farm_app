'use strict';
// Correct a posted expense or wholesale receipt by a same-day reversal and,
// optionally, an atomic replacement. Never erase the original or its receipt.
const {createHash}=require('node:crypto');
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const {cashDelta}=require('./nk12_reporting');
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
const A=['CASH','MOBILE_MONEY','BANK_TRANSFER'],MAX=1e12;
const sum=b=>A.reduce((s,k)=>s+b[k],0);
const valid=b=>b&&Object.keys(b).length===3&&A.every(k=>Number.isSafeInteger(b[k])&&b[k]>=0&&b[k]<=MAX);
module.exports=opts=>{
 const {db,nowMs=Date.now,documentId}=opts,{farm,ref,uid,fail,id,str,integer,required,timestamp}=core(opts);
 const bad=m=>fail('failed-precondition',m);
 const day=v=>{if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||!Number.isFinite(Date.parse(v))||new Date(v+'T00:00:00Z').toISOString().slice(0,10)!==v||v>new Date(nowMs()+3600000).toISOString().slice(0,10))fail('invalid-argument','Date comptable invalide.');return v;};
 async function post(d,c){
  const actor=uid(c),target=d?.target;if(!['EXPENSE','WHOLESALE'].includes(target)||d.confirmed!==true)fail('invalid-argument','Correction et confirmation explicites requises.');
  const p={target,sourceId:id(d.sourceId),expectedAmount:integer(d.expectedAmount,'Montant original',1,MAX),expectedDate:day(d.expectedDate),amount:integer(d.amount,'Montant corrigé (0 = annulation)',0,MAX),date:day(d.date),note:str(d.note,'Motif de correction',500),requestId:id(d.requestId)};
  const key=hash(['NK14G1D2',actor,p.requestId]),rr=ref('business_requests',key),fp=hash(p);
  return db.runTransaction(async tx=>{
   if(!isAdmin((await tx.get(ref('users',actor))).data(),c))fail('permission-denied','Administrateur actif requis.');
   const phase=(await tx.get(ref('commercial_cutover','current'))).data();if(phase?.phase!=='LIVE')bad('Exploitation réelle requise.');
   const old=await tx.get(rr);if(old.exists){const v=old.data();if(v.operation!=='treasury.correct' ||v.fingerprint!==fp)fail('already-exists','Référence déjà utilisée.');return v.result;}
   if(opts.sheetsEventCapture===true)bad('Synchronisation active : rapprochement spécifique requis.');
   const sr=ref('treasury_state','current'),s=required(await tx.get(sr),'Trésorerie');if(s.source!=='REAL_OPENING'||s.openingDate!==phase.openingDate||!valid(s.balances)||!valid(s.openingBalances)||sum(s.balances)!==s.total||!Number.isSafeInteger(s.revision)||s.revision<1)bad('Trésorerie incohérente.');
   const wholesale=target==='WHOLESALE',jid=wholesale?hash(['WHOLESALE_RECEIPT',p.sourceId]):p.sourceId,jr=ref('treasury_journal',jid),j=required(await tx.get(jr),'Écriture originale');
   if(j.type!==(wholesale?'WHOLESALE_RECEIPT':'EXPENSE')||j.amount!==p.expectedAmount||j.date!==p.expectedDate||!A.includes(j.account)||j.date<=s.openingDate||p.date<=s.openingDate||(!wholesale&&(j.source!=null||j.sourceId!=null)))bad('Écriture originale incompatible ou modifiée.');
   if(p.amount===0&&p.date!==j.date)bad('Annulation à la date de l’opération originale requise.');
   try{cashDelta(j);}catch(e){bad(e.message);}
   const rev=ref('treasury_reversals',jid);if((await tx.get(rev)).exists||j.correctionExcluded===true)fail('already-exists','Écriture déjà annulée ou corrigée.');
   for(const kind of ['FARM_RECEIPT','FARM_DISBURSEMENT','FINANCIAL_REVIEW'])if((await tx.get(ref('sheets_event_outbox',hash([kind,jid])))).exists)bad('Écriture liée à Sheets : rapprochement spécifique requis.');
   let pay=null,delivery=null,deliveryRef=null,paid=null,remaining=null;
   if(wholesale){
    pay=required(await tx.get(ref('wholesale_payments',p.sourceId)),'Règlement');
    if(pay.cancelled===true||j.source!=='wholesale_payments'||j.sourceId!==p.sourceId||pay.amount!==j.amount||pay.method!==j.account||pay.date!==j.date||pay.reference!==j.reference||pay.createdBy!==j.actor)bad('Règlement et journal divergents.');
    deliveryRef=ref('wholesale_deliveries',id(pay.transferId));delivery=required(await tx.get(deliveryRef),'Livraison');
    const link=required(await tx.get(ref('treasury_source_links',hash(['wholesale_payments',p.sourceId]))),'Lien financier');
    if(link.source!=='wholesale_payments'||link.sourceId!==p.sourceId||link.settled!==j.amount||delivery.depotId!==pay.depotId||!['RECEIVED','RECEIVED_WITH_DISCREPANCIES'].includes(delivery.logisticStatus)||!Number.isSafeInteger(delivery.paidAmount)||!Number.isSafeInteger(delivery.balanceDue)||!Number.isSafeInteger(delivery.invoiceAmount)||delivery.paidAmount<j.amount||delivery.balanceDue<0||delivery.paidAmount+delivery.balanceDue!==delivery.invoiceAmount||p.date<delivery.receiptDate)bad('Pièce commerciale incohérente.');
    paid=delivery.paidAmount-j.amount+p.amount;remaining=delivery.invoiceAmount-paid;if(!Number.isSafeInteger(paid)||remaining<0)bad('Montant supérieur à la créance disponible.');
   }
   const before={...s.balances},mid={...before,[j.account]:before[j.account]+(wholesale?-j.amount:j.amount)},after={...mid,[j.account]:mid[j.account]+(wholesale?p.amount:-p.amount)};
   if(!valid(mid)||!valid(after))bad('Solde disponible insuffisant pour contrepasser et remplacer.');
   // Reconcile all posted deltas against current state and check end-of-day balances
   // with the proposed accounting dates. A bounded scan fails closed.
   const docs=(await tx.get(farm.collection('treasury_journal').orderBy(documentId()).limit(1001))).docs;if(docs.length>1000)bad('Historique supérieur à 1000 écritures : rapprochement requis.');
   const byDay=new Map();const add=(date,delta)=>{if(date<=s.openingDate)bad('Journal hors période.');day(date);const b=byDay.get(date)??Object.fromEntries(A.map(k=>[k,0]));for(const k of A)b[k]+=delta[k]??0;byDay.set(date,b);};
   let openingCount=0;for(const x of docs){const v=x.data();if(v.type==='OPENING'){openingCount++;if(v.date!==s.openingDate||!valid(v.balances)||A.some(k=>v.balances[k]!==s.openingBalances[k]))bad('Journal d’ouverture incohérent.');continue;}try{cashDelta(v);}catch(e){bad(e.message);}add(v.date,Object.fromEntries(A.map(k=>[k,v.after[k]-v.before[k]])));}
   if(openingCount!==1)bad('Journal d’ouverture unique requis.');
   const reconcile={...s.openingBalances};for(const b of byDay.values())for(const k of A)reconcile[k]+=b[k];if(A.some(k=>reconcile[k]!==before[k]))bad('Journal et trésorerie divergents.');
   add(j.date,{[j.account]:wholesale?-j.amount:j.amount});if(p.amount)add(p.date,{[j.account]:wholesale?p.amount:-p.amount});
   const balance={...s.openingBalances};for(const date of [...byDay.keys()].sort()){for(const k of A)balance[k]+=byDay.get(date)[k];if(!valid(balance))bad('Solde de fin de journée insuffisant le '+date+'.');}
   if(A.some(k=>balance[k]!==after[k]))bad('Rapprochement final incohérent.');
   const rid=hash(['REVERSAL',key]),paymentId=wholesale?key.slice(0,40):null,newId=p.amount?(wholesale?hash(['WHOLESALE_RECEIPT',paymentId]):hash(['REPLACEMENT',key])):null;
   const now=timestamp(),reversal={type:wholesale?'REVERSE_WHOLESALE':'REVERSE_MANUAL',date:j.date,amount:j.amount,account:j.account,toAccount:null,reference:j.reference??'',note:p.note,source:'treasury_journal',sourceId:jid,before,after:mid,cashEffect:sum(mid)-sum(before),actor,createdAt:now,correctionExcluded:true,correctionId:key};
   const replacement=p.amount?{type:j.type,date:p.date,amount:p.amount,account:j.account,toAccount:null,reference:j.reference??'',note:j.note??'',category:j.category??null,source:wholesale?'wholesale_payments':null,sourceId:paymentId,before:mid,after,actor,createdAt:now,correctionOf:jid}:null;
   const result={correctionId:key,reversalId:rid,replacementId:newId,paymentId:p.amount?paymentId:null,total:sum(after),balances:after,revision:s.revision+(p.amount?2:1),balanceDue:remaining};
   tx.create(rev,{originalId:jid,reversalId:rid,replacementId:newId,date:j.date,actor,createdAt:now});
   tx.update(jr,{correctionExcluded:true,correctionId:key});tx.create(ref('treasury_journal',rid),reversal);if(replacement)tx.create(ref('treasury_journal',newId),replacement);
   if(wholesale){tx.update(ref('wholesale_payments',p.sourceId),{cancelled:true,correctionId:key,replacementPaymentId:p.amount?paymentId:null});tx.update(deliveryRef,{paidAmount:paid,balanceDue:remaining,financialStatus:remaining===0?'PAID':paid===0?'UNPAID':'PARTIAL',updatedAt:now});if(replacement){tx.create(ref('wholesale_payments',paymentId),{transferId:pay.transferId,depotId:pay.depotId,amount:p.amount,method:pay.method,reference:pay.reference,date:p.date,regularizationReason:p.note,createdAt:now,createdBy:actor,correctionOf:p.sourceId});tx.create(ref('treasury_source_links',hash(['wholesale_payments',paymentId])),{source:'wholesale_payments',sourceId:paymentId,settled:p.amount,updatedAt:now});}}
   tx.update(sr,{balances:after,total:result.total,revision:result.revision,updatedAt:now});
   tx.create(ref('treasury_correction_audit',key),{target,originalJournal:j,originalPayment:pay,originalDelivery:delivery,originalJournalId:jid,sourceId:p.sourceId,reason:p.note,correctedAmount:p.amount,correctedDate:p.date,result,actor,createdAt:now});
   tx.create(rr,{operation:'treasury.correct',fingerprint:fp,result,actor,createdAt:now});return result;
  });
 }
 return {post};
};
