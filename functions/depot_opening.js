'use strict';
// NK09C.2A candidate. Real opening is permitted only during an explicit,
// server-side cutover freeze. Never expose before closing legacy writes.
const {createHash}=require('node:crypto');
const {isAdmin}=require('./access_guard');
const makeCore=require('./business_core');
const inventory=require('./egg_inventory_value');
const types=new Set(['TRANSFER_FARM_TO_DEPOT','TRANSFER_TO_DEPOT','FARM_TO_DEPOT','TRANSFER']);
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
module.exports=opts=>{
 const {db,documentId,nowMs=Date.now}=opts;
 const core=makeCore(opts),{farm,ref,users,uid,id,str,integer,fail,timestamp}=core;
 const inv=inventory(core),{ALL,GRADES,MAX_Q,MAX_V,sum}=inv;
 async function guard(tx,c){const actor=uid(c),u=await tx.get(users.doc(actor));if(!u.exists||!isAdmin(u.data(),c))fail('permission-denied','Administrateur actif requis.');return actor;}
 function exactVector(v,label,max){if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).length!==ALL.length||ALL.some(g=>!Object.hasOwn(v,g)))fail('invalid-argument',label+' : les cinq calibres sont obligatoires.');return Object.fromEntries(ALL.map(g=>[g,integer(v[g],label+' '+g,0,max)]));}
 function day(v){const today=new Date(nowMs()+3600000).toISOString().slice(0,10);if(typeof v!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(v)||v<'2000-01-01'||v>today||!Number.isFinite(Date.parse(v))||new Date(v+'T00:00:00Z').toISOString().slice(0,10)!==v)fail('invalid-argument','Date d’ouverture invalide.');return v;}
 function snapshot(s){return {exists:s.exists,updated:s.updateTime?`${s.updateTime.seconds}:${s.updateTime.nanoseconds}`:null,data:s.exists?s.data():null};}
 async function read(tx,depotId){
  const depot=await tx.get(ref('depots',depotId));if(!depot.exists||depot.data().active===false||depot.data().deletedAt!=null)fail('failed-precondition','Dépôt indisponible.');
  const sr=ref('stocks_eggs','DEPOT_'+depotId),vr=ref('depot_inventory_values',depotId),br=ref('wholesale_opening_balances',depotId);
  const ss=await tx.get(sr),vs=await tx.get(vr),bs=await tx.get(br),freeze=await tx.get(ref('commercial_cutover','current')),central=await tx.get(ref('central_egg_stock','current'));
  const list=await tx.get(farm.collection('egg_movements').orderBy(documentId()).limit(1001));if(list.docs.length>1000)fail('failed-precondition','Plus de 1000 mouvements : rapprochement paginé requis.');
  const pending=[],unknown=[];
  for(const s of list.docs){const d=s.data();if(!types.has(d.type))continue;
   const dest=d.to?.id??d.to?.depotId??d.depotId??null;
   const received=d.received===true||d.status==='RECEIVED';
   const unresolved=d.status==='PENDING_RECEIPT'||d.received===false||(['TRANSFER_FARM_TO_DEPOT','TRANSFER_TO_DEPOT'].includes(d.type)&&!received);
   if(!unresolved)continue;
   if(typeof dest!=='string'||!dest.trim()){unknown.push(s.id);continue;}
   if(dest===depotId)pending.push({id:s.id,type:d.type,status:d.status??null,received:d.received??null,snapshot:snapshot(s)});
  }
  // Include complete pre-opening stock and transfer snapshots in the token.
  const token=hash({depotId,depot:snapshot(depot),stock:snapshot(ss),value:snapshot(vs),balance:snapshot(bs),freeze:snapshot(freeze),central:snapshot(central),pending,unknown});
  return {depot,ss,vs,bs,sr,vr,br,freeze,central,pending,unknown,token};
 }
 async function state(d,c){const depotId=id(d?.depotId,'Dépôt');return db.runTransaction(async tx=>{await guard(tx,c);const s=await read(tx,depotId),old=s.ss.exists?s.ss.data():null;return {depotId,name:s.depot.data().name??depotId,alreadyOpened:s.vs.exists||s.bs.exists,stockPresent:s.ss.exists,historicalStock:old?{eggsByGrade:old.eggsByGrade??null,goodByGrade:old.goodByGrade??null,goodTotalEggs:old.goodTotalEggs??null,brokenTotalEggs:old.brokenTotalEggs??null}:null,unresolvedTransfers:s.pending.map(({id,type,status,received})=>({id,type,status,received})),unknownTransferIds:s.unknown,openingDate:s.central.data()?.openingDate??null,freezeReady:s.freeze.data()?.phase==='FROZEN',snapshotToken:s.token};});}
 async function save(d,c){
  const actor=uid(c),depotId=id(d?.depotId,'Dépôt'),requestId=id(d?.requestId,'Référence');
  const quantities=exactVector(d?.quantities,'Quantités',MAX_Q),costs=exactVector(d?.costs,'Valeurs',MAX_V),balance=integer(d?.balance,'Dette envers la ferme',0,MAX_V),date=day(d?.date),note=str(d?.note,'Motif du rapprochement',500),snapshotToken=str(d?.snapshotToken,'Version source',64);
  if(!/^[0-9a-f]{64}$/.test(snapshotToken)||d?.confirmedPhysical!==true||d?.confirmedBalance!==true||d?.confirmedNoRealTransit!==true)fail('invalid-argument','Confirmez inventaire, dette et absence de transit réel non rapproché.');
  if(!Array.isArray(d?.excludedTestTransferIds)||d.excludedTestTransferIds.length>1000)fail('invalid-argument','Liste des transferts de test requise.');
  const excluded=d.excludedTestTransferIds.map(x=>id(x,'Transfert')).sort();if(new Set(excluded).size!==excluded.length)fail('invalid-argument','Transfert dupliqué.');
  for(const g of ALL){if(!quantities[g]&&costs[g])fail('invalid-argument','Valeur sans stock : '+g);if(GRADES.includes(g)&&quantities[g]&&!costs[g])fail('invalid-argument','Valeur requise : '+g);}
  const p={depotId,date,quantities,costs,balance,note,snapshotToken,excludedTestTransferIds:excluded,requestId},operation='cutover.depot.opening',fingerprint=hash(p),receipt=ref('business_requests',createHash('sha256').update(actor+'\0'+requestId).digest('hex')),key=receipt.id.slice(0,40);
  return db.runTransaction(async tx=>{await guard(tx,c);const r=await tx.get(receipt);if(r.exists){const v=r.data();if(v.operation!==operation||v.fingerprint!==fingerprint)fail('already-exists','Référence déjà utilisée.');return v.result;}
   const s=await read(tx,depotId),freeze=s.freeze.data(),central=s.central.data();
   if(s.vs.exists||s.bs.exists)fail('already-exists','Ouverture déjà enregistrée ou partielle : rapprochement requis.');
   if(freeze?.phase!=='FROZEN'||freeze.openingDate!==date||central?.openingDate!==date||central.lastInventoryDate!==date||central.lastMovementDate!==date)fail('failed-precondition','Bascule gelée et inventaire central de même date requis.');
   if(s.token!==snapshotToken)fail('aborted','Données historiques modifiées. Actualisez.');
   if(s.unknown.length)fail('failed-precondition','Transfert sans dépôt identifié : rapprochement global requis.');
   if(JSON.stringify(s.pending.map(x=>x.id).sort())!==JSON.stringify(excluded))fail('failed-precondition','Traitez explicitement tous les transits historiques de ce dépôt.');
   const now=timestamp(),result={depotId,openingDate:date,inventoryValue:sum(costs),openingBalance:balance,deliveryId:balance?key:null,excludedTestTransfers:excluded.length};
   // Replace ambiguous historical stock fields, but retain the entire old document in a separate audit.
   tx.create(ref('depot_opening_audit',key),{...p,beforeStock:s.ss.exists?s.ss.data():null,excludedTransfers:s.pending.map(x=>({id:x.id,...x.snapshot})),actor,createdAt:now});
   tx.set(s.sr,{...inv.stockPatch(quantities),depotId,source:'REAL_OPENING',createdAt:now});
   tx.create(s.vr,{depotId,quantities,costs,openingDate:date,openedAt:now,openedBy:actor});
   tx.create(ref('retail_inventory_audit',key),{depotId,date,quantities,costs,note,type:'OPENING',createdAt:now,createdBy:actor});
   tx.create(s.br,{depotId,balance,date,note,deliveryId:balance?key:null,createdBy:actor,createdAt:now});
   if(balance)tx.create(ref('wholesale_deliveries',key),{type:'OPENING_BALANCE',depotId,date,receiptDate:date,logisticStatus:'RECEIVED',financialStatus:'UNPAID',invoiceAmount:balance,paidAmount:0,balanceDue:balance,note,createdBy:actor,createdAt:now});
   tx.create(receipt,{operation,fingerprint,result,actor,createdAt:now});return result;
  });
 }
 return {state,save};
};
