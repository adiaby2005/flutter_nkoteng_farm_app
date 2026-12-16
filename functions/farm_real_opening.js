'use strict';
// NK09C.2B candidate. Must only be exposed when all legacy mutation paths are frozen.
const {createHash}=require('node:crypto');
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const GROUPS=['P1','P2','PT'];
function canonical(v){if(v===null||typeof v!=='object')return v;if(v instanceof Date)return v.toISOString();if(Array.isArray(v))return v.map(canonical);if(typeof v.toJSON==='function')return canonical(v.toJSON());return Object.fromEntries(Object.keys(v).sort().map(k=>[k,canonical(v[k])]));}
const hash=v=>createHash('sha256').update(JSON.stringify(canonical(v))).digest('hex');
module.exports=opts=>{
 const {db,documentId,nowMs=Date.now}=opts;
 const {farm,ref,users,uid,id,str,integer,fail,timestamp}=core(opts);
 const marker=ref('farm_real_opening','current');
 async function guard(tx,c){const a=uid(c),s=await tx.get(users.doc(a));if(!s.exists||!isAdmin(s.data(),c))fail('permission-denied','Administrateur actif requis.');return a;}
 function date(x){const today=new Date(nowMs()+3600000).toISOString().slice(0,10);if(typeof x!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(x)||x<'2000-01-01'||x>today||!Number.isFinite(Date.parse(x))||new Date(x+'T00:00:00Z').toISOString().slice(0,10)!==x)fail('invalid-argument','Date de clôture invalide.');return x;}
 function qty(x){if(typeof x!=='number'||!Number.isFinite(x)||x<0||x>100000000||Math.abs(x*1000-Math.round(x*1000))>1e-5)fail('invalid-argument','Stock intrant : quantité positive ou nulle, trois décimales maximum.');return Math.round(x*1000)/1000;}
 const snap=s=>({id:s.id,exists:s.exists,data:s.exists?s.data():null,stamp:s.updateTime?`${s.updateTime.seconds}:${s.updateTime.nanoseconds}`:null});
 const oldCount=s=>s?.totalOnHand??s?.activeSubjects??s?.currentQty??null;
 const oldItem=s=>s?.qtyOnHand??s?.qty??null;
 async function scan(tx,name,limit){const s=await tx.get(farm.collection(name).orderBy(documentId()).limit(limit+1));if(s.docs.length>limit)fail('failed-precondition','Collection '+name+' trop volumineuse : reprise paginée requise.');return s.docs;}
 async function read(tx){
  const layout=await tx.get(ref('farm_layout','current')),freeze=await tx.get(ref('commercial_cutover','current')),central=await tx.get(ref('central_egg_stock','current')),opened=await tx.get(marker);
  const l=layout.data(),a=l?.assignments;
  if(!Array.isArray(a)||a.length!==3||!Number.isSafeInteger(l.revision)||l.revision<1||GROUPS.some(k=>a.filter(x=>x.code===k).length!==1)||new Set(a.map(x=>x.buildingId)).size!==3)fail('failed-precondition','Configurez les trois bâtiments réels.');
  const buildings=await scan(tx,'buildings',100),allLots=await scan(tx,'subjects_lots',1000),items=await scan(tx,'items',100);
  const groups=[];
  for(const code of GROUPS){const buildingId=id(a.find(x=>x.code===code).buildingId),b=buildings.find(x=>x.id===buildingId);if(!b||b.data().active===false||b.data().deletedAt!=null)fail('failed-precondition','Bâtiment indisponible : '+code);
   const pointer=await tx.get(ref('building_active_lots',buildingId)),stock=await tx.get(ref('stocks_subjects','BUILDING_'+buildingId));
   const lots=allLots.filter(x=>x.data().buildingId===buildingId&&(x.data().active===true||x.data().status==='ACTIVE'||(pointer.data()?.active===true&&pointer.data()?.lotId===x.id)));
   if(pointer.data()?.active===true){const target=allLots.find(x=>x.id===pointer.data().lotId);if(!target||target.data().buildingId!==buildingId)fail('failed-precondition','Pointeur historique orphelin ou croisé : '+code);}
   if(lots.length>10)fail('failed-precondition','Trop de lots actifs historiques : '+code);
   groups.push({code,buildingId,b,pointer,stock,lots});
  }
  const inputs=[];
  for(const item of items){const v=item.data();if(v.active===false||v.deletedAt!=null)continue;const stock=await tx.get(ref('stocks_items',item.id));inputs.push({item,stock});}
  const extras=buildings.filter(b=>!groups.some(g=>g.buildingId===b.id)).map(b=>({id:b.id,name:String(b.data().name??b.id),active:b.data().active!==false&&b.data().deletedAt==null}));
  const token=hash({layout:snap(layout),freeze:snap(freeze),central:snap(central),opened:snap(opened),groups:groups.map(g=>({code:g.code,b:snap(g.b),pointer:snap(g.pointer),stock:snap(g.stock),lots:g.lots.map(snap)})),inputs:inputs.map(i=>({item:snap(i.item),stock:snap(i.stock)})),extras});
  return {layout,freeze,central,opened,groups,inputs,extras,token};
 }
 function ready(s){const f=s.freeze.data(),c=s.central.data(),l=s.layout.data();return f?.phase==='FROZEN'&&!!f.openingDate&&c?.openingDate===f.openingDate&&c.lastInventoryDate===f.openingDate&&c.lastMovementDate===f.openingDate&&l.locked===true&&c.layoutRevision===l.revision;}
 async function state(_d,c){return db.runTransaction(async tx=>{await guard(tx,c);const s=await read(tx);return {snapshotToken:s.token,opened:s.opened.exists,freezeReady:ready(s),openingDate:s.freeze.data()?.openingDate??null,groups:s.groups.map(g=>({code:g.code,buildingId:g.buildingId,name:String(g.b.data().name??g.buildingId),capacity:g.b.data().capacity??null,historicalCount:oldCount(g.stock.data()),historicalActiveLotIds:g.lots.map(x=>x.id)})),items:s.inputs.map(i=>({itemId:i.item.id,name:String(i.item.data().name??i.item.id),unit:String(i.item.data().unitLabel??i.item.data().unit??'unité'),historicalQuantity:oldItem(i.stock.data())})),otherBuildings:s.extras};});}
 function normalize(d){if(d?.confirmedPhysical!==true||d?.confirmedReplaceTestLots!==true||d?.confirmedAllInputs!==true)fail('invalid-argument','Confirmez le comptage, le remplacement des lots de test et tous les intrants.');if(!Array.isArray(d.groups)||d.groups.length!==3||GROUPS.some(k=>d.groups.filter(x=>x?.code===k).length!==1)||!Array.isArray(d.items)||d.items.length>100)fail('invalid-argument','Inventaire complet requis.');
 const groups=GROUPS.map(code=>{const g=d.groups.find(x=>x.code===code);return {code,buildingId:id(g.buildingId),count:integer(g.count,'Effectif '+code,1,1000000),strain:str(g.strain,'Souche '+code,100),ageWeeks:integer(g.ageWeeks,'Âge semaines',0,520),ageDays:integer(g.ageDays,'Âge jours',0,6)};});
 const items=d.items.map(i=>({itemId:id(i?.itemId),quantity:qty(i?.quantity)})).sort((a,b)=>a.itemId.localeCompare(b.itemId));if(new Set(items.map(i=>i.itemId)).size!==items.length)fail('invalid-argument','Intrant dupliqué.');
 const snapshotToken=str(d.snapshotToken,'Version source',64);if(!/^[a-f0-9]{64}$/.test(snapshotToken))fail('invalid-argument','Version source invalide.');return {date:date(d.date),groups,items,note:str(d.note,'Motif',500),snapshotToken,requestId:id(d.requestId,'Référence')};}
 async function save(d,c){const p=normalize(d),actor=uid(c),receipt=ref('business_requests',createHash('sha256').update(actor+'\0'+p.requestId).digest('hex')),operation='cutover.farm.opening',fingerprint=hash(p),key=receipt.id.slice(0,40);return db.runTransaction(async tx=>{await guard(tx,c);const old=await tx.get(receipt);if(old.exists){const v=old.data();if(v.operation!==operation||v.fingerprint!==fingerprint)fail('already-exists','Référence déjà utilisée.');return v.result;}
  const s=await read(tx);if(s.opened.exists)fail('already-exists','Initialisation réelle déjà effectuée.');if(!ready(s)||p.date!==s.freeze.data().openingDate)fail('failed-precondition','Gel effectif et inventaire central de même date requis.');if(s.token!==p.snapshotToken)fail('aborted','Données modifiées. Actualisez.');
  if(p.items.length!==s.inputs.length||s.inputs.some(i=>!p.items.some(x=>x.itemId===i.item.id)))fail('invalid-argument','Chaque intrant actif doit être compté, même à zéro.');
  const plan=[];
  for(const g of s.groups){const v=p.groups.find(x=>x.code===g.code);if(v.buildingId!==g.buildingId)fail('invalid-argument','Bâtiment hors correspondance.');const capacity=g.b.data().capacity;if(!Number.isSafeInteger(capacity)||v.count>capacity)fail('failed-precondition','Capacité insuffisante : '+g.code);const lotId=key+'_'+g.code;const target=await tx.get(ref('subjects_lots',lotId));if(target.exists)fail('already-exists','Lot d’ouverture déjà présent.');plan.push({g,v,lotId});}
  const now=timestamp(),start=new Date(p.date+'T00:00:00+01:00');
  for(const {g,v,lotId} of plan){
   tx.create(ref('farm_opening_audit',key+'_'+g.code),{type:'SUBJECT_OPENING',date:p.date,buildingId:g.buildingId,beforePointer:g.pointer.data()??null,beforeStock:g.stock.data()??null,afterCount:v.count,lotId,note:p.note,actor,createdAt:now});
   for(const l of g.lots){tx.create(ref('farm_opening_audit',key+'_lot_'+l.id),{type:'ARCHIVED_TEST_LOT',date:p.date,lotId:l.id,before:l.data(),actor,createdAt:now});tx.update(ref('subjects_lots',l.id),{active:false,status:'ARCHIVED_TEST',archivedAt:now,archivedBy:actor,archiveReason:p.note,updatedAt:now});}
   const meta={strain:v.strain,startAgeWeeks:v.ageWeeks,startAgeDays:v.ageDays,startedAt:start,openingDate:p.date,source:'REAL_OPENING'};
   tx.create(ref('subjects_lots',lotId),{...meta,lotId,buildingId:g.buildingId,initialQty:v.count,totalOnHand:v.count,active:true,status:'ACTIVE',createdAt:now,updatedAt:now,createdBy:actor});
   tx.set(ref('building_active_lots',g.buildingId),{...meta,lotId,buildingId:g.buildingId,active:true,updatedAt:now});
   tx.set(ref('stocks_subjects','BUILDING_'+g.buildingId),{buildingId:g.buildingId,totalOnHand:v.count,source:'REAL_OPENING',openingDate:p.date,updatedAt:now});
  }
  for(const i of s.inputs){const itemId=i.item.id,quantity=p.items.find(x=>x.itemId===itemId).quantity,unitLabel=String(i.item.data().unitLabel??i.item.data().unit??'unité');tx.create(ref('farm_opening_audit',key+'_item_'+itemId),{type:'INPUT_OPENING',date:p.date,itemId,before:i.stock.data()??null,afterQuantity:quantity,unitLabel,note:p.note,actor,createdAt:now});tx.set(ref('stocks_items',itemId),{itemId,qtyOnHand:quantity,unitLabel,source:'REAL_OPENING',openingDate:p.date,updatedAt:now});}
  const result={openingDate:p.date,totalSubjects:p.groups.reduce((a,g)=>a+g.count,0),groups:plan.map(({g,v,lotId})=>({code:g.code,buildingId:g.buildingId,count:v.count,lotId})),itemCount:p.items.length,archivedTestLots:plan.reduce((a,x)=>a+x.g.lots.length,0)};
  tx.create(marker,{...result,layoutRevision:s.layout.data().revision,note:p.note,createdBy:actor,createdAt:now});tx.create(receipt,{operation,fingerprint,result,actor,createdAt:now});return result;
 });}
 return {state,save};
};
