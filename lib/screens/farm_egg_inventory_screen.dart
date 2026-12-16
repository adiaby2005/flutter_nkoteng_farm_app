import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

// Candidate for NK09C: mount only once the server-side inventory endpoints
// and the commercial rules have been activated together.
class FarmEggInventoryScreen extends StatefulWidget {
  const FarmEggInventoryScreen({super.key});

  @override
  State<FarmEggInventoryScreen> createState() => _FarmEggInventoryScreenState();
}

class _FarmEggInventoryScreenState extends State<FarmEggInventoryScreen> {
  static const _labels = {
    'SMALL': 'Small', 'MEDIUM': 'Medium', 'LARGE': 'Large',
    'XL': 'XL', 'BROKEN': 'Cassés',
  };
  final _reason = TextEditingController();
  final _fields = <String, Map<String, TextEditingController>>{};
  final _form = GlobalKey<FormState>();
  Map<String, dynamic>? _snapshot;
  String _mode = 'COUNT';
  bool _busy = false;
  String? _error, _success, _fingerprint, _requestId;

  static Map<String, dynamic> _map(dynamic value) =>
      Map<String, dynamic>.from(value as Map);
  List<Map<String, dynamic>> get _rows =>
      ((_snapshot?['rows'] as List?) ?? const []).map(_map).toList();
  @override
  void initState() {
    super.initState();
    _load();
  }
  void _disposeFields() {
    for (final row in _fields.values) {
      for (final c in row.values) {
        c.dispose();
      }
    }
    _fields.clear();
  }
  @override
  void dispose() {
    _disposeFields();
    _reason.dispose();
    super.dispose();
  }
  Future<void> _load() async {
    setState(() { _busy = true; _error = null; });
    try {
      final data = await BusinessApi.call('nkFarmEggInventoryState', {});
      if (!mounted) { return; }
      setState(() {
        _disposeFields();
        _snapshot = data;
        for (final r in _rows) {
          final q = _map(r['quantities']);
          _fields[r['buildingId'] as String] = {
            for (final g in _labels.keys)
              g: TextEditingController(text: '${q[g]}'),
          };
        }
        _fingerprint = null;
        _requestId = null;
      });
    } catch (e) {
      if (mounted) { setState(() => _error = '$e'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }
  int? _quantity(String? value) {
    final n = int.tryParse(value?.trim() ?? '');
    return n != null && n >= 0 && n <= 100000000 ? n : null;
  }
  int _total(String g) => _fields.values.fold<int>(0,
      (n, row) => n + (_quantity(row[g]!.text) ?? 0));
  Future<void> _save() async {
    if (_busy || _snapshot == null || !_form.currentState!.validate()) { return; }
    final payload = <String, dynamic>{
      'mode': _mode, 'date': _snapshot!['date'],
      'revision': _snapshot!['revision'], 'reason': _reason.text.trim(),
      'rows': [for (final r in _rows) {
        'buildingId': r['buildingId'],
        'quantities': {for (final g in _labels.keys)
          g: _quantity(_fields[r['buildingId']]![g]!.text)!},
      }],
    };
    final confirm = await showDialog<bool>(context: context, builder: (ctx) =>
        AlertDialog(title: const Text('Confirmer l’inventaire'),
          content: const Text('Les quantités physiques remplacent les stocks '
            'des bâtiments. Le stock global est recalculé. '
            'Les dépôts et les livraisons en transit restent inchangés.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Valider'))]));
    if (!mounted || confirm != true) { return; }
    final fingerprint = jsonEncode(payload);
    if (_fingerprint != fingerprint) {
      _fingerprint = fingerprint;
      _requestId = BusinessApi.newRequestId();
    }
    setState(() { _busy = true; _error = null; _success = null; });
    try {
      final result = await BusinessApi.call('nkSaveFarmEggInventory', {
        ...payload, 'requestId': _requestId,
      });
      if (!mounted) { return; }
      setState(() {
        _success = 'Inventaire enregistré : ${result['auditId']}';
        _snapshot = null;
      });
      _reason.clear();
      await _load();
    } catch (e) {
      if (mounted) { setState(() => _error = '$e'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }
  @override
  Widget build(BuildContext context) {
    final before = _snapshot == null ? <String, dynamic>{} : _map(_snapshot!['totals']);
    final recorded = _snapshot?['recordedGlobal'];
    final currentGlobal = recorded == null ? <String, dynamic>{} : _map(_map(recorded)['quantities']);
    return Scaffold(appBar: AppBar(title: const Text('Inventaire global des œufs'),
      actions: [IconButton(onPressed: _busy ? null : _load,
        tooltip: 'Actualiser (annule les saisies non enregistrées)',
        icon: const Icon(Icons.refresh))]),
      body: Form(key: _form, child: ListView(padding: const EdgeInsets.all(16), children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        if (_success != null) Text(_success!, style: const TextStyle(color: Colors.green)),
        if (_snapshot != null) ...[
          Text('Inventaire au ${_snapshot!['date']} (jour civil camerounais)'),
          const Text('Quantités en œufs, pas en alvéoles. 1 alvéole = 30 œufs.'),
          DropdownButtonFormField<String>(initialValue: _mode,
            decoration: const InputDecoration(labelText: 'Type d’inventaire'),
            items: const [DropdownMenuItem(value: 'COUNT', child: Text('Régularisation')),
              DropdownMenuItem(value: 'OPENING', child: Text('Initialisation'))],
            onChanged: _busy ? null : (v) { if (v != null) { setState(() => _mode = v); } }),
          const SizedBox(height: 12),
          const Text('Ventilation du stock physique', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final r in _rows) Card(child: Padding(padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['name']}${r['active'] == false ? ' (inactif)' : ''}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final g in _labels.keys) TextFormField(
                controller: _fields[r['buildingId']]![g], enabled: !_busy,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: '${_labels[g]} – œufs'),
                validator: (v) => _quantity(v) == null ? 'Entier positif ou zéro obligatoire' : null,
                onChanged: (_) => setState(() {}),
              ),
            ]))),
          const SizedBox(height: 12),
          const Text('Récapitulatif par calibre', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final g in _labels.keys) ListTile(
            title: Text('${_labels[g]} : ${_total(g)} œufs'),
            subtitle: Text('Bâtiments : ${before[g] ?? 0} · Global enregistré : ${currentGlobal[g] ?? 'absent'}'),
            trailing: Text('Écart ${_total(g) - (before[g] as num? ?? 0)}'),
          ),
          TextFormField(controller: _reason, enabled: !_busy, maxLength: 500,
            decoration: const InputDecoration(labelText: 'Motif obligatoire'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Indiquez le motif' : null),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Valider l’inventaire')),
        ],
      ])),
    );
  }
}
