import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

const String kFarmId = 'farm_nkoteng';
const _roles = ['ADMIN', 'FERMIER', 'VETERINAIRE', 'DEPOT'];

class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final _functions = FirebaseFunctions.instanceFor(region: 'us-central1');
  final _auth = FirebaseAuth.instance;
  late final _users = FirebaseFirestore.instance.collection('farms').doc(kFarmId).collection('users').snapshots();
  String _query = '';
  bool _busy = false;

  String _text(dynamic value) => (value ?? '').toString();
  void _notice(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message, style: const TextStyle(color: Colors.white)),
      backgroundColor: error ? Colors.red.shade800 : Colors.green.shade800,
    ));
  }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      await operation();
    } on FirebaseFunctionsException catch (e) {
      _notice(e.message ?? 'Opération refusée (${e.code}).', error: true);
    } on FirebaseAuthException catch (e) {
      _notice(e.message ?? 'Erreur Firebase Auth (${e.code}).', error: true);
    } catch (_) {
      _notice('Opération non confirmée. Vérifiez la liste avant de réessayer.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<dynamic> _call(String name, Map<String, dynamic> data) async {
    final result = await _functions.httpsCallable(name).call(data);
    return result.data;
  }

  Future<void> _form({String? uid, Map<String, dynamic>? data}) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _UserForm(data: data),
    );
    if (!mounted || result == null) return;
    await _run(() async {
      if (uid == null) {
        final response = await _call('nkCreateUser', result);
        if (result['initialPasswordMode'] == 'temporary') {
          if (!mounted) return;
          final password = response is Map ? response['temporaryPassword'] : null;
          if (password is! String || password.isEmpty) {
            _notice('Compte créé, mais mot de passe non reçu. Envoyez un lien de réinitialisation.', error: true);
            return;
          }
          await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
            title: const Text('Mot de passe temporaire'),
            content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(result['email'] as String), const SizedBox(height: 12),
              SelectableText(password), const SizedBox(height: 12),
              const Text('À communiquer uniquement à cet employé par un canal sûr. Ce mot de passe ne sera plus affiché. Le changement est obligatoire à la première connexion.'),
            ])),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
          ));
          _notice('Compte créé. Changement du mot de passe obligatoire.');
          return;
        }
        try {
          await _auth.sendPasswordResetEmail(email: result['email'] as String);
          _notice('Compte créé. Demande d’envoi du lien de définition du mot de passe effectuée.');
        } catch (_) {
          _notice('Compte créé, mais envoi du lien non confirmé. Utilisez le menu « Envoyer un lien ».', error: true);
        }
      } else {
        await _call('nkUpdateUser', {...result, 'uid': uid});
        _notice('Profil mis à jour.');
      }
    });
  }

  Future<void> _action(String action, String uid, Map<String, dynamic> data) async {
    if (action == 'edit') {
      await _form(uid: uid, data: data);
      return;
    }
    final active = data['active'] == true;
    final name = _text(data['displayName']);
    final label = action == 'delete' ? 'Supprimer logiquement' : action == 'reset' ? 'Envoyer un lien de réinitialisation' : action == 'resetTemporary' ? 'Réinitialiser le mot de passe' : active ? 'Désactiver' : 'Réactiver';
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(label),
      content: Text(action == 'delete' ? '$name : les accès seront retirés, mais le profil et l’historique seront conservés.' : action == 'resetTemporary' ? '$name : son ancien mot de passe ne sera plus valide. Les accès métier seront bloqués jusqu’au changement obligatoire du nouveau mot de passe temporaire.' : '$label : $name ?'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirmer'))],
    ));
    if (!mounted || confirmed != true) return;
    await _run(() async {
      if (action == 'reset') {
        final email = _text(data['email']).trim();
        if (email.isEmpty) { _notice('Adresse e-mail absente.', error: true); return; }
        await _auth.sendPasswordResetEmail(email: email);
        _notice('Demande d’envoi du lien effectuée.');
      } else if (action == 'resetTemporary') {
        final response = await _call('nkResetUserPassword', {'uid': uid});
        if (!mounted) return;
        final password = response is Map ? response['temporaryPassword'] : null;
        if (password is! String || password.isEmpty) {
          _notice('Réinitialisation non confirmée : mot de passe non reçu. Vérifiez le compte avant de réessayer.', error: true);
          return;
        }
        await showDialog<void>(context: context, barrierDismissible: false, builder: (ctx) => AlertDialog(
          title: const Text('Nouveau mot de passe temporaire'),
          content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_text(data['email'])), const SizedBox(height: 12),
            SelectableText(password), const SizedBox(height: 12),
            const Text('À transmettre uniquement à cet employé par un canal sûr. Le mot de passe ne sera plus affiché. L’employé doit se déconnecter, se reconnecter et le changer obligatoirement.'),
          ])),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Fermer'))],
        ));
        _notice('Mot de passe réinitialisé. Changement obligatoire.');
      } else if (action == 'delete') {
        await _call('nkDeleteUser', {'uid': uid});
        _notice('Compte supprimé logiquement.');
      } else {
        await _call('nkSetUserActive', {'uid': uid, 'active': !active});
        _notice(active ? 'Compte désactivé.' : 'Compte réactivé.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Administration des comptes')),
      floatingActionButton: FloatingActionButton.extended(onPressed: _busy ? null : () => _form(), icon: const Icon(Icons.person_add), label: const Text('Nouveau compte')),
      body: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        Padding(padding: const EdgeInsets.all(12), child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Nom, e-mail, rôle, UID'),
          onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
        )),
        Expanded(child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _users,
          builder: (context, snapshot) {
            if (snapshot.hasError) return const Center(child: Text('Lecture des comptes impossible.', style: TextStyle(color: Colors.red)));
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final docs = snapshot.data!.docs.where((d) {
              final p = d.data();
              return [d.id, p['displayName'], p['email'], p['role']].map(_text).join(' ').toLowerCase().contains(_query);
            }).toList()..sort((a, b) => _text(a.data()['displayName']).toLowerCase().compareTo(_text(b.data()['displayName']).toLowerCase()));
            if (docs.isEmpty) return const Center(child: Text('Aucun compte.'));
            return ListView.builder(padding: const EdgeInsets.only(bottom: 90), itemCount: docs.length, itemBuilder: (context, i) {
              final doc = docs[i]; final data = doc.data();
              final deleted = data['deletedAt'] != null;
              final active = data['active'] == true && !deleted;
              final mine = doc.id == _auth.currentUser?.uid;
              return ListTile(
                leading: Icon(deleted ? Icons.person_off : Icons.person, color: active ? Colors.green : Colors.grey),
                title: Text(_text(data['displayName']).isEmpty ? '(Sans nom)' : _text(data['displayName'])),
                subtitle: Text('${_text(data['email'])}\n${_text(data['role'])} · ${deleted ? 'Supprimé' : active ? 'Actif' : 'Inactif'}${data['passwordChangeRequired'] == true ? ' · Mot de passe à changer' : ''}${mine ? ' · Moi' : ''}'),
                isThreeLine: true,
                trailing: deleted || mine ? null : PopupMenuButton<String>(
                  enabled: !_busy,
                  onSelected: (action) => _action(action, doc.id, data),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Text('Modifier')),
                    PopupMenuItem(value: 'status', child: Text(active ? 'Désactiver' : 'Réactiver')),
                    if (active) const PopupMenuItem(value: 'resetTemporary', child: Text('Réinitialiser le mot de passe')),
                    if (active) const PopupMenuItem(value: 'reset', child: Text('Envoyer un lien')),
                    const PopupMenuItem(value: 'delete', child: Text('Supprimer logiquement', style: TextStyle(color: Colors.red))),
                  ],
                ),
              );
            });
          },
        )),
      ]),
    );
  }
}

