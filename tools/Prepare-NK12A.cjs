'use strict';
// Local only. Does not access Firebase, does not include any credentials.
const fs=require('node:fs'),path=require('node:path'),{plan}=require('../functions/historical_archive');
const dir=path.join(__dirname,'../import_review');
const input=path.join(dir,'NK12A_snapshot_review.json'),output=path.join(dir,'NK12A_archive_plan.json');
const p=plan(JSON.parse(fs.readFileSync(input,'utf8')));
console.log('Archive brute non rapprochée : '+p.manifest.rowCount+' lignes / '+p.batches.length+' lots.');
console.log('Clôture provisoire : '+p.manifest.cutoff+' ; SHA-256 : '+p.manifestHash);
console.log('Exclusions :',p.excluded);
if(process.argv.includes('--write-local')){fs.writeFileSync(output,JSON.stringify(p,null,2),{flag:'wx'});console.log('Plan local créé : '+output);}
console.log('Aucune écriture Firebase. Aucune ligne validée comptablement.');
