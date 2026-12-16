'use strict';
const fs=require('node:fs'),path=require('node:path');
const {project}=require('../functions/sheets_daily_projection');
const {previewDaily}=require('../functions/sheets_preview');
const {preview}=require('../functions/sheets_daily_preview');
const snapshot=JSON.parse(fs.readFileSync(path.join(__dirname,'../import_review/NK12A_snapshot_review.json'),'utf8'));
// Explicitly synthetic, not a real report. No writes in either mode.
const q=(SMALL,MEDIUM,LARGE,XL,BROKEN)=>({SMALL,MEDIUM,LARGE,XL,BROKEN});
const fixture={date:'2026-12-15',cutoff:snapshot.provisionalCutoff,revision:1,sourceVersion:'a'.repeat(64),rows:[
 {code:'P1',status:'OK',mortality:0,feedBags:9,waterLiters:800,eggs:q(180,2250,600,13,17),spoiled:0,production:3060},
 {code:'P2',status:'OK',mortality:0,feedBags:10,waterLiters:1000,eggs:q(560,2180,620,16,18),spoiled:0,production:3394},
 {code:'PT',status:'OK',mortality:0,feedBags:3.5,waterLiters:500,eggs:q(130,765,420,12,7),spoiled:0,production:1334}],values:{groups:{P1:{effectif:4353,souche:'Hy-Line',ageDays:301},P2:{effectif:4350,souche:'Hy-Line',ageDays:301},PT:{effectif:1933,souche:'Hy-Line',ageDays:301}},feedClosing:48,eggOut:q(0,0,0,0,60),eggClosing:q(2241,10921,3933,721,51),observations:'SIMULATION — ne pas importer',needs:''}};
(async()=>{const args=process.argv.slice(2),p=project(fixture);let result;if(args.length===1&&args[0]==='--local'){const x=previewDaily({snapshot,date:p.date,cutoff:fixture.cutoff,values:p.fields});result={...x,review:p.review};}else if(args.length===3&&args[0]==='--remote'){result=await preview({url:args[1],productionUrl:args[2],snapshot,projection:p,token:fs.readFileSync(0,'utf8').trim()});}else throw Error('Usage : --local ou --remote URL_COPIE URL_PRODUCTION (jeton par stdin).');
 const counts={};for(const c of result.cells)counts[c.status]=(counts[c.status]??0)+1;console.log(JSON.stringify({...result,synthetic:true,note:'Simulation uniquement, aucune écriture.',counts},null,2));})().catch(e=>{console.error(e.message);process.exitCode=1;});