class _UserForm extends StatefulWidget {
  const _UserForm({this.data});
  final Map<String, dynamic>? data;
  @override
  State<_UserForm> createState() => _UserFormState();
}

class _UserFormState extends State<_UserForm> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: (widget.data?['displayName'] ?? '').toString());
  late final _email = TextEditingController(text: (widget.data?['email'] ?? '').toString());
  String _mode = 'temporary';
  late String? _role = widget.data == null ? 'FERMIER' : _roles.contains(widget.data?['role']) ? widget.data!['role'] as String : null;
  @override
  void dispose() { _name.dispose(); _email.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final create = widget.data == null;
    return AlertDialog(title: Text(create ? 'Nouveau compte' : 'Modifier le profil'),
      content: Form(key: _key, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Nom complet'), validator: (v) => v == null || v.trim().isEmpty || v.trim().length > 120 ? 'Nom obligatoire (120 caractères maximum)' : null),
        TextFormField(controller: _email, readOnly: !create, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Adresse e-mail'), validator: (v) => create && (v == null || !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(v.trim()) || v.trim().length > 254) ? 'Adresse e-mail valide obligatoire' : null),
        DropdownButtonFormField<String>(initialValue: _role, decoration: const InputDecoration(labelText: 'Rôle transitoire'), items: _roles.map((role) => DropdownMenuItem(value: role, child: Text(role))).toList(), onChanged: (v) => setState(() => _role = v), validator: (v) => v == null ? 'Sélectionnez un rôle' : null),
        if (create) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(initialValue: _mode, decoration: const InputDecoration(labelText: 'Activation'), items: const [
            DropdownMenuItem(value: 'temporary', child: Text('Mot de passe temporaire')),
            DropdownMenuItem(value: 'email', child: Text('Lien par e-mail')),
          ], onChanged: (v) { if (v != null) setState(() => _mode = v); }),
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(_mode == 'temporary' ? 'Le mot de passe sera affiché une seule fois. Changement obligatoire à la connexion.' : 'Un lien sera envoyé pour définir le mot de passe.')),
        ],
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')), FilledButton(onPressed: () {
        if (_key.currentState?.validate() != true) return;
        Navigator.pop(context, <String, dynamic>{'displayName': _name.text.trim(), 'role': _role, if (create) 'email': _email.text.trim().toLowerCase(), if (create) 'initialPasswordMode': _mode});
      }, child: Text(create ? 'Créer' : 'Enregistrer'))],
    );
  }
}
