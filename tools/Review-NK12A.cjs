'use strict';
// Lecture seule. Aucun SDK Firebase, aucun réseau, aucune écriture.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const file=path.join(__dirname,'../import_review/NK12A_snapshot_review.json');
const data=JSON.parse(fs.readFileSync(file,'utf8'));
const names=['Rapport Journalier','Suivi des Stocks Aliments','Suivi des Stocks Oeufs','Vaccins & Traitements','Ventes & Recettes','Dépenses'];
if(data.schemaVersion!==1||data.mode!=='REVIEW_ONLY'||!Array.isArray(data.sheets)||JSON.stringify(data.sheets.map(s=>s.name))!==JSON.stringify(names))throw Error('Format inattendu');
if(process.argv[2]){const actual=crypto.createHash('sha256').update(fs.readFileSync(process.argv[2])).digest('hex');if(actual!==data.sha256)throw Error('Classeur différent de la source du diagnostic. Nouvelle extraction requise.');console.log('Empreinte source vérifiée.');}
const allowed=new Set(['CANDIDATE_REVIEW','AFTER_CUTOFF','UNDATED_REVIEW','TEMPLATE','INCOMPLETE_REVIEW']);let total=0;
console.log('Clôture provisoire : '+data.provisionalCutoff+' — consultation seulement.');
for(const s of data.sheets){const seen=new Set(),counts={},flags={};for(const r of s.rows){if(!Number.isSafeInteger(r.row)||r.row<2||seen.has(r.row)||!allowed.has(r.status)||!Array.isArray(r.values)||r.values.length!==s.headers.length||!Array.isArray(r.flags))throw Error('Ligne incohérente : '+s.name+' / '+r.row);seen.add(r.row);if(r.status==='CANDIDATE_REVIEW'&&(!r.date||r.date>data.provisionalCutoff))throw Error('Date candidate hors période');counts[r.status]=(counts[r.status]??0)+1;for(const flag of r.flags)flags[flag]=(flags[flag]??0)+1;}
for(const k of new Set([...Object.keys(counts),...Object.keys(s.counts)]))if(counts[k]!==s.counts[k])throw Error('Comptage différent : '+s.name);total+=counts.CANDIDATE_REVIEW??0;console.log(s.name,counts,flags);}
console.log('Lignes candidates à vérifier : '+total);console.log('Rapprochements possibles achats/dépenses : '+data.possiblePurchaseExpenseMatches.length);console.log('Aucune écriture Firebase. Aucune importation autorisée.');
