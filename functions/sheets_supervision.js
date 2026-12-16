'use strict';
// Internal read-only candidate. No scheduler, no callable, no external write.
const core=require('./business_core');
const {isAdmin}=require('./access_guard');
const collections={daily:'sheets_sync_outbox',events:'sheets_event_outbox',dailyDelivery:'sheets_sync_delivery',eventDelivery:'sheets_event_delivery'};
module.exports=opts=>{
 const {farm,ref,uid,fail,id,integer}=core(opts);
 async function page(d,c){
  const kind=d?.kind;if(!Object.hasOwn(collections,kind))fail('invalid-argument','Liste inconnue.');
  const limit=integer(d?.limit??40,'Taille',1,100),cursor=d?.cursor==null?null:id(d.cursor,'Curseur');
  return opts.db.runTransaction(async tx=>{
   if(!isAdmin((await tx.get(ref('users',uid(c)))).data(),c))fail('permission-denied','Administrateur actif requis.');
   const phase=(await tx.get(ref('commercial_cutover','current'))).data();
   const lock=(await tx.get(ref('sheets_event_locks','copy'))).data();
   let q=farm.collection(collections[kind]).orderBy(opts.documentId());if(cursor)q=q.startAfter(cursor);
   const docs=(await tx.get(q.limit(limit+1))).docs;
   const rows=docs.slice(0,limit).map(x=>{const v=x.data();return {id:x.id,status:typeof v.status==='string'?v.status:'UNKNOWN',date:v.date??v.event?.date??null,kind:v.kind??v.event?.kind??null,revision:v.revision??v.event?.revision??null,review:Array.isArray(v.review)?v.review:[],manualRecovery:['CLAIMED','ARMED','UNCERTAIN'].includes(v.status)};});
   const pageCounts={};for(const r of rows)pageCounts[r.status]=(pageCounts[r.status]??0)+1;
   return {phase:phase?.phase??'TRAINING',kind,rows,pageCounts,nextCursor:docs.length>limit?docs[limit-1].id:null,totalsComplete:false,eventLockActive:!!lock?.attempt,writeAllowed:false};
  });
 }
 return {page};
};
