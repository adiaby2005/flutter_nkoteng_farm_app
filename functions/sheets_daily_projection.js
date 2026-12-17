'use strict';
// Candidate: only complete, freshly consolidated daily declarations. No Google writes.
const {createHash}=require('node:crypto');
const {day}=require('./sheets_preview');
const codes=['P1','P2','PT'],grades=['SMALL','MEDIUM','LARGE','XL','BROKEN'];
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
function integer(n,label){if(!Number.isSafeInteger(n)||n<0||n>1e9)throw Error(label+' invalide.');return n;}
function bags(n){if(typeof n!=='number'||!Number.isFinite(n)||n<0||n>1e6||Math.abs(n*1000-Math.round(n*1000))>1e-6)throw Error('Quantité aliment invalide.');return n;}
function text(s){if(typeof s!=='string'||s.length>1500||s.startsWith('='))throw Error('Texte non admissible.');return s;}
function project({date,rows,values,revision,sourceVersion,cutoff}){
 if(typeof date!=='string'||typeof cutoff!=='string'||day(date)!==date||day(cutoff)!==cutoff||date<=cutoff||!Number.isSafeInteger(revision)||revision<1||typeof sourceVersion!=='string'||! /^[a-f0-9]{64}$/.test(sourceVersion))throw Error('Date, clôture ou version invalide.');
 if(!Array.isArray(rows)||rows.length!==3||!codes.every(c=>rows.filter(r=>r.code===c&&r.status==='OK').length===1))throw Error('Trois rapports complets requis.');
 const r=codes.map(c=>rows.find(x=>x.code===c)),g=codes.map(c=>values?.groups?.[c]);
 const fields=[],review=[];const put=(header,value)=>fields.push({header,value});
 const sum=a=>a.reduce((x,y)=>x+y,0);const pair=(a,b,n)=>{put(a,Math.floor(n/30));put(b,n%30);};
 const effects=g.map(x=>integer(x?.effectif,'Effectif')),ages=g.map(x=>integer(x?.ageDays,'Âge')),strains=g.map(x=>text(x?.souche));
 if(new Set(strains).size===1)put('Souche',strains[0]);else review.push('SOUCHES_MULTIPLES');
 if(new Set(ages).size===1){put('Âge (jour)',ages[0]);}else review.push('AGES_MULTIPLES');
 // Âge semaine has its own workbook formatting/convention: retain untouched.
 const suffix=['P1','P2','Bâtiment PT'];
 put('Effectif Total',sum(effects));r.forEach((x,i)=>put('Effectif '+suffix[i],effects[i]));
 const mortality=r.map(x=>integer(x.mortality,'Mortalité'));r.forEach((x,i)=>put('Mortalité '+suffix[i],mortality[i]));put('Total Mortalité',sum(mortality));
 const feed=r.map(x=>bags(x.feedBags));r.forEach((x,i)=>put('Aliment '+suffix[i]+' (sacs)',feed[i]));put('Total Aliment (sacs)',sum(feed.map(x=>Math.round(x*1000)))/1000);
 const water=r.map(x=>integer(x.waterLiters,'Eau'));r.forEach((x,i)=>put('Eau '+suffix[i]+' (L)',water[i]));put('Total Eau (L)',sum(water));put('Stock Aliment (sacs)',bags(values.feedClosing));
 const production=r.map(x=>{const n=sum(grades.map(k=>integer(x.eggs?.[k],'Ponte '+k)))+integer(x.spoiled,'Gâtés');if(n!==x.production)throw Error('Production incohérente.');return n;});
 // Workbook AC adds AP:AR (broken eggs) separately. Export only intact eggs
 // in the per-building tray/remainder cells; spoiled eggs remain a review item.
 const intact=r.map(x=>sum(grades.filter(k=>k!=='BROKEN').map(k=>integer(x.eggs?.[k],'Ponte '+k))));
 pair('Ponte P1 (alv)','Ponte P1 (œufs)',intact[0]);pair('Ponte P2 (alv)','Ponte P2 (œufs)',intact[1]);pair('Bâtiment PT (alv)','Ponte Bâtiment PT (œufs)',intact[2]);
 // Existing Total Ponte (Oeufs) is a total, NOT isolated eggs (e.g. 7741 in historical row 299).
 put('Total Ponte (Alv)',Math.floor(sum(production)/30));put('Total Ponte (Oeufs)',sum(production));if(sum(effects)>0)put('% Ponte',sum(production)/sum(effects));else review.push('TAUX_NON_CALCULABLE');
 const out=sum(grades.map(k=>integer(values.eggOut?.[k],'Sorties')));if(out%30===0)put('Sortie (Alvéoles)',out/30);else review.push('SORTIES_OEUFS_ISOLES_NON_REPRESENTABLES');
 const stock=grades.map(k=>integer(values.eggClosing?.[k],'Stock œufs'));pair('Stock Magasin (alv)','Stock Magasin (œufs)',sum(stock));
 const labels=['Petits','Moyens','Gros','Super Gros'];labels.forEach((l,i)=>pair('Calibrage '+l+' (alv)','Calibrage '+l+' ('+(i===3?'oeufs':'œufs')+')',stock[i]));
 ['P1 Cassés (oeufs)','P2 Cassés (œufs)','Bâtiment PT cassés (oeufs)'].forEach((h,i)=>put(h,r[i].eggs.BROKEN));
 put('Observations',text(values.observations??''));put('Besoins',text(values.needs??''));
 if(sum(r.map(x=>x.spoiled))>0)review.push('GATES_NON_VENTILES_DANS_CLASSEUR');
 if(stock[4]>0)review.push('STOCK_CASSES_NON_VENTILE_DANS_CLASSEUR');
 const data={sheet:'Rapport Journalier',date,revision,sourceVersion,fields,review};return {...data,projectionHash:hash(data)};
}
module.exports={project,hash};
