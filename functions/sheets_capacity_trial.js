'use strict';
// Separate, explicitly approved test-copy extension. Never called by a business transaction.
const {hash}=require('./sheets_daily_projection');
const {projection,cutoff}=require('./sheets_event_trial');
async function capacityTrial(adapter,name,approvalHash){
 if(approvalHash!==undefined&&!/^[a-f0-9]{64}$/.test(approvalHash))throw Error('Empreinte invalide.');
 const p=projection(name),report=await adapter.read(p,cutoff,{}),cap=report.capacity??null;
 const eligible=report.status==='NO_EMPTY_ROW'&&cap?.tailRows===0&&cap.rowCount+100<=10000;
 const plan={mode:'TEST_COPY_CAPACITY_ONLY',synthetic:true,case:name,sheet:p.sheet,status:report.status,capacity:cap,extensionAllowed:eligible,approvalHash:hash({id:adapter.id,case:name,projectionHash:p.projectionHash,report})};
 if(!approvalHash)return plan;
 if(!eligible){if(['NEW_ROW_CANDIDATE','UNCHANGED'].includes(report.status))return {...plan,result:'NO_EXTENSION_REQUIRED',addedRows:0};throw Error('Extension interdite : '+report.status);}
 if(approvalHash!==plan.approvalHash)throw Error('Empreinte modifiée.');
 const r=await adapter.extend(p,cutoff,{},report);
 return {...plan,extensionAllowed:false,result:'TEST_EXTENSION_VERIFIED',...r,addedRows:100};
}
module.exports={capacityTrial};
