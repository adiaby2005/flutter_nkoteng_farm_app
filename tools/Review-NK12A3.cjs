'use strict';
// Local only: creates an optional checklist, never accepts reconciliation implicitly.
const fs=require('node:fs'),path=require('node:path');const dir=path.join(__dirname,'../import_review');
const snap=JSON.parse(fs.readFileSync(path.join(dir,'NK12A_snapshot_review.json'),'utf8'));
const p=require('../functions/historical_archive').plan(snap);
const rows=snap.sheets.flatMap(s=>s.rows.filter(r=>r.flags.length||['UNDATED_REVIEW','INCOMPLETE_REVIEW'].includes(r.status)).map(r=>({sheet:s.name,row:r.row,date:r.date,status:r.status,flags:r.flags,decision:'PENDING',note:''})));
const review={mode:'REVIEW_ONLY',sourceHash:snap.sha256,manifestHash:p.manifestHash,cutoff:p.manifest.cutoff,rows};
console.log('Lignes à examiner : '+rows.length+' ; archive candidate : '+p.manifest.rowCount+' ; clôture provisoire : '+review.cutoff);
if(process.argv.includes('--write-local')){const out=path.join(dir,'NK12A_reconciliation_review.json');fs.writeFileSync(out,JSON.stringify(review,null,2),{flag:'wx'});console.log('Checklist locale créée : '+out);}
console.log('Aucune décision comptable, aucune écriture Firebase.');
