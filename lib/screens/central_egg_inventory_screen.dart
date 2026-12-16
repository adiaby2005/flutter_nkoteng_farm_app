import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

// Candidate: do not connect to HomeScreen before the coordinated cutover.
class CentralEggInventoryScreen extends StatefulWidget {
  final String? openingDay;
  const CentralEggInventoryScreen({super.key, this.openingDay});
  @override
  State<CentralEggInventoryScreen> createState() => _CentralEggInventoryScreenState();
}

class _CentralEggInventoryScreenState extends State<CentralEggInventoryScreen> {
  static const _labels = {'SMALL': 'Petits (P)', 'MEDIUM': 'Moyens (M)',
    'LARGE': 'Gros (G)', 'XL': 'Super gros (GS)', 'BROKEN': 'Cassés récupérables (C)'};
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  final _trays = {for (final g in _labels.keys) g: TextEditingController()};
  final _eggs = {for (final g in _labels.keys) g: TextEditingController()};
  Map<String, dynamic>? _state;
  String? _date, _error, _success, _fingerprint, _requestId;
  bool _busy = false, _confirmed = false;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() {
    _reason.dispose();
    for (final c in [..._trays.values, ..._eggs.values]) { c.dispose(); }
    super.dispose();
  }
  int? _qty(String? text, int max) {
    final v = int.tryParse((text ?? '').trim());
    return v != null && v >= 0 && v <= max ? v : null;
  }
  int? _total(String g) {
    final t = _qty(_trays[g]!.text, 3333333), e = _qty(_eggs[g]!.text, 29);
    if (t == null || e == null || t * 30 + e > 100000000) { return null; }
    return t * 30 + e;
  }
  int _old(String g) => (_state?['quantities'] as Map?)?[g] as int? ?? 0;
  String _format(String day) => '${day.substring(8, 10)}/${day.substring(5, 7)}/${day.substring(0, 4)}';
  Future<void> _load({String? message}) async {
    setState(() { _busy = true; _state = null; _error = null; _success = message; _confirmed = false; });
    try {
      final r = await BusinessApi.call('nkCentralEggStockState', {});
      if (!mounted) { return; }
      setState(() {
        _state = r; _date = widget.openingDay ?? r['today'] as String;
        for (final g in _labels.keys) {
          _trays[g]!.text = r['opened'] == true ? '${_old(g) ~/ 30}' : '';
          _eggs[g]!.text = r['opened'] == true ? '${_old(g) % 30}' : '';
        }
      });
    } catch (e) {
      if (mounted) { setState(() => _error = '$e'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }
  Future<void> _pickDate() async {
    final today = DateTime.parse(_state!['today'] as String);
    final first = _state!['lastMovementDate'] == null
        ? DateTime(2000) : DateTime.parse(_state!['lastMovementDate'] as String);
    final d = await showDatePicker(context: context, initialDate: DateTime.parse(_date!),
      firstDate: first, lastDate: today);
    if (!mounted || d == null) { return; }
    setState(() { _date = d.toIso8601String().substring(0, 10); _confirmed = false; });
  }
  Future<void> _save() async {
    if (_busy || _state == null || !_form.currentState!.validate()) { return; }
    if (!_confirmed || _labels.keys.any((g) => _total(g) == null)) {
      setState(() => _error = 'Vérifiez les quantités et confirmez le comptage de clôture.'); return;
    }
    final p = <String, dynamic>{'mode': _state!['opened'] == true ? 'COUNT' : 'OPENING',
      'date': _date, 'expectedRevision': _state!['revision'], 'layoutRevision': _state!['layoutRevision'],
      'quantities': {for (final g in _labels.keys) g: _total(g)!},
      'reason': _reason.text.trim(), 'confirmedClosing': true};
    final yes = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Confirmer le stock physique'),
      content: Text('Comptage de fin de journée du ${_format(_date!)}. Les opérations de stock à cette date ou avant seront clôturées. Les dépôts ne seront pas modifiés.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmer'))]));
    if (!mounted || yes != true) { return; }
    final fp = jsonEncode(p);
    if (_fingerprint != fp) { _fingerprint = fp; _requestId = BusinessApi.newRequestId(); }
    setState(() { _busy = true; _error = null; _success = null; });
    try {
      final result = await BusinessApi.call(widget.openingDay != null ? 'nkSaveCentralEggInventory' : 'nkCountCentralEggStock', {...p, 'requestId': _requestId});
      if (!mounted) { return; }
      _reason.clear();
      await _load(message: 'Inventaire enregistré : ${result['journalId']}');
    } catch (e) {
      if (mounted) { setState(() => _error = '$e'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }
  @override
  Widget build(BuildContext context) {
    final total = _labels.keys.fold<int>(0, (n,g) => n + (_total(g) ?? 0));
    return Scaffold(appBar: AppBar(title: const Text('Inventaire du magasin central'), actions: [
      IconButton(onPressed: _busy ? null : () => _load(), icon: const Icon(Icons.refresh), tooltip: 'Actualiser')]),
      body: Form(key: _form, child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        if (_success != null) Text(_success!, style: const TextStyle(color: Colors.green)),
        if (_state != null) ...[
          Text(_state!['opened'] == true ? (widget.openingDay != null ? 'Inventaire d’ouverture enregistré' : 'Régularisation physique') : 'Initialisation du stock réel', style: Theme.of(context).textTheme.titleLarge),
          const Text('Inventaire de fin de journée. 1 alvéole = 30 œufs. Ne saisir que les œufs physiquement disponibles ; exclure les gâtés.'),
          ListTile(title: const Text('Date du comptage'), subtitle: Text(_format(_date!)), trailing: const Icon(Icons.calendar_month), onTap: _busy || widget.openingDay != null ? null : _pickDate),
          for (final g in _labels.keys) Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_labels[g]!, style: const TextStyle(fontWeight: FontWeight.bold)),
            Row(children: [Expanded(child: TextFormField(controller: _trays[g], enabled: !_busy && !(widget.openingDay != null && _state!['opened'] == true),
              keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Alvéoles'),
              validator: (v) => _qty(v, 3333333) == null ? 'Entier requis' : null, onChanged: (_) => setState(() { _confirmed = false; }))),
              const SizedBox(width: 12), Expanded(child: TextFormField(controller: _eggs[g], enabled: !_busy && !(widget.openingDay != null && _state!['opened'] == true),
                keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Œufs isolés'),
                validator: (v) => _qty(v, 29) == null ? '0 à 29' : null, onChanged: (_) => setState(() { _confirmed = false; }))) ]),
            Text('Avant : ${_old(g)} · Après : ${_total(g) ?? '—'} · Écart : ${_total(g) == null ? '—' : _total(g)! - _old(g)}'),
          ]))),
          Text('Total : $total œufs (${total ~/ 30} alvéoles + ${total % 30} œufs)', style: Theme.of(context).textTheme.titleMedium),
          TextFormField(controller: _reason, enabled: !_busy && !(widget.openingDay != null && _state!['opened'] == true), maxLength: 500,
            decoration: const InputDecoration(labelText: 'Motif obligatoire'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Indiquez le motif' : null),
          CheckboxListTile(value: _confirmed, onChanged: _busy || (widget.openingDay != null && _state!['opened'] == true) ? null : (v) => setState(() => _confirmed = v == true),
            title: const Text('Je confirme le stock réel après tous les mouvements de cette journée.')),
          FilledButton(onPressed: _busy || !_confirmed || (widget.openingDay != null && _state!['opened'] == true) ? null : _save, child: const Text('Enregistrer l’inventaire')),
        ],
      ])),
    );
  }
}
