'use strict';
// Candidate only. Wire together with central stock cutover; never expose alongside legacy writes.
const {createHash}=require('node:crypto');
const core=require('./business_core');
const eggSuggestion=require('./closure_egg_suggestion');
const farmSuggestion=require('./closure_farm_suggestion');
const {isAdmin}=require('./access_guard');
const GROUPS={P1:['A1','A2'],P2:['B1','B2'],PT:['C']};
const GRADES=['SMALL','MEDIUM','LARGE','XL','BROKEN'];
const LABELS=['P','M','G','GS','C récupérables'];
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
const sum=a=>a.reduce((s,x)=>s+x,0);
const stamp=v=>v?.seconds!=null?`${v.seconds}:${v.nanoseconds??0}`:v instanceof Date?String(v.getTime()):v==null?null:String(v);
module.exports=opts=>{
 const {farm,ref,fail,authorize,execute,integer,str,timestamp}=core(opts);
 const daily=require('./daily_business')({...opts,centralEggStock:true,zoneDailyReport:true});
 const zoneApi=require('./daily_zone_report')(opts);
 const today=()=>new Date((opts.nowMs??Date.now)()+3600000).toISOString().slice(0,10);
 function date(d){const x=d?.date;if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(x)||!Number.isFinite(Date.parse(x))||new Date(x+'T00:00:00Z').toISOString().slice(0,10)!==x||x>today())fail('invalid-argument','Date invalide.');return x;}
 const num=(x,l,max=1000000000)=>integer(x,l,0,max);
 const bags=(x,l)=>{if(typeof x!=='number'||!Number.isFinite(x)||x<0||x>1000000||Math.abs(x*1000-Math.round(x*1000))>1e-6)fail('invalid-argument',l+' : trois décimales maximum.');return Math.round(x*1000)/1000;};
 const text=(x,l,max=500)=>str(x,l,max,true);
 function vector(x,l){return Object.fromEntries(GRADES.map(g=>[g,num(x?.[g],l+' '+g)]));}
 async function read(tx,day,c){
  await authorize(tx,c,['BUILDINGS_READ','DAILY_ENTRIES_READ']);
  const ls=await tx.get(ref('farm_layout','current')),l=ls.exists?ls.data():null;
  if(l?.locked!==true||!Array.isArray(l.assignments)||l.assignments.length!==3||!Object.keys(GROUPS).every(g=>l.assignments.filter(a=>a.code===g).length===1)||new Set(l.assignments.map(a=>a.buildingId)).size!==3)fail('failed-precondition','Initialisez le magasin central et verrouillez le référentiel.');
  const ids=l.assignments.map(a=>a.buildingId);
  await authorize(tx,c,['BUILDINGS_READ','DAILY_ENTRIES_READ'],ids);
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
 function normalize(d){
  const groups=Object.fromEntries(Object.keys(GROUPS).map(k=>{const r=d?.groups?.[k];return [k,{effectif:num(r?.effectif,'Effectif '+k,1000000),souche:str(r?.souche,'Souche '+k,100),ageDays:num(r?.ageDays,'Âge '+k,5000)}];}));
  const p={groups,feedIn:d?.feedIn==null?null:bags(d.feedIn,'Entrées aliment'),feedClosing:bags(d?.feedClosing,'Stock aliment'),eggOut:vector(d?.eggOut,'Sorties'),eggClosing:vector(d?.eggClosing,'Stock magasin'),rodent:num(d?.rodent,'Pertes souris'),otherLoss:num(d?.otherLoss,'Autres pertes'),traysPacks:d?.traysPacks==null?null:num(d.traysPacks,'Paquets alvéoles'),crates:d?.crates==null?null:num(d.crates,'Caisses'),treatment:text(d?.treatment,'Traitements',1500),observations:text(d?.observations,'Observations',1500),needs:text(d?.needs,'Besoins',1500)};
  if(d?.confirmed!==true)fail('invalid-argument','Confirmez les données déclarées à cette date.');return p;
 }
 const fmt=n=>n==null?'Non renseigné':String(n).replace('.',',');const qty=n=>`${Math.floor(n/30)} alv. + ${n%30} oeufs`;
 function document(day,rows,p,revision){
  const totalEggs=Object.fromEntries(GRADES.map(g=>[g,sum(rows.map(r=>r.eggs[g]))]));const spoiled=sum(rows.map(r=>r.spoiled));const production=sum(rows.map(r=>r.production));const effectif=sum(Object.values(p.groups).map(g=>g.effectif));const rate=(n,e)=>e?`${(100*n/e).toFixed(2).replace('.',',')} %`:'Non calculable';
  const table=(title,headers,rows)=>({title,headers,rows});const lines=(title,lines)=>({title,lines});
  return {date:day,revision,source:'Données déclarées à date ; consommations et ponte issues des rapports validés.',sections:[
   table('01 - Souche et âge',['Bâtiment','Souche','Âge'],Object.keys(GROUPS).map(k=>[k,p.groups[k].souche,`${Math.floor(p.groups[k].ageDays/7)} sem. + ${p.groups[k].ageDays%7} j`])),
   table('02 à 05 - Mortalité, effectifs et consommations',['Zone','Mortalité','Aliment (sacs)','Eau (L)'],[...rows.flatMap(r=>r.detail.map(z=>[z.zone,fmt(z.mortality),fmt(z.feedBags),fmt(z.waterLiters)])),['Total',fmt(sum(rows.map(r=>r.mortality))),fmt(sum(rows.map(r=>Math.round(r.feedBags*1000)))/1000),fmt(sum(rows.map(r=>r.waterLiters)))]]),
   table('03 - Effectifs déclarés',['P1','P2','PT','Total'],[[...Object.keys(GROUPS).map(k=>fmt(p.groups[k].effectif)),fmt(effectif)]]),
   lines('06 et 07 - Entrées et stock aliments déclarés',[`Entrées : ${fmt(p.feedIn)} sacs ; stock de clôture : ${fmt(p.feedClosing)} sacs.`]),
   table('08 à 10 - Production et taux de ponte',['Calibre (oeufs)','P1','P2','PT','Total'],[...GRADES.map((g,i)=>[LABELS[i],...rows.map(r=>fmt(r.eggs[g])),fmt(totalEggs[g])]),['Gâtés',...rows.map(r=>fmt(r.spoiled)),fmt(spoiled)],['Total',...rows.map(r=>fmt(r.production)),fmt(production)],['Taux de ponte',...rows.map(r=>rate(r.production,p.groups[r.code].effectif)),rate(production,effectif)]]),
   lines('08 - Production totale',[qty(production)]),
   table('11 à 13 - Sorties et stock magasin déclarés',['Calibre','Sorties (oeufs)','Stock (oeufs)'],[...GRADES.map((g,i)=>[LABELS[i],fmt(p.eggOut[g]),fmt(p.eggClosing[g])]),['Total',fmt(sum(Object.values(p.eggOut))),fmt(sum(Object.values(p.eggClosing)))]]),
   lines('12 - Stock magasin',[qty(sum(Object.values(p.eggClosing)))]),
   lines('14 à 17 - Pertes, traitements, observations, besoins',[`14. Souris : ${p.rodent} ; autres pertes : ${p.otherLoss} oeufs.`,`15. Traitements : ${p.treatment||'Néant déclaré'}.`,`16. Alvéoles : ${fmt(p.traysPacks)} paquets ; caisses : ${fmt(p.crates)}.`,`Observations : ${p.observations||'Néant déclaré'}.`,`17. Besoins : ${p.needs||'Néant déclaré'}.`])
  ]};
 }
 async function suggestion(tx,day,c){const u=(await tx.get(ref('users',c.auth.uid))).data();if(!isAdmin(u,c))return {available:false,reason:'Préremplissage central réservé à l’administrateur.'};return eggSuggestion.read(tx,farm,ref,day,opts.documentId);}
 async function farmPrefill(tx,day,c,s){const u=(await tx.get(ref('users',c.auth.uid))).data();if(!isAdmin(u,c))return {values:{},warnings:['Préremplissage ferme réservé à l’administrateur.'],token:null};return farmSuggestion.read(opts,tx,{farm,ref},s.rows,day);}
 async function state(d,c){const day=date(d);return opts.db.runTransaction(async tx=>{const s=await read(tx,day,c);await authorize(tx,c,['ITEMS_READ'],s.ids);const list=await tx.get(farm.collection('items').orderBy(opts.documentId()).limit(501));if(list.docs.length>500)fail('failed-precondition','Catalogue trop volumineux.');const feeds=list.docs.filter(x=>{const i=x.data();return i.active!==false&&(i.isFeed===true||[i.type,i.category,i.kind].some(v=>['FEED','ALIMENT'].includes(String(v??'').toUpperCase())));}).map(x=>({id:x.id,name:String(x.data().name??x.id)}));const decl=s.declaration;const fresh=s.complete&&decl?.sourceVersion===s.version;const eggPrefill=s.complete&&!decl?await suggestion(tx,day,c):null;const farmPrefillData=s.complete&&!decl?await farmPrefill(tx,day,c,s):null;return {date:day,today:today(),rows:s.rows,complete:s.complete,sourceVersion:s.version,feeds,eggPrefill,farmPrefill:farmPrefillData,declaration:decl?.values??null,declarationRevision:decl?.revision??0,stale:!!decl&&!fresh,report:fresh?document(day,s.rows,decl.values,decl.revision):null};});}
 async function saveGroup(d,c){date(d);const e=d?.sections?.eggs;vector({...e?.goodByGrade,BROKEN:e?.brokenTotalEggs},'Ponte');num(e?.spoiledEggs,'Gâtés');return daily.save(d,c);}
 async function saveDeclaration(d,c){const day=date(d),values=normalize(d?.values),expectedRevision=num(d?.expectedRevision,'Révision'),sourceVersion=str(d?.sourceVersion,'Version source',64),payload={date:day,values,expectedRevision,sourceVersion,requestId:d?.requestId,...(d?.eggSuggestionToken!=null?{eggSuggestionToken:str(d.eggSuggestionToken,'Version du stock',64),eggOverrideReason:text(d.eggOverrideReason??'','Motif de l’écart')}: {}),...(d?.farmSuggestionToken!=null?{farmSuggestionToken:str(d.farmSuggestionToken,'Version des données ferme',64),farmOverrideReason:text(d.farmOverrideReason??'','Motif de l’écart ferme')}: {})};return execute('daily.declaration.save',payload,c,['BUILDINGS_READ','DAILY_ENTRIES_READ','DAILY_ENTRIES_UPDATE'],[],async(tx,actor,key)=>{const s=await read(tx,day,c);await authorize(tx,c,['DAILY_ENTRIES_UPDATE'],s.ids);if(!s.complete)fail('failed-precondition','Les trois rapports doivent être enregistrés.');if(s.version!==sourceVersion||(s.declaration?.revision??0)!==expectedRevision)fail('aborted','Rapport modifié. Actualisez.');let prefill=null;if(payload.eggSuggestionToken!=null){prefill=await suggestion(tx,day,c);if(!prefill.available||prefill.token!==payload.eggSuggestionToken)fail('aborted','Journal central modifié. Actualisez avant de confirmer.');const differs=['eggOut','eggClosing'].some(k=>GRADES.some(g=>values[k][g]!==prefill.values[k][g]))||['rodent','otherLoss'].some(k=>values[k]!==prefill.values[k]);if(differs&&!payload.eggOverrideReason)fail('invalid-argument','Motif obligatoire pour un écart avec le journal central.');}let farmProof=null;if(payload.farmSuggestionToken!=null){farmProof=await farmPrefill(tx,day,c,s);if(!farmProof.token||farmProof.token!==payload.farmSuggestionToken)fail('aborted','Données ferme modifiées. Actualisez avant de confirmer.');if(farmSuggestion.differs(farmProof.values,values)&&!payload.farmOverrideReason)fail('invalid-argument','Motif obligatoire pour un écart avec les données ferme.');}const revision=expectedRevision+1,now=timestamp();const queue=opts.sheetsQueue===true?await require('./sheets_sync_queue')(opts).prepare(tx,{date:day,rows:s.rows,values,revision,sourceVersion}):null;tx.set(ref('daily_report_declarations',day),{date:day,values,revision,sourceVersion,updatedBy:actor,updatedAt:now});tx.create(ref('daily_report_declaration_audit',key),{date:day,before:s.declaration?.values??null,after:values,revision,actor,createdAt:now,...(prefill?{eggPrefill:prefill.values,eggSuggestionToken:prefill.token,eggOverrideReason:payload.eggOverrideReason}: {}),...(farmProof?{farmPrefill:farmProof.values,farmSuggestionToken:farmProof.token,farmOverrideReason:payload.farmOverrideReason}: {})});if(queue)queue();return {revision};});}
 return {state,saveGroup,saveDeclaration,read};
};
