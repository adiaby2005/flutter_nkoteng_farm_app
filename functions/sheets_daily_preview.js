'use strict';
// Read-only preview against TEST API. No PUT, no POST and no production access.
const {layout,probe,spreadsheetId,day,GRID_FIELDS,sheetsHttpError}=require('./sheets_preview');
const {hash}=require('./sheets_daily_projection');
const SHEET='Rapport Journalier';
const scalar=v=>v?.numberValue??v?.stringValue??v?.boolValue??null;
function column(n){let s='';while(n){n--;s=String.fromCharCode(65+n%26)+s;n=Math.floor(n/26);}return s;}
function classify(cell,value){
 const entered=cell?.userEnteredValue,effective=cell?.effectiveValue,before=scalar(effective);
 if(entered?.formulaValue!==undefined)return {before,status:before===value?'FORMULA_MATCH':'FORMULA_CONFLICT'};
 if(effective?.errorValue!==undefined)return {before,status:'CELL_ERROR'};
 if(entered==null&&effective==null)return {before,status:'EMPTY_CANDIDATE'};
 if(scalar(entered)===value&&before===value)return {before,status:'UNCHANGED'};
 return {before,status:'EXISTING_VALUE_REVIEW'};
}
async function preview({url,productionUrl,snapshot,projection,token,fetchImpl=fetch,includeInputKind=false}){
 const id=spreadsheetId(url),prod=spreadsheetId(productionUrl);if(id===prod)throw Error('Copie distincte obligatoire.');
 if(typeof token!=='string'||!token.trim())throw Error('Jeton absent.');
 const expected=layout(snapshot),headers=expected[0].headers;
 const {projectionHash,...p}=projection??{};
 if(hash(p)!==projectionHash||p.sheet!==SHEET||typeof p.date!=='string'||day(p.date)!==p.date||typeof snapshot.provisionalCutoff!=='string'||p.date<=snapshot.provisionalCutoff||!Array.isArray(p.fields)||!p.fields.length||!Array.isArray(p.review))throw Error('Projection ou date invalide.');
 const seen=new Set();for(const {header,value} of p.fields){if(headers.filter(h=>h===header).length!==1||header===headers[0]||seen.has(header)||!(typeof value==='number'&&Number.isFinite(value)||typeof value==='string'&&!value.startsWith('=')&&value.length<=1500))throw Error('Champ non admissible.');seen.add(header);}
 const meta=await probe({url,expected,token,fetchImpl});if(!meta.readyForMapping||!meta.title.endsWith(' - TEST API'))throw Error('Copie ou en-têtes non conformes.');
 const base=`https://sheets.googleapis.com/v4/spreadsheets/${id}`;
 async function grid(range,startRow,startColumn){const params=new URLSearchParams({ranges:range,fields:GRID_FIELDS});let res;try{res=await fetchImpl(base+'?'+params,{method:'GET',headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(25000)});}catch{throw Error('Transport Google Sheets interrompu.');}if(!res.ok)throw await sheetsHttpError(res,'prévisualisation du rapport',token);const b=await res.json(),s=b.sheets?.[0],d=s?.data?.[0];if(b.spreadsheetId!==id||b.properties?.title!==meta.title||b.sheets?.length!==1||s?.properties?.title!==SHEET||s.properties.sheetType!=='GRID'||s.data?.length!==1||(d.startRow??0)!==startRow||(d.startColumn??0)!==startColumn)throw Error('Grille incohérente.');return d.rowData??[];}
 const dates=await grid(`'${SHEET}'!A:A`,0,0);if(dates.length>10000)throw Error('Trop de lignes.');const matches=dates.flatMap((r,i)=>i>0&&day(scalar(r.values?.[0]?.effectiveValue))===p.date?[i+1]:[]);if(matches.length!==1)throw Error('Date absente ou dupliquée.');const row=matches[0];
 const rs=await grid(`'${SHEET}'!A${row}:${column(headers.length)}${row}`,row-1,0);if(rs.length!==1||day(scalar(rs[0].values?.[0]?.effectiveValue))!==p.date)throw Error('Date modifiée.');
 const cells=p.fields.map(({header,value})=>{const i=headers.indexOf(header);const cell=rs[0].values?.[i],entered=cell?.userEnteredValue;const literal=entered!=null&&entered.formulaValue===undefined&&scalar(entered)!==null&&scalar(entered)===scalar(cell?.effectiveValue);return {header,cell:column(i+1)+row,proposed:value,...classify(cell,value),...(includeInputKind?{literal}: {})};});
 const conflicts=cells.filter(c=>!['FORMULA_MATCH','UNCHANGED','EMPTY_CANDIDATE'].includes(c.status)).length;
 return {mode:'TEST_COPY_PREVIEW_ONLY',date:p.date,row,revision:p.revision,projectionHash,cells,review:p.review,conflicts,emptyCandidates:cells.filter(c=>c.status==='EMPTY_CANDIDATE').length,writeAllowed:false};
}
module.exports={preview,classify};
