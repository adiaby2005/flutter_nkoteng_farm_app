'use strict';
// Read-only proposals for real opening lots and intrants. Unknown data stays manual.
const {createHash}=require('node:crypto');
const LIMIT=2000;
class Unavailable extends Error{}
function need(ok,message){if(!ok)throw new Unavailable(message);}
const int=n=>Number.isSafeInteger(n)&&n>=0;
const dayOK=d=>typeof d==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(d)&&Number.isFinite(Date.parse(d))&&new Date(d+'T00:00:00Z').toISOString().slice(0,10)===d;
const ms=v=>v instanceof Date?v.getTime():v?.toMillis?.();
const civil=v=>Number.isFinite(ms(v))?new Date(ms(v)+3600000).toISOString().slice(0,10):null;
const beforeOpening=(v,open)=>Number.isFinite(ms(v.createdAt))&&Number.isFinite(ms(open.createdAt))&&ms(v.createdAt)<ms(open.createdAt);
const stable=v=>v instanceof Date?v.toISOString():Array.isArray(v)?v.map(stable):v&&typeof v==='object'?Object.fromEntries(Object.keys(v).sort().map(k=>[k,stable(v[k])])):v;
const milli=n=>typeof n==='number'&&Number.isFinite(n)&&Math.abs(n*1000-Math.round(n*1000))<1e-6?Math.round(n*1000):NaN;
function add(map,day,n){map.set(day,(map.get(day)??0)+n);}
function balanceAt(initial,days,day,current){let all=initial,at=initial;for(const [d,n] of [...days].sort(([a],[b])=>a.localeCompare(b))){all+=n;need(int(all),'Stock historique négatif ou hors limite.');if(d<=day)at=all;}need(all===current,'Stock courant non rapproché.');return at;}
function inputAt(open,stock,purchases,moves,day,today){
 const opening=open?.date;
 need(open?.type==='INPUT_OPENING'&&dayOK(opening)&&day>opening&&day<=today&&stock?.source==='REAL_OPENING'&&stock.openingDate===opening&&stock.itemId===open.itemId&&int(milli(open.afterQuantity))&&int(milli(stock.qtyOnHand)),'Ouverture ou stock intrant non vérifiable.');
 const days=new Map();let incoming=0;
 for(const p of purchases){if(p.source!=='REAL_OPERATION'){need(beforeOpening(p,open)&&civil(p.purchaseDate)!=null&&civil(p.purchaseDate)<=opening,'Achat hors circuit réel à rapprocher.');continue;}const d=civil(p.purchaseDate);need(dayOK(d)&&d>opening&&d<=today&&p.itemId===open.itemId&&int(p.quantity)&&p.quantity>0,'Achat réel non vérifiable.');const n=p.quantity*1000;need(int(n),'Quantité achat hors limite.');add(days,d,n);if(d===day)incoming+=n;}
 for(const m of moves){const d=m.date??civil(m.createdAt);need(dayOK(d),'Mouvement intrant sans date.');if(d<=opening){need(beforeOpening(m,open),'Mouvement à la date historique non vérifiable.');continue;}need(d<=today&&m.itemId===open.itemId&&['DAILY_REPORT_DELTA','STOCK_ADJUSTMENT'].includes(m.reason)&&['IN','OUT'].includes(m.type)&&int(milli(m.qty))&&m.qty>0&&int(milli(m.before))&&int(milli(m.after)),'Mouvement intrant non reconnu.');const n=milli(m.qty)*(m.type==='IN'?1:-1);need(milli(m.after)-milli(m.before)===n,'Delta intrant incohérent.');add(days,d,n);}
 const closing=balanceAt(milli(open.afterQuantity),days,day,milli(stock.qtyOnHand));need(int(incoming),'Entrées hors limite.');return {incoming:incoming/1000,closing:closing/1000};
}
function groupAt(open,pointer,lot,stock,moves,mortality,day,today,expectedMortality){
 const b=open?.buildingId,opening=open?.date,lotId=open?.lotId;
 need(open?.type==='SUBJECT_OPENING'&&dayOK(opening)&&day>opening&&day<=today&&int(open.afterCount)&&pointer?.source==='REAL_OPENING'&&lot?.source==='REAL_OPENING'&&stock?.source==='REAL_OPENING'&&pointer.active===true&&lot.active===true&&pointer.lotId===lotId&&lot.lotId===lotId&&[pointer,lot,stock].every(x=>x.buildingId===b&&x.openingDate===opening)&&int(stock.totalOnHand)&&lot.totalOnHand===stock.totalOnHand&&lot.initialQty===open.afterCount,'Lot d’ouverture non vérifiable ou renouvelé.');
 need(typeof pointer.strain==='string'&&pointer.strain.trim()&&pointer.strain===lot.strain&&int(pointer.startAgeWeeks)&&pointer.startAgeWeeks===lot.startAgeWeeks&&int(pointer.startAgeDays)&&pointer.startAgeDays<=6&&pointer.startAgeDays===lot.startAgeDays&&civil(pointer.startedAt)===opening&&ms(pointer.startedAt)===ms(lot.startedAt),'Souche ou âge du lot incohérent.');
 const days=new Map();
 for(const m of moves){if(m.source!=='REAL_OPERATION'){need(beforeOpening(m,open)&&(m.date==null||dayOK(m.date)&&m.date<=opening),'Mouvement hors circuit réel à rapprocher.');continue;}need(dayOK(m.date)&&m.date>opening&&m.date<=today&&['OUT_REFORM','OUT_SALE','TRANSFER'].includes(m.type)&&int(m.qty)&&m.qty>0,'Correction, changement de lot ou mouvement non vérifiable.');const incoming=m.toBuildingId===b;need(incoming?m.type==='TRANSFER'&&m.toLotId===lotId&&m.buildingId!==b:m.buildingId===b&&m.lotId===lotId,'Mouvement rattaché à un autre lot.');const before=incoming?m.targetBefore:m.beforeCount,after=incoming?m.targetAfter:m.afterCount,n=incoming?m.qty:-m.qty;need(int(before)&&int(after)&&after-before===n,'Delta sujet incohérent.');add(days,m.date,n);}
 let totalMortality=0,actualMortality=0;const seen=new Set();
 for(const m of mortality){need(dayOK(m.date),'Mortalité non datée.');if(m.date<=opening)continue;need(m.date<=today&&m.buildingId===b&&m.source==='daily_server'&&int(m.qty)&&(!m.qty||m.lotId===lotId)&&!seen.has(m.date),'Mortalité non vérifiable.');seen.add(m.date);totalMortality+=m.qty;if(m.date===day)actualMortality=m.qty;add(days,m.date,-m.qty);}
 need(actualMortality===expectedMortality&&totalMortality===(lot.totalMortality??lot.mortalityTotal??0),'Mortalité non rapprochée avec le lot et le rapport.');
 const effectif=balanceAt(open.afterCount,days,day,stock.totalOnHand),ageDays=pointer.startAgeWeeks*7+pointer.startAgeDays+(Date.parse(day)-Date.parse(opening))/86400000;
 need(int(ageDays)&&ageDays<=5000&&effectif<=1000000,'Âge ou effectif hors limite.');return {effectif,souche:pointer.strain,ageDays};
}
async function read(opts,tx,core,rows,day){
 const {farm,ref}=core,values={},warnings=[],proof=[];
 const today=new Date((opts.nowMs??Date.now)()+3600000).toISOString().slice(0,10);
 const doc=async(col,id)=>{const s=await tx.get(ref(col,id)),v=s.data()??null;proof.push([col,id,v]);return v;};
 const list=async(col,field,value)=>{const q=farm.collection(col).where(field,'==',value).limit(LIMIT+1);const docs=(await tx.get(q)).docs;need(docs.length<=LIMIT,'Historique trop volumineux.');const entries=[...docs].sort((a,b)=>a.id.localeCompare(b.id)).map(s=>[s.id,s.data()]);proof.push([col,field,value,entries]);return entries;};
 const phase=await doc('commercial_cutover','current');if(phase?.phase!=='LIVE'||!dayOK(day)||!dayOK(phase.openingDate)||day<=phase.openingDate||day>today)return {values,warnings:['Date hors exploitation réelle.'],token:null};
 const opening=phase.openingDate;
 const attempt=async(label,fn)=>{try{await fn();}catch(e){if(!(e instanceof Unavailable))throw e;warnings.push(label+' : '+e.message);}};
 let openings;async function inputOpenings(){if(!openings)openings=(await list('farm_opening_audit','type','INPUT_OPENING')).map(x=>x[1]).filter(x=>x.date===opening);return openings;}
 async function item(id){const a=(await inputOpenings()).filter(x=>x.itemId===id);need(a.length===1,'Ouverture intrant absente ou multiple.');return inputAt(a[0],await doc('stocks_items',id),(await list('purchases','itemId',id)).map(x=>x[1]),(await list('items_movements','itemId',id)).map(x=>x[1]),day,today);}
 const groups={};for(const r of rows){await attempt(r.code,async()=>{const b=r.buildingId,a=(await list('farm_opening_audit','buildingId',b)).map(x=>x[1]).filter(x=>x.type==='SUBJECT_OPENING'&&x.date===opening);need(a.length===1,'Ouverture sujet absente ou multiple.');const pointer=await doc('building_active_lots',b);need(typeof pointer?.lotId==='string'&&pointer.lotId===a[0].lotId,'Lot actif non rapproché.');const moves=new Map([...(await list('subjects_movements','buildingId',b)),...(await list('subjects_movements','toBuildingId',b))]);groups[r.code]=groupAt(a[0],pointer,await doc('subjects_lots',pointer.lotId),await doc('stocks_subjects','BUILDING_'+b),[...moves.values()],(await list('daily_mortality','buildingId',b)).map(x=>x[1]),day,today,r.mortality);});}
 if(Object.keys(groups).length)values.groups=groups;
 await attempt('Aliment',async()=>{const ids=[...new Set(rows.map(r=>r.feedItemId).filter(Boolean))];need(ids.length===1,'Aliment unique non identifié.');const itemDoc=await doc('items',ids[0]);need(itemDoc&&(itemDoc.isFeed===true||[itemDoc.type,itemDoc.category,itemDoc.kind].some(v=>['FEED','ALIMENT'].includes(String(v??'').toUpperCase())))&&(/50\s*kg/i.test(String(itemDoc.name??''))||/50\s*kg/i.test(String(itemDoc.unitLabel??itemDoc.unit??''))),'Conditionnement de 50 kg non vérifiable.');const v=await item(ids[0]);need(v.incoming<=1000000&&v.closing<=1000000,'Quantités hors limite.');values.feedIn=v.incoming;values.feedClosing=v.closing;});
 await attempt('Alvéoles carton',async()=>{const candidates=[];for(const a of await inputOpenings()){const i=await doc('items',a.itemId);if(i?.name==='Alvéoles vides en cartons'&&/paquet/i.test(String(i.unitLabel??i.unit??'')))candidates.push(a.itemId);}need(candidates.length===1,'Article non identifié sans ambiguïté.');const v=await item(candidates[0]);need(int(v.closing)&&v.closing<=1000000000,'Paquets non entiers ou hors limite.');values.traysPacks=v.closing;});
 // No implicit equivalence between plastic trays and crates; no treatment invented.
 return {values,warnings,token:Object.keys(values).length?createHash('sha256').update(JSON.stringify(stable({day,values,warnings,proof}))).digest('hex'):null};
}
function differs(proposal,values){return Object.entries(proposal).some(([k,v])=>k==='groups'?Object.entries(v).some(([g,row])=>Object.entries(row).some(([field,n])=>values.groups?.[g]?.[field]!==n)):values[k]!==v);}
module.exports={inputAt,groupAt,read,differs};
