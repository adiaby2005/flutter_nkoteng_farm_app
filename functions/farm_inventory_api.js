'use strict';
// Do not expose until commercial cutover closes legacy stock writes.
module.exports=opts=>{
 const inventory=require('./farm_egg_inventory')(opts);
 return {nkFarmEggInventoryState:inventory.state,nkSaveFarmEggInventory:inventory.save};
};
