'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const {projectEvent}=require('../sheets_event_projection');
const {project}=require('../sheets_daily_projection');
const {context}=require('../sheets_daily_batch_trial');
const fixture=require('../../tools/NK12B3_test_fixture.cjs');
const cutoff='2026-12-14',date='2026-12-15';
const ev=(kind,data,id='id1',revision=1)=>({source:'REAL_OPERATION',kind,date,id,revision,data});
const vals=p=>Object.fromEntries(p.fields.map(x=>[x.column,x.value]));
const quantities={SMALL:360,MEDIUM:390,LARGE:0,XL:0,BROKEN:31};
test('NK12B3B : achats aliment, unité explicite, stock final non inventé',()=>{
 const data={unit:'SAC_50_KG',quantity:20,feedType:'Ponte',totalAmount:300000};const p=projectEvent(ev('FEED_PURCHASE',data),cutoff);
 assert.equal(p.sheet,'Suivi des Stocks Aliments');assert.deepEqual(vals(p),{B:20,D:'Ponte',F:300000});assert(p.review.includes('STOCK_FINAL_A_DATE_NON_DISPONIBLE'));assert.equal(p.writeAllowed,false);assert.throws(()=>projectEvent(ev('FEED_PURCHASE',{...data,unit:'KG'}),cutoff),/Unité/);
});
test('NK12B3B : sorties, cartons de 12 alvéoles, isolés et colonne K non inventés',()=>{
 const p=projectEvent(ev('EGG_DISPATCH',{quantities,destination:'Test'}),cutoff);assert.equal(vals(p).B,1);assert.equal(vals(p).D,1);assert.equal(vals(p).E,1);assert.equal(vals(p).J,1);assert(!Object.hasOwn(vals(p),'K'));assert(!Object.hasOwn(vals(p),'L'));assert(p.review.includes('OEUFS_ISOLES_BROKEN'));assert(p.review.includes('COLONNE_K_SIGNIFICATION_A_VALIDER'));
});
test('NK12B3B : facture gros séparée des encaissements et conditionnement signalé',()=>{
 const p=projectEvent(ev('WHOLESALE_INVOICE',{quantities,pricePerTray:{SMALL:1000,MEDIUM:1000,LARGE:1000,XL:1000,BROKEN:100},amount:26000,note:'Facture'}),cutoff);assert.equal(vals(p).C,12000);assert.equal(vals(p).L,26000);assert(!Object.hasOwn(vals(p),'D'));assert(!Object.hasOwn(vals(p),'M'));assert(p.review.includes('CONDITIONNEMENT_NON_REPRESENTABLE_MEDIUM'));const r=projectEvent(ev('FARM_RECEIPT',{amount:2000,note:'Règlement'}),cutoff);assert.deepEqual(vals(r),{M:2000,N:'Règlement'});assert.notEqual(p.rowKey,r.rowKey);
});
test('NK12B3B : traitements et décaissements, aucun transfert interne ni détail distributeur',()=>{
 const v=projectEvent(ev('VET_TREATMENT',{product:'Vitamine',quantity:1.5,building:'P1',unit:'L'}),cutoff);assert.equal(vals(v).C,1.5);assert.equal(vals(v).D,'P1 — L');const p=projectEvent(ev('FARM_DISBURSEMENT',{reason:'Transport',amount:2000,account:'MOBILE_MONEY',actor:'Test'}),cutoff);assert.equal(vals(p).D,'Mobile Money');assert(p.review.includes('BENEFICIAIRE_NON_RENSEIGNE'));for(const kind of ['TRANSFER','RETAIL_SALE','OPENING'])assert.throws(()=>projectEvent(ev(kind,{}),cutoff),/non synchronisable/);
});
test('NK12B3B : identifiants stables, versions et refus historique/formation',()=>{
 const d={amount:2000,note:'Règlement'};const a=projectEvent(ev('FARM_RECEIPT',d),cutoff),b=projectEvent(ev('FARM_RECEIPT',{...d,amount:3000},'id1',2),cutoff),c=projectEvent(ev('FARM_RECEIPT',d,'id2'),cutoff);assert.equal(a.rowKey,b.rowKey);assert.notEqual(a.projectionHash,b.projectionHash);assert.notEqual(a.rowKey,c.rowKey);assert.throws(()=>projectEvent({...ev('FARM_RECEIPT',d),source:'FORMATION'},cutoff));assert.throws(()=>projectEvent({...ev('FARM_RECEIPT',d),date:cutoff},cutoff));assert.throws(()=>projectEvent(ev('FARM_RECEIPT',{...d,note:' =HYPERLINK()'}),cutoff));
});
const names=['Rapport Journalier','Suivi des Stocks Aliments','Suivi des Stocks Oeufs','Vaccins & Traitements','Ventes & Recettes','Dépenses'];const id='a'.repeat(30),prod='b'.repeat(30),url=x=>'https://docs.google.com/spreadsheets/d/'+x+'/edit';const projection=project(fixture),headers=['Date',...projection.fields.map(f=>f.header)];const snapshot={schemaVersion:1,provisionalCutoff:cutoff,sheets:names.map((name,i)=>({name,headers:i?['Date','Valeur']:headers}))};
function mock(){const data=new Map(),writes=[];const sheet=(name,d)=>({properties:{title:name,sheetType:'GRID'},data:[d]}),row=values=>({values}),dt={effectiveValue:{numberValue:46371}};let title='Ferme - TEST API';
 const fetchImpl=async(u,o)=>{const parsed=new URL(u);assert.equal(parsed.hostname,'sheets.googleapis.com');assert.equal(o.redirect,'error');if(o.method==='POST'){assert.equal(parsed.pathname,`/v4/spreadsheets/${id}/values:batchUpdate`);const body=JSON.parse(o.body);assert.equal(body.valueInputOption,'RAW');writes.push(body);for(const d of body.data){const cell=d.range.match(/!([A-Z]+)2$/)[1];let col=0;for(const char of cell)col=col*26+char.charCodeAt(0)-64;data.set(col-1,{userEnteredValue:{numberValue:d.values[0][0]},effectiveValue:{numberValue:d.values[0][0]}});}return {ok:true,json:async()=>({spreadsheetId:id,totalUpdatedCells:body.data.length,totalUpdatedSheets:1})};}
 assert.equal(o.method,'GET');const ranges=parsed.searchParams.getAll('ranges');let sheets;if(ranges.length===6)sheets=snapshot.sheets.map(s=>sheet(s.name,{rowData:[row(s.headers.map(h=>({userEnteredValue:{stringValue:h}})))]}));else if(ranges[0].endsWith('!A:A'))sheets=[sheet(names[0],{rowData:[row([]),row([dt])]})];else sheets=[sheet(names[0],{startRow:1,rowData:[row([dt,...headers.slice(1).map((_,i)=>data.get(i+1)??{})])]})];return {ok:true,json:async()=>({spreadsheetId:id,properties:{title},sheets})};};
 return {fetchImpl,writes,data,setTitle:v=>title=v};}
