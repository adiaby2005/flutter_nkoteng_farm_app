'use strict';
const fs=require('node:fs'),path=require('node:path');
const {createCopyClient}=require('../functions/sheets_marker_setup');
(async()=>{const [url,productionUrl,approvalHash,...extra]=process.argv.slice(2);if(extra.length||!url||!productionUrl||approvalHash&&!/^[a-f0-9]{64}$/.test(approvalHash))throw Error('Arguments invalides.');const snapshot=JSON.parse(fs.readFileSync(path.join(__dirname,'../import_review/NK12A_snapshot_review.json'),'utf8'));const token=fs.readFileSync(0,'utf8').trim();console.log(JSON.stringify(await createCopyClient({url,productionUrl,snapshot,token}).setup(approvalHash),null,2));})().catch(e=>{console.error(e.message);process.exitCode=1;});
