'use strict';
const fs=require('node:fs'),path=require('node:path');
const {context}=require('../functions/sheets_copy_trial');
(async()=>{
 const [copy,production,mode,approval,...extra]=process.argv.slice(2);
 if(extra.length||!copy||!production||!(mode==='--preview'&&!approval||mode==='--apply'&&approval))throw Error('Usage : node tools/Test-NK12B2.cjs URL_COPIE URL_PRODUCTION --preview ou --apply EMPREINTE');
 const snapshot=JSON.parse(fs.readFileSync(path.join(__dirname,'../import_review/NK12A_snapshot_review.json'),'utf8'));
 const t=context({url:copy,productionUrl:production,snapshot,token:fs.readFileSync(0,'utf8').trim()});
 console.log(JSON.stringify(await (mode==='--preview'?t.preview():t.apply(approval)),null,2));
})().catch(e=>{console.error(e.message);process.exitCode=1;});
