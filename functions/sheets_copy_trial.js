'use strict';
// NK12B.2: local, explicitly approved trial on a distinct TEST API copy only.
const {createHash}=require('node:crypto');
const {layout,probe,spreadsheetId,day,GRID_FIELDS,sheetsHttpError}=require('./sheets_preview');
const hash=x=>createHash('sha256').update(JSON.stringify(x)).digest('hex');
const SHEET='Rapport Journalier',HEADER='Ponte P1 (alv)',VALUE=102,TEST_DATE='2026-12-15';
const quoted=`'${SHEET}'`;
function column(n){let s='';while(n){n--;s=String.fromCharCode(65+n%26)+s;n=Math.floor(n/26);}return s;}
const scalar=v=>v?.numberValue??v?.stringValue??v?.boolValue??null;
function context({url,productionUrl,snapshot,token,fetchImpl=fetch}){
 const id=spreadsheetId(url),prod=spreadsheetId(productionUrl);if(id===prod)throw Error('La copie et le classeur de production doivent être distincts.');
 if(typeof token!=='string'||!token.trim())throw Error('Jeton OAuth local absent.');
 const expected=layout(snapshot),headers=expected[0].headers;
 if(headers.filter(h=>h===HEADER).length!==1||headers[0]!=='Date')throw Error('Correspondance de colonnes invalide.');
 const idx=headers.indexOf(HEADER);if(day(TEST_DATE)!==TEST_DATE||!day(snapshot.provisionalCutoff)||TEST_DATE<=snapshot.provisionalCutoff)throw Error('Date de test incompatible avec la clôture provisoire.');
 const base=`https://sheets.googleapis.com/v4/spreadsheets/${id}`;
 async function call(endpoint,method='GET',body){let r;try{r=await fetchImpl(endpoint,{method,headers:{Authorization:'Bearer '+token,...(body?{'Content-Type':'application/json'}:{})},...(body?{body:JSON.stringify(body)}:{}),redirect:'error',signal:AbortSignal.timeout(25000)});}catch{throw Error('Google Sheets : transport interrompu. Relancer la prévisualisation, sans répétition automatique.');}if(!r.ok)throw await sheetsHttpError(r,method==='PUT'?'écriture de test':'lecture de la grille',token);return r.json();}
 async function grid(range,startRow,startColumn){const p=new URLSearchParams({ranges:range});
 p.set('fields',GRID_FIELDS);
 const b=await call(base+'?'+p);if(b.spreadsheetId!==id||!b.properties?.title?.endsWith(' - TEST API'))throw Error('Copie TEST API non reconnue.');const s=b.sheets?.[0],d=s?.data?.[0];if(b.sheets?.length!==1||s?.properties?.title!==SHEET||s.properties.sheetType!=='GRID'||s.data?.length!==1||(d.startRow??0)!==startRow||(d.startColumn??0)!==startColumn)throw Error('Plage retournée incohérente.');return d.rowData??[];}
 async function preview(){const meta=await probe({url,expected,token,fetchImpl});if(!meta.title.endsWith(' - TEST API')||!meta.readyForMapping)throw Error('Copie TEST API ou six en-têtes non conformes.');
 const dates=await grid(quoted+'!A:A',0,0);if(dates.length>10000)throw Error('Colonne dates trop volumineuse pour cet essai.');
 const matches=dates.flatMap((r,i)=>i>0&&day(scalar(r.values?.[0]?.effectiveValue))===TEST_DATE?[i+1]:[]);if(matches.length!==1)throw Error('Date de test absente ou dupliquée.');const row=matches[0];
 const rs=await grid(`${quoted}!A${row}:${column(headers.length)}${row}`,row-1,0);if(rs.length!==1||day(scalar(rs[0].values?.[0]?.effectiveValue))!==TEST_DATE)throw Error('Date modifiée pendant la lecture.');
 const c=rs[0].values?.[idx]??{},entered=c.userEnteredValue,effective=c.effectiveValue;
 const before=scalar(effective),status=entered?.formulaValue!==undefined?'FORMULA_PROTECTED':entered?.numberValue===VALUE&&before===VALUE?'UNCHANGED':entered!=null||effective!=null?'EXISTING_VALUE_REVIEW':'EMPTY_CANDIDATE';
 const plan={mode:'TEST_COPY_ONLY',date:TEST_DATE,cell:column(idx+1)+row,header:HEADER,before,status,proposed:VALUE,synthetic:true};return {...plan,approvalHash:hash({id,prod,title:meta.title,headers,plan}),writeAllowed:status==='EMPTY_CANDIDATE'};}
 async function apply(approvalHash){if(typeof approvalHash!=='string'||!/^[a-f0-9]{64}$/.test(approvalHash))throw Error('Empreinte de prévisualisation requise.');const plan=await preview();if(plan.status==='UNCHANGED')return {...plan,result:'ALREADY_PRESENT_NO_WRITE'};if(!plan.writeAllowed||plan.approvalHash!==approvalHash)throw Error('Cellule protégée, conflit ou prévisualisation périmée.');
 const range=`${quoted}!${plan.cell}`;const p=new URLSearchParams({valueInputOption:'RAW'});const r=await call(base+'/values/'+encodeURIComponent(range)+'?'+p,'PUT',{range,majorDimension:'ROWS',values:[[VALUE]]});if(r.spreadsheetId!==id||r.updatedCells!==1)throw Error('Réponse écriture non confirmée. Relancer la prévisualisation.');const after=await preview();if(after.cell!==plan.cell||after.status!=='UNCHANGED')throw Error('Vérification après écriture incohérente. Examiner la copie.');return {...after,result:'TEST_WRITE_VERIFIED'};}
 return {preview,apply};
}
module.exports={context};
