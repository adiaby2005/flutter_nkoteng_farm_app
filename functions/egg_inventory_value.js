'use strict';
// Valeur d'inventaire privée : quantités en œufs, valeurs en FCFA entiers.
const GRADES=['SMALL','MEDIUM','LARGE','XL'];
const ALL=[...GRADES,'BROKEN'];
const MAX_Q=100000000, MAX_V=1000000000000;
const sum=v=>Object.values(v).reduce((a,b)=>a+b,0);
const zero=()=>Object.fromEntries(ALL.map(g=>[g,0]));
module.exports=core=>{
 const {fail,integer,ref,timestamp}=core;
 function vector(v,label,max=MAX_Q){
  if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).some(k=>!ALL.includes(k)))fail('invalid-argument',label+' invalide.');
  return Object.fromEntries(ALL.map(g=>[g,integer(v[g]??0,label+' '+g,0,max)]));
 }
 function historical(v,label,max){if(!Number.isSafeInteger(v)||v<0||v>max)fail('failed-precondition',label+' incohérent. Inventaire requis.');return v;}
 function physical(s){const q=Object.fromEntries(ALL.map(g=>[g,historical((g==='BROKEN'?s?.brokenTotalEggs:s?.eggsByGrade?.[g])??0,'Stock '+g,MAX_Q)]));if(s?.goodTotalEggs!=null&&s.goodTotalEggs!==GRADES.reduce((n,g)=>n+q[g],0))fail('failed-precondition','Total bons œufs incohérent avec les calibres. Inventaire requis.');return q;}
 function stockPatch(q){return {eggsByGrade:Object.fromEntries(GRADES.map(g=>[g,q[g]])),goodTotalEggs:GRADES.reduce((n,g)=>n+q[g],0),brokenTotalEggs:q.BROKEN,updatedAt:timestamp()};}
 async function load(tx,depotId,{required=true}={}){
  const sr=ref('stocks_eggs','DEPOT_'+depotId),vr=ref('depot_inventory_values',depotId);
  const ss=await tx.get(sr),vs=await tx.get(vr),q=physical(ss.exists?ss.data():{});
  if(!vs.exists){if(required)fail('failed-precondition','Inventaire d’ouverture valorisé requis.');return {sr,vr,ss,q,value:null};}
  const value=vs.data();
  if(value.depotId!==depotId||ALL.some(g=>value.quantities?.[g]!==q[g]))fail('failed-precondition','Stock physique et valorisé divergents. Rapprochement nécessaire.');
  const costs=Object.fromEntries(ALL.map(g=>[g,historical(value.costs?.[g],'Valeur '+g,MAX_V)]));
  if(ALL.some(g=>q[g]===0&&costs[g]!==0))fail('failed-precondition','Valeur résiduelle sans stock.');
  return {sr,vr,ss,q,value,costs};
 }
 // Quotient entier arrondi au franc le plus proche, sans erreur flottante.
 function prorata(value,part,total){if(total<=0||part<0||part>total)fail('failed-precondition','Prorata invalide.');return Number((BigInt(value)*BigInt(part)*2n+BigInt(total))/(2n*BigInt(total)));}
 function line(q,p){return prorata(q*p,1,30);}
 function write(tx,state,depotId,q,costs){
  for(const g of ALL){integer(q[g],'Stock '+g,0,MAX_Q);integer(costs[g],'Valeur '+g,0,MAX_V);if(q[g]===0&&costs[g]!==0)fail('failed-precondition','Valeur sans stock.');}
  tx.set(state.sr,{...stockPatch(q),depotId},{merge:true});
  tx.update(state.vr,{quantities:q,costs,updatedAt:timestamp()});
 }
 // Ventile exactement la facture entre marchandises reçues et pertes de transport.
 // Si le dépôt supporte les écarts, une perte est reconnue à coût de gros.
 function receiptCosts(delivery,received,damaged,originalBroken,responsibility,total){
  const q=delivery.quantities,p=delivery.pricePerTray,costs=zero();let loss=0;
  for(const g of GRADES){
   const good=received[g],broken=damaged[g];
   if(responsibility==='DEPOT'){
    // Le coût des œufs perdus est distinct de celui du stock vendable.
    const billed=line(q[g],p[g]);
    const goodCost=q[g]?prorata(billed,good,q[g]):0;
    const recoveredCost=q[g]?prorata(billed,good+broken,q[g]):0;
    costs[g]+=goodCost;costs.BROKEN+=recoveredCost-goodCost;loss+=billed-recoveredCost;
   }else{
    const billed=Number((BigInt(good)*BigInt(p[g])+BigInt(broken)*BigInt(p.BROKEN)+15n)/30n);
    const goodCost=Math.min(billed,line(good,p[g]));costs[g]+=goodCost;costs.BROKEN+=billed-goodCost;
   }
  }
  const originalCost=responsibility==='DEPOT'?line(q.BROKEN,p.BROKEN):line(originalBroken,p.BROKEN);
  const recovered=responsibility==='DEPOT'?(q.BROKEN?prorata(originalCost,originalBroken,q.BROKEN):0):originalCost;
  costs.BROKEN+=recovered;loss+=originalCost-recovered;
  if(sum(costs)+loss!==total)fail('failed-precondition','Ventilation de la facture incohérente.');
  return {costs,loss};
 }
 return {ALL,GRADES,MAX_Q,MAX_V,zero,sum,vector,physical,stockPatch,load,write,prorata,line,receiptCosts};
};
