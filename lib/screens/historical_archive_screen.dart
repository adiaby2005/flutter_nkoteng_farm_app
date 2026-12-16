import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import '../services/business_api.dart';

class HistoricalArchiveScreen extends StatefulWidget {
  const HistoricalArchiveScreen({super.key});
  @override State<HistoricalArchiveScreen> createState()=>_HistoricalArchiveScreenState();
}
class _HistoricalArchiveScreenState extends State<HistoricalArchiveScreen> {
  Map<String,dynamic>? _state,_plan;
  List<Map<String,dynamic>> _rows=[];
  String? _error,_cursor;
  bool _busy=false,_loaded=false;
  final _note=TextEditingController();
  @override void initState(){super.initState();_refresh();}
  @override void dispose(){_note.dispose();super.dispose();}
  Future<void> _run(Future<void> Function() fn) async {
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    try{await fn();}catch(e){if(mounted)setState(()=>_error='$e');}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _readState() async {final s=await BusinessApi.call('nkHistoricalArchiveState',{});if(mounted)setState(()=>_state=s);}
  Future<void> _refresh()=>_run(_readState);
  Future<void> _pick()=>_run(()async{
    final f=await FilePicker.pickFile(type:FileType.custom,allowedExtensions:['json']);if(f==null)return;
    final bytes=await f.readAsBytes();if(bytes.length>16*1024*1024)throw Exception('Plan trop volumineux.');
    final p=Map<String,dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
    final m=p['manifest'];final b=p['batches'];
    if(p['schemaVersion']!=1||p['mode']!='ARCHIVE_ONLY'||m is! Map||b is! List||m['batches'] is! List||b.isEmpty||b.length>500||b.length!=(m['batches'] as List).length||b.any((v)=>v is! List||v.isEmpty||v.length>40)||p['manifestHash'] is! String)throw Exception('Plan historique non reconnu.');
    if(mounted)setState(()=>_plan=p);
  });
  bool get _eligible=>_state?['phase']=='FROZEN'&&_plan!=null&&(_plan!['manifest'] as Map)['cutoff']==_state?['openingDate']&&(_state?['initialized']!=true||_state?['manifestHash']==_plan?['manifestHash'])&&_state?['completed']!=true;
  Future<void> _import()async{
    if(!_eligible||_busy)return;
    final note=_note.text.trim();if(note.isEmpty){setState(()=>_error='Motif obligatoire.');return;}
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmer l’archive brute'),content:const Text('Aucun stock, effectif, solde ou document comptable ne sera modifié. Les lignes restent non rapprochées.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Annuler')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Archiver'))]));
    if(yes!=true||!mounted)return;
    await _run(()async{
      final p=_plan!;final batches=p['batches'] as List;
      await BusinessApi.call('nkHistoricalArchiveStart',{'manifest':p['manifest'],'manifestHash':p['manifestHash'],'confirmedArchiveOnly':true,'note':note});
      await _readState();if(!mounted)return;
      final received=Set<int>.from((_state!['received'] as List).map((x)=>(x as num).toInt()));
      for(var i=0;i<batches.length;i++){
        if(!mounted)return;if(received.contains(i))continue;
        final r=await BusinessApi.call('nkHistoricalArchiveBatch',{'manifestHash':p['manifestHash'],'index':i,'rows':batches[i]});
        if(!mounted)return;setState(()=>_state={..._state!,...r});
      }
      await _readState();
    });
  }
  Future<void> _page({bool reset=false})=>_run(()async{
    final r=await BusinessApi.call('nkHistoricalArchivePage',{'limit':40,if(!reset&&_cursor!=null)'cursor':_cursor});
    if(mounted)setState((){if(reset)_rows=[];_rows.addAll((r['rows'] as List).map((v)=>Map<String,dynamic>.from(v as Map)));_cursor=r['nextCursor'] as String?;_loaded=true;});
  });
  void _detail(Map<String,dynamic> r){showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:Text('${r['sheet']} — ligne ${r['row']}'),content:SizedBox(width:500,child:SingleChildScrollView(child:SelectableText('${r['date']}\nArchive non rapprochée\n\n${r['raw']}'))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fermer'))]));}
  @override Widget build(BuildContext context){final m=_plan?['manifest'] as Map?;return Scaffold(appBar:AppBar(title:const Text('Archives historiques'),actions:[IconButton(onPressed:_busy?null:_refresh,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Import d’archives brutes uniquement. Aucun effet sur les stocks ni la trésorerie.'),
    if(_busy)const LinearProgressIndicator(),if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
    if(_state!=null)Card(child:ListTile(title:Text('Phase : ${_state!['phase']}'),subtitle:Text('Clôture : ${_state!['openingDate']??'non fixée'}\nLignes archivées : ${_state!['imported']} / ${_state!['rowCount']}\n${_state!['completed']==true?'Archive terminée':'Archive non terminée'}'))),
    OutlinedButton.icon(onPressed:_busy?null:_pick,icon:const Icon(Icons.folder_open),label:const Text('Sélectionner le plan JSON local')),
    if(m!=null)...[Text('Plan : ${m['rowCount']} lignes — clôture ${m['cutoff']}'),SelectableText('${_plan!['manifestHash']}'),Text('Exclusions : ${_plan!['excluded']}'),TextField(controller:_note,enabled:!_busy,decoration:const InputDecoration(labelText:'Motif de l’archivage')),FilledButton(onPressed:_eligible&&!_busy?_import:null,child:const Text('Importer / reprendre l’archive'))],
    if(_state?['phase']!='FROZEN')const Text('Import bloqué jusqu’au gel et à la fixation de la clôture définitive.',style:TextStyle(color:Colors.red)),
    const Divider(),OutlinedButton(onPressed:_busy?null:()=>_page(reset:true),child:const Text('Consulter les archives')),
    if(_loaded&&_rows.isEmpty)const Text('Aucune ligne archivée.'),
    for(final r in _rows)ListTile(title:Text('${r['sheet']} — ligne ${r['row']}'),subtitle:Text('${r['date']} | non rapprochée'),onTap:()=>_detail(r)),
    if(_cursor!=null)OutlinedButton(onPressed:_busy?null:()=>_page(),child:const Text('Page suivante')),
  ]));}
}
