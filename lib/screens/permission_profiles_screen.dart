import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:material_ui/material_ui.dart';
import 'business_scope_screen.dart';

const _farmId = 'farm_nkoteng';
const _roles = ['FERMIER', 'VETERINAIRE', 'DEPOT'];
Map<String, dynamic> _map(dynamic data) => Map<String, dynamic>.from(data as Map);
List<Map<String, dynamic>> _maps(dynamic data) => (data as List).map(_map).toList();

class PermissionProfilesScreen extends StatefulWidget {
  const PermissionProfilesScreen({super.key});
  @override
  State<PermissionProfilesScreen> createState() => _PermissionProfilesScreenState();
}

class _PermissionProfilesScreenState extends State<PermissionProfilesScreen> {
  final _functions = FirebaseFunctions.instanceFor(region: 'us-central1');
  late final _users = FirebaseFirestore.instance.collection('farms').doc(_farmId).collection('users').snapshots();
  List<Map<String, dynamic>> _catalog = [], _profiles = [];
  bool _busy = true;
  bool _loaded = false;
  String? _error;

  @override
  void initState() { super.initState(); _refresh(); }

  Future<dynamic> _call(String name, Map<String, dynamic> data) async => (await _functions.httpsCallable(name).call(data)).data;
  Future<void> _load() async {
    final data = _map(await _call('nkListPermissionProfiles', {}));
    if (!mounted) return;
    setState(() { _catalog = _maps(data['catalog']); _profiles = _maps(data['profiles']); _loaded = true; });
  }
  Future<void> _run(Future<void> Function() action) async {
    if (!mounted) return;
    setState(() { _busy = true; _error = null; });
    try { await action(); }
    on FirebaseFunctionsException catch (e) { if (mounted) setState(() => _error = e.message ?? 'Opération refusée (${e.code}).'); }
    catch (_) { if (mounted) setState(() => _error = 'Opération non confirmée. Actualisez avant de réessayer.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _refresh() => _run(_load);

  Future<void> _edit([Map<String, dynamic>? profile]) async {
    final payload = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ProfileForm(catalog: _catalog, profile: profile));
    if (!mounted || payload == null) return;
    await _run(() async { await _call('nkSavePermissionProfile', payload); await _load(); });
  }

  Future<void> _assign(String uid, Map<String, dynamic> user) async {
    final current = user['permissionProfileId'] as String?;
    final choices = _profiles.where((p) => p['legacyRole'] == user['role'] && (p['active'] == true || p['id'] == current)).toList();
    String? selected = choices.any((p) => p['id'] == current) ? current : null;
    final result = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setDialog) => AlertDialog(
      title: Text('Affectation : ${user['displayName'] ?? uid}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(initialValue: selected ?? '', isExpanded: true, decoration: const InputDecoration(labelText: 'Profil'), items: [
          const DropdownMenuItem(value: '', child: Text('Sans profil (rôle historique)')),
          ...choices.map((p) => DropdownMenuItem(value: p['id'] as String, child: Text('${p['name']}${p['active'] == true ? '' : ' (inactif)'}', overflow: TextOverflow.ellipsis))),
        ], onChanged: (v) => setDialog(() => selected = v == '' ? null : v)),
        const SizedBox(height: 12),
        const Text('Retirer le profil rétablit les droits historiques du rôle. Un profil désactivé bloque les opérations métier.', style: TextStyle(color: Colors.red)),
      ])),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Appliquer'))],
    )));
    if (!mounted || result != true) return;
    await _run(() async { await _call('nkAssignPermissionProfile', {'uid':uid,'profileId':selected,'expectedProfileId':current}); await _load(); });
  }

  String _profileName(dynamic id) {
    if (id == null) return 'Rôle historique';
    for (final p in _profiles) { if (p['id'] == id) return '${p['name']}${p['active'] == true ? '' : ' (inactif)'}'; }
    return 'Profil introuvable';
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(length: 2, child: Scaffold(
    appBar: AppBar(title: const Text('Profils et permissions'), bottom: const TabBar(tabs: [Tab(text:'Profils'),Tab(text:'Affectations')]), actions: [IconButton(onPressed: _busy ? null : _refresh, icon: const Icon(Icons.refresh))]),
    body: Column(children: [
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      if (!_loaded && !_busy) const Text('Actualisez pour charger les profils.'),
      if (_loaded) Expanded(child: TabBarView(children: [
        ListView(padding: const EdgeInsets.all(12), children: [
          const Text('Phase transitoire : les profils restreignent les droits historiques, sauf création/modification des bâtiments explicitement accordée aux fermiers. Les administrateurs restent hors profil.'),
          const SizedBox(height: 12),
          FilledButton.icon(onPressed: _busy ? null : () => _edit(), icon: const Icon(Icons.add), label: const Text('Nouveau profil')),
          ..._profiles.map((p) => Card(child: ListTile(title: Text('${p['name']}'), subtitle: Text('${p['legacyRole']} · ${p['active'] == true ? 'Actif' : 'Inactif'} · ${(p['permissions'] as List).length} droits'), trailing: const Icon(Icons.edit), onTap: _busy ? null : () => _edit(p)))),
        ]),
        StreamBuilder<QuerySnapshot<Map<String,dynamic>>>(stream: _users, builder: (context,snapshot) {
          if (snapshot.hasError) return const Center(child: Text('Lecture impossible.', style: TextStyle(color: Colors.red)));
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snapshot.data!.docs.where((d) => d.data()['deletedAt'] == null && _roles.contains(d.data()['role'])).toList();
          return ListView(children: docs.map((d) => ListTile(title: Text('${d.data()['displayName'] ?? d.id}'), subtitle: Text('${d.data()['role']} · ${_profileName(d.data()['permissionProfileId'])}'), trailing: IconButton(tooltip: 'Périmètres métier (pilote)', icon: const Icon(Icons.location_on), onPressed: _busy ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => BusinessScopeScreen(uid: d.id, user: d.data())))), onTap: _busy ? null : () => _assign(d.id,d.data()))).toList());
        }),
      ])),
    ]),
  ));
}

