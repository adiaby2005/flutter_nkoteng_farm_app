import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class FarmLayoutScreen extends StatefulWidget {
  const FarmLayoutScreen({super.key});
  @override
  State<FarmLayoutScreen> createState() => _FarmLayoutScreenState();
}

class _FarmLayoutScreenState extends State<FarmLayoutScreen> {
  static const _groups = {'P1': 'Poussinière 1 — A1 + A2', 'P2': 'Poussinière 2 — B1 + B2', 'PT': 'Bâtiment 2000 — C'};
  final Map<String, String> _selected = {};
  List<Map<String, dynamic>> _buildings = [];
  int? _revision;
  bool _busy = false, _locked = false;
  String? _error, _message;
  Map<String, dynamic>? _pending;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; _message = null; _revision = null; });
    try {
      final r = await BusinessApi.call('nkFarmLayoutState', {});
      if (!mounted) { return; }
      setState(() {
        _buildings = (r['buildings'] as List).map((x) => Map<String, dynamic>.from(x as Map)).toList();
        _selected.clear();
        for (final x in r['assignments'] as List) {
          final a = Map<String, dynamic>.from(x as Map);
          _selected[a['code'] as String] = a['buildingId'] as String;
        }
        _revision = r['revision'] as int;
        _locked = r['locked'] == true;
        _pending = null;
      });
    } catch (e) {
      if (mounted) { setState(() => _error = '$e'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _save() async {
    if (_revision == null || _locked || _busy) { return; }
    if (_groups.keys.any((k) => !_buildings.any((b) => b['id'] == _selected[k] && b['active'] == true)) || _selected.values.toSet().length != 3) {
      setState(() => _error = 'Sélectionnez trois bâtiments actifs distincts.'); return;
    }
    final payload = _pending ??= {'expectedRevision': _revision, 'requestId': BusinessApi.newRequestId(), 'assignments': _groups.keys.map((k) => {'code': k, 'buildingId': _selected[k]}).toList()};
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final r = await BusinessApi.call('nkSaveFarmLayout', payload);
      if (!mounted) { return; }
      setState(() { _revision = r['revision'] as int; _pending = null; _message = 'Correspondances enregistrées. Aucun effectif ni stock modifié.'; });
    } catch (e) {
      if (mounted) { setState(() => _error = '$e. Réessayez la même demande ou actualisez pour vérifier son résultat.'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bâtiments et zones de suivi')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Associez les codes des rapports réels aux bâtiments existants. Les compartiments ne possèdent pas d’effectif indépendant. Ce réglage prépare la mise en service sans modifier les stocks.'),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
      if (_message != null) Text(_message!, style: const TextStyle(color: Colors.green)),
      if (_revision != null) ...[
        Text('Révision : $_revision${_locked ? ' — verrouillée' : ''}'),
        for (final g in _groups.entries) ...[
          const SizedBox(height: 12),
          Text(g.value, style: const TextStyle(fontWeight: FontWeight.bold)),
          DropdownButton<String>(
            isExpanded: true,
            value: _buildings.any((b) => b['id'] == _selected[g.key]) ? _selected[g.key] : null,
            hint: const Text('Sélectionner le bâtiment réel'),
            items: _buildings.map((b) => DropdownMenuItem<String>(value: b['id'] as String, enabled: b['active'] == true, child: Text('${b['name']}${b['active'] == true ? '' : ' (inactif)'}', overflow: TextOverflow.ellipsis))).toList(),
            onChanged: _busy || _locked || _pending != null ? null : (v) { if (v != null) { setState(() { _selected[g.key] = v; _message = null; }); } },
          ),
        ],
        FilledButton(onPressed: _busy || _locked ? null : _save, child: Text(_pending == null ? 'Enregistrer les correspondances' : 'Réessayer la même demande')),
      ],
      OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Actualiser')),
    ]),
  );
}
