import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';
import 'real_subject_history_screen.dart';

class RealSubjectsScreen extends StatefulWidget {
  const RealSubjectsScreen({super.key});
  @override
  State<RealSubjectsScreen> createState() => _RealSubjectsScreenState();
}

class _RealSubjectsScreenState extends State<RealSubjectsScreen> {
  List<Map<String, dynamic>> _rows = [];
  Map<String, dynamic>? _pending;
  String? _day, _openingDate, _error;
  bool _busy = false;
  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_busy || _pending != null) { return; }
    setState(() { _busy = true; _error = null; _rows = []; _day = null; });
    try {
      final data = await BusinessApi.call('nkRealSubjectsState', {});
      if (mounted) {
        setState(() {
          _day = data['date'] as String;
          _openingDate = data['openingDate'] as String;
          _rows = (data['rows'] as List).map((x) => Map<String, dynamic>.from(x as Map)).toList();
        });
      }
    } catch (e) { if (mounted) { setState(() => _error = '$e'); } }
    finally { if (mounted) { setState(() => _busy = false); } }
  }

  Future<void> _start(Map<String, dynamic> row, String action) async {
    if (_busy || _day == null || _pending != null) { return; }
    final data = await showDialog<Map<String, dynamic>>(context: context,
      builder: (_) => _SubjectOperationDialog(row: row, action: action, day: _day!, openingDate: _openingDate!, targets: _rows.where((x) => x['buildingId'] != row['buildingId'] && x['active'] == true).toList()));
    if (!mounted || data == null) { return; }
    setState(() => _pending = {...data, 'requestId': BusinessApi.newRequestId()});
    await _send();
  }

  Future<void> _send() async {
    if (_busy || _pending == null) { return; }
    setState(() { _busy = true; _error = null; });
    try {
      await BusinessApi.call('nkRealSaveSubjectOperation', _pending!);
      if (!mounted) { return; }
      setState(() { _busy = false; _pending = null; });
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Opération confirmée.')));
      await _load();
    } catch (e) { if (mounted) { setState(() => _error = '$e'); } }
    finally { if (mounted) { setState(() => _busy = false); } }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Volailles — exploitation réelle'), actions: [IconButton(onPressed: _busy || _pending != null ? null : _load, icon: const Icon(Icons.refresh))]),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Effectifs courants des bâtiments réels, hors données de formation. Vente, réforme et transfert : date passée autorisée avant tout rapport ou mouvement ultérieur incompatible.'),
      if (_day != null) Text('Date comptable : $_day'),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
      if (_pending != null) ...[
        const Text('Résultat non confirmé. Réessayez avec la même référence pour éviter une double opération. En cas de refus définitif, actualisez après avoir vérifié le stock.', style: TextStyle(color: Colors.red)),
        FilledButton(onPressed: _busy ? null : _send, child: const Text('Réessayer avec la même référence')),
        OutlinedButton(onPressed: _busy ? null : () async {
          final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Abandonner cette tentative ?'), content: const Text('Si le serveur a déjà enregistré le mouvement, il reste valable. Vérifiez le stock actualisé avant toute nouvelle saisie.'), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Actualiser'))]));
          if (mounted && yes == true) { setState(() => _pending = null); await _load(); }
        }, child: const Text('Abandonner la tentative et actualiser')),
      ],
      if (_day != null) Text('Effectif du périmètre : ${_rows.fold<int>(0, (a, x) => a + (x['count'] as int))}'),
      for (final row in _rows) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${row['code']} — ${row['name']}', style: Theme.of(context).textTheme.titleMedium),
        Text('Effectif : ${row['count']} / ${row['capacity']}'),
        Text(row['active'] == true ? 'Lot actif • ${row['strain']}' : 'Lot clôturé'),
        OutlinedButton(onPressed: _busy||_pending!=null?null:()=>Navigator.push(context,MaterialPageRoute(builder:(_)=>RealSubjectHistoryScreen(buildingId:row['buildingId'] as String,name:row['code'] as String))),child:const Text('Historique des mouvements')),
        if (row['active'] == true) Text('Âge au début du lot : ${row['startAgeWeeks']} sem. + ${row['startAgeDays']} j'),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final action in (row['active'] == true ? <String>['SALE','REFORM','TRANSFER','CORRECT',if (row['count'] == 0) 'CLOSE'] : <String>['ENTRY']))
            OutlinedButton(onPressed: _busy || _pending != null || (action == 'TRANSFER' && !_rows.any((x) => x['buildingId'] != row['buildingId'] && x['active'] == true)) ? null : () => _start(row, action), child: Text(_labels[action]!)),
        ]),
      ]))),
    ]),
  );
}

