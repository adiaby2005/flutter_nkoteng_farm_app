import 'dart:convert';
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'nk_report_fonts.dart';

class Nk12PeriodExport {
  static const keys=['date','status','production','effectif','rate','mortality','feedBags','waterLiters','broken','spoiled','eggOut','eggClosing','feedClosing','inflow','outflow','net','entries'];
  static const headers=['Date','Etat','Ponte (oeufs)','Effectif','Taux (%)','Mortalite','Aliment (sacs)','Eau (L)','Casses','Gates','Sorties oeufs','Stock oeufs','Stock aliment','Entrees FCFA','Sorties FCFA','Net FCFA','Ecritures'];
  static String display(Object? v)=>v==null?'':v is double?v.toStringAsFixed(3):'$v';
  // Presentation only: keep machine-readable CSV values unchanged.
  static String formatted(Object? v) {
    if(v==null)return 'N/D';
    if(v is! num)return '$v';
    final raw=v is int?v.toString():v.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'),'').replaceFirst(RegExp(r'\.$'),'');
    final parts=raw.split('.');
    final integer=parts.first.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>'\u202f');
    return parts.length==1?integer:'$integer,${parts[1]}';
  }
  static String statusLabel(Object? status)=>switch(status){
    'OK'=>'Validé', 'INCOMPLETE'=>'Incomplet', 'STALE'=>'À actualiser',
    'UNDECLARED'=>'Non déclaré', 'INCONSISTENT'=>'Incohérent', _=>'État inconnu',
  };
  static List<Map<String,dynamic>> rows(Map<String,dynamic> r)=>(r['rows'] as List).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
  static Uint8List csv(Map<String,dynamic> r){
    String cell(Object? v){final s=display(v).replaceAll('.',v is num?',':'.');return '"${s.replaceAll('"','""')}"';}
    final demo=r['demo']==true;
    final lines=[(demo?['Mode',...headers]:headers).map(cell).join(';'),for(final row in rows(r))(demo?['DEMONSTRATION - DONNEES FICTIVES',...keys.map((k)=>row[k])]:keys.map((k)=>row[k])).map(cell).join(';')];
    return Uint8List.fromList([0xef,0xbb,0xbf,...utf8.encode('${lines.join('\r\n')}\r\n')]);
  }
  static Future<Uint8List> pdf(Map<String,dynamic> r)async{
    final fonts=await NkReportFonts.load();
    final p=r['production'] as Map,f=r['finance'] as Map,doc=pw.Document(theme:fonts.theme);
    String n(Object? v)=>formatted(v);
    final rate=p['weightedRate']==null?'N/D':"${n(p['weightedRate'])} %";
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4.landscape,build:(_)=>[
      pw.Header(level:0,text:r['demo']==true?'DÉMONSTRATION — DONNÉES FICTIVES':'NKOTENG FARM — État de période'),pw.Text('${r['from']} au ${r['to']} | ${r['demo']==true?'Simulation locale - non comptable':'Exploitation réelle'}'),
      pw.Text('Rapports validés : ${p['completeDays']}/${p['days']} | Ponte totale : ${n(p['production'])} | Taux pondéré : $rate'),
      pw.Text('Flux entrants : ${n(f['inflow'])} FCFA | Flux sortants : ${n(f['outflow'])} FCFA | Net : ${n(f['net'])} FCFA'),
      pw.Text('Flux de trésorerie, pas un résultat comptable. N/D : donnée non disponible.'),pw.SizedBox(height:10),
      pw.TableHelper.fromTextArray(headers:['Date','État','Ponte','Effectif','Morts','Sacs','Eau L','Entrées','Sorties','Net'],data:[for(final row in rows(r))['date','status','production','effectif','mortality','feedBags','waterLiters','inflow','outflow','net'].map((k)=>k=='status'?statusLabel(row[k]):n(row[k])).toList()],cellStyle:const pw.TextStyle(fontSize:8),headerStyle:pw.TextStyle(fontSize:8,fontWeight:pw.FontWeight.bold)),
    ]));return doc.save();
  }
}
