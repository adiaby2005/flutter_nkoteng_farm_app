'use strict';
// Candidate NK08C.3A. The flock belongs to the parent building, never a zone.
const layout=require('./farm_layout');
const core=require('./business_core');
const GROUPS={P1:['A1','A2'],P2:['B1','B2'],PT:['C']};
module.exports=opts=>{
 const {fail,id,str,ref}=core(opts), zones=layout(opts);
 function normalize(d){const code=d?.code;if(!Object.hasOwn(GROUPS,code))fail('invalid-argument','Groupe inconnu.');
  const a=zones.aggregateZones(GROUPS[code],d.zones);
  const feedItemId=a.feedBags>0?id(d.feedItemId,'Aliment'):null;
  return {code,zones:a.detail,sections:{feed:{feedItemId,bags50:a.feedBags},water:{mode:'MANUAL',liters:a.waterLiters,note:''},mortality:{qty:a.mortality,cause:str(d.mortalityCause??'','Cause',1000,true),note:str(d.mortalityNote??'','Note',1000,true)}}};
 }
 async function check(tx,b,code){const s=await tx.get(ref('farm_layout','current')),l=s.exists?s.data():null;
  if(l?.locked!==true||!Array.isArray(l.assignments)||l.assignments.filter(a=>a.code===code&&a.buildingId===b).length!==1)fail('failed-precondition','Bâtiment hors référentiel verrouillé.');
 }
 return {normalize,check};
};
