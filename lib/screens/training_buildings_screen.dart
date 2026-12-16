import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class TrainingBuildingsScreen extends StatefulWidget {
  const TrainingBuildingsScreen({super.key});
  @override
  State<TrainingBuildingsScreen> createState() => _TrainingBuildingsScreenState();
}
class _TrainingBuildingsScreenState extends State<TrainingBuildingsScreen> {
  Map<String,dynamic>? _data, _pending;
  String? _error;
  bool _busy=false;
  @override
  void initState(){super.initState();_load();}
  Future<void> _load() async {
    if(_busy){return;}
    setState((){_busy=true;_error=null;_data=null;});
    try{final r=await BusinessApi.call('nkTrainingBuildingsState',{});if(mounted){setState(()=>_data=r);}}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _confirm(Map row) async {
    String note='';
    final form=GlobalKey<FormState>();
    bool confirmed=false;
    String? reason;
    reason=await showDialog<String>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:Text('Archiver ${row['name']} ?'),content:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        const Text('Les documents historiques seront conservés. Aucun sujet réel ne doit être présent dans ce bâtiment.'),
        TextFormField(onChanged:(v)=>note=v,decoration:const InputDecoration(labelText:'Motif obligatoire'),validator:(v)=>v==null||v.trim().isEmpty?'Motif requis':v.trim().length>500?'500 caractères maximum':null),
        CheckboxListTile(value:confirmed,onChanged:(v)=>update(()=>confirmed=v==true),title:const Text('Je confirme qu’il s’agit uniquement de formation, sans sujets réels.')),
      ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Annuler')),FilledButton(onPressed:confirmed?(){if(form.currentState!.validate()){Navigator.pop(ctx,note.trim());}}:null,child:const Text('Archiver'))])));
    if(!mounted||reason==null){return;}
    setState(()=>_pending={'buildingId':row['id'],'token':row['token'],'note':reason,'confirmedTraining':true,'confirmedNoRealSubjects':true,'requestId':BusinessApi.newRequestId()});
    await _send();
  }
  Future<void> _send() async {
    if(_busy||_pending==null){return;}
    setState((){_busy=true;_error=null;});
    try{await BusinessApi.call('nkArchiveTrainingBuilding',_pending!);if(!mounted){return;}setState((){_pending=null;_busy=false;});await _load();}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Bâtiments de formation'),actions:[IconButton(onPressed:_busy||_pending!=null?null:_load,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Seuls les bâtiments hors P1, P2 et PT sont affichés. Archivage autorisé uniquement durant l’initialisation ; les historiques sont conservés.'),
    if(_busy)const LinearProgressIndicator(),
    if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
    if(_pending!=null)...[FilledButton(onPressed:_busy?null:_send,child:const Text('Réessayer avec la même référence')),OutlinedButton(onPressed:_busy?null:() async {setState(()=>_pending=null);await _load();},child:const Text('Actualiser et vérifier le résultat'))],
    if(_data!=null)for(final r in _data!['rows'] as List) Card(child:ListTile(title:Text('${r['name']}'),subtitle:Text('Effectif historique : ${r['historicalCount']??'non renseigné'}\n${r['archived']==true?'Archivé':r['realSource']==true?'Données réelles détectées — bloqué':'À examiner'}'),trailing:r['archived']==true?const Icon(Icons.check_circle):TextButton(onPressed:_busy||_pending!=null||_data!['phase']!='FROZEN'||r['realSource']==true?null:()=>_confirm(r as Map),child:const Text('Archiver')))),
  ]));
}
