'use strict';
// Synthetic report for copy only. Never operational data.
const q=(SMALL,MEDIUM,LARGE,XL,BROKEN)=>({SMALL,MEDIUM,LARGE,XL,BROKEN});
const fixture={date:'2026-12-15',cutoff:'2026-12-14',revision:1,sourceVersion:'a'.repeat(64),rows:[
 {code:'P1',status:'OK',mortality:0,feedBags:9,waterLiters:800,eggs:q(180,2250,600,13,17),spoiled:0,production:3060},
 {code:'P2',status:'OK',mortality:0,feedBags:10,waterLiters:1000,eggs:q(560,2180,620,16,18),spoiled:0,production:3394},
 {code:'PT',status:'OK',mortality:0,feedBags:3.5,waterLiters:500,eggs:q(130,765,420,12,7),spoiled:0,production:1334}],values:{groups:{P1:{effectif:4353,souche:'Hy-Line',ageDays:301},P2:{effectif:4350,souche:'Hy-Line',ageDays:301},PT:{effectif:1933,souche:'Hy-Line',ageDays:301}},feedClosing:48,eggOut:q(0,0,0,0,60),eggClosing:q(2241,10921,3933,721,51),observations:'SIMULATION — ne pas importer',needs:''}};
module.exports=fixture;
