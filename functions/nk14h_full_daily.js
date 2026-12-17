'use strict';
// One-day copy-only pilot. Explicit approval, externally revalidated source. Not a production worker.
const {createHash}=require('node:crypto');
const {isDeepStrictEqual:eq}=require('node:util');
const {COPY,SOURCE,TARGET}=require('./nk14h_pilot_daily');
const NAME='Rapport Journalier', ROW=303, DATE=46372, BASE='https://sheets.googleapis.com/v4/spreadsheets/'+COPY;
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
const col=i=>{let s='';for(i++;i>0;i=Math.floor((i-1)/26))s=String.fromCharCode(65+(i-1)%26)+s;return s;};
const scalar=v=>v?.numberValue??v?.stringValue??v?.boolValue??null;
const val=v=>typeof v==='number'?{numberValue:v}:{stringValue:v};
const T=[['EFFECTIF_P1',4349],['EFFECTIF_P2',4348],['EFFECTIF_PT',1929],['ALIMENT_STOCK',71.5],['OEUFS_STOCK_TOTAL',33706],['OEUFS_CASSES_STOCK',79],['OEUFS_PETITS_STOCK',2926],['OEUFS_MOYENS_STOCK',20642],['OEUFS_GROS_STOCK',9212],['OEUFS_XL_STOCK',847],['ALIMENT_ENTREE',23],['SOURCE_HASH',SOURCE],['DECLARATION_REVISION',1]];
const prefix='NK14_SYNC_';
const L=[[1,'hy-line','Hy-line'],[2,303,302],[10,0,1],[16,1000,800]];
const EMPTY=[[30,0],[33,97],[34,16],[35,688],[36,2],[37,307],[38,2],[39,28],[40,7]];
const F=[[5,4354,0],[6,4349,1],[7,1935,2],[20,25.5,3],[31,null,4]]; // AF depends on already-posted production; old effective value is not fixed.
const fixed=[[8,0],[9,0],[12,9],[13,10],[14,3.5],[17,1000],[18,500]];
const keep=[11,15,19,27,28,29];
const reviewedFormulas={4:"=E302-L302",5:"=F302-I302",6:"=G302-J302",7:"=H302-K302",20:"=U302-P302",31:"=AF302+AB303-AE303"};
const keptFormulas={11:"=I303+J303+K303",15:"=M303+N303+O303",19:"=Q303+R303+S303",27:"=QUOTIENT(AC303;30)",28:"=(V303+X303+Z303)*30+(W303+Y303+AA303)+(AP303+AQ303+AR303)",29:"=AC303/E303"};
const expect=[[4,10626],[5,4349],[6,4348],[7,1929],[11,1],[15,22.5],[19,2300],[20,71.5],[27,266],[28,7990],[29,7990/10626],[31,1123],[32,16]];
const FIELD='spreadsheetId,properties(title),sheets(properties(sheetId,title,sheetType,gridProperties(rowCount,columnCount)),merges,protectedRanges,data(startRow,startColumn,rowData(values(userEnteredValue,effectiveValue,note,dataValidation))) )'.replace(/ /g,'');
function blocked(s,i,row){return [...(s.merges??[]),...(s.protectedRanges??[]).map(p=>p.namedRangeId||p.tableId?null:p.range)].some(r=>!r||r.sheetId!==s.properties.sheetId||((r.startRowIndex??0)<row&&(r.endRowIndex??Infinity)>row-1&&(r.startColumnIndex??0)<=i&&(r.endColumnIndex??Infinity)>i));}
function safe(s,i,row,c){return !blocked(s,i,row)&&c?.note===undefined&&c?.dataValidation===undefined&&!c?.effectiveValue?.errorValue;}
function empty(c){return c?.userEnteredValue==null&&c?.effectiveValue==null;}
function literal(c,v){return eq(c?.userEnteredValue,val(v))&&scalar(c?.effectiveValue)===v;}
function calc(c,v){return typeof c?.userEnteredValue?.formulaValue==='string'&&typeof scalar(c?.effectiveValue)==='number'&&Math.abs(scalar(c.effectiveValue)-v)<1e-9;}
function formulas(start){return [[4,"=SUM(F303:H303)"],...F.map(([i,,k])=>[i,k===4?`=QUOTIENT(${col(start+k)}303;30)`:`=${col(start+k)}303`]),[32,`=MOD(${col(start+4)}303;30)`]];}
async function run({request,schema,credentialFn,fetchImpl=fetch}){
 let posted=false;
 const result=(status,extra={})=>({mode:'COPY_ONLY_FULL_DAILY_PILOT',productionWriteAllowed:false,sourceRevalidation:'EXTERNAL_CLOUD_SHELL_REQUIRED',sourceHash:SOURCE,status,writtenCells:0,...extra});
 if(!request||!['PREVIEW','COMMIT'].includes(request.action)||request.sourceHash!==SOURCE||Object.keys(request).some(k=>!['action','sourceHash','approvalHash'].includes(k))||(request.action==='COMMIT'?!/^[a-f0-9]{64}$/.test(request.approvalHash??''):Object.hasOwn(request,'approvalHash')))return result('INVALID_REQUEST');
 try{
  if(schema?.schemaVersion!==1||schema.sheets?.length!==6||schema.sheets[0].name!==NAME||schema.sheets[0].headers?.length!==46)throw Error('SCHEMA');
  const headers=schema.sheets[0].headers.map(x=>x??null),token=await credentialFn();
  async function get(range){const p=new URLSearchParams({fields:FIELD,ranges:`'${NAME}'!${range}`});const r=await fetchImpl(BASE+'?'+p,{method:'GET',headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(45000)});if(!r.ok)throw Error('GET_'+r.status);const b=await r.json(),s=b.sheets?.[0],g=s?.properties?.gridProperties;if(b.spreadsheetId!==COPY||!b.properties?.title?.endsWith(' - TEST API')||b.sheets?.length!==1||s.properties.title!==NAME||s.properties.sheetType!=='GRID'||!Number.isSafeInteger(s.properties.sheetId)||!Number.isSafeInteger(g?.rowCount)||g.rowCount<ROW||g.rowCount>10000||!Number.isSafeInteger(g.columnCount)||g.columnCount<46||g.columnCount>200||s.data?.length!==1)throw Error('COPY_GRID');return s;}
  function rows(s,start){const g=s.data[0];if((g.startRow??0)!==start||(g.startColumn??0)!==0)throw Error('OFFSET');return g.rowData??[];}
  async function inspect(){const h0=await get('A1:AT1'),g=h0.properties.gridProperties,n=g.columnCount;const [h,d,s]=await Promise.all([get('A1:'+col(n-1)+'1'),get('A2:A'+g.rowCount),get('A303:'+col(n-1)+'303')]);if([h,d,s].some(x=>!eq(x.properties,h0.properties)))throw Error('GRID_CHANGED');const hr=rows(h,0),rr=rows(s,302);if(hr.length!==1||rr.length!==1)throw Error('ROW');const hc=hr[0].values??[],c=rr[0].values??[];if(!eq(headers,Array.from({length:46},(_,i)=>scalar(hc[i]?.userEnteredValue))))throw Error('HEADER');const dates=rows(d,1).flatMap((r,i)=>[DATE,'2026-12-16'].includes(scalar(r.values?.[0]?.effectiveValue))?[i+2]:[]);if(!eq(dates,[ROW])||![DATE,'2026-12-16'].includes(scalar(c[0]?.effectiveValue)))throw Error('DATE');
   if(!TARGET.every(([,i,,v])=>literal(c[i],v))||!calc(c[27],266)||!calc(c[28],7990))throw Error('PONTE_PILOT_NOT_VERIFIED');
   if(!fixed.every(([i,v])=>literal(c[i],v))||![44,45].every(i=>empty(c[i])))throw Error('OTHER_INPUT_CHANGED');
   if(!keep.every(i=>c[i]?.userEnteredValue?.formulaValue===keptFormulas[i]))throw Error("PRESERVED_FORMULA_CHANGED");
   const found=Array.from({length:n},(_,i)=>i).filter(i=>String(scalar(hc[i]?.userEnteredValue)??'').startsWith(prefix));
   if(found.length){const start=found[0],all=found.length===T.length&&T.every(([k,v],j)=>found[j]===start+j&&literal(hc[start+j],prefix+k)&&literal(c[start+j],v));if(!all||!formulas(start).every(([i,f])=>c[i]?.userEnteredValue?.formulaValue===f)||!L.every(([i,,v])=>literal(c[i],v))||!EMPTY.every(([i,v])=>literal(c[i],v)))throw Error('TECH_PARTIAL_OR_CHANGED');return {already:true,start,preserved:keep.map(i=>({index:i,cell:col(i)+ROW,formula:c[i]?.userEnteredValue?.formulaValue})),checks:expect.map(([i,v])=>({cell:col(i)+ROW,expected:v,actual:scalar(c[i]?.effectiveValue),ok:calc(c[i],v)}))};}
   const start=n;if(start+T.length>200)throw Error('GRID_LIMIT');const changes=[];
   const add=(i,v,kind)=>{if(!safe(s,i,ROW,c[i]))throw Error('PROTECTED_'+col(i));changes.push({cell:col(i)+ROW,index:i,before:c[i]?.userEnteredValue??null,effective:scalar(c[i]?.effectiveValue),after:v,kind});};
   for(const [i,old,v] of L){if(!literal(c[i],old))throw Error('EXISTING_CHANGED_'+col(i));add(i,val(v),'REPLACE_REVIEWED_LITERAL');}
   for(const [i,v] of EMPTY){if(!empty(c[i]))throw Error('NOT_EMPTY_'+col(i));add(i,val(v),'FILL_EMPTY');}
   if(!calc(c[4],10638)||c[4]?.userEnteredValue?.formulaValue!==reviewedFormulas[4])throw Error("FORMULA_CHANGED_E");
   for(const [i,old] of F){if(c[i]?.userEnteredValue?.formulaValue!==reviewedFormulas[i]||(old!==null&&!calc(c[i],old)))throw Error('FORMULA_CHANGED_'+col(i));}
   if(!empty(c[32]))throw Error('NOT_EMPTY_AG');
   for(const [i,f] of formulas(start))add(i,{formulaValue:f},i===32?'FILL_FORMULA':'REPLACE_REVIEWED_FORMULA');
   const preserved=keep.map(i=>({index:i,cell:col(i)+ROW,formula:c[i]?.userEnteredValue?.formulaValue}));if(preserved.some(x=>typeof x.formula!=='string'))throw Error('MISSING_PRESERVED_FORMULA');
   for(let j=0;j<T.length;j++){if(blocked(s,start+j,ROW)||blocked(h,start+j,1))throw Error('TECH_PROTECTED');}
   const technical=T.map(([k,v],j)=>({header:prefix+k,column:col(start+j),value:v}));const approvalHash=hash({copy:COPY,source:SOURCE,properties:s.properties,header:hc,row:c,merges:s.merges??[],protectedRanges:s.protectedRanges??[],changes,technical});return {start,sheetId:s.properties.sheetId,changes,technical,preserved,approvalHash};
  }
  const p=await inspect();if(p.already)return result(p.checks.every(c=>c.ok)?'ALREADY_PRESENT_NO_WRITE':'ALREADY_PRESENT_FORMULA_REVIEW',{checks:p.checks});
  const info={row:ROW,changes:p.changes,technical:p.technical,preservedFormulas:p.preserved,approvalHash:p.approvalHash};if(request.action==='PREVIEW')return result('FULL_PREVIEW_READY',info);if(request.approvalHash!==p.approvalHash)return result('APPROVAL_CHANGED');
  const fresh=await inspect();if(fresh.approvalHash!==p.approvalHash)return result('GRID_CHANGED');
  const update=(rowIndex,columnIndex,userEnteredValue)=>({updateCells:{start:{sheetId:p.sheetId,rowIndex,columnIndex},rows:[{values:[{userEnteredValue}]}],fields:'userEnteredValue'}});
  const requests=[{appendDimension:{sheetId:p.sheetId,dimension:'COLUMNS',length:T.length}},...T.flatMap(([k,v],j)=>[update(0,p.start+j,val(prefix+k)),update(302,p.start+j,val(v))]),...p.changes.map(c=>update(302,c.index,c.after)),{updateDimensionProperties:{range:{sheetId:p.sheetId,dimension:'COLUMNS',startIndex:p.start,endIndex:p.start+T.length},properties:{hiddenByUser:true},fields:'hiddenByUser'}}];
  posted=true;const resp=await fetchImpl(BASE+':batchUpdate',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({requests}),redirect:'error',signal:AbortSignal.timeout(45000)});if(!resp.ok)throw Error('POST_'+resp.status);const ack=await resp.json();if(ack.spreadsheetId!==COPY||ack.replies?.length!==requests.length)throw Error('ACK');const after=await inspect();if(!after.already||!eq(after.preserved,p.preserved))throw Error('VERIFY');
  return result(after.checks.every(c=>c.ok)?'FULL_COPY_VERIFIED':'FULL_COPY_FORMULA_REVIEW',{writtenCells:p.changes.length+T.length*2,checks:after.checks});
 }catch(e){return result(posted?'UNCERTAIN_STOP':'READ_FAILED',{reason:String(e.message).slice(0,100),writtenCells:posted?null:0});}
}
function manual(functions){return functions.runWith({serviceAccount:'nk-sheets-write-runtime@nkoteng-farm-app.iam.gserviceaccount.com',timeoutSeconds:540,maxInstances:1,invoker:'private'}).https.onRequest(async(req,res)=>{if(req.method!=='POST')return res.status(405).json({status:'METHOD_NOT_ALLOWED',productionWriteAllowed:false});return res.status(200).json(await run({request:req.body,schema:require('./sheets_schema.json'),credentialFn:require('./sheets_writer_probe').credential}));});}
module.exports={run,manual,T,L,EMPTY,F,expect,col};
