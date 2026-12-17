'use strict';
// Conservative catch-up window: no retroactive replay over an already posted report
// or later stock movement. All checks run inside the same write transaction.
const DAY=86400000;
const MAX_DAYS=31;
const MAX_MOVEMENTS=500;
const civil=ms=>new Date(ms+3600000).toISOString().slice(0,10);
const validDay=v=>typeof v==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(v)&&Number.isFinite(Date.parse(v))&&new Date(v+'T00:00:00Z').toISOString().slice(0,10)===v;
const millis=v=>v instanceof Date?v.getTime():v?.toMillis?.();
function windowDays(day,today,fail){
 if(!validDay(day)||!validDay(today)||day>today)fail('invalid-argument','Date comptable invalide.');
 const span=(Date.parse(today)-Date.parse(day))/DAY;
 if(span>MAX_DAYS)fail('failed-precondition','Saisie rétroactive au-delà de 31 jours : rapprochement nécessaire.');
 return Array.from({length:span+1},(_,i)=>new Date(Date.parse(day)+i*DAY).toISOString().slice(0,10));
}
async function noReports(tx,ref,ids,days,fail){
 for(const day of days)for(const b of ids){if((await tx.get(ref('daily_entries',b+'_'+day))).exists)fail('failed-precondition','Rapport du '+day+' déjà enregistré : rapprochement préalable nécessaire.');}
}
async function noLaterMovements(tx,farm,col,field,value,day,fail,isRelevant,getDay){
 const rows=(await tx.get(farm.collection(col).where(field,'==',value).limit(MAX_MOVEMENTS+1))).docs;
 if(rows.length>MAX_MOVEMENTS)fail('failed-precondition','Historique trop volumineux pour une saisie rétroactive sûre.');
 for(const row of rows){const v=row.data();if(!isRelevant(v))continue;const d=getDay(v);if(!validDay(d)||d>day)fail('failed-precondition','Mouvement ultérieur ou non daté : rapprochement nécessaire.');}
}
async function subject(tx,{farm,ref,ids,day,today,fail}){
 const days=windowDays(day,today,fail);
 await noReports(tx,ref,ids,days,fail);
 for(const b of ids)for(const field of ['buildingId','toBuildingId','fromBuildingId'])await noLaterMovements(tx,farm,'subjects_movements',field,b,day,fail,v=>v.source==='REAL_OPERATION',v=>v.date);
}
async function purchase(tx,{farm,ref,itemId,stock,day,today,fail,note}){
 const days=windowDays(day,today,fail);
 if(typeof note!=='string'||!note.trim())fail('invalid-argument','Motif de saisie rétroactive obligatoire.');
 const layout=(await tx.get(ref('farm_layout','current'))).data();
 if(layout?.locked!==true||!Array.isArray(layout.assignments)||layout.assignments.length!==3||!['P1','P2','PT'].every(k=>layout.assignments.filter(a=>a.code===k).length===1)||new Set(layout.assignments.map(a=>a.buildingId)).size!==3||layout.assignments.some(a=>typeof a.buildingId!=='string'||!a.buildingId||a.buildingId.includes('/')))fail('failed-precondition','Référentiel réel incomplet.');
 await noReports(tx,ref,layout.assignments.map(a=>a.buildingId),days,fail);
 if(stock.lastPurchaseDate!=null){const ms=millis(stock.lastPurchaseDate);if(!Number.isFinite(ms)||civil(ms)>day)fail('failed-precondition','Achat ultérieur : rapprochement nécessaire.');}
 // Daily movements have a business date. Stock adjustments use createdAt in V1.
 await noLaterMovements(tx,farm,'items_movements','itemId',itemId,day,fail,()=>true,v=>{if(v.date!=null)return v.date;const ms=millis(v.createdAt);return Number.isFinite(ms)?civil(ms):null;});
}
module.exports={MAX_DAYS,windowDays,subject,purchase};
