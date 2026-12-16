'use strict';
// Adaptateur prêt à raccorder, volontairement non importé dans index.js.
// Ne pas déployer avant fermeture des écritures et lectures historiques.
const retail=require('./retail_business');
const wholesale=require('./wholesale_business');
module.exports=opts=>{
 const r=retail(opts),w=wholesale({...opts,requireCommercialSetup:true,centralEggStock:true});
 return {
  nkCommercialListDepots:r.listDepots,
  nkCommercialState:r.state,
  nkCommercialList:r.list,
  nkGetWholesaleTariff:r.wholesaleTariff,
  nkSaveWholesaleTariff:r.saveWholesaleTariff,
  nkSaveRetailTariff:r.saveRetailTariff,
  nkOpenDepotInventory:r.opening,
  nkOpenWholesaleBalance:r.openingDebt,
  nkDispatchWholesale:w.dispatch,
  nkReceiveWholesale:w.receive,
  nkPayWholesale:w.payment,
  nkSaveRetailCustomer:r.saveCustomer,
  nkSellRetail:r.sale,
  nkRecoverRetail:r.recovery,
  nkAdjustDepotInventory:r.adjust,
 };
};
