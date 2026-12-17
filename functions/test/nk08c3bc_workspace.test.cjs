'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const retail=require('../retail_business'),wholesale=require('../wholesale_business'),daily=require('../daily_business'),central=require('../central_egg_stock');
class HttpsError extends Error{constructor(code,msg){super(msg);this.code=code;}}
const day='2026-12-14',admin={auth:{uid:'a',token:{auth_time:100}}},depot={auth:{uid:'d',token:{auth_time:100}}},other={auth:{uid:'e',token:{auth_time:100}}},worker={auth:{uid:'w',token:{auth_time:100}}};
const prices={SMALL:2400,MEDIUM:2500,LARGE:2600,XL:2800,BROKEN:600},gross={SMALL:1800,MEDIUM:2000,LARGE:2200,XL:2400,BROKEN:300};
const empty={SMALL:0,MEDIUM:0,LARGE:0,XL:0,BROKEN:0};
function setup(){
 const m=new Map([['users/a',{role:'ADMIN',active:true}],['users/d',{role:'DEPOT',active:true,depotScopeIds:['d1']}],['users/e',{role:'DEPOT',active:true,depotScopeIds:['d2']}],['users/w',{role:'FERMIER',active:true}],['depots/d1',{name:'Distributeur A',active:true}],['depots/d2',{name:'Distributeur B',active:true}],['stocks_eggs/BUILDING_b',{eggsByGrade:{SMALL:300,MEDIUM:100},brokenTotalEggs:10}],['stocks_eggs/DEPOT_d1',{eggsByGrade:{SMALL:30,MEDIUM:30},brokenTotalEggs:0}]]);
 let clock=0,failCommit=false;
 const doc=(col,id)=>({id,key:col+'/'+id});const snap=r=>({id:r.id,ref:r,exists:m.has(r.key),data:()=>structuredClone(m.get(r.key))});
 const query=(name,filters=[],after=null,max=Infinity)=>({query:name,filters,after,max,where:(...f)=>query(name,[...filters,f],after,max),orderBy:()=>query(name,filters,after,max),startAfter:a=>query(name,filters,a,max),limit:l=>query(name,filters,after,l)});
 const col=name=>({doc:id=>doc(name,id),where:(...f)=>query(name,[f]),orderBy:()=>query(name)});
 const db={collection:()=>({doc:()=>({collection:col})}),runTransaction:async fn=>{const writes=[];const tx={get:async r=>{assert.equal(writes.length,0,'reads before writes');if(!r.query)return snap(r);const docs=[...m.keys()].filter(k=>k.startsWith(r.query+'/')).map(k=>snap(doc(r.query,k.slice(r.query.length+1)))).filter(s=>r.filters.every(([field,op,value])=>{const v=field==='__name__'?s.id:s.data()[field];return op==='=='?v===value:op==='>='?v>=value:v<=value;})).sort((a,b)=>a.id.localeCompare(b.id)).filter(s=>!r.after||s.id>r.after).slice(0,r.max);return {docs};},create:(r,p)=>writes.push(()=>{assert(!m.has(r.key));m.set(r.key,structuredClone(p));}),set:(r,p,o)=>writes.push(()=>m.set(r.key,{...(o?.merge?m.get(r.key):{}),...structuredClone(p)})),update:(r,p)=>writes.push(()=>{assert(m.has(r.key));m.set(r.key,{...m.get(r.key),...structuredClone(p)});})};const result=await fn(tx);if(failCommit)throw Error('commit');writes.forEach(w=>w());return result;}};
 const opts={db,HttpsError,timestamp:()=>++clock,farmId:'farm_nkoteng',nowMs:()=>Date.parse(day+'T14:00:00Z'),documentId:()=> '__name__'};
 for(const id of ['b','c','p'])m.set('buildings/'+id,{name:id,capacity:5000});
 m.set('farm_layout/current',{revision:1,locked:false,assignments:[{code:'P1',buildingId:'b'},{code:'P2',buildingId:'c'},{code:'PT',buildingId:'p'}]});
 return {m,opts,workspace:require('../daily_report_workspace')(opts),consolidated:require('../consolidated_daily_report')(opts),r:retail(opts),w:wholesale({...opts,requireCommercialSetup:true,centralEggStock:true}),d:daily({...opts,centralEggStock:true,zoneDailyReport:true}),c:central(opts),fail:()=>{failCommit=true;}};
}
const deny=(p,code)=>assert.rejects(p,e=>e.code===code);
const q=(SMALL=0,MEDIUM=0,LARGE=0,XL=0,BROKEN=0)=>({SMALL,MEDIUM,LARGE,XL,BROKEN});
const opening={mode:'OPENING',date:'2026-12-13',quantities:q(100,100,100,100,10),reason:'Comptage signé',expectedRevision:0,layoutRevision:1,confirmedClosing:true,requestId:'central_open'};
const stock=s=>s.m.get('central_egg_stock/current');
const report=(buildingId='b',small=30,broken=2,spoiled=3,requestId='report')=>({buildingId,date:day,mode:'entry',sections:{eggs:{goodByGrade:{SMALL:small},brokenTotalEggs:broken,spoiledEggs:spoiled}},requestId});
const count=(s,over={})=>({...opening,mode:'COUNT',date:day,expectedRevision:stock(s).revision,requestId:'count',...over});
const loss={date:day,quantities:q(2,0,0,0,1),category:'RODENT',reason:'Constat',requestId:'loss'};
async function ready(s){await s.c.save(opening,admin);await s.r.opening({depotId:'d1',quantities:{SMALL:30,MEDIUM:30},costs:{SMALL:1800,MEDIUM:2000},date:day,note:'Inventaire',requestId:'depot_open'},admin);await s.r.openingDebt({depotId:'d1',balance:0,date:day,note:'Rapprochement',requestId:'debt'},admin);await s.r.saveWholesaleTariff({prices:gross,expectedRevision:0,requestId:'gross'},admin);}
const dispatch={depotId:'d1',goodByGrade:{SMALL:60,MEDIUM:30},brokenOut:3,pricePerTray:gross,tariffRevision:1,date:day,requestId:'dispatch'};

