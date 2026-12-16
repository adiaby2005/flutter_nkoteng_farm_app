'use strict';
const assert=require('node:assert/strict');
const p=require('../sheets_technical_probe'),w=require('../sheets_writer_probe'),schema=require('../sheets_schema.json');
const value=x=>x==null?{}:(()=>{const v=typeof x==='number'?{numberValue:x}:{stringValue:x};return {userEnteredValue:v,effectiveValue:v};})();
function mock({failPost=false,wrongIdentity=false}={}){
 const cells=schema.sheets.map((s,i)=>[[...s.headers.map(value),...(i?[value('NK_SYNC_ID')]:[])]]);let posts=0,calls=0;
 const fetchImpl=async(u,o)=>{calls++;const x=new URL(u);assert.equal(o.redirect,'error');if(x.hostname==='metadata.google.internal')return {ok:true,text:async()=>wrongIdentity?'bad':w.RUNTIME,json:async()=>({access_token:'secret-runtime'})};if(x.hostname==='iamcredentials.googleapis.com'){assert(x.pathname.endsWith(w.WRITER+':generateAccessToken'));assert.deepEqual(JSON.parse(o.body).scope,[w.SCOPE]);return {ok:true,json:async()=>({accessToken:'secret-writer',expireTime:new Date(Date.now()+600000).toISOString()})};}
 assert.equal(x.hostname,'sheets.googleapis.com');assert.equal(o.headers.Authorization,'Bearer secret-writer');
 if(o.method==='POST'){posts++;assert.equal(x.pathname,'/v4/spreadsheets/'+p.COPY+':batchUpdate');const b=JSON.parse(o.body);assert.equal(b.requests.length,4);for(const {updateCells:q} of b.requests){assert.equal(q.start.sheetId,4);const {rowIndex:r,columnIndex:c}=q.start;cells[4][r]??=[];const v=q.rows[0].values[0].userEnteredValue;cells[4][r][c]=value(v.numberValue??v.stringValue);}if(failPost)throw Error('secret-writer');return {ok:true,json:async()=>({spreadsheetId:p.COPY,replies:b.requests.map(()=>({}))})};}
 assert.equal(x.pathname,'/v4/spreadsheets/'+p.COPY);assert.equal(o.method,'GET');const ranges=x.searchParams.getAll('ranges');const sheets=ranges.map(r=>{const i=schema.sheets.findIndex(s=>r.startsWith("'"+s.name+"'!")),s=schema.sheets[i],n=s.headers.length,header=r.endsWith('1'),marker=/!([A-Z]+):\1$/.test(r);assert(i>=0);const rowData=header?[{values:cells[i][0].slice(0,n)}]:marker?cells[i].map(row=>({values:[row[n]??{}]})):cells[i].map(row=>({values:Array.from({length:row.length},(_,j)=>row[j]??{})}));return {properties:{sheetId:i,title:s.name,sheetType:'GRID',gridProperties:{rowCount:1000,columnCount:Math.max(n+1,26)}},data:[{...(marker?{startColumn:n}:{}),rowData}]};});return {ok:true,json:async()=>({spreadsheetId:p.COPY,properties:{title:'Ferme - TEST API'},sheets})};};
 return {fetchImpl,cells,get posts(){return posts;},get calls(){return calls;}};
}
module.exports={mock,value};
