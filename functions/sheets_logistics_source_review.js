'use strict';
// Read-only diagnostics. Never authorizes a spreadsheet write or a correction.
const {isDeepStrictEqual:eq}=require('node:util');
const {day}=require('./sheets_preview');
const G=['SMALL','MEDIUM','LARGE','XL'], A=[...G,'BROKEN'];
const validDay=v=>typeof v==='string'&&day(v)===v;
const str=v=>typeof v==='string'&&v.trim().length>0;
const id=v=>str(v)&&v.length<=128&&!v.includes('/')&&!['.','..'].includes(v);
const int=(v,max=Number.MAX_SAFE_INTEGER)=>Number.isSafeInteger(v)&&v>=0&&v<=max;
const map=(v,keys,max=100000000)=>v&&typeof v==='object'&&!Array.isArray(v)&&Object.keys(v).length===keys.length&&keys.every(g=>int(v[g],max));
const sum=xs=>xs.reduce((a,b)=>a+b,0);
const by=(keys,f)=>Object.fromEntries(keys.map(k=>[k,f(k)]));
const line=(q,p)=>Math.floor((q*p+15)/30);
const reject=reason=>({status:'NEEDS_REVIEW',reason,writeAllowed:false});
const verified=review=>({status:'SOURCE_VERIFIED_REVIEW_REQUIRED',review,writeAllowed:false});
const withoutStamp=v=>{if(!v||typeof v!=='object')return null;const {savedAt,...rest}=v;return rest;};
function validVet(v){return v&&typeof v.none==='boolean'&&typeof v.note==='string'&&Array.isArray(v.items)&&v.items.length<=50&&(!v.none||!v.items.length)&&new Set(v.items.map(x=>x?.itemId)).size===v.items.length&&v.items.every(x=>id(x?.itemId)&&int(x.qtyUsed,1e9)&&x.qtyUsed>0&&str(x.unitLabel));}
async function verifyLogisticsSource(opts,get,e,cutoff){
 if(e.kind==='VET_REVIEW'){
  const v=await get('daily_vet_versions',e.id);
  if(!v||v.source!=='REAL_OPERATION'||v.date!==e.date||!str(v.actor)||!['entry','edit'].includes(v.mode)||!id(v.buildingId)||v.reportId!==v.buildingId+'_'+e.date||!id(v.reportId)||!str(v.building)||!validVet(v.next)||(v.previous!==null&&!validVet(v.previous)))return reject('VET_VERSION_SOURCE_INVALID');
  const {buildingId,building,reportId,previous,next,metadata}=v;
  const ids=[...new Set([...(previous?.items??[]),...next.items].map(x=>x.itemId))].sort();
  if(!ids.length||!Array.isArray(metadata)||metadata.length!==ids.length||metadata.some((m,i)=>m?.itemId!==ids[i]||!str(m.name)||!str(m.unit)))return reject('VET_METADATA_INVALID');
  if(!eq(e.data,{buildingId,building,reportId,previous,next,metadata}))return reject('SOURCE_PAYLOAD_DIVERGENT');
  const report=await get('daily_entries',reportId);
  if(!report||report.source!=='daily_server'||report.buildingId!==buildingId||report.date!==e.date)return reject('VET_REPORT_SOURCE_INVALID');
  if(report.sheetsVetVersionKey!==e.id)return reject('VET_VERSION_SUPERSEDED_OR_UNPROVEN');
  if(!eq(withoutStamp(report.vet),next))return reject('VET_REPORT_DIVERGENT');
  if(v.mode==='edit'){
   const a=await get('daily_entry_adjustments',e.id);
   if(!a||a.actor!==v.actor||a.date!==e.date||a.buildingId!==buildingId||a.dailyEntryId!==reportId||!eq(a.before?.vet??null,previous)||!eq(withoutStamp(a.after?.vet),next))return reject('VET_ADJUSTMENT_DIVERGENT');
  }else if(previous!==null)return reject('VET_VERSION_SOURCE_INVALID');
  return verified(['TRAITEMENT_ET_VERSION_A_RAPPROCHER',...(previous!==null?['CORRECTION_TRAITEMENT_A_RAPPROCHER']:[])]);
 }
 const m=await get('egg_movements',e.id),d=await get('wholesale_deliveries',e.id),j=await get('central_egg_journal',e.id);
 if(!m||!d||!j||m.farmId!==opts.farmId||m.type!=='TRANSFER_FARM_TO_DEPOT'||m.stockSource!=='CENTRAL_V1'||m.wholesaleVersion!==1||m.from?.kind!=='FARM'||m.from?.id!==opts.farmId||m.to?.kind!=='DEPOT'||!id(m.to.id)||!str(m.to.name)||d.transferId!==e.id||d.depotId!==m.to.id||!validDay(m.date)||m.date<=cutoff||m.date>e.date||d.date!==m.date||!str(m.createdBy)||d.createdBy!==m.createdBy||!map(m.goodByGrade,G)||!int(m.brokenOut,1e8)||m.goodTotalEggs!==sum(G.map(g=>m.goodByGrade[g])))return reject('DISPATCH_SOURCE_INVALID');
 const q={...m.goodByGrade,BROKEN:m.brokenOut},p=d.pricePerTray;
 if(!sum(A.map(g=>q[g]))||!eq(q,d.quantities)||!map(p,A,10000000)||G.some(g=>q[g]>0&&(p[g]===0||p.BROKEN>p[g]))||!int(d.tariffRevision)||d.tariffRevision===0||d.estimatedAmount!==sum(A.map(g=>line(q[g],p[g]))))return reject('DISPATCH_QUANTITIES_OR_TARIFF_DIVERGENT');
 if(j.type!=='WHOLESALE_DISPATCH'||j.date!==m.date||j.actor!==m.createdBy||!map(j.before,A)||!map(j.after,A)||!j.delta||Object.keys(j.delta).length!==A.length||A.some(g=>j.delta[g]!==-q[g])||A.some(g=>j.before[g]-j.after[g]!==q[g]))return reject('DISPATCH_STOCK_JOURNAL_DIVERGENT');
 if(m.status==='PENDING_RECEIPT'?(m.received!==false||d.logisticStatus!=='PENDING_RECEIPT'||d.financialStatus!=='NOT_INVOICED'):m.status!=='RECEIVED'||m.received!==true||!['RECEIVED','RECEIVED_WITH_DISCREPANCIES'].includes(d.logisticStatus))return reject('DELIVERY_STATUS_DIVERGENT');
 if(e.kind==='EGG_DISPATCH'){
  if(e.date!==m.date||!eq(e.data,{quantities:q,destination:m.to.name}))return reject('SOURCE_PAYLOAD_DIVERGENT');
  return verified(['COLONNE_K_SIGNIFICATION_A_VALIDER',...A.filter(g=>q[g]%30).map(g=>'OEUFS_ISOLES_'+g)]);
 }
 if(e.kind!=='WHOLESALE_INVOICE')return reject('SOURCE_KIND_NOT_YET_CERTIFIED');
 if(m.status!=='RECEIVED'||d.receiptDate!==e.date||m.receiptDate!==e.date||!str(d.receivedBy)||!map(d.receivedByGrade,G)||!map(d.damagedByGrade,G)||!map(d.missingByGrade,G)||!int(d.receivedOriginalBroken,1e8)||!int(d.missingBroken,1e8))return reject('INVOICE_RECEIPT_INVALID');
 const r=d.receivedByGrade,b=d.damagedByGrade,missing=d.missingByGrade;
 const damaged=sum(G.map(g=>b[g])),lost=sum(G.map(g=>missing[g]))+d.missingBroken,hasGap=damaged+lost>0;
 const resp=d.responsibility;
 if(G.some(g=>r[g]+b[g]+missing[g]!==q[g])||d.receivedOriginalBroken+d.missingBroken!==q.BROKEN||d.receivedBroken!==d.receivedOriginalBroken+damaged||m.receivedBrokenTotalEggs!==d.receivedBroken||m.receivedGoodTotalEggs!==sum(G.map(g=>r[g]))||!eq(m.receivedByGrade,r)||!eq(m.damagedByGrade,b)||!eq(m.missingByGrade,missing)||!eq(m.lossesByGrade,by(G,g=>b[g]+missing[g]))||m.brokenLoss!==d.missingBroken||m.responsibility!==resp||(hasGap?(!['FARM','DEPOT','TRANSPORTER'].includes(resp)||!str(d.note)||d.logisticStatus!=='RECEIVED_WITH_DISCREPANCIES'):(resp!=='NONE'||d.logisticStatus!=='RECEIVED')))return reject('INVOICE_DISCREPANCIES_DIVERGENT');
 const total=resp==='DEPOT'?d.estimatedAmount:sum(G.map(g=>Math.floor((r[g]*p[g]+b[g]*p.BROKEN+15)/30)))+line(d.receivedOriginalBroken,p.BROKEN);
 if(!int(total)||total===0||total>d.estimatedAmount||d.invoiceAmount!==total||d.adjustmentAmount!==d.estimatedAmount-total||!int(d.paidAmount)||!int(d.balanceDue)||d.paidAmount+d.balanceDue!==total||d.financialStatus!==(d.balanceDue===0?'PAID':d.paidAmount===0?'UNPAID':'PARTIAL'))return reject('INVOICE_AMOUNT_OR_BALANCE_DIVERGENT');
 const quantities=resp==='DEPOT'?q:{...r,BROKEN:d.receivedBroken};
 if(!eq(e.data,{quantities,pricePerTray:p,amount:total,note:'Facture '+e.id}))return reject('SOURCE_PAYLOAD_DIVERGENT');
 return verified(['FORMULE_FACTURE_A_RAPPROCHER',...A.filter(g=>quantities[g]%(g==='BROKEN'?30:360)).map(g=>'CONDITIONNEMENT_NON_REPRESENTABLE_'+g),...(hasGap?['ECART_LIVRAISON_A_RAPPROCHER']:[])]);
}
module.exports={verifyLogisticsSource};
