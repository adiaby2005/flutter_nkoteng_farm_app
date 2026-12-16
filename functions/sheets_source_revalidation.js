'use strict';
// Internal read-only validation of immutable business sources. Never trust an outbox alone.
const {isDeepStrictEqual}=require('node:util');
const {hash}=require('./sheets_daily_projection');
const {projectEvent}=require('./sheets_event_projection');
const {day}=require('./sheets_preview');
const core=require('./business_core');
const {COPY}=require('./sheets_technical_probe');
const receiptTypes=new Set(['OTHER_RECEIPT','SUBJECT_RECEIPT','WHOLESALE_RECEIPT']);
const ok={status:'SOURCE_VERIFIED'};
const review=reason=>({status:'NEEDS_REVIEW',reason});
async function verifyEventSource(opts,tx,event,cutoff){
 const {ref}=core(opts);
 if(!event||event.source!=='REAL_OPERATION'||event.revision!==1||typeof event.id!=='string'||! /^[a-f0-9]{40,64}$/.test(event.id)||day(event.date)!==event.date||day(cutoff)!==cutoff||event.date<=cutoff)return review('SOURCE_ID_OR_DATE_INVALID');
 if(event.kind!=='FARM_RECEIPT')return review('SOURCE_KIND_NOT_YET_CERTIFIED');
 const j=(await tx.get(ref('treasury_journal',event.id))).data();
 const reversal=(await tx.get(ref('treasury_reversals',event.id))).data();
 if(reversal)return review('SOURCE_REVERSED');
 if(!j||!receiptTypes.has(j.type)||j.date!==event.date||!Number.isSafeInteger(j.amount)||j.amount<=0||typeof j.actor!=='string'||!j.actor||!['CASH','MOBILE_MONEY','BANK_TRANSFER'].includes(j.account))return review('SOURCE_JOURNAL_INVALID');
 // For linked receipts, verify the source document as well. No arbitrary collection names.
 if(j.type==='WHOLESALE_RECEIPT'){
  if(j.source!=='wholesale_payments'||typeof j.sourceId!=='string'||! /^[a-f0-9]{40,64}$/.test(j.sourceId))return review('SOURCE_LINK_INVALID');
  const pay=(await tx.get(ref('wholesale_payments',j.sourceId))).data();
  if(!pay||pay.amount!==j.amount||pay.date!==j.date||pay.method!==j.account||pay.createdBy!==j.actor)return review('SOURCE_LINK_DIVERGENT');
  const link=(await tx.get(ref('treasury_source_links',hash(['wholesale_payments',j.sourceId])))).data();
  if(!link||link.source!=='wholesale_payments'||link.sourceId!==j.sourceId||link.settled!==j.amount)return review('SOURCE_LINK_DIVERGENT');
 }else if(j.type==='SUBJECT_RECEIPT'){
  if(j.source!=='subjects_movements'||typeof j.sourceId!=='string'||! /^[a-f0-9]{40,64}$/.test(j.sourceId))return review('SOURCE_LINK_INVALID');
  const sale=(await tx.get(ref('subjects_movements',j.sourceId))).data();
  const link=(await tx.get(ref('treasury_source_links',hash(['subjects_movements',j.sourceId])))).data();
  const n=sale?.saleInfo?.totalAmount,price=sale?.saleInfo?.unitPrice;
  if(!sale||sale.source!=='REAL_OPERATION'||sale.type!=='OUT_SALE'||day(sale.date)!==sale.date||sale.date<=cutoff||sale.date>j.date||!Number.isSafeInteger(sale.qty)||sale.qty<=0||!Number.isSafeInteger(price)||price<=0||!Number.isSafeInteger(n)||n!==price*sale.qty||!Number.isSafeInteger(sale.beforeCount)||!Number.isSafeInteger(sale.afterCount)||sale.beforeCount-sale.afterCount!==sale.qty||sale.afterCount<0)return review('SUBJECT_SALE_INVALID');
  if(!link||link.source!=='subjects_movements'||link.sourceId!==j.sourceId||!Number.isSafeInteger(link.settled)||link.settled<j.amount||link.settled>n)return review('SOURCE_LINK_DIVERGENT');
 }
 else if(j.source!=null)return review('SOURCE_LINK_INVALID');
 const a=j.account;if(!Number.isSafeInteger(j.before?.[a])||!Number.isSafeInteger(j.after?.[a])||j.after[a]-j.before[a]!==j.amount)return review('SOURCE_CASH_DELTA_INVALID');
 const data={amount:j.amount,note:`${j.type} — ${j.note||j.type} — ${j.sourceId??event.id}`};
 const reconstructed={source:'REAL_OPERATION',kind:'FARM_RECEIPT',id:event.id,date:j.date,revision:1,data};
 try{if(!isDeepStrictEqual(reconstructed,event)||projectEvent(reconstructed,cutoff).review.length)return review('SOURCE_PAYLOAD_DIVERGENT');}catch{return review('SOURCE_PAYLOAD_INVALID');}
 return ok;
}
// This capability is created in server code only. It is not an Auth claim or a JSON token.
// A caller cannot reproduce its object identity. No callable or scheduler is exported here.
function createTechnicalReceiptRunner(opts,adapter){
 if(opts.sheetsTechnicalReceiptTestEnabled!==true||opts.sheetsWorkerTestEnabled!==true||opts.sheetsTestCopyId!==COPY||adapter.id!==COPY)throw Error('Recette technique non autorisée.');
 const capability=Object.freeze({});
 const worker=require('./sheets_event_worker').createEventWorker({...opts,sheetsTechnicalCapability:capability,sheetsStrictSourceCheck:true},adapter);
 return {run:key=>worker.run(key,capability)};
}
module.exports={verifyEventSource,createTechnicalReceiptRunner};
