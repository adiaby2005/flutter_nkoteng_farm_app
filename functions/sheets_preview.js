'use strict';
// NK12B.1: no write method. Plans only, no credentials stored.
const {createHash}=require('node:crypto');
const names=['Rapport Journalier','Suivi des Stocks Aliments','Suivi des Stocks Oeufs','Vaccins & Traitements','Ventes & Recettes','Dépenses'];
const sha=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
const DAY=86400000;
const GRID_FIELDS='spreadsheetId,properties(title),sheets(properties(title,sheetType),data(startRow,startColumn,rowData(values(userEnteredValue,effectiveValue))))';
async function sheetsHttpError(res,stage,token){
 let detail='';
 try { const body=await res.json(); if(typeof body?.error?.message==='string') detail=body.error.message; } catch { /* non-JSON or unavailable response */ }
 if(token)detail=detail.split(token).join('[REDACTED]');
 detail=detail.replace(/Bearer\s+[^\s,;]+/gi,'Bearer [REDACTED]').replace(/[\x00-\x1f\x7f]/g,' ').slice(0,400);
 return Error(`Google Sheets : HTTP ${res.status} (${stage})${detail? ' : '+detail : '.'}`);
}
const validDate=s=>typeof s==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(s)&&Number.isFinite(Date.parse(s))&&new Date(s+'T00:00:00Z').toISOString().slice(0,10)===s;
function day(v){if(validDate(v))return v;if(Number.isInteger(v)&&v>=36526&&v<=100000)return new Date(Date.UTC(1899,11,30)+v*DAY).toISOString().slice(0,10);return null;}
function col(n){let s='';while(n){n--;s=String.fromCharCode(65+n%26)+s;n=Math.floor(n/26);}return s;}
function spreadsheetId(input){const m=typeof input==='string'&&input.match(/^https:\/\/docs\.google\.com\/spreadsheets\/d\/([A-Za-z0-9_-]{20,200})(?:\/[^?#]*)?(?:[?#].*)?$/);if(!m)throw Error('URL Google Sheets native invalide.');return m[1];}
function layout(snapshot){if(snapshot?.schemaVersion!==1||JSON.stringify(snapshot.sheets?.map(s=>s.name))!==JSON.stringify(names))throw Error('Les six feuilles attendues sont obligatoires.');return snapshot.sheets.map(s=>({name:s.name,headers:s.headers.map(x=>x??null)}));}
function compare(expected,actual){return expected.map(s=>{const a=actual.find(x=>x.name===s.name);return {name:s.name,ok:!!a&&JSON.stringify(s.headers)===JSON.stringify(a.headers),missing:!a};});}
function previewDaily({snapshot,date,values,cutoff}){
 if(!validDate(date)||!validDate(cutoff)||date<=cutoff)throw Error('Date de rapport postérieure à la clôture requise.');
 const s=layout(snapshot)[0],source=snapshot.sheets[0];if(!Array.isArray(values)||!values.length)throw Error('Champs requis.');
 const found=source.rows.filter(r=>r.date===date||day(r.values?.[0])===date);if(found.length!==1)throw Error('Date absente ou dupliquée : insertion automatique interdite.');
 const r=found[0],used=new Set();const cells=values.map(({header,value})=>{
  const indexes=s.headers.flatMap((h,i)=>h===header?[i]:[]);if(indexes.length!==1||indexes[0]===0||used.has(header))throw Error('Colonne non unique ou protégée : '+header);used.add(header);
  if(typeof value!=='number'&&typeof value!=='string'||typeof value==='number'&&!Number.isFinite(value)||typeof value==='string'&&(value.length>1500||value.startsWith('=')))throw Error('Valeur non admissible.');
  const i=indexes[0],old=r.values[i]??null,formula=r.formulas?.[String(i+1)]??null;
  const status=formula?'FORMULA_PROTECTED':old===value?'UNCHANGED':old===null||old===''?'EMPTY_CANDIDATE':'EXISTING_VALUE_REVIEW';
  return {header,cell:col(i+1)+r.row,status,before:old,proposed:value};
 });
 return {mode:'PREVIEW_ONLY',date,row:r.row,cells,layoutHash:sha(s.headers),writeAllowed:false};
}
// Deliberately GET only, with fixed host and exact ranges; never forwards auth to a redirect.
async function probe({url,expected,token,fetchImpl=fetch}){
 const id=spreadsheetId(url);if(typeof token!=='string'||!token.trim())throw Error('Jeton OAuth local absent.');
 const ranges=expected.map(s=>`'${s.name.replaceAll("'","''")}'!A1:${col(s.headers.length)}1`);
 const p=new URLSearchParams();for(const r of ranges)p.append('ranges',r);p.set('fields',GRID_FIELDS);
 const res=await fetchImpl(`https://sheets.googleapis.com/v4/spreadsheets/${id}?${p}`,{method:'GET',headers:{Authorization:'Bearer '+token},redirect:'error',signal:AbortSignal.timeout(25000)});
 if(!res.ok)throw await sheetsHttpError(res,'lecture des six en-têtes',token);
 const body=await res.json();if(body.spreadsheetId!==id)throw Error('Identifiant du classeur incohérent.');
 const actual=(body.sheets??[]).map(s=>{const e=expected.find(x=>x.name===s.properties?.title);const data=s.data?.[0];const row=data?.rowData?.[0]?.values??[];if(s.properties?.sheetType!=='GRID'||!e|| (data?.startRow??0)!==0||(data?.startColumn??0)!==0)return {name:s.properties?.title,headers:[]};return {name:e.name,headers:Array.from({length:e.headers.length},(_,i)=>{const v=row[i]?.userEnteredValue;return v?.stringValue??(v==null?null:'[NON_TEXT]');})};});
 const checks=compare(expected,actual);return {mode:'READ_ONLY',title:body.properties?.title??'',checks,readyForMapping:checks.every(c=>c.ok),writeAllowed:false};
}
module.exports={layout,compare,previewDaily,probe,spreadsheetId,day,GRID_FIELDS,sheetsHttpError};
