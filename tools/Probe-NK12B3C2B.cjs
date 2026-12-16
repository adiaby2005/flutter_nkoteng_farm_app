'use strict';
const fs=require('node:fs'),path=require('node:path');
const {preflight}=require('../functions/sheets_marker_preflight');
(async()=>{const [url,productionUrl,...extra]=process.argv.slice(2);if(extra.length||!url||!productionUrl)throw Error('Deux URL distinctes requises.');const snapshot=JSON.parse(fs.readFileSync(path.join(__dirname,'../import_review/NK12A_snapshot_review.json'),'utf8'));console.log(JSON.stringify(await preflight({url,productionUrl,snapshot,token:fs.readFileSync(0,'utf8').trim()}),null,2));})().catch(e=>{console.error(e.message);process.exitCode=1;});
