'use strict';
// Optional read-only API probe. Token received through stdin, not args or disk.
const fs=require('node:fs'),path=require('node:path'),s=require('../functions/sheets_preview');
const snapshot=JSON.parse(fs.readFileSync(path.join(__dirname,'../import_review/NK12A_snapshot_review.json'),'utf8'));
(async()=>{const expected=s.layout(snapshot);if(process.argv[2]==='--local'){
 const preview=s.previewDaily({snapshot,date:'2026-12-15',cutoff:snapshot.provisionalCutoff,values:[{header:'Eau P1 (L)',value:800},{header:'Effectif P1',value:4353},{header:'Ponte P1 (alv)',value:102}]});console.log(JSON.stringify({mode:'SYNTHETIC_PREVIEW',note:'Valeurs fictives pour tester le moteur, ne pas importer.',...preview},null,2));return;}
 if(process.argv.length!==3)throw Error('Usage : node tools/Probe-NK12B.cjs --local ou URL_DE_LA_COPIE (jeton stdin).');
 const token=fs.readFileSync(0,'utf8').trim();const r=await s.probe({url:process.argv[2],expected,token});console.log(JSON.stringify(r,null,2));if(!r.readyForMapping)process.exitCode=2;
})().catch(e=>{console.error(e.message);process.exitCode=1;});
