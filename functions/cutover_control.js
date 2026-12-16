'use strict';
const {createHash}=require('node:crypto');
const {isAdmin}=require('./access_guard');
const core=require('./business_core');
// Gate INSIDE every legacy transaction, including Firestore retries.
function guardedDb(opts,check){
 const {db,farmId,HttpsError}=opts;
 const phase=db.collection('farms').doc(farmId).collection('commercial_cutover').doc('current');
 return {collection:(...a)=>db.collection(...a),runTransaction:(work,...a)=>db.runTransaction(async tx=>{
  const s=await tx.get(phase);await check(s.exists?s.data():null,HttpsError,tx);return work(tx);
 },...a)};
}
const trainingDb=opts=>guardedDb(opts,(p,E)=>{if(p!==null)throw new E('failed-precondition','Ancien circuit verrouillé. Utilisez la mise en service.');});
const openingDb=(opts,day)=>guardedDb(opts,(p,E)=>{if(p?.phase!=='FROZEN'||p.openingDate!==day)throw new E('failed-precondition','Gel et date commune d’ouverture requis.');});
function create(opts){
 const {db,documentId,nowMs=Date.now}=opts;
 const {farm,ref,users,uid,fail,id,str,timestamp}=core(opts),marker=ref('commercial_cutover','current');
 const today=()=>new Date(nowMs()+3600000).toISOString().slice(0,10);
 async function guard(tx,c){const a=uid(c),s=await tx.get(users.doc(a));if(!s.exists||!isAdmin(s.data(),c))fail('permission-denied','Administrateur actif requis.');return a;}
 async function read(tx){
  const p=await tx.get(marker),l=await tx.get(ref('farm_layout','current')),s=await tx.get(ref('central_egg_stock','current')),f=await tx.get(ref('farm_real_opening','current'));
  const list=await tx.get(farm.collection('depots').orderBy(documentId()).limit(101));if(list.docs.length>100)fail('failed-precondition','Trop de dépôts pour cette reprise.');
  const depots=[];for(const d of list.docs){if(d.data().active===false||d.data().deletedAt!=null)continue;const v=await tx.get(ref('depot_inventory_values',d.id)),b=await tx.get(ref('wholesale_opening_balances',d.id));depots.push({id:d.id,name:String(d.data().name??d.id),opened:v.exists&&b.exists,partial:v.exists!==b.exists,openingDate:v.data()?.openingDate??null,balanceDate:b.data()?.date??null});}
  const a=l.data()?.assignments,layoutReady=Array.isArray(a)&&a.length===3&&new Set(a.map(x=>x.buildingId)).size===3&&['P1','P2','PT'].every(k=>a.some(x=>x.code===k))&&Number.isSafeInteger(l.data()?.revision)&&l.data().revision>0;
  let valid=layoutReady;if(valid)for(const x of a){const b=await tx.get(ref('buildings',id(x.buildingId)));if(!b.exists||b.data().active===false||b.data().deletedAt!=null)valid=false;}
  return {p,l,s,f,depots,layoutReady:valid};
 }
 async function preFreeze(tx,r,day){
  const blockers=[];if(!r.layoutReady)return ['Référentiel réel incomplet.'];
  for(const a of r.l.data().assignments){const b=(await tx.get(ref('buildings',a.buildingId))).data();if(!Number.isSafeInteger(b?.capacity)||b.capacity<1)blockers.push('Capacité invalide : '+a.code);}
  const movements=(await tx.get(farm.collection('egg_movements').orderBy(documentId()).limit(1001))).docs;
  if(movements.length>1000)blockers.push('Plus de 1000 anciens mouvements : rapprochement paginé requis.');
  else for(const s of movements){const d=s.data();if(!['TRANSFER_FARM_TO_DEPOT','TRANSFER_TO_DEPOT','FARM_TO_DEPOT','TRANSFER'].includes(d.type))continue;const received=d.received===true||d.status==='RECEIVED',unresolved=d.status==='PENDING_RECEIPT'||d.received===false||(['TRANSFER_FARM_TO_DEPOT','TRANSFER_TO_DEPOT'].includes(d.type)&&!received);if(!unresolved)continue;const dest=d.to?.id??d.to?.depotId??d.depotId??null;if(!r.depots.some(x=>x.id===dest))blockers.push('Transit sans distributeur actif : '+s.id);}
  const reports=(await tx.get(farm.collection('daily_entries').orderBy(documentId()).limit(2001))).docs;
  if(reports.length>2000)blockers.push('Plus de 2000 anciens rapports : contrôle paginé requis.');
  else for(const s of reports){const d=s.data();if(r.l.data().assignments.some(a=>a.buildingId===d.buildingId)&&typeof d.date==='string'&&d.date>day)blockers.push('Rapport postérieur à la clôture : '+s.id);}
  return blockers;
 }
 function openingsRecorded(r){const day=r.p.data()?.openingDate;return r.p.data()?.phase==='FROZEN'&&r.layoutReady&&r.s.data()?.openingDate===day&&r.f.data()?.openingDate===day&&r.depots.every(d=>d.opened&&d.openingDate===day&&d.balanceDate===day);}
 async function readyForLive(tx,r){
  if(!openingsRecorded(r))return false;
  if(opts.requireTreasuryOpening===true){
   const cash=(await tx.get(ref('treasury_state','current'))).data();
   const keys=['CASH','MOBILE_MONEY','BANK_TRANSFER'];
   if(cash?.source!=='REAL_OPENING'||cash.openingDate!==r.p.data().openingDate||cash.revision!==1||!keys.every(k=>Number.isSafeInteger(cash.balances?.[k])&&cash.balances[k]>=0&&cash.balances[k]===cash.openingBalances?.[k])||cash.total!==keys.reduce((n,k)=>n+cash.balances[k],0))return false;
  }
  if(opts.requireTreasuryObligations===true){
   const o=(await tx.get(ref('treasury_obligations','opening'))).data();
   if(o?.confirmed!==true||o.date!==r.p.data().openingDate)return false;
   for(const [col,count,total] of [['treasury_supplier_debts',o.debtCount,o.debtTotal],['treasury_work_advances',o.advanceCount,o.advanceTotal]]){
    const docs=(await tx.get(farm.collection(col).orderBy(documentId()).limit(101))).docs;
    if(!Number.isSafeInteger(count)||count<0||count>100||docs.length!==count||!Number.isSafeInteger(total)||total<0)return false;
    if(docs.some(x=>{const v=x.data();return v.source!=='REAL_OPENING'||v.date!==o.date||v.revision!==1||!Number.isSafeInteger(v.amount)||v.amount<=0||v.remaining!==v.amount;})||docs.reduce((n,x)=>n+x.data().amount,0)!==total)return false;
   }
  }
  if(opts.requireFinalChecks===true){const a=await require('./training_building_archive')(opts).inspect(tx);if(a.rows.some(x=>!x.archived||x.realSource))return false;}

  const day=r.p.data().openingDate,l=r.l.data(),s=r.s.data(),f=r.f.data();
  if(l.locked!==true||s.schemaVersion!==1||s.layoutRevision!==l.revision||f.layoutRevision!==l.revision||s.lastInventoryDate!==day||s.lastMovementDate!==day||!Number.isSafeInteger(s.revision)||s.revision<1||!['SMALL','MEDIUM','LARGE','XL','BROKEN'].every(g=>Number.isSafeInteger(s.quantities?.[g])&&s.quantities[g]>=0))return false;
  if(!Array.isArray(f.groups)||f.groups.length!==3)return false;
  for(const a of l.assignments){const g=f.groups.find(x=>x.code===a.code&&x.buildingId===a.buildingId);if(!g||typeof g.lotId!=='string'||!Number.isSafeInteger(g.count)||g.count<1)return false;const p=await tx.get(ref('building_active_lots',a.buildingId)),q=await tx.get(ref('stocks_subjects','BUILDING_'+a.buildingId)),lot=await tx.get(ref('subjects_lots',id(g.lotId)));if(p.data()?.lotId!==g.lotId||p.data()?.active!==true||p.data()?.source!=='REAL_OPENING'||q.data()?.totalOnHand!==g.count||lot.data()?.totalOnHand!==g.count||lot.data()?.buildingId!==a.buildingId||lot.data()?.active!==true)return false;}
  const inv=require('./egg_inventory_value')(core(opts));for(const d of r.depots){try{const v=await inv.load(tx,d.id);if(!v.ss.exists||v.value.openingDate!==day)return false;}catch(e){if(e instanceof opts.HttpsError)return false;throw e;}}
  if(opts.requireFinalChecks===true){
   const scan=async(name,max)=>{const docs=(await tx.get(farm.collection(name).orderBy(documentId()).limit(max+1))).docs;return docs.length>max?null:docs;};
   const items=await scan('items',100),audit=await scan('farm_opening_audit',250);
   if(!items||!audit)return false;
   const active=items.filter(i=>i.data().active!==false&&i.data().deletedAt==null);
   if(f.itemCount!==active.length)return false;
   for(const i of active){const q=(await tx.get(ref('stocks_items',i.id))).data(),records=audit.filter(x=>x.data().type==='INPUT_OPENING'&&x.data().date===day&&x.data().itemId===i.id);if(records.length!==1||q?.source!=='REAL_OPENING'||q.openingDate!==day||!Number.isFinite(q.qtyOnHand)||q.qtyOnHand<0||q.qtyOnHand!==records[0].data().afterQuantity)return false;}
   for(const g of f.groups){const q=(await tx.get(ref('stocks_subjects','BUILDING_'+g.buildingId))).data(),lot=(await tx.get(ref('subjects_lots',g.lotId))).data();if(q?.source!=='REAL_OPENING'||q.openingDate!==day||lot?.source!=='REAL_OPENING'||lot.openingDate!==day)return false;}
   for(const d of r.depots){const b=(await tx.get(ref('wholesale_opening_balances',d.id))).data();if(!Number.isSafeInteger(b?.balance)||b.balance<0||b.depotId!==d.id)return false;if(b.balance===0){if(b.deliveryId!==null)return false;}else {if(typeof b.deliveryId!=='string')return false;const v=(await tx.get(ref('wholesale_deliveries',id(b.deliveryId)))).data();if(v?.type!=='OPENING_BALANCE'||v.depotId!==d.id||v.date!==day||v.invoiceAmount!==b.balance||v.balanceDue!==b.balance||v.paidAmount!==0)return false;}}
  }
  return true;
 }
 async function state(_d,c){return db.runTransaction(async tx=>{await guard(tx,c);const r=await read(tx),p=r.p.data(),day=p?.openingDate??null,freezeBlockers=opts.requireFinalChecks===true&&!r.p.exists?await preFreeze(tx,r,today()):[];return {phase:r.p.exists?(p?.phase??'UNKNOWN'):'TRAINING',openingDate:day,today:today(),layoutReady:r.layoutReady,layoutRevision:r.l.data()?.revision??0,phaseRevision:p?.revision??0,centralOpened:r.s.exists,centralDate:r.s.data()?.openingDate??null,farmOpened:r.f.exists,farmDate:r.f.data()?.openingDate??null,depots:r.depots,allOpeningsRecorded:openingsRecorded(r),freezeBlockers,freezeAvailable:opts.enableTransitions===true&&!r.p.exists&&r.layoutReady&&freezeBlockers.length===0,activationAuthorized:opts.enableTransitions===true&&await readyForLive(tx,r)};});}
 async function freeze(d,c){
  const actor=uid(c),requestId=id(d?.requestId,'Référence'),day=d?.openingDate,backup=str(d?.backupReference,'Référence de sauvegarde',250),note=str(d?.note,'Motif',500);
  if(typeof day!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(day)||day<'2000-01-01'||day>today()||!Number.isFinite(Date.parse(day))||new Date(day+'T00:00:00Z').toISOString().slice(0,10)!==day)fail('invalid-argument','Date de clôture invalide.');
  if(opts.requireFinalChecks===true&&(d?.confirmedContinuity!==true||d?.confirmedCircuitRecipe!==true))fail('invalid-argument','Confirmez la recette et le suivi provisoire des opérations non raccordées.');
  if(d?.confirmedBackup!==true||d?.confirmedStopped!==true||d?.confirmedTraining!==true)fail('invalid-argument','Confirmez la sauvegarde, l’arrêt des opérations et la nature des données de formation.');
  const key=createHash('sha256').update(actor+'\0'+requestId).digest('hex'),fp=createHash('sha256').update(JSON.stringify({day,backup,note})).digest('hex'),receipt=ref('business_requests',key);
  return db.runTransaction(async tx=>{await guard(tx,c);const old=await tx.get(receipt);if(old.exists){const v=old.data();if(v.operation!=='cutover.freeze'||v.fingerprint!==fp)fail('already-exists','Référence déjà utilisée.');return v.result;}
   if(opts.requireFinalChecks===true&&opts.enableTransitions!==true)fail('failed-precondition','Autorisation de gel non publiée.');
   const r=await read(tx);if(r.p.exists)fail('failed-precondition','Gel déjà engagé ; pas de retour automatique.');if(!r.layoutReady||r.l.data()?.locked===true)fail('failed-precondition','Référentiel réel incomplet ou verrouillé.');if(r.s.exists||r.f.exists||r.depots.some(x=>x.opened||x.partial))fail('failed-precondition','Une ouverture antérieure existe : rapprochement manuel requis.');if(opts.requireFinalChecks===true){const blockers=await preFreeze(tx,r,day);if(blockers.length)fail('failed-precondition',blockers.slice(0,5).join(' ; '));}
   const result={phase:'FROZEN',openingDate:day,revision:1};tx.create(marker,result);tx.create(ref('cutover_audit',key),{...result,actor,backupReference:backup,note,...(opts.requireFinalChecks===true?{confirmedContinuity:true,confirmedCircuitRecipe:true}:{}),createdAt:timestamp()});tx.create(receipt,{operation:'cutover.freeze',fingerprint:fp,result,actor,createdAt:timestamp()});return result;
  });
 }
 async function activate(d,c){
  const actor=uid(c),requestId=id(d?.requestId,'Référence'),note=str(d?.note,'Motif',500),revision=d?.expectedRevision;
  if(d?.confirmedOpenings!==true||d?.confirmedRecipe!==true||!Number.isSafeInteger(revision))fail('invalid-argument','Confirmez les inventaires et la recette de bascule.');
  const key=createHash('sha256').update(actor+'\0'+requestId).digest('hex'),fp=createHash('sha256').update(JSON.stringify({revision,note})).digest('hex'),receipt=ref('business_requests',key);
  return db.runTransaction(async tx=>{await guard(tx,c);if(opts.enableTransitions!==true)fail('failed-precondition','Autorisation de mise en service non publiée.');const old=await tx.get(receipt);if(old.exists){const v=old.data();if(v.operation!=='cutover.activate'||v.fingerprint!==fp)fail('already-exists','Référence déjà utilisée.');return v.result;}
   const r=await read(tx),p=r.p.data();if(p?.revision!==revision||!(await readyForLive(tx,r)))fail('failed-precondition','Ouvertures incomplètes ou incohérentes.');
   const result={phase:'LIVE',openingDate:p.openingDate,revision:revision+1};tx.set(marker,{...p,...result,activatedAt:timestamp(),activatedBy:actor});tx.create(ref('cutover_audit',key),{...result,actor,note,createdAt:timestamp()});tx.create(receipt,{operation:'cutover.activate',fingerprint:fp,result,actor,createdAt:timestamp()});return result;
  });
 }
 return {state,freeze,activate};
}
module.exports={create,trainingDb,openingDb};
