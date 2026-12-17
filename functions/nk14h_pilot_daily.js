'use strict';
// Temporary private copy-only pilot, restricted to nine numeric cells on 2026-12-16.
const {createHash}=require('node:crypto');
const {isDeepStrictEqual}=require('node:util');
const COPY='1AeQy9NJO20XuhUqfhXwR-XH4FdHEX5zyvZqp9YtBzRw';
const SOURCE='a277929f8ad93bf9b7eef2309b5368460c069e421368261ad793233d801b6c06';
const NAME='Rapport Journalier', ROW=303, DATE=46372;
const BASE='https://sheets.googleapis.com/v4/spreadsheets/'+COPY;
const TARGET=[['V',21,'Ponte P1 (alv)',104],['W',22,'Ponte P1 (œufs)',10],['X',23,'Ponte P2 (alv)',114],['Y',24,'Ponte P2 (œufs)',7],['Z',25,'Bâtiment PT (alv)',47],['AA',26,'Ponte Bâtiment PT (œufs)',10],['AP',41,'P1 Cassés (oeufs)',2],['AQ',42,'P2 Cassés (œufs)',4],['AR',43,'Bâtiment PT cassés (oeufs)',7]];
const FIELD='spreadsheetId,properties(title),sheets(properties(sheetId,title,sheetType,gridProperties(rowCount,columnCount)),merges,protectedRanges,data(startRow,startColumn,rowData(values(userEnteredValue,effectiveValue,note,dataValidation))) )'.replace(/ /g,'');
const scalar=v=>v?.numberValue??v?.stringValue??v?.boolValue??null;
const hash=v=>createHash('sha256').update(JSON.stringify(v)).digest('hex');
const base={mode:'COPY_ONLY_DAILY_PILOT',productionWriteAllowed:false,sourceHash:SOURCE,sourceRevalidation:'EXTERNAL_CLOUD_SHELL_REQUIRED'};
const guard=(s,i)=>[...(s.merges??[]),...(s.protectedRanges??[]).map(p=>p.namedRangeId||p.tableId?null:p.range)].some(r=>!r||r.sheetId!==s.properties.sheetId||((r.startRowIndex??0)<ROW&&(r.endRowIndex??Infinity)>ROW-1&&(r.startColumnIndex??0)<=i&&(r.endColumnIndex??Infinity)>i));
const num=(c)=>c?.effectiveValue?.numberValue??null;
async function run({request,schema,credentialFn,fetchImpl=fetch}){
 let posted=false;
 const result=(status,extra={})=>({...base,status,writtenCells:0,...extra});
 if(!request||!['PREVIEW','COMMIT'].includes(request.action)||request.sourceHash!==SOURCE||Object.keys(request).some(k=>!['action','sourceHash','approvalHash'].includes(k))||(request.action==='COMMIT'?!/^[a-f0-9]{64}$/.test(request.approvalHash??''):Object.hasOwn(request,'approvalHash')))return result('INVALID_REQUEST');
 try{
  if(schema?.schemaVersion!==1||schema.sheets?.length!==6||schema.sheets[0].name!==NAME)throw Error('SCHEMA');
  const headers=schema.sheets[0].headers.map(x=>x??null);if(headers.length!==46||TARGET.some(([,i,h])=>headers[i]!==h))throw Error('SCHEMA');
  const token=await credentialFn();
  async function get(range){const p=new URLSearchParams({fields:FIELD,ranges:`'${NAME}'!${range}`});const r=await fetchImpl(BASE+'?'+p,{method:'GET',headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(45000)});if(!r.ok)throw Error('GET_'+r.status);const b=await r.json();if(b.spreadsheetId!==COPY||!b.properties?.title?.endsWith(' - TEST API')||b.sheets?.length!==1)throw Error('COPY_MISMATCH');const s=b.sheets[0],p2=s.properties;if(p2?.title!==NAME||p2.sheetType!=='GRID'||!Number.isSafeInteger(p2.sheetId)||!Number.isSafeInteger(p2.gridProperties?.rowCount)||p2.gridProperties.rowCount<ROW||p2.gridProperties.rowCount>10000||p2.gridProperties.columnCount<46||s.data?.length!==1)throw Error('GRID_MISMATCH');return s;}
  function rows(s,start){const g=s.data[0];if((g.startRow??0)!==start||(g.startColumn??0)!==0)throw Error('OFFSET');return g.rowData??[];}
  async function inspect(){const h=await get('A1:AT1'),hr=rows(h,0);if(hr.length!==1||!isDeepStrictEqual(headers,Array.from({length:46},(_,i)=>scalar(hr[0].values?.[i]?.userEnteredValue))))throw Error('HEADER_MISMATCH');const n=h.properties.gridProperties.rowCount;
   const [d,s]=await Promise.all([get('A2:A'+n),get('A303:AT303')]);for(const x of [d,s])if(!isDeepStrictEqual(x.properties,h.properties))throw Error('GRID_CHANGED');
   const dates=rows(d,1).flatMap((r,i)=>{const v=scalar(r.values?.[0]?.effectiveValue);return v===DATE||v==='2026-12-16'?[i+2]:[];});if(!isDeepStrictEqual(dates,[ROW]))throw Error('DATE_MISMATCH');
   const rr=rows(s,ROW-1);if(rr.length!==1)throw Error('ROW_MISMATCH');const c=rr[0].values??[];if(scalar(c[0]?.effectiveValue)!==DATE&&scalar(c[0]?.effectiveValue)!=='2026-12-16')throw Error('DATE_MISMATCH');
   // Formula texts are retained in the fingerprint, never overwritten.
   for(const i of [27,28,29])if(typeof c[i]?.userEnteredValue?.formulaValue!=='string')throw Error('FORMULA_MISSING');
   const cells=TARGET.map(([col,i,header,value])=>{const v=c[i]??{};const safe=!guard(s,i)&&v.note===undefined&&v.dataValidation===undefined&&!v.effectiveValue?.errorValue;const empty=v.userEnteredValue==null&&v.effectiveValue==null;const exact=isDeepStrictEqual(v.userEnteredValue,{numberValue:value})&&num(v)===value;return {cell:col+ROW,index:i,header,value,status:safe&&empty?'EMPTY':safe&&exact?'EXACT':'BLOCKED'};});
   const formulas=[27,28,29].map((i,j)=>({cell:['AB303','AC303','AD303'][j],formula:c[i].userEnteredValue.formulaValue,value:num(c[i])}));
   const approvalHash=hash({copy:COPY,sourceHash:SOURCE,properties:s.properties,row:c,merges:s.merges??[],protectedRanges:s.protectedRanges??[],cells});return {sheetId:s.properties.sheetId,cells,formulas,approvalHash};
  }
  const p=await inspect();const info={row:ROW,cells:p.cells,formulas:p.formulas};
  const checks=()=>({production:p.formulas[1].value===7990,alvéoles:p.formulas[0].value===266});
  if(p.cells.some(x=>x.status==='BLOCKED'))return result('CELL_CONFLICT',info);
  if(p.cells.every(x=>x.status==='EXACT'))return result('ALREADY_PRESENT_NO_WRITE',{...info,checks:checks()});
  if(!p.cells.every(x=>x.status==='EMPTY'))return result('PARTIAL_OCCUPATION_REVIEW',info);
  if(request.action==='PREVIEW')return result('PREVIEW_READY',{...info,approvalHash:p.approvalHash});
  if(request.approvalHash!==p.approvalHash)return result('APPROVAL_CHANGED',info);
  const fresh=await inspect();if(fresh.approvalHash!==p.approvalHash)return result('GRID_CHANGED',info);
  const requests=TARGET.map(([,i,,value])=>({updateCells:{start:{sheetId:p.sheetId,rowIndex:ROW-1,columnIndex:i},rows:[{values:[{userEnteredValue:{numberValue:value}}]}],fields:'userEnteredValue'}}));
  posted=true;const r=await fetchImpl(BASE+':batchUpdate',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({requests}),redirect:'error',signal:AbortSignal.timeout(45000)});if(!r.ok)throw Error('POST_'+r.status);const ack=await r.json();if(ack.spreadsheetId!==COPY||ack.replies?.length!==9)throw Error('ACK');
  const after=await inspect();if(!after.cells.every(x=>x.status==='EXACT')||!isDeepStrictEqual(after.formulas.map(x=>x.formula),p.formulas.map(x=>x.formula)))throw Error('VERIFY');
  const verified=after.formulas[1].value===7990&&after.formulas[0].value===266;return result(verified?'COPY_PILOT_VERIFIED':'COPY_PILOT_WRITTEN_FORMULA_REVIEW',{row:ROW,writtenCells:9,formulas:after.formulas,checks:{production:after.formulas[1].value===7990,alvéoles:after.formulas[0].value===266}});
 }catch(e){return result(posted?'UNCERTAIN_STOP':'READ_FAILED',{reason:String(e.message).replace(/[^A-Z0-9_]/g,'').slice(0,80),writtenCells:posted?null:0});}
}
function manual(functions){return functions.runWith({serviceAccount:'nk-sheets-write-runtime@nkoteng-farm-app.iam.gserviceaccount.com',timeoutSeconds:540,maxInstances:1,invoker:'private'}).https.onRequest(async(req,res)=>{if(req.method!=='POST')return res.status(405).json({status:'METHOD_NOT_ALLOWED',productionWriteAllowed:false});const r=await run({request:req.body,schema:require('./sheets_schema.json'),credentialFn:require('./sheets_writer_probe').credential});return res.status(200).json(r);});}
module.exports={run,manual,TARGET,SOURCE,COPY};
