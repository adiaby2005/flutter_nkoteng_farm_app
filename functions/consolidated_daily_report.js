'use strict';
// Candidate read model. Never substitute today's physical stock/effectif for a historical date.
const core=require('./business_core');
const groups=['P1','P2','PT'],grades=['SMALL','MEDIUM','LARGE','XL'];
module.exports=opts=>{
 const {ref,fail,authorize}=core(opts), today=()=>new Date((opts.nowMs??Date.now)()+3600000).toISOString().slice(0,10);
 const sum=(a)=>a.reduce((s,v)=>s+v,0);
 async function read(d,c){const day=d?.date;if(typeof day!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(day)||!Number.isFinite(Date.parse(day))||new Date(day+'T00:00:00Z').toISOString().slice(0,10)!==day||day>today())fail('invalid-argument','Date invalide.');
 return opts.db.runTransaction(async tx=>{await authorize(tx,c,['BUILDINGS_READ','DAILY_ENTRIES_READ']);const snap=await tx.get(ref('farm_layout','current')),l=snap.exists?snap.data():null;
 if(l?.locked!==true||!Array.isArray(l.assignments)||l.assignments.length!==3||!groups.every(g=>l.assignments.filter(a=>a.code===g).length===1)||new Set(l.assignments.map(a=>a.buildingId)).size!==3)fail('failed-precondition','Référentiel réel non verrouillé.');
 await authorize(tx,c,['BUILDINGS_READ','DAILY_ENTRIES_READ'],l.assignments.map(a=>a.buildingId));
 const normalize=require('./daily_zone_report')(opts),rows=[];
 for(const code of groups){const a=l.assignments.find(a=>a.code===code),s=await tx.get(ref('daily_entries',a.buildingId+'_'+day)),v=s.exists?s.data():null;
 if(!v||v.zoneReport?.code!==code||v.eggStockMode!=='CENTRAL_V1'||v.date!==day||v.buildingId!==a.buildingId){rows.push({code,buildingId:a.buildingId,status:'MISSING_OR_LEGACY'});continue;}
 try{const z=normalize.normalize({...v.zoneReport,feedItemId:v.feed?.feedItemId});const egg=v.eggs,good=Object.fromEntries(grades.map(g=>[g,egg?.goodByGrade?.[g]])),numbers=[...Object.values(good),egg?.brokenTotalEggs,egg?.spoiledEggs];
 if(numbers.some(n=>!Number.isSafeInteger(n)||n<0)||z.sections.feed.bags50!==v.feed?.bags50||z.sections.mortality.qty!==v.mortality?.qty||z.sections.water.liters!==v.water?.liters)throw Error('incoherent');
 rows.push({code,buildingId:a.buildingId,status:'OK',zones:z.zones,feedBags:v.feed.bags50,waterLiters:v.water.liters,mortality:v.mortality.qty,goodByGrade:good,brokenRecoverable:egg.brokenTotalEggs,spoiled:egg.spoiledEggs,production:sum(numbers)});
 }catch{rows.push({code,buildingId:a.buildingId,status:'INCONSISTENT'});}}
 const complete=rows.every(r=>r.status==='OK');return {schemaVersion:1,date:day,complete,rows,totals:complete?{mortality:sum(rows.map(r=>r.mortality)),feedBags:sum(rows.map(r=>Math.round(r.feedBags*1000)))/1000,waterLiters:sum(rows.map(r=>r.waterLiters)),goodByGrade:Object.fromEntries(grades.map(g=>[g,sum(rows.map(r=>r.goodByGrade[g]))])),brokenRecoverable:sum(rows.map(r=>r.brokenRecoverable)),spoiled:sum(rows.map(r=>r.spoiled)),production:sum(rows.map(r=>r.production))}:null,notYetAvailable:['effectifs et âge à la date du rapport','entrées et stocks d’aliments à la clôture','sorties et stock magasin à la clôture','traitements et observations consolidés','besoins et consommables'],publishable:false};});}
 return {read};
};
