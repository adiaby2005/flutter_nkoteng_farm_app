'use strict';
// NK08B/NK09A : noyau à intégrer aux écrans avant activation en production.
const {createHash}=require('node:crypto');
const createCore=require('./business_core');
const createInventory=require('./egg_inventory_value');
const GRADES=['SMALL','MEDIUM','LARGE','XL'];
const ALL=[...GRADES,'BROKEN'];
const sum=xs=>xs.reduce((a,b)=>a+b,0);
const hash=s=>createHash('sha256').update(s).digest('hex');
module.exports=opts=>{
 const {db,nowMs=()=>Date.now()}=opts;
 const core=createCore(opts),{farm,ref,users,fail,uid,id,str,integer,required,authorize,timestamp}=core;
 const inv=createInventory(core);
 const central=opts.centralEggStock===true;
 const requireCommercialSetup=opts.requireCommercialSetup===true;
 const qty=(v,label)=>integer(v,label,0,100000000);
 const obj=(v,keys,label,parse)=>{if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).some(k=>!keys.includes(k)))fail('invalid-argument',label+' invalide.');return Object.fromEntries(keys.map(k=>[k,parse(v[k]??0,label+' '+k)]));};
 const grades=v=>obj(v,GRADES,'Quantité',qty);
 const prices=v=>obj(v,ALL,'Prix par alvéole',(n,l)=>integer(n,l,0,10000000));
 const date=(v,reason)=>{const today=new Date(nowMs()+3600000).toISOString().slice(0,10);if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<'2000-01-01'||v>today||!Number.isFinite(Date.parse(v))||new Date(v+'T00:00:00Z').toISOString().slice(0,10)!==v)fail('invalid-argument','Date effective invalide.');return {date:v,regularizationReason:str(reason??'','Motif de régularisation',500,v===today)};};
 const line=(q,p)=>Math.floor((q*p+15)/30); // FCFA, arrondi au franc par ligne
 const amount=(q,p)=>sum(ALL.map(g=>line(q[g]??0,p[g])));
 const oldQty=(v,l)=>{if(v==null)return 0;if(!Number.isSafeInteger(v)||v<0||v>100000000)fail('failed-precondition','Stock historique incohérent : '+l);return v;};
 const stock=s=>({...Object.fromEntries(GRADES.map(g=>[g,oldQty(s.eggsByGrade?.[g],g)])),BROKEN:oldQty(s.brokenTotalEggs,'Casses')});
 const stockPatch=(q,now)=>({eggsByGrade:Object.fromEntries(GRADES.map(g=>[g,q[g]])),goodTotalEggs:sum(GRADES.map(g=>q[g])),brokenTotalEggs:q.BROKEN,updatedAt:now});
 const permission=['DEPOTS_READ','EGG_MOVEMENTS_READ','EGG_MOVEMENTS_CREATE','STOCKS_EGGS_READ','STOCKS_EGGS_UPDATE'];
 async function run(op,p,c,codes,roles,work){
  const actor=uid(c),rid=id(p.requestId,'Référence de requête'),key=hash(actor+'\0'+rid),r=ref('business_requests',key),fingerprint=hash(JSON.stringify(p));
  return db.runTransaction(async tx=>{
   await authorize(tx,c,codes,[],[p.depotId]);
   const profile=required(await tx.get(users.doc(actor)),'Compte');
   if(!roles.includes(profile.role))fail('permission-denied','Opération non autorisée pour ce rôle.');
   if(profile.role==='DEPOT'&&(!Array.isArray(profile.depotScopeIds)||!profile.depotScopeIds.includes(p.depotId)))fail('permission-denied','Affectation explicite au dépôt obligatoire.');
   const depot=required(await tx.get(ref('depots',p.depotId)),'Dépôt');
   if(depot.active===false||depot.deletedAt!=null)fail('failed-precondition','Dépôt désactivé.');
   const old=await tx.get(r);
   if(old.exists){const v=old.data();if(v.operation!==op||v.fingerprint!==fingerprint)fail('already-exists','Référence déjà utilisée.');return v.result;}
   const result=await work(tx,actor,key.slice(0,40),profile,depot);
   tx.create(r,{operation:op,fingerprint,result,actor,createdAt:timestamp()});return result;
  });
 }
 async function dispatch(d,c){
  const depotId=id(d?.depotId),goodByGrade=grades(d?.goodByGrade),brokenOut=qty(d?.brokenOut??0,'Casses'),pricePerTray=prices(d?.pricePerTray),q={...goodByGrade,BROKEN:brokenOut};
  if(!sum(Object.values(q)))fail('invalid-argument','Livraison vide.');
  for(const g of GRADES)if(q[g]&&(pricePerTray[g]<=0||pricePerTray.BROKEN>pricePerTray[g]))fail('invalid-argument','Prix de gros invalide : '+g);
  const p={depotId,goodByGrade,brokenOut,pricePerTray,...date(d.date,d.regularizationReason),requestId:d.requestId};
  if(requireCommercialSetup)p.tariffRevision=integer(d.tariffRevision,'Révision du tarif de gros',1);
  return run('wholesale.dispatch',p,c,permission,['ADMIN','FERMIER','VETERINAIRE'],async(tx,actor,key,profile,depot)=>{
   if(requireCommercialSetup){
    const t=required(await tx.get(ref('wholesale_tariffs','current')),'Tarif de gros');
    if(t.revision!==p.tariffRevision||ALL.some(g=>pricePerTray[g]!==t.prices?.[g]))fail('aborted','Tarif de gros modifié. Actualisez.');
    const v=await inv.load(tx,depotId);
    required(await tx.get(ref('wholesale_opening_balances',depotId)),'Solde d’ouverture (y compris zéro)');
    if(p.date<v.value.openingDate)fail('invalid-argument','Expédition antérieure à l’ouverture du dépôt.');
   }
   const syncPhase=opts.sheetsEventCapture===true?(await tx.get(ref('commercial_cutover','current'))).data():null;
   const now=timestamp(),estimatedAmount=amount(q,pricePerTray),deductions=new Map();
   if(central){if(profile.role!=='ADMIN')fail('permission-denied','Expédition du magasin central réservée à l’administrateur jusqu’à définition du périmètre magasin.');const write=await require('./central_egg_stock')(opts).prepareDelta(tx,{delta:Object.fromEntries(ALL.map(g=>[g,-q[g]])),date:p.date,type:'WHOLESALE_DISPATCH',actor,key});write();}
   else {
   // Les documents BUILDING_* sont la source de vérité, jamais FARM_GLOBAL.
   const query=farm.collection('stocks_eggs').where(opts.documentId(),'>=','BUILDING_').where(opts.documentId(),'<=','BUILDING_\uf8ff');
   const rows=(await tx.get(query)).docs.map(s=>({id:s.id.slice(9),ref:s.ref,q:stock(s.data())}));
   const selected=rows.filter(r=>profile.role==='ADMIN'||profile.buildingScopeIds==null||Array.isArray(profile.buildingScopeIds)&&profile.buildingScopeIds.includes(r.id));
   await authorize(tx,c,permission,selected.map(r=>r.id),[depotId]);

   for(const g of ALL){let remaining=q[g];for(const row of [...selected].sort((a,b)=>b.q[g]-a.q[g]||a.id.localeCompare(b.id))){const n=Math.min(row.q[g],remaining);if(!n)continue;row.q[g]-=n;remaining-=n;if(!deductions.has(row.id))deductions.set(row.id,{});deductions.get(row.id)[g]=n;}if(remaining)fail('failed-precondition','Stock insuffisant : '+g);}

   for(const row of selected)if(deductions.has(row.id))tx.update(row.ref,stockPatch(row.q,now));
   }
   tx.create(ref('egg_movements',key),{type:'TRANSFER_FARM_TO_DEPOT',status:'PENDING_RECEIPT',received:false,farmId:opts.farmId,createdAt:now,sentAt:now,date:p.date,regularizationReason:p.regularizationReason,from:{kind:'FARM',id:opts.farmId,name:'Ferme'},to:{kind:'DEPOT',id:depotId,name:depot.name??depotId},goodByGrade,goodTotalEggs:sum(Object.values(goodByGrade)),brokenOut,deductionsByBuilding:Object.fromEntries(deductions),...(central?{stockSource:'CENTRAL_V1'}:{}),wholesaleVersion:1,createdBy:actor});
   if(opts.sheetsEventCapture===true)require('./sheets_event_capture').dispatch(opts,tx,syncPhase,{key,date:p.date,quantities:q,destination:depot.name??depotId});
   tx.create(ref('wholesale_deliveries',key),{transferId:key,depotId,date:p.date,regularizationReason:p.regularizationReason,quantities:q,pricePerTray,estimatedAmount,...(requireCommercialSetup?{tariffRevision:p.tariffRevision}:{}),logisticStatus:'PENDING_RECEIPT',financialStatus:'NOT_INVOICED',createdAt:now,createdBy:actor});
   return {transferId:key,estimatedAmount};
  });
 }
 async function receive(d,c){
  const depotId=id(d?.depotId),transferId=id(d?.transferId),receivedByGrade=grades(d?.receivedByGrade),damagedByGrade=grades(d?.damagedByGrade),receivedOriginalBroken=qty(d?.receivedOriginalBroken??0,'Casses expédiées reçues'),responsibility=d?.responsibility??'NONE';
  if(!['NONE','FARM','DEPOT','TRANSPORTER'].includes(responsibility))fail('invalid-argument','Responsabilité invalide.');
  const note=str(d?.note??'','Observation',500,true),p={depotId,transferId,receivedByGrade,damagedByGrade,receivedOriginalBroken,responsibility,note,...date(d.date,d.regularizationReason),requestId:d.requestId};
  return run('wholesale.receive',p,c,permission,['ADMIN','DEPOT'],async(tx,actor,key,profile)=>{
   const dr=ref('wholesale_deliveries',transferId),delivery=required(await tx.get(dr),'Livraison commerciale');
   const mr=ref('egg_movements',transferId),movement=required(await tx.get(mr),'Transfert');
   if(delivery.depotId!==depotId||movement.to?.id!==depotId)fail('permission-denied','Dépôt incorrect.');
   if(delivery.logisticStatus!=='PENDING_RECEIPT'||movement.status!=='PENDING_RECEIPT'||movement.received===true)fail('failed-precondition','Livraison déjà réceptionnée ou incompatible.');
   if(p.date<delivery.date)fail('invalid-argument','Réception antérieure à la livraison.');
   const q=delivery.quantities,pp=delivery.pricePerTray,missingByGrade={};
   for(const g of GRADES){missingByGrade[g]=q[g]-receivedByGrade[g]-damagedByGrade[g];if(missingByGrade[g]<0)fail('invalid-argument','Quantité reçue supérieure à la quantité expédiée : '+g);}
   const missingBroken=q.BROKEN-receivedOriginalBroken,damaged=sum(Object.values(damagedByGrade)),missing=sum(Object.values(missingByGrade))+missingBroken;
   if(missingBroken<0)fail('invalid-argument','Casses reçues supérieures aux casses expédiées.');
   const discrepancies=damaged+missing>0;
   if(discrepancies&&(responsibility==='NONE'||!note))fail('invalid-argument','Responsabilité et observation obligatoires en cas d’écart.');
   if(discrepancies&&profile.role!=='ADMIN')fail('permission-denied','La ferme doit valider la responsabilité des écarts.');
   if(!discrepancies&&responsibility!=='NONE')fail('invalid-argument','Aucun écart à imputer.');
   const receivedBroken=receivedOriginalBroken+damaged;
   // Arrondi unique par ligne expédiée, y compris les casses récupérables.
   const total=responsibility==='DEPOT'?delivery.estimatedAmount:sum(GRADES.map(g=>Math.floor((receivedByGrade[g]*pp[g]+damagedByGrade[g]*pp.BROKEN+15)/30)))+line(receivedOriginalBroken,pp.BROKEN);
   if(total>delivery.estimatedAmount)fail('failed-precondition','Valorisation des écarts incohérente.');
   const state=await inv.load(tx,depotId,{required:requireCommercialSetup}),{sr,ss}=state,current=state.q;
   if(state.value&&p.date<state.value.openingDate)fail('invalid-argument','Réception antérieure à l’ouverture.');
   if(!ss.exists)await authorize(tx,c,['STOCKS_EGGS_CREATE'],[],[depotId]);
   const next={...Object.fromEntries(GRADES.map(g=>[g,qty(current[g]+receivedByGrade[g],g)])),BROKEN:qty(current.BROKEN+receivedBroken,'Casses')};
   const syncPhase=opts.sheetsEventCapture===true?(await tx.get(ref('commercial_cutover','current'))).data():null;
   const now=timestamp(),financialStatus=total===0?'PAID':'UNPAID';
   let valuation={};
   if(state.value){
    const v=inv.receiptCosts(delivery,receivedByGrade,damagedByGrade,receivedOriginalBroken,responsibility,total);
    const costs=Object.fromEntries(ALL.map(g=>[g,state.costs[g]+v.costs[g]]));
    inv.write(tx,state,depotId,next,costs);
    valuation={inventoryCostByGrade:v.costs,transportLossCost:v.loss};
    tx.create(ref('retail_inventory_audit',key),{depotId,transferId,type:'WHOLESALE_RECEIPT',quantities:{...receivedByGrade,BROKEN:receivedBroken},...valuation,date:p.date,createdAt:now,createdBy:actor});
   }else tx.set(sr,{...stockPatch(next,now),depotId,source:'wholesale_receipt'},{merge:true});
   tx.update(mr,{status:'RECEIVED',received:true,receivedAt:now,receiptDate:p.date,receivedByGrade,receivedGoodTotalEggs:sum(Object.values(receivedByGrade)),receivedBrokenTotalEggs:receivedBroken,lossesByGrade:Object.fromEntries(GRADES.map(g=>[g,missingByGrade[g]+damagedByGrade[g]])),brokenLoss:missingBroken,damagedByGrade,missingByGrade,responsibility,updatedAt:now});
   tx.update(dr,{logisticStatus:discrepancies?'RECEIVED_WITH_DISCREPANCIES':'RECEIVED',financialStatus,receiptDate:p.date,receiptRegularizationReason:p.regularizationReason,receivedByGrade,damagedByGrade,missingByGrade,receivedOriginalBroken,missingBroken,receivedBroken,responsibility,note,invoiceAmount:total,...valuation,adjustmentAmount:delivery.estimatedAmount-total,paidAmount:0,balanceDue:total,receivedAt:now,receivedBy:actor,updatedAt:now});
   if(opts.sheetsEventCapture===true&&total>0)require('./sheets_event_capture').invoice(opts,tx,syncPhase,{key:transferId,date:p.date,quantities:responsibility==='DEPOT'?delivery.quantities:{...receivedByGrade,BROKEN:receivedBroken},pricePerTray:pp,amount:total,note:'Facture '+transferId,discrepancies});
   return {transferId,invoiceAmount:total,balanceDue:total,financialStatus};
  });
 }
 async function payment(d,c){
  const depotId=id(d?.depotId),transferId=id(d?.transferId),paidAmount=integer(d?.amount,'Montant',1,Number.MAX_SAFE_INTEGER),method=d?.method;
  if(!['CASH','MOBILE_MONEY','BANK_TRANSFER'].includes(method))fail('invalid-argument','Mode de paiement invalide.');
  const p={depotId,transferId,amount:paidAmount,method,reference:str(d?.reference??'','Référence',120,method==='CASH'),...date(d.date,d.regularizationReason),requestId:d.requestId};
  return run('wholesale.payment',p,c,['DEPOTS_READ'],['ADMIN'],async(tx,actor,key)=>{
   const r=ref('wholesale_deliveries',transferId),v=required(await tx.get(r),'Livraison commerciale');
   if(v.depotId!==depotId)fail('permission-denied','Dépôt incorrect.');
   if(!['RECEIVED','RECEIVED_WITH_DISCREPANCIES'].includes(v.logisticStatus)||!Number.isSafeInteger(v.balanceDue)||!Number.isSafeInteger(v.paidAmount)||v.balanceDue+v.paidAmount!==v.invoiceAmount)fail('failed-precondition','Livraison non facturée ou solde incohérent.');
   if(p.date<v.receiptDate)fail('invalid-argument','Règlement antérieur à la réception.');
   if(paidAmount>v.balanceDue)fail('failed-precondition','Montant supérieur au solde dû.');
   const balanceDue=v.balanceDue-paidAmount,financialStatus=balanceDue?'PARTIAL':'PAID',now=timestamp();
   const postCash=opts.integratedTreasury===true?await require('./treasury_core')(opts).prepareWholesale(tx,{actor,key,p}):null;
   if(postCash)postCash();
   tx.update(r,{paidAmount:v.paidAmount+paidAmount,balanceDue,financialStatus,updatedAt:now});
   tx.create(ref('wholesale_payments',key),{transferId,depotId,amount:paidAmount,method,reference:p.reference,date:p.date,regularizationReason:p.regularizationReason,createdAt:now,createdBy:actor});
   return {paymentId:key,transferId,balanceDue,financialStatus};
  });
 }
 return {dispatch,receive,payment};
};
