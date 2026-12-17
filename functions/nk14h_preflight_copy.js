'use strict';
const assert=require('node:assert/strict');
const {layout,day}=require('./sheets_preview');
const {hash}=require('./sheets_daily_projection');
const {col,quote}=require('./sheets_marker_setup');
const COPY='1AeQy9NJO20XuhUqfhXwR-XH4FdHEX5zyvZqp9YtBzRw';
const PROD='1TOzPda7vre_vhoZxiNb4S_udDijgmO0wQlFRhqdwKDI';
const {credential,RUNTIME}=require('./sheets_technical_probe');
const PLAN_HASH='e78e1bf4dacf3f9db5f7510516f85645d3a2fd5e24f083c1198b5523767d852b';
const url=id=>`https://docs.google.com/spreadsheets/d/${id}/edit`;
const dates=['2026-12-16','2026-12-17'];
const scalar=c=>c?.numberValue??c?.stringValue??c?.boolValue??null;
const occupied=c=>c?.userEnteredValue!=null||c?.effectiveValue!=null||c?.note!==undefined||c?.dataValidation!==undefined;
function readonly(fetchImpl){return (u,o)=>{const p=new URL(u);if(p.origin!=='https://sheets.googleapis.com'||p.pathname!==`/v4/spreadsheets/${COPY}`||o?.method!=='GET'||o.redirect!=='error'||o.body!==undefined)throw Error('READ_ONLY_COPY_TRANSPORT');return fetchImpl(u,o);};}
function countRows(rs,marker,keys){let last=1;const byDate=Object.fromEntries(dates.map(d=>[d,{marked:0,unmarked:0}]));const matches=Object.fromEntries(keys.map(k=>[k,[]]));for(let i=1;i<rs.length;i++){const cells=rs[i].values??[];if(cells.some(occupied))last=i+1;const d=day(scalar(cells[0]?.effectiveValue));const k=scalar(cells[marker]?.userEnteredValue);if(dates.includes(d))byDate[d][k?'marked':'unmarked']++;if(Object.hasOwn(matches,k))matches[k].push({row:i+1,date:d});}return {lastOccupiedRow:last,byDate,matches};}
function selfTest(plan){const {projectionHash,...p}=plan.daily.projection;assert.equal(hash(p),projectionHash);for(const q of [plan.feed,...plan.receipts]){const {projectionHash,writeAllowed,...p}=q.projection;assert.equal(hash(p),projectionHash);assert.equal(writeAllowed,false);}const r=countRows([{}, {values:[{effectiveValue:{stringValue:'2026-12-16'}},{}]}, {values:[{effectiveValue:{stringValue:'2026-12-17'}},{userEnteredValue:{stringValue:'a'}}]}],1,['a']);assert.equal(r.byDate['2026-12-16'].unmarked,1);assert.equal(r.byDate['2026-12-17'].marked,1);assert.equal(r.matches.a[0].row,3);const guard=readonly(()=>true);assert.throws(()=>guard(`https://sheets.googleapis.com/v4/spreadsheets/${PROD}`,{method:'GET',redirect:'error'}));assert.throws(()=>guard(`https://sheets.googleapis.com/v4/spreadsheets/${COPY}`,{method:'POST',redirect:'error'}));assert.equal(guard(`https://sheets.googleapis.com/v4/spreadsheets/${COPY}?x=1`,{method:'GET',redirect:'error'}),true);}
// Narrow follow-up: only the daily report and the two sheets with date collisions.
// Each request is restricted to the exact copy and to GET, with no full-grid read.
const META_FIELDS='spreadsheetId,properties(title),sheets(properties(sheetId,title,sheetType,gridProperties(rowCount,columnCount)))';
const ROW_FIELDS='spreadsheetId,properties(title),sheets(properties(sheetId,title,sheetType,gridProperties(rowCount,columnCount)),merges,protectedRanges(range,namedRangeId),data(startRow,startColumn,rowData(values(userEnteredValue,effectiveValue,note,dataValidation))) )'.replace(/ /g,'');
const DATE_FIELDS='spreadsheetId,properties(title),sheets(properties(sheetId,title,sheetType,gridProperties(rowCount,columnCount)),data(startRow,startColumn,rowData(values(userEnteredValue,effectiveValue))))';
function info(c){return {value:scalar(c?.effectiveValue),input:scalar(c?.userEnteredValue),formula:c?.userEnteredValue?.formulaValue!==undefined,error:c?.effectiveValue?.errorValue!==undefined,annotated:c?.note!==undefined,validation:c?.dataValidation!==undefined};}
async function run({plan,schema,credentialFn=credential,fetchImpl=fetch}={}){
 if(!plan||hash(plan)!==PLAN_HASH||plan.cutoff!=='2026-12-15')throw Error('PLAN_NOT_APPROVED');
 selfTest(plan);
 const expected=layout({...schema,provisionalCutoff:plan.cutoff});
 const token=await credentialFn(), safe=readonly(fetchImpl), base=`https://sheets.googleapis.com/v4/spreadsheets/${COPY}`;
 async function get(fields,ranges=[],stage='METADATA'){
  const params=new URLSearchParams({fields});for(const r of ranges)params.append('ranges',r);
  let response;try{response=await safe(base+'?'+params,{method:'GET',headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(45000)});}catch(e){throw Error(stage+'_TRANSPORT_'+(e?.name==='TimeoutError'||e?.name==='AbortError'?'TIMEOUT':'ERROR'));}
  if(!response.ok)throw Error(stage+'_HTTP_'+response.status);
  const body=await response.json();if(body.spreadsheetId!==COPY||typeof body.properties?.title!=='string'||!body.properties.title.endsWith(' - TEST API'))throw Error('COPY_ID_OR_TITLE_MISMATCH');return body;
 }
 const meta=await get(META_FIELDS);const names=['Rapport Journalier','Ventes & Recettes','Vaccins & Traitements'];
 const {classify}=require('./sheets_daily_preview');const {blocked}=require('./sheets_marker_setup');
 async function scan(name){
  const match=meta.sheets?.filter(s=>s.properties?.title===name)??[];const m=match[0]?.properties, n=m?.gridProperties?.rowCount, width=m?.gridProperties?.columnCount;
  const headers=expected.find(s=>s.name===name)?.headers;const daily=name===names[0], h=daily?headers:[...headers,'NK_SYNC_ID'];
  if(match.length!==1||m.sheetType!=='GRID'||!Number.isSafeInteger(n)||n<2||n>10000||!Number.isSafeInteger(width)||h.length>width||h.length>100)throw Error('SHEET_LAYOUT_INVALID');
  const targetDates=daily?['2026-12-16']:dates;
  function extract(b,r0,c0){const s=b.sheets?.[0],g=s?.data?.[0];if(b.sheets?.length!==1||s.properties?.sheetId!==m.sheetId||s.properties?.title!==name||s.properties?.gridProperties?.rowCount!==n||s.properties?.gridProperties?.columnCount!==width||s.data?.length!==1||(g.startRow??0)!==r0||(g.startColumn??0)!==c0)throw Error('GRID_CHANGED');return {s,g,rows:g.rowData??[]};}
  const q=quote(name), end=col(h.length);
  const [head,dateGrid]=await Promise.all([get(DATE_FIELDS,[`${q}!A1:${end}1`],'HEADERS'),get(DATE_FIELDS,[`${q}!A2:A${n}`],'DATES')]);
  const hr=extract(head,0,0).rows;if(hr.length!==1||h.some((x,i)=>x!==scalar(hr[0]?.values?.[i]?.userEnteredValue)))throw Error('HEADERS_CHANGED');
  const dr=extract(dateGrid,1,0).rows;if(dr.length>n-1)throw Error('DATE_GRID_TOO_LARGE');
  const found=dr.flatMap((r,i)=>{const d=day(scalar(r.values?.[0]?.effectiveValue));return targetDates.includes(d)?[{row:i+2,date:d}]:[];});
  if(daily&&found.length!==1)return {sheet:name,status:'DATE_MISSING_OR_DUPLICATE',found,writeAllowed:false};
  if(found.length>8)return {sheet:name,status:'TOO_MANY_DATE_ROWS',found,writeAllowed:false};
  const details=await Promise.all(found.map(async({row,date})=>{
   const b=await get(ROW_FIELDS,[`${q}!A${row}:${end}${row}`],'ROW');const {s,rows}=extract(b,row-1,0);if(rows.length!==1||day(scalar(rows[0]?.values?.[0]?.effectiveValue))!==date)throw Error('DATE_CHANGED');const cells=rows[0].values??[];
   if(daily){const result=plan.daily.projection.fields.map(f=>{const i=h.indexOf(f.header);if(i<=0||h.lastIndexOf(f.header)!==i)throw Error('PROJECTION_HEADER_INVALID');const c=cells[i], status=classify(c,f.value).status;return {cell:col(i+1)+row,header:f.header,proposed:f.value,...info(c),status,protected:blocked(s,row-1,row,i,i+1)};});const statuses={};for(const c of result)statuses[c.status]=(statuses[c.status]??0)+1;return {row,date,statuses,review:plan.daily.projection.review,cells:result};}
   return {row,date,marker:info(cells[h.length-1]),cells:h.flatMap((header,i)=>{const c=cells[i];return occupied(c)?[{cell:col(i+1)+row,header,...info(c)}]:[];})};
  }));return {sheet:name,status:'READ_COMPLETE_REVIEW_REQUIRED',rows:details,writeAllowed:false};
 }
 const reports=await Promise.all(names.map(async name=>{try{return await scan(name);}catch(e){return {sheet:name,status:'READ_FAILED',reason:String(e.message).slice(0,100),writeAllowed:false};}}));
 return {status:reports.every(r=>r.status==='READ_COMPLETE_REVIEW_REQUIRED')?'TARGETED_REVIEW_COMPLETE':'TARGETED_REVIEW_INCOMPLETE',writeAllowed:false,productionWriteAllowed:false,reports};
}
// Private IAM HTTP endpoint: fixed plan, exact test copy, GET only.
// No Firestore writes or reads, no schedule, no caller-supplied URL or token.
function manual(functions){return functions.runWith({serviceAccount:RUNTIME,timeoutSeconds:240,maxInstances:1,invoker:'private'}).https.onRequest(async(req,res)=>{
 const base={writeAllowed:false,productionWriteAllowed:false};
 if(req.method!=='POST')return res.status(405).json({...base,status:'METHOD_NOT_ALLOWED'});
 try{
  if(Buffer.isBuffer(req.body)||typeof req.body==='string'){
   if(Buffer.byteLength(req.body)>40000)return res.status(400).json({...base,status:'INVALID_PLAN'});
  }
  const plan=Buffer.isBuffer(req.body)||typeof req.body==='string'?JSON.parse(req.body.toString()):req.body;
  if(!plan||hash(plan)!==PLAN_HASH)return res.status(400).json({...base,status:'PLAN_NOT_APPROVED'});
  const result=await run({plan,schema:require('./sheets_schema.json')});
  return res.status(200).json(result);
 }catch(e){
  // Do not return provider responses, tokens or stack traces on outer failures.
  const known=['RUNTIME_IDENTITY_MISMATCH','RUNTIME_TOKEN_UNAVAILABLE','READER_TOKEN_UNAVAILABLE','PLAN_NOT_APPROVED'];
  return res.status(200).json({...base,status:known.includes(e?.message)?e.message:'PREFLIGHT_FAILED'});
 }
});}
module.exports={run,manual,selfTest,readonly,PLAN_HASH};
