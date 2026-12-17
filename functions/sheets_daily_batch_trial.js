'use strict';
// Explicit local trial, no production route. Five synthetic input cells only.
const {preview}=require('./sheets_daily_preview');
const {hash}=require('./sheets_daily_projection');
const {spreadsheetId,sheetsHttpError}=require('./sheets_preview');
const target=new Map([['Ponte P1 (œufs)',13],['Ponte P2 (alv)',112],['Ponte P2 (œufs)',16],['Bâtiment PT (alv)',44],['Ponte Bâtiment PT (œufs)',7]]);
function context(input){
 const id=spreadsheetId(input.url),prod=spreadsheetId(input.productionUrl);if(id===prod)throw Error('Copie distincte obligatoire.');
 const p=input.projection;if(p?.date!=='2026-12-15'||p?.sourceVersion!=='a'.repeat(64)||p?.revision!==1||!p.fields?.some(f=>f.header==='Observations'&&f.value==='SIMULATION — ne pas importer')||[...target].some(([h,v])=>p.fields.filter(f=>f.header===h&&f.value===v).length!==1))throw Error('Uniquement le rapport fictif de recette autorisé.');
 const fetchImpl=input.fetchImpl??fetch;
 async function plan(){
  const report=await preview({...input,fetchImpl});const cells=report.cells.filter(c=>target.has(c.header));
  if(cells.length!==target.size)throw Error('Champs de recette incomplets.');
  const blocked=cells.filter(c=>!['EMPTY_CANDIDATE','UNCHANGED'].includes(c.status));
  const pending=cells.filter(c=>c.status==='EMPTY_CANDIDATE');
  const payload={mode:'TEST_COPY_BATCH_ONLY',date:report.date,row:report.row,projectionHash:report.projectionHash,cells,formulaChecks:report.cells.filter(c=>c.status.startsWith('FORMULA_')).map(({header,cell,before,proposed,status})=>({header,cell,before,proposed,status})),otherConflicts:report.cells.filter(c=>!target.has(c.header)&&!['FORMULA_MATCH','UNCHANGED','EMPTY_CANDIDATE'].includes(c.status)).length,review:report.review,synthetic:true,completeReport:false};
  return {...payload,approvalHash:hash({id,prod,payload}),writeAllowed:blocked.length===0&&pending.length>0,blocked:blocked.length,pending:pending.length};
 }
 async function apply(approvalHash){
  if(typeof approvalHash!=='string'||! /^[a-f0-9]{64}$/.test(approvalHash))throw Error('Empreinte requise.');
  const before=await plan();if(before.blocked)throw Error('Cellules de recette protégées ou divergentes.');
  if(!before.pending)return {...before,result:'ALREADY_PRESENT_NO_WRITE'};
  if(!before.writeAllowed||before.approvalHash!==approvalHash)throw Error('Prévisualisation périmée : aucune écriture.');
  const data=before.cells.filter(c=>c.status==='EMPTY_CANDIDATE').map(c=>({range:`'Rapport Journalier'!${c.cell}`,majorDimension:'ROWS',values:[[c.proposed]]}));
  let r;try{r=await fetchImpl(`https://sheets.googleapis.com/v4/spreadsheets/${id}/values:batchUpdate`,{method:'POST',headers:{Authorization:'Bearer '+input.token,'Content-Type':'application/json'},body:JSON.stringify({valueInputOption:'RAW',data}),redirect:'error',signal:AbortSignal.timeout(25000)});}catch{throw Error('Résultat du transport inconnu : refaire la prévisualisation sans répétition automatique.');}
  if(!r.ok)throw await sheetsHttpError(r,'écriture groupée de recette',input.token);
  const response=await r.json();if(response.spreadsheetId!==id||response.totalUpdatedCells!==data.length||response.totalUpdatedSheets!==1)throw Error('Réponse incomplète : examiner la copie avant reprise.');
  const after=await plan();if(after.row!==before.row||after.cells.some(c=>c.status!=='UNCHANGED'))throw Error('Vérification après écriture non conforme : examiner la copie.');
  return {...after,result:'TEST_BATCH_VERIFIED',writtenCells:data.length};
 }
 return {plan,apply};
}
module.exports={context};
