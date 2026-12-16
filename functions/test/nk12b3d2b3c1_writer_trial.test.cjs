'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {run,manual,projection}=require('../sheets_writer_trial'),p=require('../sheets_technical_probe'),w=require('../sheets_writer_probe'),schema=require('../sheets_schema.json');
const value=x=>x==null?{}:(()=>{const v=typeof x==='number'?{numberValue:x}:{stringValue:x};return {userEnteredValue:v,effectiveValue:v};})();
function mock({failPost=false,wrongIdentity=false}={}){
 const cells=schema.sheets.map((s,i)=>[[...s.headers.map(value),...(i?[value('NK_SYNC_ID')]:[])]]);let posts=0,calls=0;
 const fetchImpl=async(u,o)=>{calls++;const x=new URL(u);assert.equal(o.redirect,'error');if(x.hostname==='metadata.google.internal')return {ok:true,text:async()=>wrongIdentity?'bad':w.RUNTIME,json:async()=>({access_token:'secret-runtime'})};if(x.hostname==='iamcredentials.googleapis.com'){assert(x.pathname.endsWith(w.WRITER+':generateAccessToken'));assert.deepEqual(JSON.parse(o.body).scope,[w.SCOPE]);return {ok:true,json:async()=>({accessToken:'secret-writer',expireTime:new Date(Date.now()+600000).toISOString()})};}
 assert.equal(x.hostname,'sheets.googleapis.com');assert.equal(o.headers.Authorization,'Bearer secret-writer');
 if(o.method==='POST'){posts++;assert.equal(x.pathname,'/v4/spreadsheets/'+p.COPY+':batchUpdate');const b=JSON.parse(o.body);assert.equal(b.requests.length,4);for(const {updateCells:q} of b.requests){assert.equal(q.start.sheetId,4);const {rowIndex:r,columnIndex:c}=q.start;cells[4][r]??=[];const v=q.rows[0].values[0].userEnteredValue;cells[4][r][c]=value(v.numberValue??v.stringValue);}if(failPost)throw Error('secret-writer');return {ok:true,json:async()=>({spreadsheetId:p.COPY,replies:b.requests.map(()=>({}))})};}
 assert.equal(x.pathname,'/v4/spreadsheets/'+p.COPY);assert.equal(o.method,'GET');const ranges=x.searchParams.getAll('ranges');const sheets=ranges.map(r=>{const i=schema.sheets.findIndex(s=>r.startsWith("'"+s.name+"'!")),s=schema.sheets[i],n=s.headers.length,header=r.endsWith('1'),marker=/!([A-Z]+):\1$/.test(r);assert(i>=0);const rowData=header?[{values:cells[i][0].slice(0,n)}]:marker?cells[i].map(row=>({values:[row[n]??{}]})):cells[i].map(row=>({values:Array.from({length:row.length},(_,j)=>row[j]??{})}));return {properties:{sheetId:i,title:s.name,sheetType:'GRID',gridProperties:{rowCount:1000,columnCount:Math.max(n+1,26)}},data:[{...(marker?{startColumn:n}:{}),rowData}]};});return {ok:true,json:async()=>({spreadsheetId:p.COPY,properties:{title:'Ferme - TEST API'},sheets})};};
 return {fetchImpl,cells,get posts(){return posts;},get calls(){return calls;}};
}
const preview=m=>run({enabled:true,request:{action:'PREVIEW'},fetchImpl:m.fetchImpl});const commit=(m,h)=>run({enabled:true,request:{action:'COMMIT',approvalHash:h},fetchImpl:m.fetchImpl});
test('NK12B3D2B3C1 : désactivé et données métier arbitraires refusées avant accès',async()=>{const m=mock();assert.equal((await run({fetchImpl:m.fetchImpl})).status,'DISABLED');assert.equal((await run({enabled:true,request:{action:'PREVIEW',amount:1},fetchImpl:m.fetchImpl})).status,'INVALID_REQUEST');assert.equal(m.calls,0);});
test('NK12B3D2B3C1 : prévisualisation sans POST, écriture de quatre cellules et rejeu',async()=>{const m=mock(),a=await preview(m);assert.equal(a.status,'PREVIEW_READY');assert.equal(a.writes.length,4);assert.equal(m.posts,0);const b=await commit(m,a.approvalHash);assert.equal(b.status,'TEST_WRITER_VERIFIED');assert.equal(b.writtenCells,4);assert.equal(m.posts,1);assert.equal((await commit(m,a.approvalHash)).status,'ALREADY_PRESENT_NO_WRITE');assert.equal(m.posts,1);assert.equal(m.cells[4][1][19].userEnteredValue.stringValue,projection().rowKey);});
test('NK12B3D2B3C1 : empreinte invalide ou plan déplacé, aucune écriture',async()=>{const m=mock(),a=await preview(m);assert.equal((await commit(m,'0'.repeat(64))).status,'APPROVAL_CHANGED');m.cells[4].push([value(46000)]);assert.equal((await commit(m,a.approvalHash)).status,'APPROVAL_CHANGED');assert.equal(m.posts,0);});
test('NK12B3D2B3C1 : POST incertain jamais déclaré réussi, lecture seule retrouve le marqueur',async()=>{const m=mock({failPost:true}),a=await preview(m),b=await commit(m,a.approvalHash);assert.equal(b.status,'UNCERTAIN_STOP');assert.equal(b.writtenCells,null);assert.equal(m.posts,1);assert.equal((await preview(m)).status,'ALREADY_PRESENT_NO_WRITE');assert.equal(m.posts,1);assert(!JSON.stringify(b).includes('secret'));});
test('NK12B3D2B3C1 : identité invalide et marqueur absent',async()=>{const m=mock({wrongIdentity:true});assert.equal((await preview(m)).status,'IDENTITY_CHECK_FAILED');assert.equal(m.posts,0);const n=mock();n.cells[4][0].pop();assert.equal((await preview(n)).status,'READ_OR_PLAN_FAILED');assert.equal(n.posts,0);});
test('NK12B3D2B3C1 : route HTTP IAM privée, compte dédié, aucun scheduler',()=>{let config;const f=manual({runWith:c=>{config=c;return {https:{onRequest:h=>h}};}});assert.equal(typeof f,'function');assert.deepEqual(config,{serviceAccount:w.RUNTIME,timeoutSeconds:180,maxInstances:1,invoker:'private'});});

test('NK12B3D2B3C2B : adaptateur réel simulé exige quatre valeurs littérales et aucune autre occupation',async()=>{
 const m=mock(),a=await preview(m);assert.equal((await commit(m,a.approvalHash)).status,'TEST_WRITER_VERIFIED');
 const {copyEventAdapter}=require('../sheets_event_worker');
 const {credential}=require('../sheets_writer_probe');
 const token=await credential(m.fetchImpl);
 // Use the already authenticated fixture transport; token only exists inside the mock.
 const adapter=copyEventAdapter({url:'https://docs.google.com/spreadsheets/d/'+p.COPY+'/edit',productionUrl:'https://docs.google.com/spreadsheets/d/'+p.PRODUCTION+'/edit',snapshot:schema,token,fetchImpl:m.fetchImpl});
 const get=()=>adapter.read(projection(),'2026-12-14',{}, {recoveryEvidence:true});
 assert.equal((await get()).evidence.exact,true);
 m.cells[4][1][1]=value(1);assert.equal((await get()).evidence.exact,false);m.cells[4][1][1]={};
 m.cells[4][1][0].userEnteredValue={stringValue:'16/12/2026'};assert.equal((await get()).evidence.exact,false);assert.equal(m.posts,1);
});
