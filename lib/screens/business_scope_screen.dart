import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class BusinessScopeScreen extends StatefulWidget {
  final String uid;
  final Map<String, dynamic> user;
  const BusinessScopeScreen({super.key, required this.uid, required this.user});
  @override
  State<BusinessScopeScreen> createState() => _BusinessScopeScreenState();
}
class _BusinessScopeScreenState extends State<BusinessScopeScreen> {
  bool _busy = true, _loaded = false;
  String? _error;
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _buildings = [], _depots = [];
  late bool _allBuildings = widget.user['buildingScopeIds'] == null;
  late bool _allDepots = widget.user['depotScopeIds'] == null;
  late final Set<String> _buildingIds = Set<String>.from(widget.user['buildingScopeIds'] as List? ?? []);
  late final Set<String> _depotIds = Set<String>.from(widget.user['depotScopeIds'] as List? ?? []);
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    final farm = FirebaseFirestore.instance.collection('farms').doc('farm_nkoteng');
    try {
      final a = await farm.collection('buildings').get(const GetOptions(source: Source.server));
      final b = await farm.collection('depots').get(const GetOptions(source: Source.server));
      if (mounted) setState(() { _buildings = a.docs; _depots = b.docs; _loaded = true; });
    } catch (_) { if (mounted) setState(() => _error = 'Chargement impossible. Réouvrez cet écran.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _save() async {
    setState(() { _busy = true; _error = null; });
    try {
      await BusinessApi.call('nkAssignBusinessScopes', {
        'uid': widget.uid, 'buildingScopeIds': _allBuildings ? null : _buildingIds.toList(),
        'depotScopeIds': _allDepots ? null : _depotIds.toList(), 'expectedRevision': widget.user['scopeRevision'] ?? 0,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Widget _checks(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs, Set<String> selected) => Column(children: [
    for (final d in docs) CheckboxListTile(title: Text('${d.data()['name'] ?? d.id}'), value: selected.contains(d.id), onChanged: _busy ? null : (v) => setState(() { if (v == true) { selected.add(d.id); } else { selected.remove(d.id); } })),
    for (final id in selected.where((id) => !docs.any((d) => d.id == id)).toList()) ListTile(title: Text('Ressource absente : $id', style: const TextStyle(color: Colors.red)), trailing: IconButton(onPressed: _busy ? null : () => setState(() => selected.remove(id)), icon: const Icon(Icons.close))),
  ]);
  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Périmètres métier (pilote)')), body: ListView(padding: const EdgeInsets.all(16), children: [
    Text('${widget.user['displayName'] ?? widget.uid}'),
    const Text('Pilote : ces affectations limitent seulement les nouvelles écritures serveur des bâtiments et sujets. Les lectures, rapports journaliers et dépôts historiques ne sont pas encore cloisonnés.', style: TextStyle(color: Colors.red)),
    if (_busy) const LinearProgressIndicator(),
    if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
    if (_loaded) ...[
      SwitchListTile(title: const Text('Tous les bâtiments'), value: _allBuildings, onChanged: _busy ? null : (v) => setState(() => _allBuildings = v)),
      if (!_allBuildings) _checks(_buildings, _buildingIds),
      SwitchListTile(title: const Text('Tous les dépôts (préparation)'), value: _allDepots, onChanged: _busy ? null : (v) => setState(() => _allDepots = v)),
      if (!_allDepots) _checks(_depots, _depotIds),
      const Text('Aucune sélection avec le mode limité signifie aucun accès aux ressources pour les opérations migrées.'),
      FilledButton(onPressed: _busy ? null : _save, child: const Text('Enregistrer les affectations')),
    ],
  ]));
}
