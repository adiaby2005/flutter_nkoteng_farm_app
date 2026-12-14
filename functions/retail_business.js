'use strict';
// NK09B/NK10A — noyau additif. Ne pas exporter avant bascule de toutes les écritures historiques.
const {createHash}=require('node:crypto');
const createCore=require('./business_core');
const createInventory=require('./egg_inventory_value');
const hash=v=>createHash('sha256').update(v).digest('hex');
module.exports=opts=>{
 const {db,nowMs=()=>Date.now()}=opts,core=createCore(opts),inv=createInventory(core);
 const {farm,ref,users,fail,uid,id,str,integer,required,authorize,timestamp}=core;
 const {ALL,GRADES,MAX_Q,MAX_V,zero,sum,vector,line,prorata}=inv;
 function date(d){const v=d?.date,today=new Date(nowMs()+3600000).toISOString().slice(0,10);if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<'2000-01-01'||v>today||!Number.isFinite(Date.parse(v))||new Date(v+'T00:00:00Z').toISOString().slice(0,10)!==v)fail('invalid-argument','Date effective invalide.');return {date:v,regularizationReason:str(d.regularizationReason??'','Motif de régularisation',500,v===today)};}
 function payFields(d,allowNone=false){const amount=integer(d.amount,'Montant',allowNone?0:1,MAX_V);if(!amount)return {amount,method:null,reference:null};if(!['CASH','MOBILE_MONEY','BANK_TRANSFER'].includes(d.method))fail('invalid-argument','Mode de paiement invalide.');return {amount,method:d.method,reference:str(d.reference??'','Référence',120,d.method==='CASH')};}
 function tariff(v){const p=vector(v,'Prix par alvéole',10000000);if(GRADES.some(g=>p[g]<=0))fail('invalid-argument','Prix des bons œufs obligatoires.');return p;}
 async function gate(tx,c,depotId,codes,roles=['ADMIN','DEPOT']){
  const actor=uid(c);await authorize(tx,c,codes,[],depotId?[depotId]:[]);
  const profile=required(await tx.get(users.doc(actor)),'Compte');
  if(!roles.includes(profile.role))fail('permission-denied','Rôle non autorisé.');
  if(profile.role==='DEPOT'&&(!depotId||!Array.isArray(profile.depotScopeIds)||!profile.depotScopeIds.includes(depotId)))fail('permission-denied','Affectation explicite obligatoire.');
  if(depotId){const depot=required(await tx.get(ref('depots',depotId)),'Dépôt');if(depot.active===false||depot.deletedAt!=null)fail('failed-precondition','Dépôt désactivé.');}
  return actor;
 }
 async function run(op,p,c,codes,roles,work){const actor=uid(c),requestId=id(p.requestId,'Référence de requête'),key=hash(actor+'\0'+requestId),r=ref('business_requests',key),fingerprint=hash(JSON.stringify(p));return db.runTransaction(async tx=>{
  await gate(tx,c,p.depotId??null,codes,roles);const old=await tx.get(r);if(old.exists){const v=old.data();if(v.operation!==op||v.fingerprint!==fingerprint)fail('already-exists','Référence déjà utilisée.');return v.result;}
  const result=await work(tx,actor,key.slice(0,40));tx.create(r,{operation:op,fingerprint,result,actor,createdAt:timestamp()});return result;
 });}
 async function saveWholesaleTariff(d,c){const p={prices:tariff(d?.prices),expectedRevision:integer(d?.expectedRevision,'Révision',0),requestId:d?.requestId};if(GRADES.some(g=>p.prices.BROKEN>p.prices[g]))fail('invalid-argument','Prix des casses supérieur au prix des bons œufs.');return saveTariff(p,c,true);}
 async function saveRetailTariff(d,c){const p={depotId:id(d?.depotId),prices:tariff(d?.prices),expectedRevision:integer(d?.expectedRevision,'Révision',0),requestId:d?.requestId};return saveTariff(p,c,false);}
 async function saveTariff(p,c,wholesale){return run(wholesale?'wholesale.tariff':'retail.tariff',p,c,wholesale?[]:['DEPOTS_READ','DEPOT_SALES_UPDATE'],wholesale?['ADMIN']:['DEPOT'],async(tx,actor)=>{
  const r=wholesale?ref('wholesale_tariffs','current'):ref('retail_tariffs',p.depotId),s=await tx.get(r),revision=s.exists?s.data().revision:0;if(revision!==p.expectedRevision)fail('aborted','Tarif modifié. Actualisez.');
  const next={prices:p.prices,revision:revision+1,updatedAt:timestamp(),updatedBy:actor};if(p.depotId)next.depotId=p.depotId;tx.set(r,next);return {revision:next.revision};
 });}
 async function opening(d,c){const p={depotId:id(d?.depotId),quantities:vector(d?.quantities,'Quantité constatée'),costs:vector(d?.costs,'Valeur d’ouverture',MAX_V),...date(d),note:str(d?.note,'Justification d’ouverture',500),requestId:d?.requestId};return run('retail.opening',p,c,[],['ADMIN'],async(tx,actor,key)=>{
  const state=await inv.load(tx,p.depotId,{required:false});if(state.value)fail('already-exists','Inventaire déjà ouvert.');
  for(const g of ALL){if(state.q[g]!==p.quantities[g])fail('aborted','Stock physique modifié : '+g);if(!p.quantities[g]&&p.costs[g])fail('invalid-argument','Valeur sans quantité : '+g);if(GRADES.includes(g)&&p.quantities[g]&&!p.costs[g])fail('invalid-argument','Valeur d’ouverture requise : '+g);}
  tx.create(state.vr,{depotId:p.depotId,quantities:p.quantities,costs:p.costs,openingDate:p.date,openedAt:timestamp(),openedBy:actor});
  tx.create(ref('retail_inventory_audit',key),{...p,type:'OPENING',createdAt:timestamp(),createdBy:actor});return {depotId:p.depotId,inventoryValue:sum(p.costs)};
 });}
 async function saveCustomer(d,c){const customerId=d?.customerId==null?null:id(d.customerId),p={depotId:id(d?.depotId),customerId,name:str(d?.name,'Nom client',120),phone:str(d?.phone??'','Téléphone',40,true),expectedRevision:integer(d?.expectedRevision??0,'Révision',0),requestId:d?.requestId};return run('retail.customer',p,c,['DEPOTS_READ',customerId?'CUSTOMERS_UPDATE':'CUSTOMERS_CREATE'],['ADMIN','DEPOT'],async(tx,actor,key)=>{
  const r=ref('retail_customers',customerId??key),s=await tx.get(r);if(customerId){const v=required(s,'Client');if(v.depotId!==p.depotId)fail('permission-denied','Client hors dépôt.');if(v.revision!==p.expectedRevision)fail('aborted','Client modifié. Actualisez.');}else if(s.exists||p.expectedRevision!==0)fail('already-exists','Identifiant client déjà utilisé.');
  const revision=p.expectedRevision+1,patch={depotId:p.depotId,name:p.name,phone:p.phone,revision,updatedBy:actor,updatedAt:timestamp()};if(s.exists)tx.update(r,patch);else tx.create(r,{...patch,active:true,createdAt:timestamp(),createdBy:actor});return {customerId:r.id,revision};
 });}
 async function sale(d,c){const p={depotId:id(d?.depotId),customerId:d?.customerId==null?null:id(d.customerId),quantities:vector(d?.quantities,'Quantité vendue'),tariffRevision:integer(d?.tariffRevision,'Révision tarifaire',1),payment:payFields(d?.payment??{amount:0},true),...date(d),requestId:d?.requestId};if(!sum(p.quantities))fail('invalid-argument','Vente vide.');return run('retail.sale',p,c,['DEPOTS_READ','DEPOT_SALES_CREATE','STOCKS_EGGS_UPDATE','STOCKS_EGGS_READ'],['ADMIN','DEPOT'],async(tx,actor,key)=>{
  const tariffDoc=required(await tx.get(ref('retail_tariffs',p.depotId)),'Tarif de détail');if(tariffDoc.revision!==p.tariffRevision)fail('aborted','Tarif modifié. Actualisez.');const prices=tariff(tariffDoc.prices),total=sum(Object.fromEntries(ALL.map(g=>[g,line(p.quantities[g],prices[g])])));
  integer(total,'Total',1,MAX_V);if(p.payment.amount>total)fail('invalid-argument','Surpaiement.');const balanceDue=total-p.payment.amount;if(balanceDue&&!p.customerId)fail('invalid-argument','Client obligatoire pour une vente à crédit.');
  let customer=null;if(p.customerId){customer=required(await tx.get(ref('retail_customers',p.customerId)),'Client');if(customer.depotId!==p.depotId||customer.active!==true)fail('permission-denied','Client indisponible ou hors dépôt.');}
  const state=await inv.load(tx,p.depotId);if(p.date<state.value.openingDate)fail('invalid-argument','Vente antérieure à l’ouverture.');const q=zero(),costs=zero(),costByGrade=zero();
  for(const g of ALL){const n=p.quantities[g];if(n>state.q[g])fail('failed-precondition','Stock insuffisant : '+g);q[g]=state.q[g]-n;costByGrade[g]=n?prorata(state.costs[g],n,state.q[g]):0;costs[g]=state.costs[g]-costByGrade[g];}
  const costOfGoods=sum(costByGrade),now=timestamp();inv.write(tx,state,p.depotId,q,costs);
  tx.create(ref('retail_sales',key),{depotId:p.depotId,customerId:p.customerId,customerName:customer?.name??null,quantities:p.quantities,pricesPerTray:prices,tariffRevision:p.tariffRevision,total,paidAmount:p.payment.amount,balanceDue,costByGrade,costOfGoods,grossMargin:total-costOfGoods,date:p.date,regularizationReason:p.regularizationReason,createdAt:now,createdBy:actor});
  if(p.payment.amount)tx.create(ref('retail_payments',key),{depotId:p.depotId,saleId:key,customerId:p.customerId,...p.payment,date:p.date,regularizationReason:p.regularizationReason,createdAt:now,createdBy:actor});
  return {saleId:key,total,balanceDue,costOfGoods,grossMargin:total-costOfGoods};
 });}
 async function recovery(d,c){const p={depotId:id(d?.depotId),saleId:id(d?.saleId),payment:payFields(d??{}),...date(d),requestId:d?.requestId};return run('retail.recovery',p,c,['DEPOTS_READ','DEPOT_SALES_UPDATE'],['ADMIN','DEPOT'],async(tx,actor,key)=>{
  const r=ref('retail_sales',p.saleId),v=required(await tx.get(r),'Vente');if(v.depotId!==p.depotId)fail('permission-denied','Vente hors dépôt.');if(!v.customerId||!Number.isSafeInteger(v.total)||!Number.isSafeInteger(v.balanceDue)||!Number.isSafeInteger(v.paidAmount)||v.total!==v.balanceDue+v.paidAmount)fail('failed-precondition','Créance incohérente.');if(p.date<v.date)fail('invalid-argument','Règlement antérieur à la vente.');if(p.payment.amount>v.balanceDue)fail('failed-precondition','Montant supérieur au solde dû.');const balanceDue=v.balanceDue-p.payment.amount,now=timestamp();
  tx.update(r,{balanceDue,paidAmount:v.paidAmount+p.payment.amount,updatedAt:now});tx.create(ref('retail_payments',key),{depotId:p.depotId,saleId:p.saleId,customerId:v.customerId,...p.payment,date:p.date,regularizationReason:p.regularizationReason,createdAt:now,createdBy:actor});return {paymentId:key,balanceDue};
 });}
 async function adjust(d,c){const delta=d?.delta;if(!delta||typeof delta!=='object'||Array.isArray(delta)||Object.keys(delta).some(g=>!ALL.includes(g)))fail('invalid-argument','Variation invalide.');
  const p={depotId:id(d?.depotId),delta:Object.fromEntries(ALL.map(g=>[g,integer(delta[g]??0,'Variation '+g,-MAX_Q,MAX_Q)])),addedCosts:vector(d?.addedCosts??{},'Valeur ajoutée',MAX_V),note:str(d?.note,'Motif',500),...date(d),requestId:d?.requestId};
  if(ALL.every(g=>!p.delta[g]))fail('invalid-argument','Ajustement vide.');if(ALL.some(g=>p.delta[g]<=0&&p.addedCosts[g]))fail('invalid-argument','Valeur ajoutée sans augmentation de stock.');
  const positive=ALL.some(g=>p.delta[g]>0);return run('retail.adjust',p,c,['DEPOTS_READ','STOCKS_EGGS_UPDATE','STOCKS_EGGS_READ'],positive?['ADMIN']:['ADMIN','DEPOT'],async(tx,actor,key)=>{
   const state=await inv.load(tx,p.depotId);if(p.date<state.value.openingDate)fail('invalid-argument','Ajustement antérieur à l’ouverture.');const q=zero(),costs=zero(),removed=zero();
   for(const g of ALL){const n=p.delta[g];q[g]=state.q[g]+n;if(q[g]<0)fail('failed-precondition','Stock insuffisant : '+g);if(n>0&&GRADES.includes(g)&&!p.addedCosts[g])fail('invalid-argument','Valeur requise pour l’ajout : '+g);removed[g]=n<0?prorata(state.costs[g],-n,state.q[g]):0;costs[g]=state.costs[g]-removed[g]+p.addedCosts[g];}
   inv.write(tx,state,p.depotId,q,costs);tx.create(ref('retail_inventory_audit',key),{...p,type:'ADJUSTMENT',removedCosts:removed,createdAt:timestamp(),createdBy:actor});return {adjustmentId:key,removedValue:sum(removed),addedValue:sum(p.addedCosts)};
  });}
 async function openingDebt(d,c){const p={depotId:id(d?.depotId),balance:integer(d?.balance,'Solde d’ouverture',0,MAX_V),note:str(d?.note,'Justificatif du rapprochement',500),...date(d),requestId:d?.requestId};return run('wholesale.openingDebt',p,c,[],['ADMIN'],async(tx,actor,key)=>{
  const state=await inv.load(tx,p.depotId);if(p.date!==state.value.openingDate)fail('invalid-argument','Le solde doit être arrêté à la date d’ouverture de l’inventaire.');
  const marker=ref('wholesale_opening_balances',p.depotId),old=await tx.get(marker);if(old.exists)fail('already-exists','Solde d’ouverture déjà enregistré.');
  const now=timestamp();tx.create(marker,{depotId:p.depotId,balance:p.balance,date:p.date,note:p.note,deliveryId:p.balance?key:null,createdBy:actor,createdAt:now});
  if(p.balance)tx.create(ref('wholesale_deliveries',key),{type:'OPENING_BALANCE',depotId:p.depotId,date:p.date,receiptDate:p.date,logisticStatus:'RECEIVED',financialStatus:'UNPAID',invoiceAmount:p.balance,paidAmount:0,balanceDue:p.balance,note:p.note,createdBy:actor,createdAt:now});
  return {openingBalance:p.balance,deliveryId:p.balance?key:null};
 });}
 async function wholesaleTariff(d,c){return db.runTransaction(async tx=>{await gate(tx,c,null,['DEPOTS_READ'],['ADMIN','FERMIER','VETERINAIRE']);const s=await tx.get(ref('wholesale_tariffs','current'));return {tariff:s.exists?s.data():null};});}
 // Liste paginée : chaque collection est choisie par le serveur, requête toujours filtrée par dépôt.
 const listing={customers:['retail_customers','CUSTOMERS_READ'],sales:['retail_sales','DEPOT_SALES_READ'],payments:['retail_payments','DEPOT_SALES_READ'],deliveries:['wholesale_deliveries','EGG_MOVEMENTS_READ'],wholesalePayments:['wholesale_payments','EGG_MOVEMENTS_READ'],inventoryAudit:['retail_inventory_audit','STOCKS_EGGS_READ']};
 async function list(d,c){const depotId=id(d?.depotId),spec=listing[d?.kind];if(!Object.hasOwn(listing,d?.kind)||!spec)fail('invalid-argument','Liste inconnue.');const limit=integer(d?.limit??50,'Taille de page',1,100),after=d?.after==null?null:id(d.after);return db.runTransaction(async tx=>{
  await gate(tx,c,depotId,['DEPOTS_READ',spec[1]]);let q=farm.collection(spec[0]).where('depotId','==',depotId).orderBy(opts.documentId());if(after)q=q.startAfter(after);const docs=(await tx.get(q.limit(limit+1))).docs;return {rows:docs.slice(0,limit).map(s=>({...s.data(),id:s.id})),next:docs.length>limit?docs[limit-1].id:null};
 });}
 async function listDepots(d,c){const limit=integer(d?.limit??50,'Taille de page',1,100),after=d?.after==null?null:id(d.after);return db.runTransaction(async tx=>{
  const actor=uid(c);await authorize(tx,c,['DEPOTS_READ']);const p=required(await tx.get(users.doc(actor)),'Compte');
  const scope=p.role==='ADMIN'?null:p.depotScopeIds;
  if(p.role==='DEPOT'&&!Array.isArray(scope))fail('permission-denied','Affectation explicite obligatoire.');
  if(scope!=null&&!Array.isArray(scope))fail('permission-denied','Périmètre invalide.');
  let docs;
  if(Array.isArray(scope)){const ids=[...new Set(scope.map(x=>id(x)))].sort().filter(x=>after==null||x>after).slice(0,limit+1);docs=await Promise.all(ids.map(x=>tx.get(ref('depots',x))));}
  else{let q=farm.collection('depots').orderBy(opts.documentId());if(after)q=q.startAfter(after);docs=(await tx.get(q.limit(limit+1))).docs;}
  const rows=docs.slice(0,limit).filter(s=>s.exists&&s.data().active!==false&&s.data().deletedAt==null).map(s=>({id:s.id,name:s.data().name??s.id}));return {rows,next:docs.length>limit?docs[limit-1].id:null};
 });}
 async function state(d,c){const depotId=id(d?.depotId);return db.runTransaction(async tx=>{await gate(tx,c,depotId,['DEPOTS_READ','STOCKS_EGGS_READ']);const v=await inv.load(tx,depotId,{required:false}),r=await tx.get(ref('retail_tariffs',depotId));return {depotId,quantities:v.q,costs:v.costs??null,openingDate:v.value?.openingDate??null,tariff:r.exists?r.data():null};});}
 return {saveWholesaleTariff,saveRetailTariff,opening,openingDebt,saveCustomer,sale,recovery,adjust,list,listDepots,state,wholesaleTariff};
};