const zones=[{zone:'A1',mortality:2,feedBags:4,waterLiters:400},{zone:'A2',mortality:3,feedBags:5,waterLiters:400}];
const payload=(over={})=>({...report(),zoneReport:{code:'P1',zones,feedItemId:'feed'},...over});
async function init(){const s=setup();s.m.set('items/feed',{name:'Ponte',type:'FEED',active:true});s.m.set('stocks_items/feed',{qtyOnHand:100});s.m.set('building_active_lots/b',{lotId:'lot',active:true});s.m.set('subjects_lots/lot',{buildingId:'b',totalOnHand:4353,totalMortality:0});s.m.set('stocks_subjects/BUILDING_b',{totalOnHand:4353});await s.c.save(opening,admin);return s;}

const decl={confirmed:true,groups:Object.fromEntries(['P1','P2','PT'].map(g=>[g,{effectif:100,souche:'Hy-Line',ageDays:300}])),feedIn:0,feedClosing:91,eggOut:q(),eggClosing:q(130,100,100,100,12),rodent:0,otherLoss:0,traysPacks:30,crates:0,treatment:'Eau simple',observations:'Néant',needs:'Bottes'};
const full=(p)=>({...p,sections:{eggs:{...p.sections.eggs,goodByGrade:{SMALL:p.sections.eggs.goodByGrade.SMALL,MEDIUM:0,LARGE:0,XL:0}}}});
async function all(){const s=await init();await s.workspace.saveGroup(full(payload()),admin);for(const [b,code,zz] of [['c','P2',['B1','B2']],['p','PT',['C']]])await s.workspace.saveGroup(full({...report(b,10,1,2,'r'+b),zoneReport:{code,zones:zz.map(zone=>({zone,mortality:0,feedBags:0,waterLiters:100})),feedItemId:null}}),admin);return s;}
const request=(state,over={})=>({date:day,expectedRevision:state.declarationRevision,sourceVersion:state.sourceVersion,values:decl,requestId:'decl',...over});
test('workspace : état à date et catalogue, pas de données de clôture inventées',async()=>{const s=await init(),r=await s.workspace.state({date:day},admin);assert.equal(r.rows.length,3);assert.equal(r.rows[0].status,'MISSING');assert.equal(r.report,null);assert.deepEqual(r.feeds,[{id:'feed',name:'Ponte'}]);});
test('workspace : permissions et périmètre global',async()=>{const s=await init();await deny(s.workspace.state({date:day},depot),'permission-denied');s.m.get('users/w').buildingScopeIds=['b'];await deny(s.workspace.state({date:day},worker),'permission-denied');});
test('workspace : champs de ponte obligatoires même à zéro',async()=>{const s=await init();await deny(s.workspace.saveGroup(payload(),admin),'invalid-argument');assert.equal(s.m.has('daily_entries/b_'+day),false);});
test('workspace : trois saisies, calculs et publication déclarative sans effets sur stocks',async()=>{const s=await all(),r=await s.workspace.state({date:day},admin);assert(r.complete);assert.equal(r.report,null);const before=structuredClone(stock(s));await s.workspace.saveDeclaration(request(r),admin);await s.workspace.saveDeclaration(request(r),admin);const v=await s.workspace.state({date:day},admin);assert.equal(v.report.revision,1);assert.equal(v.report.sections.length,9);assert.deepEqual(v.report.sections[4].rows[6],['Total','35','13','13','61']);assert.deepEqual(stock(s),before);assert.equal([...s.m.keys()].filter(k=>k.startsWith('daily_report_declaration_audit/')).length,1);});
test('workspace : complément incomplet ou non confirmé refusé',async()=>{const s=await all(),r=await s.workspace.state({date:day},admin);await deny(s.workspace.saveDeclaration(request(r,{values:{...decl,confirmed:false}}),admin),'invalid-argument');await deny(s.workspace.saveDeclaration(request(r,{values:{...decl,feedClosing:null}}),admin),'invalid-argument');});
test('workspace : correction de rapport invalide la clôture et bloque export serveur',async()=>{const s=await all(),r=await s.workspace.state({date:day},admin);await s.workspace.saveDeclaration(request(r),admin);await s.workspace.saveGroup(full(payload({mode:'edit',expectedStamp:r.rows[0].expectedStamp,requestId:'edit',sections:{eggs:{goodByGrade:{SMALL:31},brokenTotalEggs:2,spoiledEggs:3}}})),admin);const newer=await s.workspace.state({date:day},admin);assert(newer.stale);assert.equal(newer.report,null);await deny(s.workspace.saveDeclaration(request(r,{requestId:'stale',expectedRevision:1}),admin),'aborted');await s.workspace.saveDeclaration(request(newer,{requestId:'updated'}),admin);assert.equal((await s.workspace.state({date:day},admin)).report.revision,2);});
test('workspace : rapports partiels, ancien rapport, version concurrente',async()=>{const s=await init();let r=await s.workspace.state({date:day},admin);await deny(s.workspace.saveDeclaration(request(r),admin),'failed-precondition');s.m.set('daily_entries/b_'+day,{buildingId:'b',date:day,eggs:{}});r=await s.workspace.state({date:day},admin);assert.equal(r.rows[0].status,'LEGACY');assert.equal(r.report,null);});
test('workspace : échec transaction de déclaration ne modifie rien',async()=>{const s=await all(),r=await s.workspace.state({date:day},admin),before=structuredClone(s.m);s.fail();await assert.rejects(s.workspace.saveDeclaration(request(r),admin),/commit/);assert.deepEqual(s.m,before);});
test('workspace : adaptateur exposé uniquement via garde LIVE',()=>{const s=setup();const fs=require('node:fs');const src=fs.readFileSync(require('node:path').join(__dirname,'../index.js'),'utf8');for(const n of ['nkDailyWorkspaceState','nkSaveZoneDailyReport','nkSaveDailyDeclaration'])assert(src.includes("exports."+n+"=functions.https.onCall(liveCall('"+n+"'))"));assert(s.workspace);});

