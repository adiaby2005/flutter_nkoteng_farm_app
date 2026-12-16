'use strict';
// Candidate only: do not wire into index.js until cutover freeze is implemented.
module.exports=opts=>{const h=require('./depot_opening')(opts);return {nkDepotOpeningState:h.state,nkReconcileDepotOpening:h.save};};
