'use strict';
// Diagnostic only. A verified source is not an authorization to write a spreadsheet.
const {isDeepStrictEqual}=require('node:util');
const {hash}=require('./sheets_daily_projection');
const {day}=require('./sheets_preview');
const {normalizeFeedUnit}=require('./sheets_event_capture');
const core=require('./business_core');
const key=v=>typeof v==='string'&&/^[a-f0-9]{40,64}$/.test(v);
const positive=v=>Number.isSafeInteger(v)&&v>0;
const nonnegative=v=>Number.isSafeInteger(v)&&v>=0;
const validDate=v=>typeof v==='string'&&day(v)===v;
const review=reason=>({status:'NEEDS_REVIEW',reason,writeAllowed:false});
const verified=reviewReasons=>({status:'SOURCE_VERIFIED_REVIEW_REQUIRED',review:reviewReasons,writeAllowed:false});
function purchaseDay(p){const ms=p?.purchaseDate instanceof Date?p.purchaseDate.getTime():p?.purchaseDate?.toMillis?.();if(!Number.isSafeInteger(ms)||ms<0||ms>4102444800000)return null;return new Date(ms+3600000).toISOString().slice(0,10);}
function validPurchase(p,cutoff,maxDate){const d=purchaseDay(p);return p?.source==='REAL_OPERATION'&&validDate(d)&&d>cutoff&&d<=maxDate&&positive(p.quantity)&&typeof p.unitPrice==='number'&&Number.isFinite(p.unitPrice)&&p.unitPrice>0&&positive(p.totalAmount)&&p.quantity*p.unitPrice===p.totalAmount&&typeof p.createdBy==='string'&&p.createdBy.length>0;}
async function verifyOtherSource(opts,tx,e,cutoff){
 const {ref}=core(opts);const get=async(c,k)=>(await tx.get(ref(c,k))).data();
 if(e?.source!=='REAL_OPERATION'||e.revision!==1||!key(e.id)||!validDate(e.date)||!validDate(cutoff)||e.date<=cutoff)return review('SOURCE_ID_OR_DATE_INVALID');
 if(['EGG_DISPATCH','WHOLESALE_INVOICE','VET_REVIEW'].includes(e.kind))return require('./sheets_logistics_source_review').verifyLogisticsSource(opts,get,e,cutoff);
 if(e.kind==='FEED_PURCHASE'){
  const p=await get('purchases',e.id);
  if(!validPurchase(p,cutoff,e.date)||purchaseDay(p)!==e.date||p.sheetsFeedAtPurchase!==true)return review('FEED_PURCHASE_SOURCE_INVALID');
  const unit=normalizeFeedUnit(p.itemUnit);
  const data={unit,quantity:p.quantity,feedType:p.itemName,supplier:p.supplier||null,totalAmount:p.totalAmount,closingBags:null};
  if(!isDeepStrictEqual(e.data,data))return review('SOURCE_PAYLOAD_DIVERGENT');
  return verified(['STOCK_FINAL_A_DATE_NON_DISPONIBLE',...(unit==='SAC_50_KG'?[]:['UNITE_ALIMENT_A_CONFIRMER'])]);
 }
 if(e.kind!=='FARM_DISBURSEMENT')return review('SOURCE_KIND_NOT_YET_CERTIFIED');
 const j=await get('treasury_journal',e.id);
 if(await get('treasury_reversals',e.id))return review('SOURCE_REVERSED');
 if(!j||!['EXPENSE','PURCHASE_PAYMENT','DEBT_PAYMENT','ADVANCE_CREATE'].includes(j.type)||j.date!==e.date||!positive(j.amount)||typeof j.actor!=='string'||!j.actor||!['CASH','MOBILE_MONEY','BANK_TRANSFER'].includes(j.account))return review('SOURCE_JOURNAL_INVALID');
 const a=j.account;
 if(!nonnegative(j.before?.[a])||!nonnegative(j.after?.[a])||j.before[a]-j.after[a]!==j.amount)return review('SOURCE_CASH_DELTA_INVALID');
 // Exclude transfers disguised as outgoing operations, including other-account changes.
 for(const k of ['CASH','MOBILE_MONEY','BANK_TRANSFER'])if(k!==a&&(!nonnegative(j.before?.[k])||!nonnegative(j.after?.[k])||j.before[k]!==j.after[k]))return review('SOURCE_CASH_DELTA_INVALID');
 let beneficiary=null;
 if(j.type==='EXPENSE'){
  if(j.source!=null||j.sourceId!=null||j.toAccount!=null)return review('SOURCE_LINK_INVALID');
 }else{
  const collection={PURCHASE_PAYMENT:'purchases',DEBT_PAYMENT:'treasury_supplier_debts',ADVANCE_CREATE:'treasury_work_advances'}[j.type];
  if(j.source!==collection||typeof j.sourceId!=='string'||!j.sourceId||j.sourceId.length>128||/[\/]/.test(j.sourceId)||['.','..'].includes(j.sourceId))return review('SOURCE_LINK_INVALID');
  const p=await get(collection,j.sourceId);
  if(j.type==='PURCHASE_PAYMENT'){
   if(!key(j.sourceId)||!validPurchase(p,cutoff,e.date))return review('PURCHASE_PAYMENT_SOURCE_INVALID');
   const link=await get('treasury_source_links',hash([collection,j.sourceId]));
   if(!link||link.source!==collection||link.sourceId!==j.sourceId||!positive(link.settled)||link.settled<j.amount||link.settled>p.totalAmount)return review('SOURCE_LINK_DIVERGENT');
  }else{
   if(!p||p.id!==j.sourceId||!validDate(p.date)||p.date<cutoff||p.date>e.date||!positive(p.amount)||!nonnegative(p.remaining)||p.remaining>p.amount||!positive(p.revision))return review('OBLIGATION_SOURCE_INVALID');
   if(j.cashEffect!==-j.amount||j.toAccount!=null)return review('SOURCE_CASH_DELTA_INVALID');
   if(j.type==='DEBT_PAYMENT'){
    if(!['REAL_OPENING','REAL_OPERATION'].includes(p.source)||p.amount-p.remaining<j.amount)return review('OBLIGATION_SOURCE_INVALID');
   }else{
    if(j.sourceId!==e.id||p.source!=='REAL_OPERATION'||p.date!==e.date||p.amount!==j.amount||p.actor!==j.actor||typeof p.party!=='string'||!p.party.trim())return review('OBLIGATION_SOURCE_INVALID');
    beneficiary=p.party;
   }
  }
 }
 const data={reason:j.note||j.type,amount:j.amount,account:a,beneficiary,actor:j.actor};
 if(!isDeepStrictEqual(e.data,data))return review('SOURCE_PAYLOAD_DIVERGENT');
 return verified(['IDENTITE_EXECUTANT_A_RAPPROCHER',...(beneficiary===null?['BENEFICIAIRE_NON_RENSEIGNE']:[])]);
}
module.exports={verifyOtherSource};
