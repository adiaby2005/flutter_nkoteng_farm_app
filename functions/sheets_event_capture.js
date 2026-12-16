'use strict';
// Internal candidate outbox. No HTTP, no callable, no scheduler. Called only by validated business transactions.
const core=require('./business_core');
const {hash}=require('./sheets_daily_projection');
const {projectEvent}=require('./sheets_event_projection');
const {day}=require('./sheets_preview');
function capture(opts,tx,phase,event,extraReview=[]){
 if(opts.sheetsEventCapture!==true)return;
 if(phase?.phase!=='LIVE'||day(phase.openingDate)!==phase.openingDate||day(event.date)!==event.date||event.date<=phase.openingDate||event.source!=='REAL_OPERATION')throw Error('Capture hors exploitation interdite.');
 const {ref,timestamp}=core(opts),key=hash([event.kind,event.id]);
 let projection=null,review=[...extraReview];
 try{projection=projectEvent(event,phase.openingDate);review.push(...projection.review);}catch{review.push('PROJECTION_NON_REPRESENTABLE');}
 review=[...new Set(review)];
 // Business receipt guarantees immutable operation identity/replay; create, not overwrite.
 tx.create(ref('sheets_event_outbox',key),{event,projection,review,status:review.length?'NEEDS_REVIEW':'PENDING_REVIEW',queuedAt:timestamp(),attempts:0,writeAllowed:false});
}
function event(kind,id,date,data){return {source:'REAL_OPERATION',kind,id,date,revision:1,data};}
function isFeedItem(item){return item.isFeed===true||[item.type,item.category,item.kind].some(x=>['FEED','ALIMENT'].includes(String(x??'').toUpperCase()));}
function normalizeFeedUnit(unit){unit=String(unit??'');return /^(sac[ s_-]*50\s*kg|sac_50_kg)$/i.test(unit.trim())?'SAC_50_KG':unit;}
function feed(opts,tx,phase,{key,date,item,quantity,totalAmount,supplier}){
 if(!isFeedItem(item))return;
 const normalized=normalizeFeedUnit(item.unitLabel??item.unit);
 capture(opts,tx,phase,event('FEED_PURCHASE',key,date,{unit:normalized,quantity,feedType:item.name??null,supplier:supplier||null,totalAmount,closingBags:null}),normalized==='SAC_50_KG'?[]:['UNITE_ALIMENT_A_CONFIRMER']);
}
function dispatch(opts,tx,phase,{key,date,quantities,destination}){capture(opts,tx,phase,event('EGG_DISPATCH',key,date,{quantities,destination}));}
function invoice(opts,tx,phase,{key,date,quantities,pricePerTray,amount,note,discrepancies}){capture(opts,tx,phase,event('WHOLESALE_INVOICE',key,date,{quantities,pricePerTray,amount,note}),discrepancies?['ECART_LIVRAISON_A_RAPPROCHER']:[]);}
function cash(opts,tx,phase,key,j){
 const note=j.note||j.type;
 if(['OTHER_RECEIPT','SUBJECT_RECEIPT','WHOLESALE_RECEIPT'].includes(j.type))return capture(opts,tx,phase,event('FARM_RECEIPT',key,j.date,{amount:j.amount,note:`${j.type} — ${note} — ${j.sourceId??key}`}),[]);
 if(['EXPENSE','PURCHASE_PAYMENT','DEBT_PAYMENT','ADVANCE_CREATE'].includes(j.type))return capture(opts,tx,phase,event('FARM_DISBURSEMENT',key,j.date,{reason:note,amount:j.amount,account:j.account,beneficiary:j.beneficiary??null,actor:j.actor}),['IDENTITE_EXECUTANT_A_RAPPROCHER']);
 if(['ADVANCE_REFUND','REVERSE_MANUAL'].includes(j.type))return capture(opts,tx,phase,event('FINANCIAL_REVIEW',key,j.date,{type:j.type,amount:j.amount,sourceId:j.sourceId??null,note}),['CONTREPASSATION_OU_REMBOURSEMENT_A_RAPPROCHER']);
 // Internal transfers and justification do not create a farm receipt or expense.
}
function vetReview(opts,tx,phase,{key,date,buildingId,building,reportId,previous,next,metadata}){
 // The original and corrected full snapshots are retained. Neither can be exported blindly.
 capture(opts,tx,phase,event('VET_REVIEW',key,date,{buildingId,building,reportId,previous,next,metadata}),['TRAITEMENT_ET_VERSION_A_RAPPROCHER']);
}
module.exports={capture,feed,dispatch,invoice,cash,vetReview,isFeedItem,normalizeFeedUnit};
