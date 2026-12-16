'use strict';
const {layout,probe,spreadsheetId,GRID_FIELDS,sheetsHttpError}=require('./sheets_preview');
const {MARKER}=require('./sheets_event_row_plan');
const col=n=>{let s='';while(n){n--;s=String.fromCharCode(65+n%26)+s;n=Math.floor(n/26);}return s;};
const blank=c=>c?.userEnteredValue==null&&c?.effectiveValue==null;
function checkColumn(rows){
 if(!Array.isArray(rows)||rows.length>10000||rows.some(r=>!r||typeof r!=='object'||(r.values?.length??0)>1))throw Error('Colonne technique non exhaustive.');
 const first=rows[0]?.values?.[0];const header=first?.userEnteredValue?.stringValue===MARKER&&first?.effectiveValue?.stringValue===MARKER;
 let occupied=0,invalid=0;const ids=new Set();let duplicates=0;
 for(const r of rows.slice(1)){const c=r.values?.[0];if(blank(c))continue;occupied++;const k=c?.userEnteredValue?.stringValue;if(typeof k!=='string'||! /^[a-f0-9]{64}$/.test(k)||c?.effectiveValue?.stringValue!==k){invalid++;continue;}if(ids.has(k))duplicates++;ids.add(k);}
 return {status:header?(invalid||duplicates?'EXISTING_MARKER_CONFLICT':'MARKER_PRESENT'):blank(first)&&!occupied?'EMPTY_COLUMN_CANDIDATE':'COLUMN_OCCUPIED',occupied,invalid,duplicates};
}
async function preflight({url,productionUrl,snapshot,token,fetchImpl=fetch}){
 const id=spreadsheetId(url);if(id===spreadsheetId(productionUrl))throw Error('Copie distincte obligatoire.');
 const expected=layout(snapshot),meta=await probe({url,expected,token,fetchImpl});if(!meta.readyForMapping||!meta.title.endsWith(' - TEST API'))throw Error('Copie ou en-têtes non conformes.');
 const targets=expected.slice(1).map(s=>({...s,column:col(s.headers.length+1)}));const params=new URLSearchParams({fields:GRID_FIELDS});for(const t of targets)params.append('ranges',`'${t.name.replaceAll("'","''")}'!${t.column}:${t.column}`);
 const res=await fetchImpl(`https://sheets.googleapis.com/v4/spreadsheets/${id}?${params}`,{method:'GET',headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(25000)});
 if(!res.ok)throw await sheetsHttpError(res,'contrôle colonnes techniques',token);
 const b=await res.json();if(b.spreadsheetId!==id||b.properties?.title!==meta.title||b.sheets?.length!==targets.length)throw Error('Réponse de grille incohérente.');
 const columns=targets.map(t=>{const matches=b.sheets.filter(s=>s.properties?.title===t.name);const s=matches[0],g=s?.data?.[0];if(matches.length!==1||s.properties.sheetType!=='GRID'||s.data?.length!==1||(g.startRow??0)!==0||(g.startColumn??0)!==t.headers.length)throw Error('Colonne technique non vérifiable : '+t.name);return {sheet:t.name,column:t.column,...checkColumn(g.rowData??[])};});
 return {mode:'TEST_COPY_MARKER_PREFLIGHT',columns,readyForSetup:columns.every(c=>['EMPTY_COLUMN_CANDIDATE','MARKER_PRESENT'].includes(c.status)),writeAllowed:false};
}
module.exports={checkColumn,preflight};