test('workspace : données facultatives manquantes signalées et non converties en zéro',async()=>{const s=await all(),r=await s.workspace.state({date:day},admin);await s.workspace.saveDeclaration(request(r,{values:{...decl,feedIn:null,crates:null}}),admin);const v=await s.workspace.state({date:day},admin);assert.equal(v.declaration.feedIn,null);assert.equal(v.declaration.crates,null);assert(v.report.sections[3].lines[0].includes('Non renseigné'));});

test('NK12B3A : déclaration et file transactionnelle, rejeu, correction et source périmée',async()=>{
 const s=await all(),o=s.opts; // options exposed only by test fixture
 s.m.set('commercial_cutover/current',{phase:'LIVE',openingDate:'2026-12-13'});
 const w=require('../daily_report_workspace')({...o,sheetsQueue:true}),q=require('../sheets_sync_queue')(o);
 let v=await w.state({date:day},admin);await w.saveDeclaration(request(v),admin);await w.saveDeclaration(request(v),admin);
 const key='sheets_sync_outbox/DAILY_'+day;assert.equal(s.m.get(key).revision,1);assert.equal((await q.inspect(day,admin,w.read)).status,'READY_FOR_PREVIEW');
 await w.saveGroup(full(payload({mode:'edit',expectedStamp:v.rows[0].expectedStamp,requestId:'edit_queue',sections:{eggs:{SMALL:0,goodByGrade:{SMALL:31},brokenTotalEggs:2,spoiledEggs:3}}})),admin);
 assert.equal((await q.inspect(day,admin,w.read)).status,'STALE_SOURCE');v=await w.state({date:day},admin);await w.saveDeclaration(request(v,{requestId:'new_queue'}),admin);assert.equal(s.m.get(key).revision,2);assert.equal((await q.inspect(day,admin,w.read)).status,'READY_FOR_PREVIEW');await deny(q.inspect(day,worker,w.read),'permission-denied');
});
test('NK12B3A : transaction interrompue ne crée ni déclaration ni file',async()=>{const s=await all();s.m.set('commercial_cutover/current',{phase:'LIVE',openingDate:'2026-12-13'});const w=require('../daily_report_workspace')({...s.opts,sheetsQueue:true});const v=await w.state({date:day},admin),before=structuredClone(s.m);s.fail();await assert.rejects(w.saveDeclaration(request(v),admin),/commit/);assert.deepEqual(s.m,before);});
test('NK12B3A : formation ou clôture exclues de la file',async()=>{const s=await all(),w=require('../daily_report_workspace')({...s.opts,sheetsQueue:true});const v=await w.state({date:day},admin);await deny(w.saveDeclaration(request(v),admin),'failed-precondition');s.m.set('commercial_cutover/current',{phase:'LIVE',openingDate:day});await deny(w.saveDeclaration(request(v),admin),'failed-precondition');assert.equal(s.m.has('sheets_sync_outbox/DAILY_'+day),false);});

