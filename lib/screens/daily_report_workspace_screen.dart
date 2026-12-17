import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import '../services/business_api.dart';
import '../services/daily_report_document.dart';

/// Candidate screen: connect only after coordinated central-stock cutover.
class DailyReportWorkspaceScreen extends StatefulWidget {
  const DailyReportWorkspaceScreen({super.key});
  @override
  State<DailyReportWorkspaceScreen> createState() => _DailyReportWorkspaceScreenState();
}
class _DailyReportWorkspaceScreenState extends State<DailyReportWorkspaceScreen> {
  static const grades = {'SMALL':'P - Petits','MEDIUM':'M - Moyens','LARGE':'G - Gros','XL':'GS - Super gros','BROKEN':'C - Cassés récupérables'};
  final _requestIds = <String,String>{};
  String _date = DateTime.now().toUtc().add(const Duration(hours:1)).toIso8601String().substring(0,10);
  Map<String,dynamic>? _state;
  bool _busy = false;
  String? _error;
  String? _success;
  Map<String,dynamic> _map(dynamic x) => x is Map ? Map<String,dynamic>.from(x) : <String,dynamic>{};
  List<Map<String,dynamic>> _list(dynamic x) => x is List ? x.map(_map).toList() : [];
  String _id(String fn, Map<String,dynamic> p) => _requestIds.putIfAbsent('$fn:${jsonEncode(p)}', BusinessApi.newRequestId);
  @override
  void initState(){super.initState();_load();}
  Future<void> _load() async {
    setState((){_busy=true;_state=null;_error=null;});
    try { final r=await BusinessApi.call('nkDailyWorkspaceState',{'date':_date});if(mounted){setState(()=>_state=r);} }
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _pick() async {
    final now=DateTime.now().toUtc().add(const Duration(hours:1));
    final d=await showDatePicker(context:context,initialDate:DateTime.parse(_date),firstDate:DateTime(2000),lastDate:DateTime(now.year,now.month,now.day));
    if(!mounted||d==null){return;}setState((){_date=d.toIso8601String().substring(0,10);_success=null;});await _load();
  }
  Future<void> _submit(String fn,Map<String,dynamic> p) async {
    setState((){_busy=true;_error=null;_success=null;});
    try{await BusinessApi.call(fn,{...p,'requestId':_id(fn,p)});if(!mounted){return;}setState(()=>_success='Enregistrement confirmé.');await _load();}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _editGroup(Map<String,dynamic> row) async {
    final existing=row['status']=='OK';
    final feeds=_list(_state!['feeds']);
    final oldZones={for(final z in _list(row['detail'])) z['zone']:z};
    final zones=(row['zones'] as List).cast<String>();
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_ReportFormDialog(title:'Rapport ${row['code']} - $_date',builder:(f){
      final widgets=<Widget>[];
      for(final zone in zones){final old=oldZones[zone];widgets.addAll([Text(zone,style:const TextStyle(fontWeight:FontWeight.bold)),f.number('${zone}_mort','Mortalité',old?['mortality']),f.number('${zone}_feed','Aliment (sacs)',old?['feedBags'],decimal:true),f.number('${zone}_water','Eau (litres)',old?['waterLiters'])]);}
      widgets.add(f.dropdown('feed','Aliment consommé (si quantité > 0)',feeds,_map(row)['feedItemId']?.toString()));
      for(final g in grades.keys){widgets.addAll(f.egg(g,grades[g]!,_map(row['eggs'])[g]));}
      widgets.addAll([f.number('spoiled','Gâtés (oeufs)',row['spoiled']),f.text('cause','Cause mortalité',row['mortalityCause']),f.text('note','Note mortalité',row['mortalityNote'])]);return widgets;
    },payload:(f)=>{'buildingId':row['buildingId'],'date':_date,'mode':existing?'edit':'entry','expectedStamp':row['expectedStamp'], 'zoneReport':{'code':row['code'],'zones':[for(final z in zones){'zone':z,'mortality':f.integer('${z}_mort'),'feedBags':f.decimal('${z}_feed'),'waterLiters':f.integer('${z}_water')}],'feedItemId':f.selected['feed'],'mortalityCause':f.value('cause'),'mortalityNote':f.value('note')},'sections':{'eggs':{'goodByGrade':{for(final g in grades.keys.where((g)=>g!='BROKEN'))g:f.eggQty(g)},'brokenTotalEggs':f.eggQty('BROKEN'),'spoiledEggs':f.integer('spoiled')}}}));
    if(!mounted||result==null){return;}await _submit('nkSaveZoneDailyReport',result);
  }
  Future<void> _editDeclaration() async {
    final state=_state!;final old=_map(state['declaration']);final farmSuggestion=_map(state['farmPrefill']);final useFarm=old.isEmpty&&farmSuggestion['token'] is String;final initialFarm=useFarm?_map(farmSuggestion['values']):old;final groups=_map(initialFarm['groups']);final suggestion=_map(state['eggPrefill']);final useSuggestion=old.isEmpty&&suggestion['available']==true;final initialEggs=useSuggestion?_map(suggestion['values']):old;final available=_map(suggestion['availableBeforeOut']);
    final result=await showDialog<Map<String,dynamic>>(context:context,builder:(_)=>_ReportFormDialog(title:'Données de clôture - $_date',builder:(f){
      final widgets=<Widget>[const Text('Renseigner les valeurs réelles à la date du rapport. Ce complément déclaratif ne crée aucun mouvement de stock ni dépense. Les quantités obligatoires doivent être renseignées, y compris les zéros. Les champs facultatifs vides sont signalés comme non renseignés.')];
      if(useFarm)widgets.add(const Text('Effectifs, âge et intrants préremplis lorsque les journaux sont rapprochés. Vérifiez les valeurs proposées.'));
      if(old.isEmpty)for(final warning in (farmSuggestion['warnings'] as List? ?? const [])) {widgets.add(Text('$warning',style:const TextStyle(color:Colors.red)));}
      for(final g in ['P1','P2','PT']){final x=_map(groups[g]);widgets.addAll([Text(g,style:const TextStyle(fontWeight:FontWeight.bold)),f.number('${g}_effectif','Effectif global',x['effectif']),f.text('${g}_souche','Souche',x['souche'],mandatory:true),f.number('${g}_age','Âge total en jours (semaines x 7 + jours)',x['ageDays'])]);}
      widgets.addAll([f.number('feedIn','Entrées aliment (sacs)',initialFarm['feedIn'],decimal:true,optional:true),f.number('feedClosing','Stock aliment de clôture (sacs)',initialFarm['feedClosing'],decimal:true)]);
      if(useSuggestion)widgets.add(const Text('Sorties, stock et pertes préremplis depuis le journal central à cette date. Modifier les sorties recalcule le stock déclaré. Aucun mouvement réel ne sera créé.'));
      if(!useSuggestion&&old.isEmpty)widgets.add(Text('Préremplissage central indisponible : ${suggestion['reason']??'serveur non actualisé'}.',style:const TextStyle(color:Colors.red)));
      for(final g in grades.keys){widgets.addAll(f.egg('out_$g','Sorties ${grades[g]}',_map(initialEggs['eggOut'])[g],onChanged:useSuggestion?()=>f.recalculateStock(g,available[g]):null));widgets.addAll(f.egg('stock_$g','Stock ${grades[g]}',_map(initialEggs['eggClosing'])[g]));}
      if(useSuggestion)widgets.add(f.text('eggOverrideReason','Motif si écart avec le journal central',''));
      if(useFarm)widgets.add(f.text('farmOverrideReason','Motif si écart avec les données ferme préremplies',''));
      widgets.addAll([f.number('rodent','Oeufs mangés par les souris',initialEggs['rodent']),f.number('otherLoss','Autres pertes (hors gâtés de ponte)',initialEggs['otherLoss']),f.number('traysPacks','Stock alvéoles (paquets)',initialFarm['traysPacks'],optional:true),f.number('crates','Stock caisses',old['crates'],optional:true),f.text('treatment','Traitements déclarés',old['treatment']),f.text('observations','Observations',old['observations']),f.text('needs','Besoins',old['needs'])]);return widgets;
    },payload:(f)=>{'date':_date,'expectedRevision':state['declarationRevision'],'sourceVersion':state['sourceVersion'],if(useSuggestion)'eggSuggestionToken':suggestion['token'],if(useSuggestion)'eggOverrideReason':f.value('eggOverrideReason'),if(useFarm)'farmSuggestionToken':farmSuggestion['token'],if(useFarm)'farmOverrideReason':f.value('farmOverrideReason'),'values':{'confirmed':true,'groups':{for(final g in ['P1','P2','PT'])g:{'effectif':f.integer('${g}_effectif'),'souche':f.value('${g}_souche'),'ageDays':f.integer('${g}_age')}},'feedIn':f.value('feedIn').isEmpty?null:f.decimal('feedIn'),'feedClosing':f.decimal('feedClosing'),'eggOut':{for(final g in grades.keys)g:f.eggQty('out_$g')},'eggClosing':{for(final g in grades.keys)g:f.eggQty('stock_$g')},for(final k in ['rodent','otherLoss'])k:f.integer(k),for(final k in ['traysPacks','crates'])k:f.value(k).isEmpty?null:f.integer(k),for(final k in ['treatment','observations','needs'])k:f.value(k)}}));
    if(!mounted||result==null){return;}await _submit('nkSaveDailyDeclaration',result);
  }
  Future<void> _export(bool pdf) async {
    setState((){_busy=true;_error=null;});
    try{
      // Refresh from server before export; never reuse a stale local declaration.
      final fresh=await BusinessApi.call('nkDailyWorkspaceState',{'date':_date});if(!mounted){return;}setState(()=>_state=fresh);
      final report=_map(fresh['report']);if(report.isEmpty){throw Exception('Complément manquant ou périmé. Actualisez et confirmez les données.');}
      if(pdf){final bytes=await DailyReportDocument.pdf(report);if(!mounted){return;}await Printing.sharePdf(bytes:bytes,filename:'Rapport_Nkoteng_$_date.pdf');}
      else{await SharePlus.instance.share(ShareParams(text:DailyReportDocument.text(report)));}
    }catch(e){if(mounted){setState(()=>_error='$e');}}finally{if(mounted){setState(()=>_busy=false);}}
  }
  @override
  Widget build(BuildContext context){final s=_state;final report=_map(s?['report']);return Scaffold(appBar:AppBar(title:const Text('Rapport journalier consolidé'),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    ListTile(title:const Text('Date du rapport'),subtitle:Text(_date),trailing:const Icon(Icons.calendar_month),onTap:_busy?null:_pick),
    if(_busy)const LinearProgressIndicator(),if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),if(_success!=null)Text(_success!,style:const TextStyle(color:Colors.green)),
    if(s!=null)...[for(final r in _list(s['rows']))Card(child:ListTile(title:Text('${r['code']} - ${(r['zones'] as List).join(' / ')}'),subtitle:Text(r['status']=='OK'?'Enregistré : ${r['production']} oeufs, ${r['feedBags']} sacs, ${r['waterLiters']} L':r['status']=='MISSING'?'À saisir':'Historique ou incohérent : correction dédiée requise',style:TextStyle(color:r['status']=='OK'?Colors.green:Colors.red)),trailing:const Icon(Icons.edit),onTap:_busy||!['OK','MISSING'].contains(r['status'])?null:()=>_editGroup(r))),
      if(s['stale']==true)const Text('Les rapports ont changé : reconfirmez les données de clôture.',style:TextStyle(color:Colors.red)),
      FilledButton(onPressed:_busy||s['complete']!=true?null:_editDeclaration,child:const Text('Compléter et confirmer la clôture')),
      if(report.isNotEmpty)...[const Divider(),SelectableText(DailyReportDocument.text(report)),FilledButton.icon(onPressed:_busy?null:()=>_export(true),icon:const Icon(Icons.picture_as_pdf),label:const Text('Générer et partager le PDF')),OutlinedButton.icon(onPressed:_busy?null:()=>_export(false),icon:const Icon(Icons.share),label:const Text('Partager le texte (WhatsApp)'))]
    ]
  ]));}
}

