'use strict';
// Candidate normalized server event -> legacy workbook row. No I/O, no source reads.
// Other five sheets allow multiple transactions on a date: row key, not date, is mandatory.
const {day}=require('./sheets_preview');
const {hash}=require('./sheets_daily_projection');
const grades=['SMALL','MEDIUM','LARGE','XL','BROKEN'];
function num(n,label,{positive=false,integer=true}={}){if(typeof n!=='number'||!Number.isFinite(n)||n>1e12||n<0||(positive&&n===0)||(integer&&!Number.isSafeInteger(n))||(!integer&&Math.abs(n*1000-Math.round(n*1000))>1e-5))throw Error(label+' invalide.');return n;}
function text(s,label,optional=false){if(optional&&s==null)return null;if(typeof s!=='string'||!s.trim()||s.length>500||/^\s*=/.test(s))throw Error(label+' invalide.');return s.trim();}
function projectEvent(event,cutoff){
 if(!event||event.source!=='REAL_OPERATION'||typeof cutoff!=='string'||day(cutoff)!==cutoff||typeof event.date!=='string'||day(event.date)!==event.date||event.date<=cutoff||typeof event.id!=='string'||!/^[A-Za-z0-9_-]{1,128}$/.test(event.id)||!Number.isSafeInteger(event.revision)||event.revision<1)throw Error('Source, date ou version non admissible.');
 const {kind,date,id,revision,data:d}=event;if(!d||typeof d!=='object')throw Error('Données requises.');
 let sheet;const fields=[],review=[];const put=(column,value)=>{if(value!==null)fields.push({column,value});};
 // Date is not a unique key for these event sheets. No automatic row selection here.
 const q=()=>grades.map(g=>num(d.quantities?.[g],g));
 switch(kind){
 case 'FEED_PURCHASE':
  sheet='Suivi des Stocks Aliments';if(d.unit!=='SAC_50_KG')throw Error('Unité aliment non représentable.');
  put('B',num(d.quantity,'Quantité',{positive:true,integer:false}));put('D',text(d.feedType,'Type aliment'));put('E',text(d.supplier,'Fournisseur',true));put('F',num(d.totalAmount,'Prix total',{positive:true}));
  if(d.closingBags==null)review.push('STOCK_FINAL_A_DATE_NON_DISPONIBLE');else put('C',num(d.closingBags,'Stock final',{integer:false}));break;
 case 'EGG_DISPATCH': {
  sheet='Suivi des Stocks Oeufs';const qty=q();const cols=[['B','C'],['D','E'],['F','G'],['H','I']];
  qty.slice(0,4).forEach((n,i)=>{put(cols[i][0],Math.floor(n/360));put(cols[i][1],Math.floor(n%360/30));if(n%30)review.push('OEUFS_ISOLES_'+grades[i]);});
  put('J',Math.floor(qty[4]/30));if(qty[4]%30)review.push('OEUFS_ISOLES_BROKEN');
  // K is labelled stock final but historical formulas calculate cartons shipped, not closing stock.
  review.push('COLONNE_K_SIGNIFICATION_A_VALIDER');put('L',!qty.some(n=>n%30)?qty.reduce((a,b)=>a+b,0)/30:null);put('M',text(d.destination,'Destination'));break;}
 case 'VET_TREATMENT':
  sheet='Vaccins & Traitements';put('B',text(d.product,'Produit'));put('C',num(d.quantity,'Quantité',{positive:true,integer:false}));put('D',`${text(d.building,'Bâtiment')} — ${text(d.unit,'Unité')}${d.note?' — '+text(d.note,'Observation'):''}`);break;
 case 'WHOLESALE_INVOICE': {
  sheet='Ventes & Recettes';const qty=q();const prices=grades.map(g=>num(d.pricePerTray?.[g],'Tarif '+g));
  const cols=[['B','C'],['D','E'],['F','G'],['H','I'],['J','K']];
  qty.forEach((n,i)=>{const unit=i===4?30:360;if(n%unit){review.push('CONDITIONNEMENT_NON_REPRESENTABLE_'+grades[i]);return;}put(cols[i][0],n/unit);put(cols[i][1],prices[i]*(i===4?1:12));});
  // Use actual invoice amount; do not infer receivable from dispatch or recompute rounded tariff.
  put('L',num(d.amount,'Facture',{positive:true}));put('N',text(d.note,'Référence facture'));review.push('FORMULE_FACTURE_A_RAPPROCHER');break;}
 case 'FARM_RECEIPT':
  sheet='Ventes & Recettes';put('M',num(d.amount,'Encaissement',{positive:true}));put('N',text(d.note,'Référence encaissement'));break;
 case 'FARM_DISBURSEMENT':
  sheet='Dépenses';put('B',text(d.reason,'Motif'));put('C',num(d.amount,'Décaissement',{positive:true}));if(!['CASH','MOBILE_MONEY','BANK_TRANSFER'].includes(d.account))throw Error('Compte invalide.');put('D',{CASH:'Espèces',MOBILE_MONEY:'Mobile Money',BANK_TRANSFER:'Virement bancaire'}[d.account]);put('E',text(d.beneficiary,'Bénéficiaire',true));put('F',text(d.actor,'Effectué par'));if(d.beneficiary==null)review.push('BENEFICIAIRE_NON_RENSEIGNE');break;
 default:throw Error('Type de mouvement non synchronisable.');
 }
 const rowKey=hash([kind,id]);const result={sheet,kind,date,rowKey,revision,fields,review};return {...result,projectionHash:hash(result),writeAllowed:false};
}
module.exports={projectEvent};
