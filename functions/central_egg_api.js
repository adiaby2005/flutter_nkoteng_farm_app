'use strict';
// Candidate only: expose after coordinated cutover, never with legacy routes enabled.
module.exports=opts=>{const s=require('./central_egg_stock')(opts);return {nkCentralEggStockState:s.state,nkSaveCentralEggInventory:s.save,nkRecordCentralEggLoss:s.loss};};
