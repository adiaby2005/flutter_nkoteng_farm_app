'use strict';
// Candidate only. Requires coordinated freeze of all old write paths.
module.exports=opts=>{const h=require('./farm_real_opening')(opts);return {nkFarmRealOpeningState:h.state,nkSaveFarmRealOpening:h.save};};
