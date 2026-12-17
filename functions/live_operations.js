'use strict';
// All candidate operations use the same transaction to validate the phase and perform writes.
const {usable}=require('./access_guard');
const core=require('./business_core');
const commerce=require('./commercial_api');
const reports=require('./daily_report_workspace_api');
const central=require('./central_egg_api');
const inputBusiness=require('./daily_business');
const dated=new Set(['nkSaveZoneDailyReport','nkSaveDailyDeclaration','nkDispatchWholesale','nkReceiveWholesale','nkPayWholesale','nkSellRetail','nkRecoverRetail','nkAdjustDepotInventory','nkRecordCentralEggLoss','nkCountCentralEggStock']);
const allowedCommerce=['nkCommercialListDepots','nkCommercialState','nkCommercialList','nkGetWholesaleTariff','nkSaveWholesaleTariff','nkSaveRetailTariff','nkDispatchWholesale','nkReceiveWholesale','nkPayWholesale','nkSaveRetailCustomer','nkSellRetail','nkRecoverRetail','nkAdjustDepotInventory'];
const names=[...allowedCommerce,'nkDailyWorkspaceState','nkSaveZoneDailyReport','nkSaveDailyDeclaration','nkCountCentralEggStock','nkRecordCentralEggLoss','nkRealAddPurchase','nkRealSaveItem','nkRealAdjustItemStock','nkRealInputsState'];
function guarded(opts,name,d,c){
 const {db,farmId,HttpsError,nowMs=Date.now}=opts;
 const {uid,ref,fail}=core(opts),actor=uid(c);
 const today=new Date(nowMs()+3600000).toISOString().slice(0,10);
 return { ...opts,db:{collection:(...a)=>db.collection(...a),runTransaction:(work,...a)=>db.runTransaction(async tx=>{
  const p=await tx.get(ref('users',actor));if(!p.exists||!usable(p.data(),c))fail('permission-denied','Compte non autorisé.');
  if(name.startsWith('nkReal')&&!['ADMIN','FERMIER','VETERINAIRE'].includes(p.data().role))fail('permission-denied','Accès aux intrants de la ferme interdit.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();
  if(phase?.phase!=='LIVE'||typeof phase.openingDate!=='string')throw new HttpsError('failed-precondition','Exploitation réelle non activée.');
  let day=null;
  if(dated.has(name))day=d?.date;
  if(name==='nkRealAddPurchase'){
   if(!Number.isSafeInteger(d?.purchaseDateMs)||d.purchaseDateMs<0||d.purchaseDateMs>4102444800000)fail('invalid-argument','Date d’achat invalide.');
   day=new Date(d.purchaseDateMs+3600000).toISOString().slice(0,10);
  }
  if(name==='nkRealSaveItem'||name==='nkRealAdjustItemStock')day=today;
  if(dated.has(name)||day!==null){
   if(typeof day!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(day)||!Number.isFinite(Date.parse(day))||new Date(day+'T00:00:00Z').toISOString().slice(0,10)!==day||day>today)fail('invalid-argument','Date réelle invalide.');
   if(day<=phase.openingDate)fail('failed-precondition','Date comprise dans l’ouverture historique.');
  }
  if(name==='nkSaveZoneDailyReport'){
   const stock=(await tx.get(ref('central_egg_stock','current'))).data();
   if(!stock||day<=stock.lastInventoryDate)fail('failed-precondition','Date couverte par un inventaire de clôture.');
  }
  return work(tx);
 },...a)}};
}
function invoke(opts,name,d,c){
 if(!names.includes(name))throw new opts.HttpsError('invalid-argument','Opération inconnue.');
 const o=guarded(opts,name,d,c);
 if(allowedCommerce.includes(name))return commerce(o)[name](d,c);
 if(['nkDailyWorkspaceState','nkSaveZoneDailyReport','nkSaveDailyDeclaration'].includes(name))return reports(o)[name](d,c);
 if(name==='nkCountCentralEggStock'){
  if(d?.mode!=='COUNT')throw new opts.HttpsError('invalid-argument','Régularisation uniquement.');
  return central(o).nkSaveCentralEggInventory(d,c);
 }
 if(name==='nkRecordCentralEggLoss')return central(o).nkRecordCentralEggLoss(d,c);
 if(name==='nkRealInputsState'){
  const {farm,ref,authorize,fail}=core(o);
  return o.db.runTransaction(async tx=>{await authorize(tx,c,['ITEMS_READ','STOCKS_ITEMS_READ']);const q=await tx.get(farm.collection('items').orderBy(opts.documentId()).limit(201));if(q.docs.length>200)fail('failed-precondition','Catalogue trop volumineux.');const rows=[];for(const x of q.docs){const v=x.data();if(v.active===false)continue;const stock=await tx.get(ref('stocks_items',x.id));rows.push({id:x.id,name:v.name??x.id,unitLabel:v.unitLabel??v.unit??'unité',quantity:stock.exists?(stock.data().qtyOnHand??stock.data().qty??null):null});}return {rows,openingDate:(await tx.get(ref('commercial_cutover','current'))).data().openingDate,today:new Date((opts.nowMs??Date.now)()+3600000).toISOString().slice(0,10)};});
 }
 const h=inputBusiness({...o,realOperations:true,guardLatePurchase:true});
 if(typeof d?.requestId!=='string'||!d.requestId.trim()||d.requestId.length>128)throw new opts.HttpsError('invalid-argument','Référence invalide.');
 d={...d,requestId:require('node:crypto').createHash('sha256').update('REAL_INPUT_V1\0'+d.requestId).digest('hex')};
 if(name==='nkRealAddPurchase')return h.purchase(d,c);
 if(name==='nkRealSaveItem')return h.saveItem(d,c);
 return h.adjustItem(d,c);
}
module.exports={names,guarded,invoke};
