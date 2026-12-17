'use strict';
// NK09C.2C.3A: circuit réel distinct. Aucune transition de phase ni suppression.
const core=require('./business_core');
const {usable}=require('./access_guard');
const crypto=require('node:crypto');
const READ=['BUILDINGS_READ','BUILDING_ACTIVE_LOTS_READ','SUBJECTS_LOTS_READ','STOCKS_SUBJECTS_READ'];
const WRITE=['BUILDING_ACTIVE_LOTS_UPDATE','SUBJECTS_LOTS_UPDATE','STOCKS_SUBJECTS_UPDATE','SUBJECTS_MOVEMENTS_CREATE'];
const REAL=new Set(['REAL_OPENING','REAL_OPERATION']);
module.exports=opts=>{
 const {db,nowMs=Date.now}=opts;
 const {farm,ref,users,uid,id,str,integer,required,fail,authorize,execute,timestamp}=core(opts);
 const today=()=>new Date(nowMs()+3600000).toISOString().slice(0,10);
 async function context(tx,c){
  const actor=uid(c),p=(await tx.get(users.doc(actor))).data();
  if(!usable(p,c)||!['ADMIN','FERMIER','VETERINAIRE'].includes(p.role))fail('permission-denied','Accès aux volailles de la ferme interdit.');
  const phase=(await tx.get(ref('commercial_cutover','current'))).data();
  if(phase?.phase!=='LIVE'||typeof phase.openingDate!=='string')fail('failed-precondition','Exploitation réelle non activée.');
  const layout=(await tx.get(ref('farm_layout','current'))).data(),opening=(await tx.get(ref('farm_real_opening','current'))).data();
  if(layout?.locked!==true||opening?.openingDate!==phase.openingDate||opening.layoutRevision!==layout.revision||!Array.isArray(layout.assignments)||layout.assignments.length!==3||new Set(layout.assignments.map(a=>a.buildingId)).size!==3||!['P1','P2','PT'].every(k=>layout.assignments.some(a=>a.code===k)))fail('failed-precondition','Référentiel ou ouverture réelle incohérent.');
  return {p,phase,layout};
 }
 const ms=v=>v instanceof Date?v.getTime():v?.toMillis?.()??null;
 async function load(tx,b){
  const bd=required(await tx.get(ref('buildings',b)),'Bâtiment');
  if(bd.active===false||bd.deletedAt!=null||!Number.isSafeInteger(bd.capacity)||bd.capacity<1)fail('failed-precondition','Bâtiment inactif ou capacité invalide.');
  const ar=ref('building_active_lots',b),sr=ref('stocks_subjects','BUILDING_'+b),a=required(await tx.get(ar),'Pointeur lot réel'),s=required(await tx.get(sr),'Stock réel');
  const n=s.totalOnHand;
  if(!REAL.has(a.source)||!REAL.has(s.source)||a.buildingId!==b||s.buildingId!==b||!Number.isSafeInteger(n)||n<0||n>bd.capacity)fail('failed-precondition','Stock ou pointeur réel incohérent.');
  const lid=id(a.lotId,'Lot'),lr=ref('subjects_lots',lid),l=required(await tx.get(lr),'Lot réel');
  if(!REAL.has(l.source)||l.buildingId!==b||l.totalOnHand!==n||typeof a.active!=='boolean'||a.active!==l.active||(!a.active&&n!==0)||a.strain!==l.strain||a.startAgeWeeks!==l.startAgeWeeks||a.startAgeDays!==l.startAgeDays||ms(a.startedAt)!==ms(l.startedAt))fail('failed-precondition','Lot et stock incohérents.');
  if(!Number.isSafeInteger(ms(a.startedAt))||typeof a.strain!=='string'||!Number.isSafeInteger(a.startAgeWeeks)||a.startAgeWeeks<0||!Number.isSafeInteger(a.startAgeDays)||a.startAgeDays<0||a.startAgeDays>6)fail('failed-precondition','Âge du lot incohérent.');
  return {bd,ar,sr,a,s,n,lid,lr,l};
 }
 function row(g,x){return {code:g.code,buildingId:g.buildingId,name:x.bd.name??g.code,capacity:x.bd.capacity,count:x.n,active:x.a.active,lotId:x.lid,strain:x.a.strain,startAgeWeeks:x.a.startAgeWeeks,startAgeDays:x.a.startAgeDays,startedAtMs:ms(x.a.startedAt)};}
 async function state(_d,c){return db.runTransaction(async tx=>{const {p,layout,phase}=await context(tx,c);const rows=[];for(const g of layout.assignments){if(p.role!=='ADMIN'&&p.buildingScopeIds!=null&&(!Array.isArray(p.buildingScopeIds)||!p.buildingScopeIds.includes(g.buildingId)))continue;await authorize(tx,c,READ,[g.buildingId]);rows.push(row(g,await load(tx,g.buildingId)));}return {date:today(),openingDate:phase.openingDate,rows};});}
 function expectation(d){return {lotId:id(d?.lotId,'Lot attendu'),count:integer(d?.count,'Effectif attendu')};}
 function meta(d){return {strain:str(d?.strain,'Souche',100),startAgeWeeks:integer(d?.startAgeWeeks,'Âge semaines',0,520),startAgeDays:integer(d?.startAgeDays,'Âge jours',0,6)};}
 function match(x,e){if(x.lid!==e.lotId||x.n!==e.count)fail('aborted','Lot ou effectif modifié. Actualisez.');}
 function countPatch(old,n){return {totalOnHand:n,...(Object.hasOwn(old,'activeSubjects')?{activeSubjects:n}:{}),...(Object.hasOwn(old,'currentQty')?{currentQty:n}:{}),updatedAt:timestamp()};}
 function setCount(tx,x,n){if(n<0||n>x.bd.capacity)fail('failed-precondition','Stock insuffisant ou capacité dépassée.');tx.update(x.sr,countPatch(x.s,n));tx.update(x.lr,countPatch(x.l,n));}
 function age(x,date){return x.a.startAgeWeeks*7+x.a.startAgeDays+Math.floor((Date.parse(date+'T00:00:00Z')-Date.parse(new Date(ms(x.a.startedAt)+3600000).toISOString().slice(0,10)+'T00:00:00Z'))/86400000);}
 async function save(d,c){
  const action=d?.action;if(!['ENTRY','SALE','REFORM','TRANSFER','CORRECT','CLOSE'].includes(action))fail('invalid-argument','Opération inconnue.');
  const b=id(d?.buildingId),target=action==='TRANSFER'?id(d?.toBuildingId):null,date=d?.date;
  if(b===target)fail('invalid-argument','Bâtiments identiques.');
  if(typeof date!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(date)||!Number.isFinite(Date.parse(date))||new Date(date+'T00:00:00Z').toISOString().slice(0,10)!==date)fail('invalid-argument','Date invalide.');
  const payload={action,buildingId:b,toBuildingId:target,date,expected:expectation(d.expected),note:str(d?.note,'Motif',500),requestId:crypto.createHash('sha256').update('REAL_SUBJECT_V1\0'+id(d?.requestId,'Référence')).digest('hex')};
  if(action!=='CLOSE')payload.qty=integer(d?.qty,'Quantité',action==='CORRECT'?0:1);
  if(action==='TRANSFER')payload.expectedTarget=expectation(d.expectedTarget);
  if(action==='ENTRY'||action==='CORRECT')payload.meta=meta(d);
  if(action==='CORRECT')payload.expectedMeta=meta(d.expectedMeta);
  if(action==='SALE'){payload.unitPrice=integer(d?.unitPrice,'Prix unitaire',1,100000000);payload.buyerName=str(d?.buyerName??'','Acheteur',120,true);if(!Number.isSafeInteger(payload.unitPrice*payload.qty))fail('invalid-argument','Montant trop élevé.');}
  const ids=target?[b,target]:[b],codes=[...READ,...WRITE,...(action==='ENTRY'?['BUILDING_ACTIVE_LOTS_CREATE','SUBJECTS_LOTS_CREATE','STOCKS_SUBJECTS_CREATE']:[])];
  // Phase and role checked even when replaying a receipt. Date checked only for new writes.
  const wrapped={...opts,db:{collection:(...a)=>db.collection(...a),runTransaction:(work,...a)=>db.runTransaction(async tx=>{const ctx=await context(tx,c);if(ids.some(i=>!ctx.layout.assignments.some(g=>g.buildingId===i)))fail('failed-precondition','Bâtiment hors référentiel réel.');return work(tx);},...a)}};
  return core(wrapped).execute('real.subject.'+action,payload,c,codes,ids,async(tx,actor,key)=>{
   const {phase}=await context(tx,c);const current=today();if(date>current||date<=phase.openingDate)fail('failed-precondition','Date hors période réelle.');
   if(date<current){if(!['REFORM','SALE','TRANSFER'].includes(action))fail('failed-precondition','Ce type de mouvement exige le jour courant.');await require('./real_date_guard').subject(tx,{farm,ref,ids,day:date,today:current,fail});}
   const x=await load(tx,b),y=target?await load(tx,target):null;match(x,payload.expected);if(y)match(y,payload.expectedTarget);
   if(date<current&&[x,...(y?[y]:[])].some(v=>date<new Date(ms(v.a.startedAt)+3600000).toISOString().slice(0,10)))fail('failed-precondition','Date antérieure au lot actif.');
   for(const i of ids){const daily=await tx.get(ref('daily_entries',i+'_'+date));if(daily.exists)fail('failed-precondition','Rapport du jour déjà enregistré. Mouvement à rapprocher avant toute correction.');}
   const qty=payload.qty,now=timestamp();let lotId=x.lid,after=x.n,targetAfter=null;
   if(action==='ENTRY'){
    if(x.a.active||x.n!==0||qty>x.bd.capacity)fail('failed-precondition','Clôturez le lot vide et vérifiez la capacité.');
    lotId=key;after=qty;const fields={...payload.meta,startedAt:new Date(date+'T00:00:00+01:00'),source:'REAL_OPERATION',buildingId:b,lotId,active:true,updatedAt:now};
    tx.create(ref('subjects_lots',key),{...fields,initialQty:qty,totalOnHand:qty,status:'ACTIVE',createdAt:now,createdBy:actor});tx.set(x.ar,fields);tx.update(x.sr,{...countPatch(x.s,qty),source:'REAL_OPERATION'});
   }else{
    if(!x.a.active)fail('failed-precondition','Aucun lot actif.');
    if(action==='CLOSE'){if(x.n!==0)fail('failed-precondition','Clôture impossible : sujets encore présents.');const p={active:false,status:'CLOSED',closedAt:now,closeReason:payload.note,updatedAt:now,updatedBy:actor};tx.update(x.ar,p);tx.update(x.lr,p);}
    else if(action==='CORRECT'){if(Object.keys(payload.expectedMeta).some(k=>payload.expectedMeta[k]!==x.a[k]))fail('aborted','Caractéristiques du lot modifiées. Actualisez.');after=qty;if(qty>x.bd.capacity)fail('failed-precondition','Capacité dépassée.');tx.update(x.sr,countPatch(x.s,qty));tx.update(x.lr,{...countPatch(x.l,qty),...payload.meta});tx.update(x.ar,{...payload.meta,updatedAt:now});}
    else if(action==='TRANSFER'){if(!y.a.active||x.a.strain!==y.a.strain||age(x,date)!==age(y,date))fail('failed-precondition','Transfert réservé aux lots actifs de même souche et âge.');after=x.n-qty;targetAfter=y.n+qty;if(after<0||targetAfter>y.bd.capacity)fail('failed-precondition','Stock insuffisant ou capacité dépassée.');setCount(tx,x,after);setCount(tx,y,targetAfter);}
    else {after=x.n-qty;setCount(tx,x,after);}
   }
   tx.create(ref('subjects_movements',key),{type:{ENTRY:'LOT_ENTRY',SALE:'OUT_SALE',REFORM:'OUT_REFORM',TRANSFER:'TRANSFER',CORRECT:'EDIT_ACTIVE_LOT',CLOSE:'CLOSE_LOT'}[action],source:'REAL_OPERATION',date,buildingId:b,lotId,qty:qty??0,beforeCount:x.n,afterCount:after,note:payload.note,createdAt:now,createdBy:actor,...(action==='CORRECT'?{beforeMeta:{strain:x.a.strain,startAgeWeeks:x.a.startAgeWeeks,startAgeDays:x.a.startAgeDays},afterMeta:payload.meta}:{}),...(y?{fromBuildingId:b,toBuildingId:target,fromLotId:x.lid,toLotId:y.lid,targetBefore:y.n,targetAfter}:{}),...(action==='SALE'?{outKind:'SALE',saleInfo:{unitPrice:payload.unitPrice,totalAmount:payload.unitPrice*qty,buyerName:payload.buyerName}}:{})});
   return {ok:true,lotId,count:after,targetCount:targetAfter};
  });
 }
 async function history(d,c){
  const b=id(d?.buildingId),limit=integer(d?.limit??30,'Limite',1,50),after=d?.after==null?null:id(d.after,'Curseur');
  return db.runTransaction(async tx=>{const {p,phase,layout}=await context(tx,c);if(!layout.assignments.some(g=>g.buildingId===b))fail('failed-precondition','Bâtiment hors référentiel réel.');await authorize(tx,c,['BUILDINGS_READ','SUBJECTS_MOVEMENTS_READ'],[b]);
   // Two indexed equality queries, shared cursor, deduplicated. Filter source server-side.
   const q=async field=>{let query=farm.collection('subjects_movements').where(field,'==',b).orderBy(opts.documentId());if(after)query=query.startAfter(after);return (await tx.get(query.limit(limit+1))).docs;};
   const docs=[...new Map([...(await q('buildingId')),...(await q('toBuildingId'))].map(x=>[x.id,x])).values()].sort((a,b)=>a.id<b.id?-1:a.id>b.id?1:0);
   const page=docs.slice(0,limit),rows=[];for(const s of page){const v=s.data();if(v.source!=='REAL_OPERATION'||typeof v.date!=='string'||v.date<=phase.openingDate)continue;
    const involved=[v.buildingId,v.toBuildingId].filter(Boolean);if(involved.some(i=>!layout.assignments.some(g=>g.buildingId===i)))continue;
    const scoped=p.role==='ADMIN'||p.buildingScopeIds==null||Array.isArray(p.buildingScopeIds)&&involved.every(i=>p.buildingScopeIds.includes(i));
    if(!scoped)continue;rows.push({id:s.id,date:v.date,type:v.type,buildingId:v.buildingId,toBuildingId:v.toBuildingId??null,qty:v.qty,beforeCount:v.beforeCount,afterCount:v.afterCount,targetBefore:v.targetBefore??null,targetAfter:v.targetAfter??null,note:v.note??'',...(p.role==='ADMIN'&&v.saleInfo?{saleInfo:v.saleInfo}:{})});
   }
   return {rows,next:docs.length>limit?page[page.length-1].id:null};
  });}
 return {state,save,history};
};
