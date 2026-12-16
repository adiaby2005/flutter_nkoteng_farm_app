'use strict';
// NK11A candidate. Not exported: integrate cash journal with business routes
// and opening checks before deployment. All amounts are integer XAF.
const {createHash}=require('node:crypto');
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const ACCOUNTS=['CASH','MOBILE_MONEY','BANK_TRANSFER'];
const EXPENSES=['ELECTRICITE','EAU','GAZ','CARBURANT','TRANSPORT','MAINTENANCE','EQUIPEMENT','SALAIRE','FORMATION','FRAIS_ADMINISTRATIFS','LOYER','ASSURANCE','TELEPHONE_INTERNET','PUBLICITE','TRAVAUX'];
const REVENUES=['FIENTE','AUTRE_HORS_VENTES_GEREES'];
const MAX=1000000000000;
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
module.exports=opts=>{
 const {db,nowMs=Date.now}=opts,{ref,uid,fail,id,str,integer,required,timestamp}=core(opts);
 const today=()=>new Date(nowMs()+3600000).toISOString().slice(0,10);
 const amount=(n,l,min=0)=>integer(n,l,min,MAX);
 function date(v){if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<'2000-01-01'||v>today()||!Number.isFinite(Date.parse(v))||new Date(v+'T00:00:00Z').toISOString().slice(0,10)!==v)fail('invalid-argument','Date invalide.');return v;}
 function account(v){if(!ACCOUNTS.includes(v))fail('invalid-argument','Moyen de paiement invalide.');return v;}
 function balances(v){if(!v||Object.keys(v).length!==3||ACCOUNTS.some(k=>!Object.hasOwn(v,k)))fail('invalid-argument','Les trois soldes sont obligatoires, même à zéro.');return Object.fromEntries(ACCOUNTS.map(k=>[k,amount(v[k],k)]));}
 const total=v=>Object.values(v).reduce((a,b)=>a+b,0);
 async function guard(tx,c){const actor=uid(c);if(!isAdmin((await tx.get(ref('users',actor))).data(),c))fail('permission-denied','Administrateur actif requis.');return {actor,phase:(await tx.get(ref('commercial_cutover','current'))).data()};}
 const sr=ref('treasury_state','current');
 async function run(op,p,c,phaseName,work){const actor=uid(c),request=id(p.requestId,'Référence de requête'),r=ref('business_requests',hash([actor,request,'NK11A'])),fp=hash(p);return db.runTransaction(async tx=>{const g=await guard(tx,c);if(g.phase?.phase!==phaseName)fail('failed-precondition','Phase non autorisée.');const old=await tx.get(r);if(old.exists){const v=old.data();if(v.operation!==op||v.fingerprint!==fp)fail('already-exists','Référence déjà utilisée.');return v.result;}const result=await work(tx,g,r.id);tx.create(r,{operation:op,fingerprint:fp,result,actor,createdAt:timestamp()});return result;});}
 async function state(_d,c){return db.runTransaction(async tx=>{const {phase}=await guard(tx,c),s=await tx.get(sr);return {phase:phase?.phase??'TRAINING',openingDate:phase?.openingDate??null,initialized:s.exists,ledger:s.exists?s.data():null,coverageComplete:false};});}
 async function open(d,c){const p={date:date(d?.date),balances:balances(d?.balances),note:str(d?.note,'Motif',500),confirmed:d?.confirmed,requestId:d?.requestId};if(p.confirmed!==true)fail('invalid-argument','Confirmation des soldes physiques obligatoire.');return run('treasury.open',p,c,'FROZEN',async(tx,g,key)=>{if(p.date!==g.phase.openingDate)fail('failed-precondition','Date commune d’ouverture obligatoire.');if((await tx.get(sr)).exists)fail('already-exists','Trésorerie déjà initialisée.');const result={openingDate:p.date,balances:p.balances,total:total(p.balances),revision:1};tx.create(sr,{...result,openingBalances:p.balances,source:'REAL_OPENING',coverageComplete:false,updatedAt:timestamp()});tx.create(ref('treasury_journal',key),{type:'OPENING',date:p.date,balances:p.balances,note:p.note,actor:g.actor,createdAt:timestamp()});return result;});}
 async function post(d,c){const kind=d?.kind;if(!['EXPENSE','OTHER_RECEIPT','PURCHASE_PAYMENT','SUBJECT_RECEIPT','WHOLESALE_RECEIPT','TRANSFER'].includes(kind))fail('invalid-argument','Opération inconnue.');
 const p={kind,requestId:d?.requestId,confirmed:d?.confirmed,note:str(d?.note,'Libellé ou motif',500)};if(p.confirmed!==true)fail('invalid-argument','Confirmez le flux réellement effectué.');
 if(kind==='WHOLESALE_RECEIPT'){p.sourceId=id(d?.sourceId,'Paiement gros');}
 else {p.date=date(d?.date);p.amount=amount(d?.amount,'Montant',1);p.account=account(d?.account);p.reference=str(d?.reference??'','Référence paiement',120,p.account==='CASH');if(kind==='TRANSFER'){p.toAccount=account(d?.toAccount);if(p.account===p.toAccount)fail('invalid-argument','Comptes identiques.');}if(kind==='EXPENSE'||kind==='OTHER_RECEIPT'){const cats=kind==='EXPENSE'?EXPENSES:REVENUES;if(!cats.includes(d?.category))fail('invalid-argument','Catégorie inconnue ou flux géré par un autre module.');p.category=d.category;}if(['PURCHASE_PAYMENT','SUBJECT_RECEIPT'].includes(kind))p.sourceId=id(d?.sourceId,'Pièce métier');}
 return run('treasury.post',p,c,'LIVE',async(tx,g,key)=>{const s=required(await tx.get(sr),'Ouverture trésorerie');if(s.openingDate!==g.phase.openingDate||s.source!=='REAL_OPENING')fail('failed-precondition','Ouverture trésorerie incohérente.');const before=balances(s.balances);if(total(before)!==s.total||!Number.isSafeInteger(s.revision)||s.revision<1)fail('failed-precondition','Soldes incohérents.');
 let day=p.date,n=p.amount,a=p.account,reference=p.reference,source=null,link=null,settled=null;
 if(kind==='WHOLESALE_RECEIPT'){source='wholesale_payments';const v=required(await tx.get(ref(source,p.sourceId)),'Règlement gros');day=date(v.date);n=amount(v.amount,'Montant règlement',1);a=account(v.method);reference=str(v.reference??'','Référence paiement',120,a==='CASH');const delivery=required(await tx.get(ref('wholesale_deliveries',id(v.transferId))),'Livraison');if(delivery.depotId!==v.depotId||!['RECEIVED','RECEIVED_WITH_DISCREPANCIES'].includes(delivery.logisticStatus)||!Number.isSafeInteger(delivery.paidAmount)||delivery.paidAmount<n)fail('failed-precondition','Règlement et livraison incohérents.');link=ref('treasury_source_links',hash([source,p.sourceId]));if((await tx.get(link)).exists)fail('already-exists','Règlement déjà comptabilisé.');settled=n;}
 if(kind==='PURCHASE_PAYMENT'||kind==='SUBJECT_RECEIPT'){source=kind==='PURCHASE_PAYMENT'?'purchases':'subjects_movements';const v=required(await tx.get(ref(source,p.sourceId)),'Pièce métier');if(v.source!=='REAL_OPERATION')fail('failed-precondition','Pièce de formation interdite.');let sourceDate,ceiling;if(kind==='PURCHASE_PAYMENT'){const ms=v.purchaseDate instanceof Date?v.purchaseDate.getTime():v.purchaseDate?.toMillis?.();if(!Number.isSafeInteger(ms))fail('failed-precondition','Date d’achat incohérente.');sourceDate=date(new Date(ms+3600000).toISOString().slice(0,10));ceiling=amount(v.totalAmount,'Montant achat',1);}else{if(v.type!=='OUT_SALE')fail('failed-precondition','Vente de volailles requise.');sourceDate=date(v.date);ceiling=amount(v.saleInfo?.totalAmount,'Montant vente',1);}if(sourceDate<=s.openingDate||day<sourceDate)fail('failed-precondition','Pièce hors période réelle.');link=ref('treasury_source_links',hash([source,p.sourceId]));const old=await tx.get(link);const previous=old.exists?amount(old.data().settled,'Montant déjà réglé'):0;settled=previous+n;if(settled>ceiling)fail('failed-precondition','Montant supérieur au reste à régler.');}
 if(day<=s.openingDate)fail('failed-precondition','Date comprise dans l’ouverture.');const after={...before};const outgoing=['EXPENSE','PURCHASE_PAYMENT','TRANSFER'].includes(kind);after[a]+=outgoing?-n:n;if(kind==='TRANSFER')after[p.toAccount]+=n;if(after[a]<0)fail('failed-precondition','Solde disponible insuffisant.');balances(after);const result={entryId:key,date:day,balances:after,total:total(after),revision:s.revision+1};
 tx.update(sr,{balances:after,total:result.total,revision:result.revision,updatedAt:timestamp()});if(link)tx.set(link,{source,sourceId:p.sourceId,settled,updatedAt:timestamp()});const journalData={type:kind,date:day,amount:n,account:a,reference,note:p.note,category:p.category??null,toAccount:p.toAccount??null,source,sourceId:p.sourceId??null,before,after,actor:g.actor,createdAt:timestamp()};tx.create(ref('treasury_journal',key),journalData);require('./sheets_event_capture').cash(opts,tx,g.phase,key,journalData);return result;
 });}
 // NK11B: called only by the validated wholesale payment transaction, never by a client.
 async function prepareWholesale(tx,{actor,key,p}){
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();
  if(phase?.phase!=='LIVE')fail('failed-precondition','Exploitation réelle non activée.');
  const s=required(await tx.get(sr),'Ouverture trésorerie');
  const day=date(p.date),n=amount(p.amount,'Montant règlement',1),a=account(p.method);
  if(s.source!=='REAL_OPENING'||s.openingDate!==phase.openingDate||day<=s.openingDate)fail('failed-precondition','Ouverture trésorerie incohérente.');
  const before=balances(s.balances);
  if(total(before)!==s.total||!Number.isSafeInteger(s.revision)||s.revision<1)fail('failed-precondition','Soldes incohérents.');
  const link=ref('treasury_source_links',hash(['wholesale_payments',key]));
  const journal=ref('treasury_journal',hash(['WHOLESALE_RECEIPT',key]));
  if((await tx.get(link)).exists||(await tx.get(journal)).exists)fail('already-exists','Règlement déjà comptabilisé.');
  const after={...before,[a]:before[a]+n};balances(after);
  return ()=>{tx.update(sr,{balances:after,total:total(after),revision:s.revision+1,updatedAt:timestamp()});
   tx.create(link,{source:'wholesale_payments',sourceId:key,settled:n,updatedAt:timestamp()});
   const journalData={type:'WHOLESALE_RECEIPT',date:day,amount:n,account:a,reference:p.reference,note:'Règlement distributeur',category:null,toAccount:null,source:'wholesale_payments',sourceId:key,before,after,actor,createdAt:timestamp()};tx.create(journal,journalData);require('./sheets_event_capture').cash(opts,tx,phase,journal.id,journalData);};
 }
 return {state,open,post,prepareWholesale};
};
