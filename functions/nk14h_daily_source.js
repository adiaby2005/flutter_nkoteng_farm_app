'use strict';
// Internal canonical report reader (read-only), previously validated by NK14H3A.
// Normalization and row/hash construction derived from deployed workspace and farm_layout.
const {project,hash}=require('./sheets_daily_projection');
const GROUPS={P1:['A1','A2'],P2:['B1','B2'],PT:['C']};
const GRADES=['SMALL','MEDIUM','LARGE','XL','BROKEN'];
const sum=a=>a.reduce((s,x)=>s+x,0);
const stamp=v=>v?.seconds!=null?`${v.seconds}:${v.nanoseconds??0}`:v instanceof Date?String(v.getTime()):v==null?null:String(v);
const fail=(_c,m)=>{throw Error(m);};
const integer=(v,label,min=0,max=1000000000)=>{if(!Number.isSafeInteger(v)||v<min||v>max)fail('invalid-argument',label+' invalide.');return v;};
const num=(x,l,max=1000000000)=>integer(x,l,0,max);
const str=(v,label,max=120,optional=false)=>{if(typeof v!=='string'||v.trim().length>max||(!optional&&!v.trim()))fail('invalid-argument',label+' invalide.');return v.trim();};
const id=(v,label='Identifiant')=>{if(typeof v!=='string'||!v.trim()||v.length>128||v.includes('/')||v==='.'||v==='..')fail('invalid-argument',label+' invalide.');return v;};
const ref=(c,i)=>c+'/'+i;
function vector(x,l){return Object.fromEntries(GRADES.map(g=>[g,num(x?.[g],l+' '+g)]));}
function aggregateZones(zones,entries){if(!Array.isArray(zones)||zones.length===0||new Set(zones).size!==zones.length||!Array.isArray(entries)||entries.length!==zones.length)fail('invalid-argument','Toutes les zones doivent être renseignées.');let mortality=0,feedMilli=0,waterLiters=0;const detail=zones.map(zone=>{const found=entries.filter(e=>e?.zone===zone);if(found.length!==1)fail('invalid-argument','Zone manquante ou dupliquée : '+zone);const e=found[0];if(Object.keys(e).some(k=>!['zone','mortality','feedBags','waterLiters'].includes(k)))fail('invalid-argument','Champ non autorisé pour une zone.');const m=integer(e.mortality,'Mortalité',0,1000000),w=integer(e.waterLiters,'Eau',0,100000000);const f=e.feedBags,n=Math.round(f*1000);if(typeof f!=='number'||!Number.isFinite(f)||f<0||f>100000||Math.abs(f*1000-n)>1e-7)fail('invalid-argument','Aliment : trois décimales maximum.');mortality+=m;feedMilli+=n;waterLiters+=w;return {zone,mortality:m,feedBags:n/1000,waterLiters:w};});return {detail,mortality,feedBags:feedMilli/1000,waterLiters};}
const zones={aggregateZones};
function normalize(d){const code=d?.code;if(!Object.hasOwn(GROUPS,code))fail('invalid-argument','Groupe inconnu.');
  const a=zones.aggregateZones(GROUPS[code],d.zones);
  const feedItemId=a.feedBags>0?id(d.feedItemId,'Aliment'):null;
  return {code,zones:a.detail,sections:{feed:{feedItemId,bags50:a.feedBags},water:{mode:'MANUAL',liters:a.waterLiters,note:''},mortality:{qty:a.mortality,cause:str(d.mortalityCause??'','Cause',1000,true),note:str(d.mortalityNote??'','Note',1000,true)}}};
 }
const zoneApi={normalize};
async function read(tx,day){
  const ls=await tx.get(ref('farm_layout','current')),l=ls.exists?ls.data():null;
  if(l?.locked!==true||!Array.isArray(l.assignments)||l.assignments.length!==3||!Object.keys(GROUPS).every(g=>l.assignments.filter(a=>a.code===g).length===1)||new Set(l.assignments.map(a=>a.buildingId)).size!==3)fail('failed-precondition','Initialisez le magasin central et verrouillez le référentiel.');
  const ids=l.assignments.map(a=>id(a.buildingId));if(!Number.isSafeInteger(l.revision)||l.revision<1)throw Error('LAYOUT_REVISION_INVALID');
  const rows=[];
  for(const code of Object.keys(GROUPS)){
   const a=l.assignments.find(x=>x.code===code),s=await tx.get(ref('daily_entries',a.buildingId+'_'+day)),v=s.exists?s.data():null;
   const base={code,buildingId:a.buildingId,zones:GROUPS[code],status:'MISSING',expectedStamp:null};
   if(!v){rows.push(base);continue;}
   if(v.zoneReport?.code!==code||v.eggStockMode!=='CENTRAL_V1'||v.date!==day||v.buildingId!==a.buildingId){rows.push({...base,status:'LEGACY'});continue;}
   try{
    const z=zoneApi.normalize({...v.zoneReport,feedItemId:v.feed?.feedItemId});
    const eggs=vector({...v.eggs?.goodByGrade,BROKEN:v.eggs?.brokenTotalEggs},'Ponte');const spoiled=num(v.eggs?.spoiledEggs,'Gâtés');
    if(z.sections.feed.bags50!==v.feed?.bags50||z.sections.water.liters!==v.water?.liters||z.sections.mortality.qty!==v.mortality?.qty||stamp(v.updatedAt)==null)throw Error('incohérent');
    rows.push({...base,status:'OK',expectedStamp:stamp(v.updatedAt),detail:z.zones,feedItemId:v.feed.feedItemId,feedBags:v.feed.bags50,waterLiters:v.water.liters,mortality:v.mortality.qty,mortalityCause:v.mortality.cause??'',mortalityNote:v.mortality.note??'',eggs,spoiled,production:sum(Object.values(eggs))+spoiled});
   }catch{rows.push({...base,status:'INCONSISTENT'});}
  }
  const complete=rows.every(r=>r.status==='OK');
  const version=hash({date:day,layoutRevision:l.revision,rows});
  const cs=await tx.get(ref('daily_report_declarations',day)),declaration=cs.exists?cs.data():null;
  return {ids,rows,complete,version,declaration};
 }

module.exports={read};
