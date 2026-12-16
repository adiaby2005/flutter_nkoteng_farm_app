import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../services/business_api.dart';
import '../services/nk12_period_export.dart';
import '../services/nk13_demo_report.dart';

class Nk12PeriodDashboard extends StatefulWidget {
  final bool demo;
  const Nk12PeriodDashboard({super.key,this.demo=false});
  @override State<Nk12PeriodDashboard> createState()=>_Nk12PeriodDashboardState();
}
class _Nk12PeriodDashboardState extends State<Nk12PeriodDashboard> {
  DateTime _from=DateTime.now(),_to=DateTime.now();
  Map<String,dynamic>? _report;
  bool _busy=false;String? _error;
  @override void initState(){super.initState();if(widget.demo){_report=Nk13DemoReport.create();_from=DateTime(2000,1,1);_to=DateTime(2000,1,3);}}
  String _day(DateTime d)=>'${d.year.toString().padLeft(4,'0')}-${d.month.toString().padLeft(2,'0')}-${d.day.toString().padLeft(2,'0')}';
  Future<void> _pick(bool start)async{final d=await showDatePicker(context:context,initialDate:start?_from:_to,firstDate:DateTime(2020),lastDate:DateTime.now());if(d!=null&&mounted)setState((){if(start){_from=d;}else{_to=d;}_report=null;_error=null;});}
  Future<void> _run(Future<void> Function() fn)async{if(_busy)return;setState((){_busy=true;_error=null;});try{await fn();}catch(e){if(mounted)setState(()=>_error='$e');}finally{if(mounted)setState(()=>_busy=false);}}
  Future<void> _load()=>_run(()async{setState(()=>_report=null);final r=widget.demo?Nk13DemoReport.create():await BusinessApi.call('nkPeriodReport',{'from':_day(_from),'to':_day(_to)});if(mounted)setState(()=>_report=r);});
  Future<void> _export(bool pdf)=>_run(()async{final r=_report!;final name="${widget.demo?'DEMO_NK13':'NK12'}_${r['from']}_${r['to']}";if(pdf){final bytes=await Nk12PeriodExport.pdf(r);if(mounted)await Printing.sharePdf(bytes:bytes,filename:'$name.pdf');}else{await SharePlus.instance.share(ShareParams(files:[XFile.fromData(Nk12PeriodExport.csv(r),mimeType:'text/csv')],fileNameOverrides:['$name.csv']));}});
  String _fmt(Object? v)=>Nk12PeriodExport.formatted(v);
  Widget _metric(String label,Object? value)=>Card(child:Padding(
    padding:const EdgeInsets.symmetric(horizontal:16,vertical:16),
    child:Row(children:[Expanded(flex:3,child:Text(label)),const SizedBox(width:12),Flexible(flex:2,child:Align(alignment:Alignment.centerRight,child:Text(_fmt(value),textAlign:TextAlign.right,style:TextStyle(fontWeight:FontWeight.bold,color:value==null?Colors.red:null))))]),
  ));
  Widget _productionBar(Map<String,dynamic> r,double max){
    final value=r['production'];
    return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Row(children:[
      SizedBox(width:100,child:Text('${r['date']}')),
      const SizedBox(width:8),
      Expanded(child:value is num?LinearProgressIndicator(value:max>0?(value/max).clamp(0.0,1.0).toDouble():0,minHeight:10):const SizedBox(height:10)),
      const SizedBox(width:8),
      SizedBox(width:80,child:Text(_fmt(value),textAlign:TextAlign.right,maxLines:1,overflow:TextOverflow.ellipsis,style:TextStyle(color:value==null?Colors.red:null))),
    ]));
  }
  @override Widget build(BuildContext context){final p=_report?['production'] as Map?,f=_report?['finance'] as Map?;final rows=_report==null?<Map<String,dynamic>>[]:Nk12PeriodExport.rows(_report!);final max=rows.fold<double>(0,(m,r)=>r['production'] is num&&(r['production'] as num)>m?(r['production'] as num).toDouble():m);return Scaffold(appBar:AppBar(title:Text(widget.demo?'Tableau de bord — DÉMO':'Tableau de bord réel')),body:ListView(padding:const EdgeInsets.all(16),children:[
    if(widget.demo)const Text('DÉMONSTRATION — DONNÉES FICTIVES. Aucun accès Firebase. Ne pas utiliser pour la comptabilité.',style:TextStyle(color:Colors.red,fontWeight:FontWeight.bold)) else const Text('Indicateurs par période de 1 à 31 jours, après la clôture. Les rapports incomplets ne sont pas assimilés à zéro.'),
    if(!widget.demo) Wrap(spacing:8,children:[OutlinedButton(onPressed:_busy?null:()=>_pick(true),child:Text('Du ${_day(_from)}')),OutlinedButton(onPressed:_busy?null:()=>_pick(false),child:Text('Au ${_day(_to)}'))]),FilledButton(onPressed:_busy?null:_load,child:const Text('Calculer')),
    if(_busy)const LinearProgressIndicator(),if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
    if(p!=null&&f!=null)...[
      Text('Rapports valides : ${p['completeDays']} / ${p['days']}',style:TextStyle(color:p['complete']==true?Colors.green:Colors.red)),
      _metric('Ponte totale (œufs)',p['production']),_metric('Taux de ponte pondéré (%)',p['weightedRate']),_metric('Mortalité',p['mortality']),_metric('Aliments consommés (sacs)',p['feedBags']),_metric('Eau consommée (L)',p['waterLiters']),_metric('Stock œufs au dernier jour',p['lastEggClosing']),_metric('Stock aliment au dernier jour',p['lastFeedClosing']),
      const Divider(),const Text('Trésorerie — flux effectifs, pas bénéfice'),_metric('Entrées (FCFA)',f['inflow']),_metric('Sorties (FCFA)',f['outflow']),_metric('Variation nette (FCFA)',f['net']),
      Wrap(spacing:8,children:[OutlinedButton.icon(onPressed:_busy?null:()=>_export(true),icon:const Icon(Icons.picture_as_pdf),label:const Text('PDF')),OutlinedButton.icon(onPressed:_busy?null:()=>_export(false),icon:const Icon(Icons.table_chart),label:const Text('CSV / Excel'))]),
      const Divider(),const Text('Production quotidienne'),
      for(final r in rows)_productionBar(r,max),
      const Divider(),
      for(final r in rows)ListTile(title:Text("${r['date']} — ${r['production']==null?'Production non disponible':'${_fmt(r['production'])} œufs'}"),subtitle:Text('${Nk12PeriodExport.statusLabel(r['status'])} | Mortalité : ${_fmt(r['mortality'])} | Flux net : ${_fmt(r['net'])} FCFA'),trailing:r['status']=='OK'?const Icon(Icons.check_circle,color:Colors.green):const Icon(Icons.warning,color:Colors.red)),
    ]
  ]));}
}
