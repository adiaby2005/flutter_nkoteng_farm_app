'use strict';
const {projectEvent}=require('../functions/sheets_event_projection');
const {layout}=require('../functions/sheets_preview');
const snapshot=require('../import_review/NK12A_snapshot_review.json');
const qty={SMALL:360,MEDIUM:720,LARGE:0,XL:0,BROKEN:30};
const samples={FEED_PURCHASE:{unit:'SAC_50_KG',quantity:20,feedType:'Ponte',supplier:'TEST',totalAmount:300000,closingBags:68},EGG_DISPATCH:{quantities:qty,destination:'TEST'},VET_TREATMENT:{product:'TEST vitamines',quantity:1.5,building:'P1',unit:'L'},WHOLESALE_INVOICE:{quantities:qty,pricePerTray:{SMALL:1500,MEDIUM:1600,LARGE:1700,XL:1800,BROKEN:500},amount:56900,note:'TEST facture'},FARM_RECEIPT:{amount:25000,note:'TEST règlement'},FARM_DISBURSEMENT:{reason:'TEST transport',amount:5000,account:'CASH',beneficiary:'TEST',actor:'TEST'}};
const expected=layout(snapshot);
for(const [kind,data] of Object.entries(samples)){
 const p=projectEvent({source:'REAL_OPERATION',kind,id:'SYNTHETIC_'+kind,date:'2026-12-15',revision:1,data},snapshot.provisionalCutoff);
 const s=expected.find(x=>x.name===p.sheet);console.log(JSON.stringify({synthetic:true,...p,fields:p.fields.map(x=>({...x,header:s.headers[x.column.charCodeAt(0)-65]}))},null,2));
}
console.log('5 feuilles, 6 projections de recette. Aucune ecriture Firebase ou Google Sheets.');