class _ProfileForm extends StatefulWidget {
  const _ProfileForm({required this.catalog,this.profile});
  final List<Map<String,dynamic>> catalog;
  final Map<String,dynamic>? profile;
  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}
class _ProfileFormState extends State<_ProfileForm> {
  late final _name = TextEditingController(text: widget.profile?['name'] as String? ?? '');
  late String _role = widget.profile?['legacyRole'] as String? ?? 'FERMIER';
  late bool _active = widget.profile?['active'] as bool? ?? true;
  late final Set<String> _selected = Set<String>.from(widget.profile?['permissions'] as List? ?? []);
  String? _error;
  @override
  void dispose() { _name.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final available = widget.catalog.where((p) => (p['roles'] as List).contains(_role)).toList();
    final groups = available.map((p) => p['group'] as String).toSet();
    return AlertDialog(title: Text(widget.profile == null ? 'Nouveau profil' : 'Modifier le profil'), content: SizedBox(width: double.maxFinite, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: _name, maxLength: 100, decoration: const InputDecoration(labelText: 'Nom du profil')),
      DropdownButtonFormField<String>(initialValue: _role, decoration: const InputDecoration(labelText: 'Rôle de référence'), items: _roles.map((r) => DropdownMenuItem(value:r,child:Text(r))).toList(), onChanged: widget.profile != null ? null : (r) { if (r != null) setState(() { _role=r; _selected.clear(); }); }),
      SwitchListTile(title: const Text('Actif'), value:_active,onChanged:(v)=>setState(()=>_active=v)),
      if (!_active) const Text('Tous les comptes affectés seront bloqués pour les opérations métier.',style:TextStyle(color:Colors.red)),
      Text('${_selected.length}/${available.length} permissions'),
      Wrap(children:[TextButton(onPressed:()=>setState(()=>_selected.addAll(available.map((p)=>p['code'] as String))),child:const Text('Tout sélectionner')),TextButton(onPressed:()=>setState(()=>_selected.clear()),child:const Text('Tout retirer'))]),
      for (final group in groups) ExpansionTile(title: Text(group), children: available.where((p)=>p['group']==group).map((p) => CheckboxListTile(title: Text('${p['action']}'), subtitle: Text('${p['code']}'), value:_selected.contains(p['code']), onChanged:(v)=>setState(() { if(v==true) {_selected.add(p['code'] as String);} else {_selected.remove(p['code']);} }))).toList()),
      if (_error != null) Text(_error!,style:const TextStyle(color:Colors.red)),
    ]))), actions: [TextButton(onPressed:()=>Navigator.pop(context),child:const Text('Annuler')),FilledButton(onPressed:(){
      if(_name.text.trim().isEmpty){setState(()=>_error='Nom obligatoire.');return;}
      Navigator.pop(context,<String,dynamic>{'id':widget.profile?['id'],'revision':widget.profile?['revision'],'name':_name.text.trim(),'legacyRole':_role,'active':_active,'permissions':_selected.toList()});
    },child:const Text('Enregistrer'))]);
  }
}