const _labels = <String,String>{'ENTRY':'Nouveau lot','SALE':'Vente','REFORM':'Réforme','TRANSFER':'Transfert','CORRECT':'Correction','CLOSE':'Clôturer'};
class _SubjectOperationDialog extends StatefulWidget {
  final Map<String, dynamic> row;
  final List<Map<String, dynamic>> targets;
  final String action, day, openingDate;
  const _SubjectOperationDialog({required this.row, required this.action, required this.day, required this.openingDate, required this.targets});
  @override State<_SubjectOperationDialog> createState() => _SubjectOperationDialogState();
}
class _SubjectOperationDialogState extends State<_SubjectOperationDialog> {
  final _form = GlobalKey<FormState>();
  final _qty = TextEditingController(), _note = TextEditingController(), _price = TextEditingController(), _buyer = TextEditingController(), _strain = TextEditingController(), _weeks = TextEditingController(), _days = TextEditingController();
  String? _target;
  late String _selectedDay;
  @override void initState() {
    super.initState();
    _selectedDay=widget.day;
    if (widget.action == 'CORRECT') {
      _qty.text = '${widget.row['count']}'; _strain.text = '${widget.row['strain']}'; _weeks.text = '${widget.row['startAgeWeeks']}'; _days.text = '${widget.row['startAgeDays']}';
    }
  }
  @override void dispose() { for (final c in [_qty,_note,_price,_buyer,_strain,_weeks,_days]) { c.dispose(); } super.dispose(); }
  Widget _intField(TextEditingController c, String label, int min, int max) => TextFormField(controller: c, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: label), validator: (v) { final n = int.tryParse(v ?? ''); return n == null || n < min || n > max ? 'Entier entre $min et $max requis' : null; });
  Map<String,dynamic> _expected(Map<String,dynamic> row) => {'lotId':row['lotId'],'count':row['count']};
  void _validate() {
    if (!_form.currentState!.validate()) { return; }
    final a = widget.action;
    Navigator.pop(context, <String,dynamic>{'action':a,'date':_selectedDay,'buildingId':widget.row['buildingId'],'expected':_expected(widget.row),'note':_note.text.trim(),
      if (a != 'CLOSE') 'qty':int.parse(_qty.text),
      if (a == 'SALE') ...{'unitPrice':int.parse(_price.text),'buyerName':_buyer.text.trim()},
      if (a == 'TRANSFER') ...{'toBuildingId':_target,'expectedTarget':_expected(widget.targets.firstWhere((x) => x['buildingId'] == _target))},
      if (a == 'ENTRY' || a == 'CORRECT') ...{'strain':_strain.text.trim(),'startAgeWeeks':int.parse(_weeks.text),'startAgeDays':int.parse(_days.text)},
      if (a == 'CORRECT') 'expectedMeta':{'strain':widget.row['strain'],'startAgeWeeks':widget.row['startAgeWeeks'],'startAgeDays':widget.row['startAgeDays']},
    });
  }
  @override Widget build(BuildContext context) {
    final a = widget.action;
    return AlertDialog(title: Text('${_labels[a]} — ${widget.row['code']}'), content: SizedBox(width: 400, child: Form(key: _form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
      if (['REFORM','SALE','TRANSFER'].contains(a)) ListTile(title:Text('Date comptable : $_selectedDay'),trailing:const Icon(Icons.calendar_today),onTap:() async {
        final last=DateTime.parse(widget.day),cutoff=DateTime.parse(widget.openingDate).add(const Duration(days:1)),window=last.subtract(const Duration(days:31));
        final first=cutoff.isAfter(window)?cutoff:window;
        if(first.isAfter(last))return;
        final picked=await showDatePicker(context:context,initialDate:DateTime.parse(_selectedDay),firstDate:first,lastDate:last);
        if(mounted&&picked!=null){setState(()=>_selectedDay=picked.toIso8601String().substring(0,10));}
      }) else Text('Date : $_selectedDay'),
      Text('Effectif actuel : ${widget.row['count']}'),
      if (a != 'CLOSE') _intField(_qty, a == 'CORRECT' ? 'Nouvel effectif absolu' : 'Nombre de sujets', a == 'CORRECT' ? 0 : 1, (a == 'ENTRY' || a == 'CORRECT' ? widget.row['capacity'] : widget.row['count']) as int),
      if (a == 'SALE') ...[_intField(_price, 'Prix unitaire (FCFA)',1,100000000),TextFormField(controller:_buyer,maxLength:120,decoration:const InputDecoration(labelText:'Acheteur (facultatif)'))],
      if (a == 'TRANSFER') FormField<String>(validator: (_) => _target == null ? 'Destination obligatoire' : null, builder: (field) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [DropdownButton<String>(isExpanded:true,value:_target,hint:const Text('Bâtiment destinataire'),items:widget.targets.map((x)=>DropdownMenuItem<String>(value:x['buildingId'] as String,child:Text('${x['code']} — ${x['count']} sujets'))).toList(),onChanged:(v){setState(()=>_target=v);field.didChange(v);}),if(field.hasError)Text(field.errorText!,style:const TextStyle(color:Colors.red))])),
      if (a == 'ENTRY' || a == 'CORRECT') ...[
        if (a == 'CORRECT') Text('Conserver la date de référence initiale : ${DateTime.fromMillisecondsSinceEpoch(widget.row['startedAtMs'] as int,isUtc:true).add(const Duration(hours:1)).toIso8601String().substring(0,10)}'),
        TextFormField(controller:_strain,maxLength:100,decoration:const InputDecoration(labelText:'Souche'),validator:(v)=>(v??'').trim().isEmpty?'Souche obligatoire':null),
        _intField(_weeks,'Âge à la date de référence (semaines)',0,520),_intField(_days,'Jours supplémentaires',0,6),
      ],
      TextFormField(controller:_note,maxLength:500,decoration:const InputDecoration(labelText:'Motif obligatoire'),validator:(v)=>(v??'').trim().isEmpty?'Motif obligatoire':null),
      if (a == 'SALE') const Text('La vente sera journalisée. Aucun encaissement de trésorerie automatique dans ce lot.'),
    ])))), actions: [TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Annuler')),FilledButton(onPressed:_validate,child:const Text('Confirmer le mouvement'))]);
  }
}
