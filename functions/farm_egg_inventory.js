'use strict';
// NK08B-STOCK-01. Candidate for commercial cutover; no direct client writes.
const {createHash} = require('node:crypto');
const createCore = require('./business_core');
const {isAdmin} = require('./access_guard');
const GRADES = ['SMALL','MEDIUM','LARGE','XL','BROKEN'];
const good = GRADES.slice(0,4);
const sum = a => a.reduce((x,y)=>x+y,0);
const hash = x => createHash('sha256').update(JSON.stringify(x)).digest('hex');
module.exports = opts => {
  const {db, documentId, nowMs = () => Date.now()} = opts;
  const {farm,ref,users,uid,fail,id,str,integer,required,timestamp} = createCore(opts);
  const zero = () => Object.fromEntries(GRADES.map(g=>[g,0]));
  const total = rows => Object.fromEntries(GRADES.map(g=>[g,sum(rows.map(r=>r.quantities[g]))]));
  const patch = (q,now) => ({eggsByGrade:Object.fromEntries(good.map(g=>[g,q[g]])),goodTotalEggs:sum(good.map(g=>q[g])),brokenTotalEggs:q.BROKEN,updatedAt:now,source:'farm_inventory_server'});
  const today = () => new Date(nowMs()+3600000).toISOString().slice(0,10);
  function storedQty(v,label,max=100000000) {
    if(v==null)return 0;
    if(!Number.isSafeInteger(v)||v<0||v>max)fail('failed-precondition','Stock historique invalide : '+label);
    return v;
  }
  function readStock(s,max=100000000) {
    if(s.eggsByGrade!=null && (typeof s.eggsByGrade!=='object'||Array.isArray(s.eggsByGrade)||Object.keys(s.eggsByGrade).some(g=>!good.includes(g))))fail('failed-precondition','Calibres historiques non reconnus.');
    return {...Object.fromEntries(good.map(g=>[g,storedQty(s.eggsByGrade?.[g],g,max)])),BROKEN:storedQty(s.brokenTotalEggs,'Casses',max)};
  }
  async function admin(tx,c) {
    const actor=uid(c),s=await tx.get(users.doc(actor));
    if(!s.exists||!isAdmin(s.data(),c))fail('permission-denied','Inventaire réservé à l’administrateur.');
    return actor;
  }
  async function snapshot(tx) {
    const bs=await tx.get(farm.collection('buildings'));
    const ss=await tx.get(farm.collection('stocks_eggs').where(documentId(),'>=','BUILDING_').where(documentId(),'<=','BUILDING_\uf8ff'));
    const gs=await tx.get(ref('stocks_eggs','FARM_GLOBAL'));
    const buildings=new Map(bs.docs.map(s=>[s.id,s.data()]));
    const stocks=new Map(ss.docs.map(s=>[s.id.slice(9),s.data()]));
    if([...stocks.keys()].some(b=>!buildings.has(b)))fail('failed-precondition','Stock rattaché à un bâtiment inconnu : rapprochement préalable obligatoire.');
    if(!buildings.size||buildings.size>100)fail('failed-precondition','Inventaire global limité à 1–100 bâtiments.');
    const rows=[...buildings.keys()].sort().map(b=>{
      const s=stocks.get(b),q=s?readStock(s):zero(),d=buildings.get(b);
      return {buildingId:b,name:String(d.name??b),active:d.active!==false,exists:!!s,quantities:q,storedGoodTotal:s?.goodTotalEggs??null};
    });
    // Include persisted totals so concurrent repairs are detected, not only counts.
    const global=gs.exists?gs.data():null;
    const recordedGlobal=global?{quantities:readStock(global,10000000000),storedGoodTotal:global.goodTotalEggs??null}:null;
    const revision=hash({rows,recordedGlobal});
    return {rows,totals:total(rows),recordedGlobal,revision,date:today()};
  }
  async function state(_d,c) {return db.runTransaction(async tx=>{await admin(tx,c);return snapshot(tx);});}
  async function save(d,c) {
    const actor=uid(c),requestId=id(d?.requestId,'Référence'),reason=str(d?.reason,'Motif',500);
    const revision=str(d?.revision,'Version',64);
    if(!/^[0-9a-f]{64}$/.test(revision)||!['OPENING','COUNT'].includes(d?.mode)||typeof d.date!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(d.date)||!Array.isArray(d.rows)||!d.rows.length||d.rows.length>100)fail('invalid-argument','Inventaire invalide. Comptez le stock à la date du jour.');
    const rows=d.rows.map(r=>{
      const b=id(r?.buildingId,'Bâtiment'),q=r?.quantities;
      if(!q||typeof q!=='object'||Array.isArray(q)||Object.keys(q).length!==GRADES.length||GRADES.some(g=>!Object.hasOwn(q,g)))fail('invalid-argument','Tous les calibres sont obligatoires.');
      return {buildingId:b,quantities:Object.fromEntries(GRADES.map(g=>[g,integer(q[g],g,0,100000000)]))};
    }).sort((a,b)=>a.buildingId.localeCompare(b.buildingId));
    if(new Set(rows.map(r=>r.buildingId)).size!==rows.length)fail('invalid-argument','Bâtiment en double.');
    const payload={mode:d.mode,date:d.date,revision,reason,rows,requestId};
    const fingerprint=hash(payload),key=hash([actor,requestId]),rr=ref('farm_inventory_requests',key),opening=ref('farm_inventory_meta','opening');
    return db.runTransaction(async tx=>{
      await admin(tx,c);
      const previous=await tx.get(rr);
      if(previous.exists){const p=previous.data();if(p.fingerprint!==fingerprint)fail('already-exists','Référence déjà utilisée.');return p.result;}
      if(d.date!==today())fail('invalid-argument','Inventaire à la date du jour uniquement.');
      const opened=await tx.get(opening);
      if(d.mode==='OPENING'&&opened.exists)fail('failed-precondition','Initialisation déjà effectuée. Utilisez la régularisation.');
      const before=await snapshot(tx);
      if(before.revision!==revision)fail('aborted','Le stock a changé. Actualisez avant de valider.');
      const byId=new Map(rows.map(r=>[r.buildingId,r.quantities]));
      if(rows.length!==before.rows.length||before.rows.some(r=>!byId.has(r.buildingId)))fail('invalid-argument','Ventilation de tous les bâtiments obligatoire.');
      const after=before.rows.map(r=>({buildingId:r.buildingId,quantities:byId.get(r.buildingId)}));
      const totals=total(after),delta=Object.fromEntries(GRADES.map(g=>[g,totals[g]-before.totals[g]])),now=timestamp();
      for(const r of after)tx.set(ref('stocks_eggs','BUILDING_'+r.buildingId),{...patch(r.quantities,now),buildingId:r.buildingId},{merge:true});
      tx.set(ref('stocks_eggs','FARM_GLOBAL'),{...patch(totals,now),lastSync:now,buildingsCount:after.length},{merge:true});
      const auditId=key.slice(0,40),result={auditId,totals,delta};
      tx.create(ref('farm_egg_inventory_audit',auditId),{mode:d.mode,date:d.date,reason,before:before.rows,after,globalBefore:before.recordedGlobal,totalsBefore:before.totals,totalsAfter:totals,delta,actor,createdAt:now});
      if(!opened.exists)tx.create(opening,{firstInventoryId:auditId,mode:d.mode,actor,createdAt:now});
      tx.create(rr,{fingerprint,result,actor,createdAt:now});
      return result;
    });
  }
  // Trigger replacement candidate: read and write aggregate within a single transaction.
  async function sync() {
    return db.runTransaction(async tx=>{
      const ss=await tx.get(farm.collection('stocks_eggs').where(documentId(),'>=','BUILDING_').where(documentId(),'<=','BUILDING_\uf8ff'));
      const globalRef=ref('stocks_eggs','FARM_GLOBAL');await tx.get(globalRef);
      const q=total(ss.docs.map(s=>({quantities:readStock(s.data())}))),now=timestamp();
      tx.set(globalRef,{...patch(q,now),lastSync:now,buildingsCount:ss.docs.length},{merge:true});return q;
    });
  }
  return {state,save,sync};
};
