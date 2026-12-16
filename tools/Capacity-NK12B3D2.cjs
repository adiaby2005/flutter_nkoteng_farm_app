'use strict';
const fs=require('node:fs');
const {spreadsheetId}=require('../functions/sheets_preview');
const {copyEventAdapter}=require('../functions/sheets_event_worker');
const {capacityTrial}=require('../functions/sheets_capacity_trial');
(async()=>{const [url,productionUrl,name,approvalHash,...extra]=process.argv.slice(2);if(extra.length||!url||!productionUrl||!name)throw Error('Arguments invalides.');
// Restrict this one-off trial to the two workbook identifiers previously validated.
if(spreadsheetId(url)!=='1AeQy9NJO20XuhUqfhXwR-XH4FdHEX5zyvZqp9YtBzRw'||spreadsheetId(productionUrl)!=='1TOzPda7vre_vhoZxiNb4S_udDijgmO0wQlFRhqdwKDI')throw Error('Destination non autorisée pour cette recette.');
const token=fs.readFileSync(0,'utf8').trim(),snapshot=require('../import_review/NK12A_snapshot_review.json');
console.log(JSON.stringify(await capacityTrial(copyEventAdapter({url,productionUrl,snapshot,token}),name,approvalHash),null,2));
})().catch(e=>{console.error(e.message);process.exitCode=1;});
