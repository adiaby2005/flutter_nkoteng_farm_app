'use strict';
// Fixed synthetic trials only; never connected to a Firestore business operation.
const {projectEvent}=require('./sheets_event_projection');
const {hash}=require('./sheets_daily_projection');
const cutoff='2026-12-14',date='2026-12-15';
const fixtures={
 VET1:['VET_TREATMENT',{product:'TEST API — vitamines',quantity:1.5,building:'P1',unit:'L',note:'FICTIF NK12B — ne pas importer'}],
 VET2:['VET_TREATMENT',{product:'TEST API — vitamines',quantity:2,building:'P2',unit:'L',note:'FICTIF NK12B — ne pas importer'}],
 FEED:['FEED_PURCHASE',{unit:'SAC_50_KG',quantity:20,feedType:'TEST API — aliment',supplier:'FICTIF NK12B',totalAmount:300000,closingBags:68}],
 RECEIPT:['FARM_RECEIPT',{amount:25000,note:'TEST API — encaissement fictif NK12B'}],
 EXPENSE:['FARM_DISBURSEMENT',{reason:'TEST API — transport fictif NK12B',amount:5000,account:'CASH',beneficiary:'TEST API',actor:'TEST API'}]
};
function projection(name){if(!Object.hasOwn(fixtures,name))throw Error('Essai inconnu.');const [kind,data]=fixtures[name];return projectEvent({source:'REAL_OPERATION',kind,id:'NK12B_TRIAL_'+name,date,revision:1,data},cutoff);}
async function trial(adapter,name,approvalHash){
 if(approvalHash!==undefined&&typeof approvalHash!=='string'||approvalHash&&!/^[a-f0-9]{64}$/.test(approvalHash))throw Error('Empreinte invalide.');
 const p=projection(name),before=await adapter.read(p,cutoff,{});
 const result={mode:'TEST_COPY_EVENT_ONLY',case:name,synthetic:true,date,sheet:p.sheet,rowKey:p.rowKey,row:before.row,status:before.status,writes:before.writes??[],review:before.review??[],capacity:before.capacity??null,writeAllowed:before.status==='NEW_ROW_CANDIDATE'&&before.writes?.length>0,approvalHash:hash({target:adapter.id,name,projectionHash:p.projectionHash,plan:before})};
 if(!approvalHash)return result;
 if(before.status==='UNCHANGED')return {...result,result:'ALREADY_PRESENT_NO_WRITE',writtenCells:0};
 if(!result.writeAllowed)throw Error('Insertion bloquée : '+before.status);
 if(approvalHash!==result.approvalHash)throw Error('Prévisualisation modifiée : recalculer l’empreinte.');
 // The adapter independently rechecks the row, markers and protections before POST.
 await adapter.write(p,cutoff,{},before);
 const after=await adapter.read(p,cutoff,{});
 if(after.status!=='UNCHANGED'||after.row!==before.row)throw Error('Résultat incertain : vérifier la ligne et son identifiant avant toute nouvelle tentative.');
 return {...result,status:after.status,writeAllowed:false,result:'TEST_EVENT_VERIFIED',writtenCells:before.writes.length};
}
module.exports={trial,projection,cutoff};
