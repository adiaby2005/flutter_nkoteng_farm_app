import 'package:material_ui/material_ui.dart';
import 'package:cloud_functions/cloud_functions.dart';
import '../services/business_api.dart';
import 'central_egg_inventory_screen.dart';
import 'farm_real_opening_screen.dart';
import 'depot_real_opening_screen.dart';
import 'training_buildings_screen.dart';
import 'treasury_screen.dart';

class FarmCutoverScreen extends StatefulWidget {
  const FarmCutoverScreen({super.key});
  @override
  State<FarmCutoverScreen> createState()=>_FarmCutoverScreenState();
}
class _FarmCutoverScreenState extends State<FarmCutoverScreen> {
  Map<String,dynamic>? _state,_pending;
  bool _busy=false,_backup=false,_stopped=false,_training=false,_continuity=false,_recipe=false,_openings=false,_activationRecipe=false;
  Map<String,dynamic>? _activationPending;
  String? _error,_date,_probeResult;
  final _backupRef=TextEditingController(),_note=TextEditingController();
  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_backupRef.dispose();_note.dispose();super.dispose();}
  Future<void> _load() async {
    if(_busy){return;}
    setState((){_busy=true;_error=null;_state=null;_pending=null;_backup=false;_stopped=false;_training=false;_continuity=false;_recipe=false;_openings=false;_activationRecipe=false;_activationPending=null;_probeResult=null;});
    try{
      final r=await BusinessApi.call('nkCutoverState',{});
      if(mounted){setState((){_state=r;_date=r['openingDate'] as String? ?? r['today'] as String;});}
    }catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _pick() async {
    final day=await showDatePicker(context:context,initialDate:DateTime.parse(_date!),firstDate:DateTime(2000),lastDate:DateTime.parse(_state!['today'] as String));
    if(mounted&&day!=null){setState(()=>_date=day.toIso8601String().substring(0,10));}
  }
  Future<void> _freeze() async {
    if(_busy||_state?['phase']!='TRAINING'||_state?['freezeAvailable']!=true){return;}
    if(_pending==null){
      if(!_backup||!_stopped||!_training||!_continuity||!_recipe||_backupRef.text.trim().isEmpty||_note.text.trim().isEmpty){setState(()=>_error='Toutes les confirmations, la référence de sauvegarde et le motif sont obligatoires.');return;}
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Suspendre les opérations ?'),content:const Text('Le gel verrouille les anciens circuits. Les inventaires devront être confirmés à la date de clôture commune avant l’activation. Les opérations non raccordées restent suivies hors application. Aucun retour automatique n’est disponible.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Annuler')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Geler définitivement les circuits historiques'))]));
      if(!mounted||yes!=true){return;}
      _pending={'openingDate':_date,'backupReference':_backupRef.text.trim(),'note':_note.text.trim(),'confirmedBackup':true,'confirmedStopped':true,'confirmedTraining':true,'confirmedContinuity':true,'confirmedCircuitRecipe':true,'requestId':BusinessApi.newRequestId()};
    }
    setState((){_busy=true;_error=null;});
    try{await BusinessApi.call('nkFreezeFarmForOpening',_pending!);if(!mounted){return;}setState(()=>_busy=false);await _load();}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _activate() async {
    if(_busy||_state?['phase']!='FROZEN'||_state?['activationAuthorized']!=true){return;}
    if(_activationPending==null){
      if(!_openings||!_activationRecipe){setState(()=>_error='Confirmez les ouvertures et la recette.');return;}
      final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Activer les données réelles ?'),content:const Text('Les anciens circuits resteront définitivement verrouillés. Les opérations réelles commencent après la date de clôture commune.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Annuler')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Activer'))]));
      if(!mounted||yes!=true){return;}
      _activationPending={'expectedRevision':_state!['phaseRevision'],'confirmedOpenings':true,'confirmedRecipe':true,'note':'Ouvertures et recette confirmées par administrateur.','requestId':BusinessApi.newRequestId()};
    }
    setState((){_busy=true;_error=null;});
    try{await BusinessApi.call('nkActivateFarm',_activationPending!);if(!mounted){return;}setState(()=>_busy=false);await _load();}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _probe() async {
    if(_busy||_state?['phase']!='TRAINING'){return;}
    setState((){_busy=true;_error=null;_probeResult=null;});
    try{
      final api=FirebaseFunctions.instanceFor(region:'us-central1');
      final checks=<String,Map<String,dynamic>>{'nkCommercialListDepots':{},'nkDailyWorkspaceState':{'date':_state!['today']},'nkRealInputsState':{},'nkRealSubjectsState':{}};
      int passed=0;
      for(final entry in checks.entries){
        try{await api.httpsCallable(entry.key).call(entry.value);throw Exception('${entry.key} : accès inattendu en formation.');}
        on FirebaseFunctionsException catch(e){if(e.code!='failed-precondition'||e.message!='Exploitation réelle non activée.'){throw Exception('${entry.key} : ${e.code} - ${e.message}');}passed++;}
      }
      if(mounted){setState(()=>_probeResult='$passed/${checks.length} circuits réels déployés et correctement bloqués.');}
    }catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _open(Widget page) async {await Navigator.push(context,MaterialPageRoute(builder:(_)=>page));if(mounted){await _load();}}
  @override
  Widget build(BuildContext context){
    final s=_state,enabled=!_busy&&_pending==null;
    final frozen=s?['phase']=='FROZEN',training=s?['phase']=='TRAINING',live=s?['phase']=='LIVE';
    return Scaffold(appBar:AppBar(title:const Text('Assistant de mise en service'),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),tooltip:'Actualiser')]),body:ListView(padding:const EdgeInsets.all(16),children:[
      if(_busy)const LinearProgressIndicator(),
      if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
      if(s!=null)...[
        Text(training?'FORMATION — aucun gel actif':frozen?'INITIALISATION — circuits historiques verrouillés':live?'EXPLOITATION — données réelles':'État non pris en charge',style:Theme.of(context).textTheme.titleLarge),
        ListTile(leading:Icon(s['layoutReady']==true?Icons.check_circle:Icons.warning),title:const Text('Référentiel P1, P2, PT'),subtitle:Text(s['layoutReady']==true?'Configuré':'Configurer dans Bâtiments et zones de suivi')),
        if(training)...[
          OutlinedButton.icon(onPressed:_busy?null:_probe,icon:const Icon(Icons.verified_user),label:const Text('Tester les nouveaux circuits')),
          if(_probeResult!=null)Text(_probeResult!,style:const TextStyle(color:Colors.green)),
          for(final blocker in (s['freezeBlockers'] as List? ?? [])) Text('$blocker',style:const TextStyle(color:Colors.red)),
          const Text('Ne geler qu’après sauvegarde vérifiée et inventaires physiques disponibles. Les dépenses, la trésorerie et les créances clients historiques restent à suivre séparément. Le gel n’active pas l’exploitation.',style:TextStyle(color:Colors.red)),
          ListTile(title:const Text('Trésorerie — consultation'),subtitle:const Text('Préparation de l’ouverture'),trailing:const Icon(Icons.chevron_right),onTap:_busy?null:()=>_open(const TreasuryScreen())),
          ListTile(title:const Text('Bâtiments de formation'),subtitle:const Text('Consulter les bâtiments hors référentiel avant le gel'),trailing:const Icon(Icons.chevron_right),onTap:_busy?null:()=>_open(const TrainingBuildingsScreen())),
          ListTile(title:const Text('Date de clôture commune'),subtitle:Text(_date??'—'),trailing:const Icon(Icons.calendar_month),onTap:enabled?_pick:null),
          TextField(controller:_backupRef,enabled:enabled,decoration:const InputDecoration(labelText:'Référence de sauvegarde vérifiée')),
          TextField(controller:_note,enabled:enabled,decoration:const InputDecoration(labelText:'Motif de mise en service')),
          CheckboxListTile(value:_backup,onChanged:enabled?(v)=>setState(()=>_backup=v==true):null,title:const Text('Sauvegarde complète effectuée et vérifiée.')),
          CheckboxListTile(value:_stopped,onChanged:enabled?(v)=>setState(()=>_stopped=v==true):null,title:const Text('Toutes les opérations anciennes sont terminées et suspendues.')),
          CheckboxListTile(value:_training,onChanged:enabled?(v)=>setState(()=>_training=v==true):null,title:const Text('Les anciennes données concernées sont de formation.')),
          CheckboxListTile(value:_recipe,onChanged:enabled?(v)=>setState(()=>_recipe=v==true):null,title:const Text('Recette des circuits et des règles Firestore validée.')),
          CheckboxListTile(value:_continuity,onChanged:enabled?(v)=>setState(()=>_continuity=v==true):null,title:const Text('Suivi externe des dépenses, de la trésorerie et des créances historiques organisé.')),
          FilledButton(onPressed:_busy||s['layoutReady']!=true||s['freezeAvailable']!=true||(_pending==null&&(!_backup||!_stopped||!_training||!_recipe||!_continuity||_probeResult==null))?null:_freeze,child:Text(_pending==null?'Geler les anciens circuits':'Réessayer le gel')),
        ],
        if(frozen)...[
          Text('Date de clôture : ${s['openingDate']}'),
          ListTile(title:const Text('Trésorerie — soldes d’ouverture'),subtitle:const Text('Obligatoire avant activation'),trailing:const Icon(Icons.chevron_right),onTap:_busy?null:()=>_open(const TreasuryScreen())),
          ListTile(title:const Text('0. Archivage des bâtiments de formation'),subtitle:const Text('Hors référentiel réel uniquement'),trailing:const Icon(Icons.chevron_right),onTap:_busy?null:()=>_open(const TrainingBuildingsScreen())),
          ListTile(leading:Icon(s['centralOpened']==true?Icons.check_circle:Icons.inventory_2),title:const Text('1. Magasin central'),subtitle:Text(s['centralOpened']==true?'Initialisé':'À initialiser'),trailing:const Icon(Icons.chevron_right),onTap:_busy||s['centralOpened']==true?null:()=>_open(CentralEggInventoryScreen(openingDay:s['openingDate'] as String))),
          ListTile(leading:Icon(s['farmOpened']==true?Icons.check_circle:Icons.pets),title:const Text('2. Effectifs et intrants'),subtitle:Text(s['farmOpened']==true?'Initialisés':'À initialiser'),trailing:const Icon(Icons.chevron_right),onTap:_busy||s['centralOpened']!=true||s['farmOpened']==true?null:()=>_open(const FarmRealOpeningScreen())),
        ],
        const Divider(),
        Text('3. Distributeurs (${(s['depots'] as List).length})',style:Theme.of(context).textTheme.titleMedium),
        for(final raw in s['depots'] as List) ListTile(leading:Icon((raw as Map)['opened']==true?Icons.check_circle:Icons.store),title:Text('${raw['name']}'),subtitle:Text(raw['partial']==true?'Ouverture partielle à examiner':raw['opened']==true?'Initialisé':'À initialiser'),trailing:const Icon(Icons.chevron_right),onTap:!frozen||_busy||s['centralOpened']!=true||raw['opened']==true||raw['partial']==true?null:()=>_open(DepotRealOpeningScreen(depotId:raw['id'] as String,depotName:raw['name'] as String))),
        if(frozen)...[
          const Divider(),
          Text(s['activationAuthorized']==true?'Contrôles serveur des ouvertures réussis.':'Activation bloquée : vérifier les ouvertures, leurs soldes et les bâtiments de formation.',style:TextStyle(color:s['activationAuthorized']==true?Colors.green:Colors.red)),
          CheckboxListTile(value:_openings,onChanged:_busy||_activationPending!=null?(null):(v)=>setState(()=>_openings=v==true),title:const Text('Inventaires et soldes physiques rapprochés.')),
          CheckboxListTile(value:_activationRecipe,onChanged:_busy||_activationPending!=null?(null):(v)=>setState(()=>_activationRecipe=v==true),title:const Text('Recette et continuité opérationnelle confirmées.')),
          FilledButton(onPressed:_busy||s['activationAuthorized']!=true||(!_openings||!_activationRecipe)?null:_activate,child:Text(_activationPending==null?'Activer l’exploitation réelle':'Réessayer l’activation')),
        ],
      ],
    ]));
  }
}
