'use strict';
const test=require('node:test'),assert=require('node:assert/strict'),guard=require('../real_date_guard');
const day='2026-12-16',today='2026-12-17';
function fixture(){
 const m=new Map([['farm_layout/current',{locked:true,assignments:[{code:'P1',buildingId:'a'},{code:'P2',buildingId:'b'},{code:'PT',buildingId:'c'}]}]]);
 const ref=(col,id)=>({key:col+'/'+id});const snap=(key)=>({exists:m.has(key),data:()=>m.get(key)});
 const farm={collection:col=>({where:(field,op,value)=>({limit:n=>({col,field,value,n})})})};
 const tx={get:async r=>r.key?snap(r.key):({docs:[...m.keys()].filter(k=>k.startsWith(r.col+'/')&&m.get(k)[r.field]===r.value).slice(0,r.n).map(snap)})};
 const fail=(code,msg)=>{throw Object.assign(Error(msg),{code});};
 return {m,tx,opts:{farm,ref,day,today,fail,ids:['a'],itemId:'feed',stock:{},note:'Rapport reçu le lendemain'}};
}
const denied=(p,code='failed-precondition')=>assert.rejects(p,e=>e.code===code);
test('fenêtre civile : hier, jour courant, date future ou invalide, plus de 31 jours',()=>{const {opts}=fixture();assert.deepEqual(guard.windowDays(day,today,opts.fail),[day,today]);assert.deepEqual(guard.windowDays(today,today,opts.fail),[today]);for(const d of ['2026-12-18','2026-11-31'])assert.throws(()=>guard.windowDays(d,today,opts.fail),/invalide/);assert.throws(()=>guard.windowDays('2026-11-15',today,opts.fail),/31 jours/);});
test('réforme rétroactive avant tout rapport et mouvement ultérieur',async()=>{const s=fixture();s.m.set('subjects_movements/m',{source:'REAL_OPERATION',buildingId:'a',date:day});await guard.subject(s.tx,s.opts);});
test('réforme bloquée par rapport du jour ou ultérieur',async()=>{for(const d of [day,today]){const s=fixture();s.m.set('daily_entries/a_'+d,{});await denied(guard.subject(s.tx,s.opts));}});
test('transfert ultérieur entrant ou sortant bloque la réforme',async()=>{for(const field of ['buildingId','fromBuildingId','toBuildingId']){const s=fixture();s.m.set('subjects_movements/m',{source:'REAL_OPERATION',[field]:'a',date:today});await denied(guard.subject(s.tx,s.opts));}});
test('rapport d’un autre bâtiment ne bloque pas la réforme locale',async()=>{const s=fixture();s.m.set('daily_entries/b_'+today,{});await guard.subject(s.tx,s.opts);});
test('achat rétroactif avant rapport avec motif autorisé',async()=>{const s=fixture();await guard.purchase(s.tx,s.opts);});
test('achat sans motif rétroactif interdit',async()=>{const s=fixture();await denied(guard.purchase(s.tx,{...s.opts,note:' '}),'invalid-argument');});
test('achat bloqué par un rapport dans chacun des bâtiments réels',async()=>{for(const b of ['a','b','c']){const s=fixture();s.m.set('daily_entries/'+b+'_'+today,{});await denied(guard.purchase(s.tx,s.opts));}});
test('achat bloqué par achat ultérieur selon la date camerounaise',async()=>{const s=fixture();await denied(guard.purchase(s.tx,{...s.opts,stock:{lastPurchaseDate:new Date('2026-12-16T23:00:00Z')}}));});
test('achat bloqué par mouvement d’intrant ultérieur, y compris ajustement V1',async()=>{for(const fields of [{date:today},{createdAt:new Date('2026-12-16T23:00:00Z')},{}]){const s=fixture();s.m.set('items_movements/m',{itemId:'feed',...fields});await denied(guard.purchase(s.tx,s.opts));}});
test('achat non bloqué par mouvement antérieur ou autre intrant',async()=>{const s=fixture();s.m.set('items_movements/m',{itemId:'feed',date:day});s.m.set('items_movements/n',{itemId:'other',date:today});await guard.purchase(s.tx,s.opts);});
test('historique excessif ou référentiel incomplet : refus sûr',async()=>{const s=fixture();for(let i=0;i<501;i++)s.m.set('subjects_movements/m'+i,{source:'REAL_OPERATION',buildingId:'a',date:day});await denied(guard.subject(s.tx,s.opts));s.m.delete('farm_layout/current');await denied(guard.purchase(s.tx,s.opts));});