class _ReportFormDialog extends StatefulWidget {
  final String title;
  final List<Widget> Function(_ReportFormDialogState) builder;
  final Map<String,dynamic> Function(_ReportFormDialogState) payload;
  const _ReportFormDialog({required this.title,required this.builder,required this.payload});
  @override
  State<_ReportFormDialog> createState()=>_ReportFormDialogState();
}
class _ReportFormDialogState extends State<_ReportFormDialog>{
  final _key=GlobalKey<FormState>();
  final _controllers=<String,TextEditingController>{};
  final selected=<String,String?>{};
  String? _error;
  bool _confirmed=false;
  TextEditingController controller(String k,dynamic v)=>_controllers.putIfAbsent(k,()=>TextEditingController(text:v?.toString()??''));
  String value(String k)=>_controllers[k]!.text.trim();
  int integer(String k)=>int.parse(value(k));
  double decimal(String k)=>double.parse(value(k).replaceAll(',','.'));
  int eggQty(String k)=>integer('${k}_a')*30+integer('${k}_u');
  Widget number(String k,String label,dynamic v,{bool decimal=false,int max=1000000000,bool optional=false,VoidCallback? onChanged})=>TextFormField(controller:controller(k,v),onChanged:onChanged==null?null:(_)=>onChanged(),keyboardType:TextInputType.numberWithOptions(decimal:decimal),decoration:InputDecoration(labelText:label),validator:(x){final raw=(x??'').trim();if(optional&&raw.isEmpty){return null;}final n=num.tryParse(raw.replaceAll(',','.'));final valid=decimal?RegExp(r'^\d+([,.]\d{1,3})?$').hasMatch(raw):RegExp(r'^\d+$').hasMatch(raw);return !valid||n==null||n<0||n>max?'Quantité invalide ou manquante':null;});
  Widget text(String k,String label,dynamic v,{bool mandatory=false})=>TextFormField(controller:controller(k,v),decoration:InputDecoration(labelText:label),maxLength:mandatory?100:500,validator:(x)=>mandatory&&(x??'').trim().isEmpty?'Champ obligatoire':null);
  void recalculateStock(String g,dynamic available){final a=int.tryParse(value('out_${g}_a')),u=int.tryParse(value('out_${g}_u'));if(a==null||u==null||a<0||u<0||u>29||available is! int)return;final n=available-a*30-u;if(n<0){_controllers['stock_${g}_a']?.clear();_controllers['stock_${g}_u']?.clear();return;}_controllers['stock_${g}_a']?.text=(n~/30).toString();_controllers['stock_${g}_u']?.text=(n%30).toString();}
  List<Widget> egg(String k,String label,dynamic v,{VoidCallback? onChanged}){final n=v is num?v.toInt():null;return [Padding(padding:const EdgeInsets.only(top:10),child:Text(label)),Row(children:[Expanded(child:number('${k}_a','Alvéoles',n==null?null:n~/30,max:33333333,onChanged:onChanged)),const SizedBox(width:12),Expanded(child:number('${k}_u','Oeufs isolés',n==null?null:n%30,max:29,onChanged:onChanged))])];}
  Widget dropdown(String k,String label,List<Map<String,dynamic>> items,String? old){final valid=items.any((i)=>i['id']==old);selected.putIfAbsent(k,()=>valid?old:null);return DropdownButtonFormField<String>(initialValue:selected[k],isExpanded:true,decoration:InputDecoration(labelText:label),items:[for(final i in items)DropdownMenuItem(value:i['id'].toString(),child:Text(i['name'].toString(),overflow:TextOverflow.ellipsis))],onChanged:(v)=>setState(()=>selected[k]=v));}
  @override
  void dispose(){for(final c in _controllers.values){c.dispose();}super.dispose();}
  @override
  Widget build(BuildContext context)=>AlertDialog(title:Text(widget.title),content:SizedBox(width:520,child:Form(key:_key,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[...widget.builder(this),CheckboxListTile(value:_confirmed,onChanged:(v)=>setState(()=>_confirmed=v==true),title:const Text('Je confirme les données saisies.')),if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red))])))),actions:[TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Annuler')),FilledButton(onPressed:!_confirmed?null:(){if(!_key.currentState!.validate()){return;}try{Navigator.pop(context,widget.payload(this));}catch(e){setState(()=>_error='$e');}},child:const Text('Enregistrer'))]);
}
