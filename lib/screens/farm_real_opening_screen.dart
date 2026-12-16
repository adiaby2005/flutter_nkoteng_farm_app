import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

/// Candidate screen: route only once the coordinated write freeze is effective.
class FarmRealOpeningScreen extends StatefulWidget {
  const FarmRealOpeningScreen({super.key});
  @override
  State<FarmRealOpeningScreen> createState() => _FarmRealOpeningScreenState();
}

class _FarmRealOpeningScreenState extends State<FarmRealOpeningScreen> {
  Map<String, dynamic>? _state, _pending;
  final _fields = <String, TextEditingController>{};
  bool _busy = false, _physical = false, _archive = false, _all = false;
  String? _error, _message;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { for (final c in _fields.values) { c.dispose(); } super.dispose(); }

  List<Map<String, dynamic>> _rows(String key) =>
      (_state?[key] as List? ?? []).map((x) => Map<String, dynamic>.from(x as Map)).toList();
  TextEditingController _controller(String key) => _fields.putIfAbsent(key, TextEditingController.new);
  String _text(String key) => _controller(key).text.trim();
  int _int(String key, String label) {
    final n = int.tryParse(_text(key));
    if (n == null || n < 0) { throw FormatException('$label : entier positif ou nul obligatoire.'); }
    return n;
  }
  double _quantity(String key, String label) {
    final value = _text(key).replaceAll(',', '.');
    if (!RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(value)) { throw FormatException('$label : quantité obligatoire, trois décimales maximum.'); }
    final n = double.tryParse(value);
    if (n == null || !n.isFinite || n > 100000000) { throw FormatException('$label : quantité invalide.'); }
    return n;
  }
  Future<void> _load() async {
    if (_busy) { return; }
    setState(() { _busy = true; _error = null; _message = null; });
    try {
      final r = await BusinessApi.call('nkFarmRealOpeningState', {});
      if (!mounted) { return; }
      // Keep typed quantities when refreshing, but require new confirmation.
      setState(() { _state = r; _pending = null; _physical = false; _archive = false; _all = false; });
    } catch (e) {
      if (mounted) { setState(() => _error = '$e'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }
  Future<void> _save() async {
    final s = _state;
    if (_busy || s == null || s['opened'] == true || s['freezeReady'] != true) { return; }
    try {
      if (_pending == null) {
        if (!_physical || !_archive || !_all) { throw const FormatException('Les trois confirmations sont obligatoires.'); }
        final groups = _rows('groups').map((g) {
          final code = g['code'] as String;
          final count = _int('$code.count', 'Effectif $code');
          final weeks = _int('$code.weeks', 'Semaines $code');
          final days = _int('$code.days', 'Jours $code');
          final strain = _text('$code.strain');
          final capacity = g['capacity'];
          if (count == 0 || capacity is! num || count > capacity || weeks > 520 || days > 6 || strain.isEmpty) {
            throw FormatException('$code : effectif, capacité, souche ou âge invalide.');
          }
          return {'code': code, 'buildingId': g['buildingId'], 'count': count, 'strain': strain, 'ageWeeks': weeks, 'ageDays': days};
        }).toList();
        final items = _rows('items').map((i) => {'itemId': i['itemId'], 'quantity': _quantity('item.${i['itemId']}', '${i['name']}')}).toList();
        final note = _text('note');
        if (note.isEmpty || note.length > 500) { throw const FormatException('Motif obligatoire (500 caractères maximum).'); }
        _pending = {'date': s['openingDate'], 'groups': groups, 'items': items, 'note': note, 'snapshotToken': s['snapshotToken'], 'confirmedPhysical': true, 'confirmedReplaceTestLots': true, 'confirmedAllInputs': true, 'requestId': BusinessApi.newRequestId()};
      }
      setState(() { _busy = true; _error = null; _message = null; });
      final r = await BusinessApi.call('nkSaveFarmRealOpening', _pending!);
      if (!mounted) { return; }
      setState(() { _state = {...s, 'opened': true}; _pending = null; _message = 'Ouverture enregistrée : ${r['totalSubjects']} sujets, ${r['itemCount']} intrants. Les anciens lots de test sont archivés.'; });
    } catch (e) {
      if (mounted) { setState(() => _error = '$e${_pending == null ? '' : '\nRéessayez la même demande ou actualisez pour vérifier son résultat.'}'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }
  Widget _field(String key, String label, {String? hint, bool decimal = false, bool text = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(controller: _controller(key), enabled: !_busy && _pending == null && _state?['opened'] != true,
      keyboardType: text ? TextInputType.text : TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(labelText: label, helperText: hint, border: const OutlineInputBorder())),
  );
  @override
  Widget build(BuildContext context) {
    final s = _state;
    final enabled = !_busy && _pending == null && s?['opened'] != true;
    return Scaffold(appBar: AppBar(title: const Text('Ouverture réelle de la ferme')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Comptez les volailles et tous les intrants à la date de clôture commune. Aucune quantité historique n’est présumée réelle.'),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        if (_message != null) Text(_message!, style: const TextStyle(color: Colors.green)),
        if (s != null) ...[
          Text('Date de clôture : ${s['openingDate'] ?? 'non configurée'}'),
          if (s['opened'] == true) const Text('Ouverture déjà enregistrée.', style: TextStyle(color: Colors.green)),
          if (s['freezeReady'] != true) const Text('Enregistrement bloqué : gel des anciennes écritures et inventaire central requis.', style: TextStyle(color: Colors.red)),
          for (final g in _rows('groups')) ...[
            const SizedBox(height: 12),
            Text('${g['code']} — ${g['name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('Historique : ${g['historicalCount'] ?? 'absent'} sujets ; capacité : ${g['capacity'] ?? 'non renseignée'}.'),
            Text('Lots actifs historiques : ${(g['historicalActiveLotIds'] as List).length}'),
            _field('${g['code']}.count', 'Effectif physique'),
            _field('${g['code']}.strain', 'Souche', text: true),
            _field('${g['code']}.weeks', 'Âge en semaines à la clôture'),
            _field('${g['code']}.days', 'Jours supplémentaires (0 à 6)'),
          ],
          const Divider(),
          const Text('Inventaire des intrants actifs', style: TextStyle(fontWeight: FontWeight.bold)),
          for (final i in _rows('items')) _field('item.${i['itemId']}', '${i['name']} (${i['unit']})', hint: 'Ancien stock : ${i['historicalQuantity'] ?? 'absent'} ; saisir 0 si vide.', decimal: true),
          if (_rows('otherBuildings').isNotEmpty) ...[
            const Divider(),
            const Text('Bâtiments hors référentiel (non modifiés) :'),
            for (final b in _rows('otherBuildings')) Text('${b['name']} — ${b['active'] == true ? 'actif' : 'inactif'}'),
          ],
          _field('note', 'Motif et référence du comptage', text: true),
          CheckboxListTile(value: _physical, onChanged: enabled ? (v) => setState(() => _physical = v == true) : null, title: const Text('Je confirme les effectifs et stocks physiques à la date indiquée.')),
          CheckboxListTile(value: _archive, onChanged: enabled ? (v) => setState(() => _archive = v == true) : null, title: const Text('Je confirme que les anciens lots actifs concernés sont des lots de test à archiver.')),
          CheckboxListTile(value: _all, onChanged: enabled ? (v) => setState(() => _all = v == true) : null, title: const Text('Tous les intrants actifs ont été comptés, y compris les stocks nuls.')),
          FilledButton(onPressed: !_busy && s['freezeReady'] == true && s['opened'] != true ? _save : null, child: Text(_pending == null ? 'Enregistrer l’ouverture réelle' : 'Réessayer la même demande')),
        ],
        OutlinedButton(onPressed: _busy ? null : _load, child: const Text('Actualiser')),
      ]));
  }
}
