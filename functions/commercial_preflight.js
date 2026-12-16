'use strict';
// NK09C.1 — diagnostic historique en lecture seule, exclusivement administrateur.
const {isAdmin}=require('./access_guard');
const makeCore=require('./business_core');
const GRADES=['SMALL','MEDIUM','LARGE','XL'];
const ALL=[...GRADES,'BROKEN'];
const COLLECTIONS=['buildings','depots','stocks_eggs','egg_movements','depot_sales','customers','users'];
const LIMIT=1000,DETAIL_LIMIT=50;
const obj=x=>x&&typeof x==='object'&&!Array.isArray(x);
const qty=x=>Number.isSafeInteger(x)&&x>=0&&x<=100000000;
const money=x=>Number.isSafeInteger(x)&&x>=0&&x<=1000000000000;
const zero=()=>Object.fromEntries(ALL.map(g=>[g,0]));
const same=(a,b)=>ALL.every(g=>a[g]===b[g]);
const plus=(a,b)=>{for(const g of ALL)a[g]+=b[g];};
const saleType=x=>['SALE','BROKEN','BROKEN_SALE'].includes(x);
const transferType=x=>['TRANSFER_FARM_TO_DEPOT','TRANSFER_TO_DEPOT','FARM_TO_DEPOT','TRANSFER'].includes(x);
module.exports=opts=>{
 const {db,documentId,nowMs=()=>Date.now()}=opts;
 const {farm,users,uid,fail}=makeCore(opts);
 return async(_d,c)=>db.runTransaction(async tx=>{
  const actor=uid(c),u=await tx.get(users.doc(actor));
  if(!u.exists||!isAdmin(u.data(),c))fail('permission-denied','Diagnostic réservé à l’administrateur.');
  const data={},counts={},truncated=[];
  for(const col of COLLECTIONS){
   const snap=await tx.get(farm.collection(col).orderBy(documentId()).limit(LIMIT+1));
   if(snap.docs.length>LIMIT)truncated.push(col);
   data[col]=snap.docs.slice(0,LIMIT).map(s=>({id:s.id,d:s.data()}));counts[col]=data[col].length;
  }
  const findings={};
  function flag(code,id,detail={}){const f=findings[code]??(findings[code]={count:0,details:[]});f.count++;if(f.details.length<DETAIL_LIMIT)f.details.push({id,...detail});}
  for(const col of truncated)flag('SCAN_LIMIT',col);
  const buildings=new Map(data.buildings.map(x=>[x.id,x.d])),depots=new Map(data.depots.map(x=>[x.id,x.d]));
  const activeDepot=id=>depots.has(id)&&depots.get(id).active!==false&&depots.get(id).deletedAt==null;
  const farmTotal=zero(),depotTotal=zero();let global=null,stockValid=true;
  const depotStocks=[];const stockIds=new Set();
  function stock(row){const {id,d}=row;const q=zero();const canonical=d.eggsByGrade;
   const alias=d.goodByGrade;
   if(canonical!=null&&(!obj(canonical)||Object.keys(canonical).some(g=>!GRADES.includes(g)))){flag('INVALID_STOCK',id,{reason:'Calibres non reconnus'});return null;}
   if(alias!=null&&(!obj(alias)||GRADES.some(g=>!qty(alias[g]??0)))){flag('INVALID_STOCK',id,{reason:'Ancien champ goodByGrade invalide'});return null;}
   for(const g of GRADES){const v=canonical?.[g]??0;if(!(id==='FARM_GLOBAL'?Number.isSafeInteger(v)&&v>=0:qty(v))){flag('INVALID_STOCK',id,{reason:'Quantité invalide '+g});return null;}q[g]=v;}
   const b=d.brokenTotalEggs??0;if(!(id==='FARM_GLOBAL'?Number.isSafeInteger(b)&&b>=0:qty(b))){flag('INVALID_STOCK',id,{reason:'Casses invalides'});return null;}q.BROKEN=b;
   if(obj(alias)&&GRADES.some(g=>(alias[g]??0)!==q[g]))flag('STOCK_ALIAS_DIFFERENCE',id,{canonical:q,alias:Object.fromEntries(GRADES.map(g=>[g,alias[g]??0]))});
   const expected=GRADES.reduce((n,g)=>n+q[g],0);
   if(d.goodTotalEggs!=null&&d.goodTotalEggs!==expected)flag('STOCK_TOTAL_DIFFERENCE',id,{computed:expected,recorded:Number.isSafeInteger(d.goodTotalEggs)?d.goodTotalEggs:null});
   return q;
  }
  for(const row of data.stocks_eggs){const {id}=row;stockIds.add(id);const q=stock(row);if(!q){stockValid=false;continue;}
   if(id==='FARM_GLOBAL')global=q;
   else if(id.startsWith('BUILDING_')){if(!buildings.has(id.slice(9)))flag('ORPHAN_BUILDING_STOCK',id);plus(farmTotal,q);}
   else if(id.startsWith('DEPOT_')){const depotId=id.slice(6);if(!depots.has(depotId))flag('ORPHAN_DEPOT_STOCK',id);plus(depotTotal,q);if(depotStocks.length<DETAIL_LIMIT)depotStocks.push({depotId,quantities:q,active:activeDepot(depotId)});if(!activeDepot(depotId)&&ALL.some(g=>q[g]>0))flag('INACTIVE_DEPOT_STOCK',id);}
   else flag('UNKNOWN_STOCK',id);
  }
  if(!stockIds.has('FARM_GLOBAL'))flag('GLOBAL_MISSING','FARM_GLOBAL');
  else if(global&&stockValid&&!truncated.includes('stocks_eggs')&&!same(global,farmTotal))flag('GLOBAL_DIFFERENCE','FARM_GLOBAL',{recorded:global,computed:farmTotal});
  if(!buildings.size)flag('NO_BUILDING','buildings');
  if(!depots.size)flag('NO_DEPOT','depots');
  for(const [id,d] of depots){if(activeDepot(id)&&!stockIds.has('DEPOT_'+id))flag('DEPOT_STOCK_MISSING',id);}
  for(const row of data.users){const {id,d}=row;if(d.role==='DEPOT'&&d.active===true&&d.deletedAt==null){const scopes=d.depotScopeIds;
    if(!Array.isArray(scopes)||!scopes.length||scopes.some(x=>typeof x!=='string'||!activeDepot(x)))flag('DEPOT_USER_SCOPE',id,{validAssignments:Array.isArray(scopes)?scopes.filter(activeDepot).length:0});
  }}
  const ledger=new Map();
  function put(row,source){const v=ledger.get(row.id)??{};v[source]=row.d;ledger.set(row.id,v);}
  for(const row of data.depot_sales)put(row,'sale');
  let pending=0;
  for(const row of data.egg_movements){const {id,d}=row;const type=d.type;
   if(saleType(type)){put(row,'movement');continue;}
   if(transferType(type)){
    const depotId=d.to?.id??d.to?.depotId??d.depotId??null;
    const expected=['TRANSFER_FARM_TO_DEPOT','TRANSFER_TO_DEPOT'].includes(type);
    const received=d.received===true||d.status==='RECEIVED';
    if(d.status==='PENDING_RECEIPT'||d.received===false){pending++;flag('PENDING_TRANSFER',id,{depotId:typeof depotId==='string'?depotId:null,type});if(received)flag('AMBIGUOUS_TRANSFER',id,{type});}
    else if(expected&&!received)flag('AMBIGUOUS_TRANSFER',id,{type});
    if(!depotId||!depots.has(depotId))flag('TRANSFER_DEPOT_UNKNOWN',id,{type});
   }else if(d.totalAmount!=null||d.amountDue!=null||d.paymentStatus!=null)flag('UNKNOWN_FINANCIAL_MOVEMENT',id);
  }
  function balance(d){const total=d.totalAmount,paid=d.amountPaid,due=d.amountDue;if(!money(total)||!money(paid)||!money(due)||total!==paid+due)return null;
   const status=due===0?'PAID':paid===0?'UNPAID':'PARTIAL';
   // Certaines ventes historiques non réglées ont été marquées PARTIAL à tort.
   return {total,paid,due,status,recordedStatus:d.paymentStatus??null,depotId:d.depotId??d.from?.id??null};
  }
  let knownOutstanding=0,knownOutstandingCount=0,unknownBalances=0,duplicates=0;
  for(const [id,x] of ledger){const a=x.sale?balance(x.sale):null,b=x.movement?balance(x.movement):null;
   if(x.sale&&x.movement)duplicates++;
   if((x.sale&&!a)||(x.movement&&!b)){unknownBalances++;flag('INVALID_LEGACY_BALANCE',id);continue;}
   if(a&&b&&(a.total!==b.total||a.paid!==b.paid||a.due!==b.due||a.depotId!==b.depotId)){unknownBalances++;flag('LEDGER_DIFFERENCE',id,{saleDue:a.due,movementDue:b.due});continue;}
   const v=a??b;if(!v){unknownBalances++;flag('INVALID_LEGACY_BALANCE',id);continue;}
   if(!depots.has(v.depotId))flag('SALE_DEPOT_UNKNOWN',id);
   if([a,b].some(x=>x&&x.recordedStatus!=null&&x.status!==x.recordedStatus))flag('LEGACY_PAYMENT_STATUS_DIFFERENCE',id);
   if(v.due){knownOutstandingCount++;knownOutstanding+=v.due;flag('LEGACY_CUSTOMER_RECEIVABLE',id,{depotId:typeof v.depotId==='string'?v.depotId:null,due:v.due});}
  }
  const customerOwnership={assigned:0,unassigned:0};
  for(const {id,d} of data.customers){if(typeof d.depotId==='string'&&depots.has(d.depotId))customerOwnership.assigned++;else{customerOwnership.unassigned++;flag('CUSTOMER_OWNERSHIP_UNKNOWN',id);}}
  return {schemaVersion:1,readOnly:true,checkedAt:new Date(nowMs()).toISOString(),counts,truncated,detailLimit:DETAIL_LIMIT,
   stocks:{farmComputed:farmTotal,farmRecorded:global,depotComputed:depotTotal,complete:stockValid&&!truncated.includes('stocks_eggs'),depots:depotStocks},
   transfers:{pending},legacySales:{distinctIds:ledger.size,matchingIds:duplicates,knownOutstandingCount,knownOutstanding,unknownBalances,notAccountingBalance:true},customerOwnership,
   findings,reviewRequired:Object.keys(findings).length>0,activationAuthorized:false};
 });
};
