'use strict';
// Candidate row identity scheme. No insertion, column creation, or external write here.
const {hash}=require('./sheets_daily_projection');
const {day,layout}=require('./sheets_preview');
const MARKER='NK_SYNC_ID';
const scalar=v=>v?.numberValue??v?.stringValue??v?.boolValue??null;
function planEventRow({snapshot,projection,headers,rows,cutoff,owned={}}){
 const {projectionHash,writeAllowed,...p}=projection??{};
 if(hash(p)!==projectionHash||writeAllowed!==false||!Array.isArray(p.fields)||!Array.isArray(p.review)||! /^[a-f0-9]{64}$/.test(p.rowKey)||!Number.isSafeInteger(p.revision)||p.revision<1||typeof p.date!=='string'||typeof cutoff!=='string'||day(p.date)!==p.date||day(cutoff)!==cutoff||p.date<=cutoff)throw Error('Projection événement invalide.');
 const expected=layout(snapshot).find(s=>s.name===p.sheet);if(!expected||p.sheet==='Rapport Journalier')throw Error('Feuille événement invalide.');
 if(!Array.isArray(headers)||JSON.stringify(headers)!==JSON.stringify([...expected.headers,MARKER]))throw Error('Colonne technique NK_SYNC_ID absente ou en-têtes modifiés.');
 if(!Array.isArray(rows)||rows.length>10000||rows.some((r,i)=>r.row!==i+2||!Array.isArray(r.cells)||r.cells.length>headers.length))throw Error('Grille de lignes non exhaustive ou invalide.');
 const colIndex=c=>{if(typeof c!=='string'||! /^[A-Z]{1,3}$/.test(c))throw Error('Colonne invalide.');return [...c].reduce((n,x)=>n*26+x.charCodeAt(0)-64,0)-1;};
 const marker=expected.headers.length,seen=new Set();
 for(const f of p.fields){const i=colIndex(f.column);if(i<=0||i>=marker||(f.header!=null&&headers[i]!==f.header)||seen.has(i)||!(typeof f.value==='number'&&Number.isFinite(f.value)||typeof f.value==='string'&&!/^\s*=/.test(f.value)))throw Error('Champ événement invalide.');seen.add(i);}
 const matches=rows.filter(r=>scalar(r.cells[marker]?.userEnteredValue)===p.rowKey||scalar(r.cells[marker]?.effectiveValue)===p.rowKey);
 if(matches.length>1)throw Error('Identifiant de ligne dupliqué.');
 if(p.review.length)return {status:'NEEDS_REVIEW',review:p.review,writeAllowed:false};
 if(!matches.length){
  // Never infer an event's identity from a prefilled date or values. Select only a completely blank supplied row.
  if(Object.keys(owned).length)return {status:'MISSING_OWNED_ROW',writeAllowed:false};
  const target=rows.find(r=>r.cells.every(c=>c?.userEnteredValue==null&&c?.effectiveValue==null));
  if(!target)return {status:'NO_EMPTY_ROW',writeAllowed:false};
  return {status:'NEW_ROW_CANDIDATE',row:target.row,rowKey:p.rowKey,fields:p.fields,date:p.date,writeAllowed:false};
 }
 const r=matches[0],m=r.cells[marker],dt=r.cells[0];if(m?.userEnteredValue?.stringValue!==p.rowKey||m?.effectiveValue?.stringValue!==p.rowKey||dt?.userEnteredValue?.formulaValue!==undefined||day(scalar(dt?.effectiveValue))!==p.date)throw Error('Identifiant ou date de ligne incohérent.');
 const writes=[],conflicts=[];for(const f of p.fields){const cell=r.cells[colIndex(f.column)],before=scalar(cell?.effectiveValue);if(cell?.userEnteredValue?.formulaValue!==undefined||cell?.effectiveValue?.errorValue!==undefined){conflicts.push(f.column);continue;}if(before===f.value&&scalar(cell?.userEnteredValue)===f.value)continue;if(Object.hasOwn(owned,f.column)&&owned[f.column]===before&&scalar(cell?.userEnteredValue)===before&&f.value!=='')writes.push(f);else conflicts.push(f.column);}
 return {status:conflicts.length?'NEEDS_REVIEW':writes.length?'UPDATE_CANDIDATE':'UNCHANGED',row:r.row,rowKey:p.rowKey,writes,conflicts,writeAllowed:false};
}
module.exports={planEventRow,MARKER};
