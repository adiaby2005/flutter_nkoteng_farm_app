'use strict';
// NK14B.1 - local only; no Firebase SDK, authentication or network calls.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const {createHash} = require('node:crypto');
const {plan} = require('../functions/historical_archive');
const sha = bytes => createHash('sha256').update(bytes).digest('hex');
const cutoff = '2026-12-15';
const names = ['Rapport Journalier','Suivi des Stocks Aliments','Suivi des Stocks Oeufs','Vaccins & Traitements','Ventes & Recettes','Dépenses'];
const counts = [301,51,36,301,107,188];
const approved = new Map([[168,['2026-11-11',350000]],[169,['2026-11-30',60000]],[170,['2026-12-02',196000]],[177,['2026-12-07',36300]]]);
function prepare(data, workbookHash) {
  assert.equal(data.format,'NK14_STAGING_V1'); assert.equal(data.revision,2); assert.equal(data.writeAllowed,false);
  assert.equal(data.source.sha256,workbookHash,'Classeur différent');
  assert.equal(data.historyThrough,cutoff); assert.equal(data.firstOperatingDate,'2026-12-16');
  assert.deepEqual(data.sheets.map(s=>s.sheet),names);
  const actualCorrections = new Set();
  const snapshot = {schemaVersion:1,mode:'REVIEW_ONLY',sha256:workbookHash,provisionalCutoff:cutoff,sheets:[]};
  const summary=[];
  for(const [i,s] of data.sheets.entries()) {
    assert.equal(s.historyCandidates.length,counts[i]); assert.equal(s.correctionsPending.length,0);
    assert.equal(s.dateColumn,'Date'); assert(s.columns.every(x=>typeof x==='string'));
    const seen=new Set();
    const rows=[];
    function convert(r,status) {
      assert(Number.isSafeInteger(r.sourceRow)&&r.sourceRow>=2&&!seen.has(r.sourceRow),'Ligne invalide ou dupliquée'); seen.add(r.sourceRow);
      assert(Array.isArray(r.values)&&r.values.length===s.columns.length);
      assert(r.values.every(v=>v===null||typeof v==='string'||typeof v==='boolean'||(typeof v==='number'&&Number.isFinite(v))),'Valeur inattendue');
      assert(typeof r.date==='string'&&/^\d{4}-\d{2}-\d{2}$/.test(r.date)&&new Date(r.date+'T00:00:00Z').toISOString().slice(0,10)===r.date);
      assert(status==='CANDIDATE_REVIEW'?r.date<=cutoff:r.date==='2026-12-16');
      const flags=['SOURCE_CACHED_VALUES_ONLY'];
      if(i===5&&approved.has(r.sourceRow)) {
        assert.deepEqual([r.date,r.values[1]],approved.get(r.sourceRow));
        assert.equal(r.correction?.confirmedByUser,true); assert(Array.isArray(r.correction.originalValues));
        flags.push('USER_VALIDATED_CORRECTION: '+JSON.stringify(r.correction)); actualCorrections.add(r.sourceRow);
      } else assert(!r.correction,'Correction non autorisée');
      rows.push({row:r.sourceRow,date:r.date,values:[r.date,...r.values],flags,status});
    }
    s.historyCandidates.forEach(r=>convert(r,'CANDIDATE_REVIEW'));
    s.day16Review.forEach(r=>convert(r,'AFTER_CUTOFF'));
    snapshot.sheets.push({name:s.sheet,headers:[s.dateColumn,...s.columns],rows});
    summary.push({sheet:s.sheet,archived:s.historyCandidates.length,day16:s.day16Review.length,sourceExcluded:s.excludedCounts});
  }
  assert.equal(actualCorrections.size,4);
  const sales=data.sheets[4].historyCandidates, expenses=data.sheets[5].historyCandidates;
  function sum(rows,index){return rows.reduce((n,r)=>{const v=r.values[index];assert(v===null||Number.isSafeInteger(v));return n+(v??0)},0)}
  const financial={sales:sum(sales,10),receipts:sum(sales,11),expenses:sum(expenses,1)};
  assert.deepEqual(financial,{sales:62456300,receipts:58076000,expenses:61888964});
  const p=plan(snapshot);
  assert.equal(p.manifest.rowCount,984); assert.equal(p.batches.length,25); assert.equal(p.excluded.AFTER_CUTOFF,2);
  assert(p.batches.flat().every(r=>Buffer.byteLength(r.raw,'utf8')<=16000));
  return {p,summary,financial};
}
function main(){
  const [input,workbook,output,...rest]=process.argv.slice(2);
  if(!input||!workbook||rest.length)throw Error('Usage: node tools/Prepare-NK14B.cjs <staging.json> <source.xlsx> [plan.json]');
  const bytes=fs.readFileSync(input), workbookHash=sha(fs.readFileSync(workbook));
  assert.equal(sha(bytes),'e3acbea75fa9a5419fe0614221cac3f73963c0703c05e42261e24620f8921a31','JSON différent de la version V2 validée');
  assert.equal(workbookHash,'459571a82caf228727951152debfc9f83d2ac47339aeac4d667079999956ea7e','Empreinte du classeur inattendue');
  const {p,summary,financial}=prepare(JSON.parse(bytes.toString('utf8')),workbookHash);
  console.log(JSON.stringify({mode:p.mode,manifestHash:p.manifestHash,cutoff:p.manifest.cutoff,rows:p.manifest.rowCount,batches:p.batches.length,summary,financial,excluded:p.excluded,maxRowBytes:Math.max(...p.batches.flat().map(r=>Buffer.byteLength(r.raw)))},null,2));
  if(output)fs.writeFileSync(output,JSON.stringify(p,null,2)+'\n',{flag:'wx'});
  console.log('Simulation locale terminée. Aucune écriture Firebase.');
}
if(require.main===module)main();
module.exports={prepare};