test('NK12 final : tableau période avec rapport réel, flux et jour manquant',async()=>{
 const s=await all();s.m.set('commercial_cutover/current',{phase:'LIVE',openingDate:'2026-12-13'});s.m.set('treasury_state/current',{source:'REAL_OPENING',openingDate:'2026-12-13'});
 const v=await s.workspace.state({date:day},admin);await s.workspace.saveDeclaration(request(v),admin);
 const b={CASH:100,MOBILE_MONEY:0,BANK_TRANSFER:0};s.m.set('treasury_journal/a',{type:'OTHER_RECEIPT',date:day,amount:50,account:'CASH',before:b,after:{...b,CASH:150}});
 s.m.set('treasury_journal/b',{type:'EXPENSE',date:day,amount:20,account:'CASH',before:{...b,CASH:150},after:{...b,CASH:130}});
 const h=require('../nk12_reporting')({...s.opts,nowMs:()=>Date.parse('2026-12-15T12:00:00Z')}),before=structuredClone(s.m);
 const r=await h.report({from:day,to:day},admin);assert.equal(r.production.production,61);assert.equal(r.production.complete,true);assert.equal(r.finance.net,30);assert.equal(r.finance.inflow,50);assert.equal(r.finance.outflow,20);assert.equal(r.rows[0].feedBags,9);assert.deepEqual(s.m,before);
 const t=await h.report({from:day,to:'2026-12-15'},admin);assert.equal(t.production.production,null);assert.equal(t.production.completeDays,1);assert.equal(t.rows[1].status,'INCOMPLETE');assert.equal(t.rows[1].production,null);assert.equal(t.production.lastEggClosing,null);assert.equal(t.finance.net,30);
 await deny(h.report({from:day,to:day},worker),'permission-denied');await deny(h.report({from:'2026-12-13',to:day},admin),'failed-precondition');
});
test('NK12 final : diagnostic quotidien sans écriture, source périmée refusée',async()=>{
 const s=await all();s.m.set('commercial_cutover/current',{phase:'LIVE',openingDate:'2026-12-13'});const w=require('../daily_report_workspace')({...s.opts,sheetsQueue:true});const v=await w.state({date:day},admin);await w.saveDeclaration(request(v),admin);
 const h=require('../nk12_source_diagnostic')(s.opts),d={kind:'daily',id:'DAILY_'+day},before=structuredClone(s.m);const r=await h.inspect(d,admin);assert.equal(r.status,'READY_FOR_PREVIEW');assert.equal(r.writeAllowed,false);assert.deepEqual(s.m,before);
 await deny(h.inspect(d,worker),'permission-denied');await deny(h.inspect({kind:'arbitrary',id:'x'},admin),'invalid-argument');
 await w.saveGroup(full(payload({mode:'edit',expectedStamp:v.rows[0].expectedStamp,requestId:'edit_final',sections:{eggs:{goodByGrade:{SMALL:31},brokenTotalEggs:2,spoiledEggs:3}}})),admin);assert.equal((await h.inspect(d,admin)).status,'STALE_SOURCE');
});

