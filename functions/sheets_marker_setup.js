'use strict';
// TEST API only. No client export, no production credentials.
const {layout,spreadsheetId,sheetsHttpError}=require('./sheets_preview');
const {hash}=require('./sheets_daily_projection');
const {preflight,checkColumn}=require('./sheets_marker_preflight');
const {MARKER}=require('./sheets_event_row_plan');
const col=n=>{let s='';while(n){n--;s=String.fromCharCode(65+n%26)+s;n=Math.floor(n/26);}return s;};
const quote=s=>"'"+s.replaceAll("'","''")+"'";
const fields='spreadsheetId,properties(title),sheets(properties(sheetId,title,sheetType,gridProperties(rowCount,columnCount)),merges,protectedRanges(range,namedRangeId),data(startRow,startColumn,rowData(values(userEnteredValue,effectiveValue,note,dataValidation))))';
function overlaps(r,sheetId,r0,r1,c0,c1){return !r||r.sheetId!==sheetId||(r.startRowIndex??0)<r1&&(r.endRowIndex??Infinity)>r0&&(r.startColumnIndex??0)<c1&&(r.endColumnIndex??Infinity)>c0;}
function blocked(s,r0,r1,c0,c1){const id=s.properties.sheetId;return (s.merges??[]).some(r=>overlaps(r,id,r0,r1,c0,c1))||(s.protectedRanges??[]).some(p=>p.namedRangeId||p.tableId||overlaps(p.range,id,r0,r1,c0,c1));}
function createCopyClient({url,productionUrl,snapshot,token,fetchImpl=fetch}){
 const id=spreadsheetId(url);if(id===spreadsheetId(productionUrl))throw Error('Copie distincte obligatoire.');if(typeof token!=='string'||!token.trim())throw Error('Jeton absent.');
 const expected=layout(snapshot),base=`https://sheets.googleapis.com/v4/spreadsheets/${id}`;
 async function call(path,method='GET',body){const res=await fetchImpl(base+path,{method,headers:{Authorization:'Bearer '+token,...(body?{'Content-Type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{}),redirect:'error',signal:AbortSignal.timeout(25000)});if(!res.ok)throw await sheetsHttpError(res,'recette copie technique',token);const b=await res.json();if(b.spreadsheetId!==id)throw Error('Classeur incohérent.');return b;}
 async function grid(ranges){const q=new URLSearchParams({fields});for(const r of ranges)q.append('ranges',r);const b=await call('?'+q);if(typeof b.properties?.title!=='string'||!b.properties.title.endsWith(' - TEST API'))throw Error('Titre de copie non conforme.');return b;}
 async function inspect(){
  const p=await preflight({url,productionUrl,snapshot,token,fetchImpl});
  const targets=expected.slice(1).map(s=>({...s,column:col(s.headers.length+1)}));
  const b=await grid(targets.map(t=>`${quote(t.name)}!${t.column}:${t.column}`));
  if(b.sheets?.length!==5)throw Error('Grille incomplète.');
  const columns=targets.map(t=>{const found=b.sheets.filter(s=>s.properties?.title===t.name),s=found[0],g=s?.data?.[0],i=t.headers.length,prop=s?.properties,n=prop?.gridProperties?.rowCount;
   if(found.length!==1||prop.sheetType!=='GRID'||!Number.isSafeInteger(prop.sheetId)||!Number.isSafeInteger(n)||n<2||n>10000||prop.gridProperties.columnCount<=i||s.data.length!==1||(g.startRow??0)!==0||(g.startColumn??0)!==i||(g.rowData?.length??0)>n)throw Error('Grille technique non vérifiable : '+t.name);
   const rows=g.rowData??[],state=checkColumn(rows),unsafe=blocked(s,0,n,i,i+1)||rows.some(r=>r.values?.some(c=>c.note!==undefined||c.dataValidation!==undefined));
   if(state.status!==p.columns.find(c=>c.sheet===t.name)?.status)throw Error('Colonne modifiée pendant contrôle.');
   return {sheet:t.name,sheetId:prop.sheetId,column:t.column,rowCount:n,columnCount:prop.gridProperties.columnCount,status:unsafe?'PROTECTED_OR_MERGED_OR_ANNOTATED':state.status,occupied:state.occupied,invalid:state.invalid,duplicates:state.duplicates};
  });
  const pending=columns.filter(c=>c.status==='EMPTY_COLUMN_CANDIDATE'),ready=columns.every(c=>['EMPTY_COLUMN_CANDIDATE','MARKER_PRESENT'].includes(c.status));
  const approvalHash=hash({id,title:b.properties.title,columns});return {mode:'TEST_COPY_MARKER_SETUP',columns,readyForSetup:ready,pending:pending.length,approvalHash,writeAllowed:ready&&pending.length>0};
 }
 async function setup(approvalHash){const before=await inspect();if(!approvalHash)return before;if(!before.readyForSetup)throw Error('Colonnes techniques bloquées.');if(!before.pending)return {...before,result:'ALREADY_PRESENT_NO_WRITE',writtenCells:0};if(before.approvalHash!==approvalHash)throw Error('Empreinte modifiée : refaire la prévisualisation.');const fresh=await inspect();if(fresh.approvalHash!==approvalHash)throw Error('Classeur modifié avant écriture.');const data=fresh.columns.filter(c=>c.status==='EMPTY_COLUMN_CANDIDATE').map(c=>({range:`${quote(c.sheet)}!${c.column}1`,values:[[MARKER]]}));
  const r=await call('/values:batchUpdate','POST',{valueInputOption:'RAW',data});if(r.totalUpdatedCells!==data.length||r.totalUpdatedSheets!==data.length)throw Error('Accusé non conforme : vérifier avant reprise.');const after=await inspect();if(!after.readyForSetup||after.pending!==0)throw Error('Vérification non conforme : contrôler avant reprise.');return {...after,result:'MARKERS_VERIFIED',writtenCells:data.length};
 }
 return {id,expected,inspect,setup,grid,call};
}
module.exports={createCopyClient,blocked,col,quote};
