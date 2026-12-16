'use strict';
const test=require('node:test'),assert=require('node:assert/strict');const {context}=require('../sheets_copy_trial');
const names=['Rapport Journalier','Suivi des Stocks Aliments','Suivi des Stocks Oeufs','Vaccins & Traitements','Ventes & Recettes','Dépenses'];
const headers=['Date','Effectif P1','Eau P1 (L)','Ponte P1 (alv)'];
const snapshot={schemaVersion:1,provisionalCutoff:'2026-12-14',sheets:names.map((name,i)=>({name,headers:i?['Date','Valeur']:headers}))};
const id='a'.repeat(30),prod='b'.repeat(30),url=x=>'https://docs.google.com/spreadsheets/d/'+x+'/edit';
function fixture(options={}){let target=options.target??{},puts=0;const title=options.title??'Gestion Ferme - TEST API';const date={effectiveValue:{numberValue:46371}};
 const row=(cells)=>({values:cells});const sheet=(name,data)=>({properties:{title:name,sheetType:'GRID'},data:[data]});const reply=body=>({ok:true,json:async()=>body});
 const fetchImpl=async(u,o)=>{assert.equal(o.redirect,'error');assert(u.startsWith('https://sheets.googleapis.com/'));const parsed=new URL(u);if(o.method==='PUT'){puts++;assert.equal(parsed.searchParams.get('valueInputOption'),'RAW');assert(decodeURIComponent(parsed.pathname).endsWith("/values/'Rapport Journalier'!D3"));assert.deepEqual(JSON.parse(o.body).values,[[102]]);target={userEnteredValue:{numberValue:102},effectiveValue:{numberValue:102}};return reply({spreadsheetId:id,updatedCells:1});}
 assert.equal(o.method,'GET');assert.equal(parsed.searchParams.get('fields'),'spreadsheetId,properties(title),sheets(properties(title,sheetType),data(startRow,startColumn,rowData(values(userEnteredValue,effectiveValue))))');const ranges=parsed.searchParams.getAll('ranges');let sheets;if(ranges.length===6){sheets=snapshot.sheets.map((s,i)=>sheet(s.name,{rowData:[row(s.headers.map((h,j)=>({userEnteredValue:{stringValue:options.badHeader&&i===0&&j===1?'Wrong':h}})))]}));}
 else if(ranges[0].endsWith('!A:A')&&options.gridError)return {ok:false,status:400,json:async()=>({error:{message:'Unable to parse range'}})};
 else if(ranges[0].endsWith('!A:A'))sheets=[sheet(names[0],{rowData:[row([]),row([{effectiveValue:{numberValue:46370}}]),row([date]),...(options.duplicate?[row([date])]:[])]})];
 else {assert.equal(ranges[0],"'Rapport Journalier'!A3:D3");sheets=[sheet(names[0],{startRow:2,rowData:[row([date,{}, {},target])]})];}
 return reply({spreadsheetId:id,properties:{title},sheets});};
 const api=context({url:url(id),productionUrl:url(prod),snapshot,token:'fake',fetchImpl});return {api,get puts(){return puts;},setTarget(v){target=v;}};}
test('NK12B2 : copie distincte obligatoire',()=>assert.throws(()=>context({url:url(id),productionUrl:url(id),snapshot,token:'fake'}),/distincts/));
test('NK12B2 : titre et six en-têtes contrôlés avant écriture',async()=>{for(const options of [{title:'Production'},{badHeader:true}]){const f=fixture(options);await assert.rejects(f.api.preview(),/conformes/);assert.equal(f.puts,0);}});
test('NK12B2 : date trouvée par valeur effective, prévisualisation sans écriture',async()=>{const f=fixture(),p=await f.api.preview();assert.equal(p.cell,'D3');assert.equal(p.status,'EMPTY_CANDIDATE');assert.equal(p.synthetic,true);assert.equal(f.puts,0);});
test('NK12B2 : écriture RAW unique et rejeu sans écriture',async()=>{const f=fixture(),p=await f.api.preview();assert.equal((await f.api.apply(p.approvalHash)).result,'TEST_WRITE_VERIFIED');assert.equal((await f.api.apply(p.approvalHash)).result,'ALREADY_PRESENT_NO_WRITE');assert.equal(f.puts,1);});
test('NK12B2 : formules même vides, valeurs et résultats calculés protégés',async()=>{for(const target of [{userEnteredValue:{formulaValue:'=""'},effectiveValue:{stringValue:''}},{userEnteredValue:{numberValue:20},effectiveValue:{numberValue:20}},{effectiveValue:{numberValue:20}},{userEnteredValue:{stringValue:''}}]){const f=fixture({target});const p=await f.api.preview();assert.equal(p.writeAllowed,false);await assert.rejects(f.api.apply(p.approvalHash),/protégée|conflit/);assert.equal(f.puts,0);}});
test('NK12B2 : conflit après prévisualisation et empreinte erronée bloquent le PUT',async()=>{const f=fixture(),p=await f.api.preview();await assert.rejects(f.api.apply('0'.repeat(64)),/périmée/);f.setTarget({userEnteredValue:{numberValue:20},effectiveValue:{numberValue:20}});await assert.rejects(f.api.apply(p.approvalHash),/conflit/);assert.equal(f.puts,0);});
test('NK12B2 : dates dupliquées bloquent avant écriture',async()=>{const f=fixture({duplicate:true});await assert.rejects(f.api.preview(),/dupliquée/);assert.equal(f.puts,0);});

test('NK12B2A : erreur de grille explicite et aucune écriture',async()=>{const f=fixture({gridError:true});await assert.rejects(f.api.preview(),/HTTP 400.*lecture de la grille.*Unable to parse range/);assert.equal(f.puts,0);});
