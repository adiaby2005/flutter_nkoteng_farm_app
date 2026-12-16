'use strict';
const fs=require('node:fs'),path=require('node:path');
const {project}=require('../functions/sheets_daily_projection');
const {context}=require('../functions/sheets_daily_batch_trial');
const fixture=require('./NK12B3_test_fixture.cjs');
(async()=>{
 const [url,productionUrl,mode,approvalHash,...extra]=process.argv.slice(2);
 if(extra.length||!['--preview','--apply'].includes(mode)||(mode==='--preview'&&approvalHash)||(mode==='--apply'&&!approvalHash))throw Error('Usage : URL_COPIE URL_PRODUCTION --preview | --apply EMPREINTE');
 const snapshot=JSON.parse(fs.readFileSync(path.join(__dirname,'../import_review/NK12A_snapshot_review.json'),'utf8'));
 const ctx=context({url,productionUrl,snapshot,projection:project(fixture),token:fs.readFileSync(0,'utf8').trim()});
 console.log(JSON.stringify(await (mode==='--apply'?ctx.apply(approvalHash):ctx.plan()),null,2));
})().catch(e=>{console.error(e.message);process.exitCode=1;});