const input=m=>({url:url(id),productionUrl:url(prod),snapshot,projection,token:'fake',fetchImpl:m.fetchImpl});
test('NK12B3C : prévisualisation 5 cellules, RAW groupé et rejeu sans écriture',async()=>{const m=mock(),ctx=context(input(m)),p=await ctx.plan();assert.equal(p.pending,5);assert.equal(p.completeReport,false);assert.equal(m.writes.length,0);const result=await ctx.apply(p.approvalHash);assert.equal(result.result,'TEST_BATCH_VERIFIED');assert.equal(result.writtenCells,5);assert.equal(m.writes[0].data.length,5);assert.deepEqual(m.writes[0].data.map(d=>d.values[0][0]),[13,112,16,44,7]);assert.equal((await ctx.apply(p.approvalHash)).result,'ALREADY_PRESENT_NO_WRITE');assert.equal(m.writes.length,1);});
test('NK12B3C : cellule formule ou valeur différente bloque tout le lot',async()=>{for(const v of [{userEnteredValue:{formulaValue:'=0'},effectiveValue:{numberValue:0}},{userEnteredValue:{numberValue:42},effectiveValue:{numberValue:42}}]){const m=mock(),ctx=context(input(m)),p=await ctx.plan();m.data.set(headers.indexOf('Ponte P1 (œufs)'),v);await assert.rejects(ctx.apply(p.approvalHash),/protégées/);assert.equal(m.writes.length,0);}});
test('NK12B3C : empreinte périmée, copie non distincte ou titre invalide refusés',async()=>{const m=mock(),ctx=context(input(m)),p=await ctx.plan();await assert.rejects(ctx.apply('a'.repeat(64)),/périmée/);m.setTitle('Production');await assert.rejects(ctx.apply(p.approvalHash),/Copie/);assert.throws(()=>context({...input(m),productionUrl:url(id)}),/distincte/);assert.equal(m.writes.length,0);});
test('NK12B3C : seule la projection synthétique prévue peut être essayée',()=>{const m=mock();assert.throws(()=>context({...input(m),projection:{...projection,sourceVersion:'b'.repeat(64)}}),/fictif/);});