test('NK14G1C : préremplissage central, écart motivé, audit et absence de mouvement',async()=>{
 const s=await all(),v=await s.workspace.state({date:day},admin),p=v.eggPrefill;assert(p.available);assert.deepEqual(p.values.eggClosing,stock(s).quantities);const before=structuredClone(stock(s));
 const req=request(v,{eggSuggestionToken:p.token,values:{...decl,...p.values,eggClosing:{...p.values.eggClosing,SMALL:p.values.eggClosing.SMALL+1}},requestId:'prefill'});
 await deny(s.workspace.saveDeclaration(req,admin),'invalid-argument');await s.workspace.saveDeclaration({...req,eggOverrideReason:'Comptage physique à rapprocher'},admin);
 const audit=[...s.m.entries()].find(([k])=>k.startsWith('daily_report_declaration_audit/'))[1];assert.deepEqual(audit.eggPrefill,p.values);assert.equal(audit.eggOverrideReason,'Comptage physique à rapprocher');assert.deepEqual(stock(s),before);assert.equal((await s.workspace.state({date:day},admin)).eggPrefill,null);
});
test('NK14G1C : journal modifié après préremplissage bloque la confirmation',async()=>{
 const s=await all(),v=await s.workspace.state({date:day},admin),p=v.eggPrefill;assert(p.available);await s.c.loss(loss,admin);
 await deny(s.workspace.saveDeclaration(request(v,{eggSuggestionToken:p.token,values:{...decl,...p.values},requestId:'stale_prefill'}),admin),'aborted');assert(!s.m.has('daily_report_declarations/'+day));
});

async function farmReady(){
 const s=await all(),openingDay='2026-12-13',start=new Date(openingDay+'T00:00:00+01:00');
 s.m.set('commercial_cutover/current',{phase:'LIVE',openingDate:openingDay});
 s.m.set('farm_opening_audit/feed',{type:'INPUT_OPENING',date:openingDay,itemId:'feed',afterQuantity:100,createdAt:start});
 Object.assign(s.m.get('items/feed'),{name:'Aliment Ponte 50 kg'});
 Object.assign(s.m.get('stocks_items/feed'),{itemId:'feed',source:'REAL_OPENING',openingDate:openingDay});
 const meta={source:'REAL_OPENING',openingDate:openingDay,buildingId:'b',lotId:'lot',active:true,strain:'Hy-line',startedAt:start,startAgeWeeks:43,startAgeDays:0};
 s.m.set('farm_opening_audit/b',{type:'SUBJECT_OPENING',date:openingDay,buildingId:'b',lotId:'lot',afterCount:4353,createdAt:start});
 Object.assign(s.m.get('building_active_lots/b'),meta);
 Object.assign(s.m.get('subjects_lots/lot'),meta,{initialQty:4353});
 Object.assign(s.m.get('stocks_subjects/BUILDING_b'),{source:'REAL_OPENING',openingDate:openingDay,buildingId:'b'});
 return s;
}
test('NK14G1C2 : préremplissage partiel ferme, justification et audit de clôture',async()=>{
 const s=await farmReady(),v=await s.workspace.state({date:day},admin),p=v.farmPrefill;
 assert.deepEqual(p.values.groups.P1,{effectif:4348,souche:'Hy-line',ageDays:302});assert.equal(p.values.feedClosing,91);assert.equal(p.values.feedIn,0);assert.equal(p.values.groups.P2,undefined);
 const values={...decl,...p.values,groups:{...decl.groups,...p.values.groups},feedClosing:90};const req=request(v,{values,farmSuggestionToken:p.token,requestId:'farm_prefill'});
 await deny(s.workspace.saveDeclaration(req,admin),'invalid-argument');const before=structuredClone(s.m.get('stocks_items/feed'));await s.workspace.saveDeclaration({...req,farmOverrideReason:'Comptage à rapprocher'},admin);
 const audit=[...s.m.entries()].find(([k])=>k.startsWith('daily_report_declaration_audit/'))[1];assert.deepEqual(audit.farmPrefill,p.values);assert.equal(audit.farmOverrideReason,'Comptage à rapprocher');assert.deepEqual(s.m.get('stocks_items/feed'),before);assert.equal((await s.workspace.state({date:day},admin)).farmPrefill,null);
});
test('NK14G1C2 : source intrant modifiée bloque la confirmation',async()=>{
 const s=await farmReady(),v=await s.workspace.state({date:day},admin),p=v.farmPrefill;
 s.m.get('stocks_items/feed').qtyOnHand=90;
 await deny(s.workspace.saveDeclaration(request(v,{values:{...decl,...p.values,groups:{...decl.groups,...p.values.groups}},farmSuggestionToken:p.token,requestId:'farm_stale'}),admin),'aborted');assert(!s.m.has('daily_report_declarations/'+day));
});
