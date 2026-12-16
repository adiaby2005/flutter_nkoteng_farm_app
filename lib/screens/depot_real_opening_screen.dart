import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class DepotRealOpeningScreen extends StatefulWidget {
  final String depotId, depotName;
  const DepotRealOpeningScreen({super.key, required this.depotId, required this.depotName});
  @override
  State<DepotRealOpeningScreen> createState() => _DepotRealOpeningScreenState();
}

class _DepotRealOpeningScreenState extends State<DepotRealOpeningScreen> {
  static const grades = {'SMALL':'Petits (P)', 'MEDIUM':'Moyens (M)', 'LARGE':'Gros (G)', 'XL':'Super gros (GS)', 'BROKEN':'Cassés récupérables (C)'};
  final _fields = <String, TextEditingController>{};
  final _excluded = <String>{};
  Map<String, dynamic>? _state, _pending;
  bool _busy=false, _physical=false, _balance=false, _transit=false;
  String? _error, _message;
  TextEditingController _field(String key) => _fields.putIfAbsent(key, TextEditingController.new);
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { for (final c in _fields.values) { c.dispose(); } super.dispose(); }
  List<Map<String,dynamic>> get _transfers => (_state?['unresolvedTransfers'] as List? ?? []).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
  Future<void> _load() async {
    if (_busy) { return; }
    setState(() { _busy=true; _error=null; _state=null; _pending=null; _excluded.clear(); _physical=false; _balance=false; _transit=false; });
    try {
      final r=await BusinessApi.call('nkDepotOpeningState', {'depotId':widget.depotId});
      if (mounted) { setState(()=>_state=r); }
    } catch(e) { if (mounted) { setState(()=>_error='$e'); } }
    finally { if (mounted) { setState(()=>_busy=false); } }
  }
  int _number(String key,int max) {
    final n=int.tryParse(_field(key).text.trim());
    if(n==null || n<0 || n>max) { throw FormatException('$key : entier explicite entre 0 et $max requis.'); }
    return n;
  }
  bool get _ready => _state != null && _state!['freezeReady']==true && _state!['alreadyOpened']!=true && _state!['openingDate']!=null && (_state!['unknownTransferIds'] as List? ?? []).isEmpty;
  Future<void> _save() async {
    if (_busy || !_ready) { return; }
    try {
      if (_pending==null) {
        if (!_physical || !_balance || !_transit || _excluded.length!=_transfers.length) { throw const FormatException('Toutes les confirmations et exclusions individuelles sont requises.'); }
        final q=<String,int>{},cost=<String,int>{};
        for(final g in grades.keys) {
          q[g]=_number('$g.alv',3333333)*30+_number('$g.oeufs',29);
          if(q[g]!>100000000) { throw const FormatException('Quantité excessive.'); }
          cost[g]=_number('$g.valeur',1000000000000);
          if ((q[g]==0 && cost[g]!=0)||(q[g]!=0 && g!='BROKEN' && cost[g]==0)) { throw FormatException('Valeur d’acquisition incohérente : ${grades[g]}.'); }
        }
        final note=_field('note').text.trim();
        if(note.isEmpty || note.length>500) { throw const FormatException('Motif obligatoire (500 caractères maximum).'); }
        final balance=_number('Dette',1000000000000);
        final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmer l’ouverture du dépôt'),content:Text('Stock : ${q.values.fold<int>(0,(a,b)=>a+b)} œufs. Dette : $balance FCFA. Cette ouverture est unique.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Annuler')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmer'))]));
        if(!mounted || yes!=true) { return; }
        _pending={'depotId':widget.depotId,'date':_state!['openingDate'],'quantities':q,'costs':cost,'balance':balance,'note':note,'snapshotToken':_state!['snapshotToken'],'excludedTestTransferIds':_excluded.toList()..sort(),'confirmedPhysical':true,'confirmedBalance':true,'confirmedNoRealTransit':true,'requestId':BusinessApi.newRequestId()};
      }
      setState(() { _busy=true; _error=null; _message=null; });
      await BusinessApi.call('nkReconcileDepotOpening',_pending!);
      if(!mounted) { return; }
      setState(() { _pending=null; _busy=false; _message='Ouverture enregistrée.'; });
      await _load();
    } catch(e) { if(mounted) { setState(()=>_error='$e'); } }
    finally { if(mounted) { setState(()=>_busy=false); } }
  }
  Widget _input(String key,String label,bool enabled,{bool text=false})=>Padding(padding:const EdgeInsets.only(bottom:8),child:TextField(controller:_field(key),enabled:enabled,keyboardType:text?TextInputType.text:TextInputType.number,decoration:InputDecoration(labelText:label,border:const OutlineInputBorder())));
  @override
  Widget build(BuildContext context) {
    final s=_state, enabled=_ready&&!_busy&&_pending==null;
    return Scaffold(appBar:AppBar(title:Text('Ouverture — ${widget.depotName}'),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),tooltip:'Actualiser')]),body:ListView(padding:const EdgeInsets.all(16),children:[
      if(_busy) const LinearProgressIndicator(),
      if(_error!=null) Text(_error!,style:const TextStyle(color:Colors.red)),
      if(_message!=null) Text(_message!,style:const TextStyle(color:Colors.green)),
      if(s!=null) ...[
        Text('Date commune : ${s['openingDate']??'non définie'}'),
        if(s['alreadyOpened']==true) const Text('Ouverture déjà enregistrée ou partielle. Vérifier l’assistant.',style:TextStyle(color:Colors.green)),
        if(!_ready && s['alreadyOpened']!=true) const Text('Gel, magasin central ou rapprochement des transferts requis.',style:TextStyle(color:Colors.red)),
        if(_ready) ...[
          const Text('Saisissez les quantités physiques et leur valeur totale d’acquisition. Tous les champs sont obligatoires, y compris les zéros.'),
          for(final g in grades.keys) Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(grades[g]!,style:const TextStyle(fontWeight:FontWeight.bold)),Row(children:[Expanded(child:_input('$g.alv','Alvéoles',enabled)),const SizedBox(width:8),Expanded(child:_input('$g.oeufs','Œufs isolés',enabled))]),_input('$g.valeur','Valeur totale FCFA',enabled)]))),
          _input('Dette','Dette envers la ferme (FCFA)',enabled),
          if(_transfers.isNotEmpty) const Text('Confirmez chaque transfert ancien comme donnée de test. Ne cochez pas une livraison réelle non rapprochée.'),
          for(final t in _transfers) CheckboxListTile(value:_excluded.contains(t['id']),title:Text('${t['id']}'),subtitle:Text('${t['type']} · ${t['status']??'statut non renseigné'}'),onChanged:enabled?(v)=>setState((){if(v==true){_excluded.add(t['id'] as String);}else{_excluded.remove(t['id']);}}):null),
          _input('note','Motif / référence du comptage',enabled,text:true),
          CheckboxListTile(value:_physical,onChanged:enabled?(v)=>setState(()=>_physical=v==true):null,title:const Text('Je confirme le stock physique.')),
          CheckboxListTile(value:_balance,onChanged:enabled?(v)=>setState(()=>_balance=v==true):null,title:const Text('Je confirme la dette réelle, même nulle.')),
          CheckboxListTile(value:_transit,onChanged:enabled?(v)=>setState(()=>_transit=v==true):null,title:const Text('Aucune livraison réelle en transit non rapprochée.')),
          FilledButton(onPressed:_busy?null:_save,child:Text(_pending==null?'Valider l’ouverture':'Réessayer la même demande')),
        ],
      ],
    ]));
  }
}
