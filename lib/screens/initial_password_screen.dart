import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

class InitialPasswordScreen extends StatefulWidget {
  const InitialPasswordScreen({super.key});
  @override
  State<InitialPasswordScreen> createState() => _InitialPasswordScreenState();
}

class _InitialPasswordScreenState extends State<InitialPasswordScreen> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final password = _password.text;
    if (password.length < 12 || password.length > 128 || password.startsWith('NkTemp_') || !RegExp(r'[A-Za-z]').hasMatch(password) || !RegExp(r'[0-9]').hasMatch(password)) {
      setState(() => _error = 'Choisissez 12 à 128 caractères, avec lettres et chiffres, différents du mot de passe temporaire.');
      return;
    }
    if (password != _confirm.text) {
      setState(() => _error = 'Les mots de passe ne correspondent pas.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await FirebaseFunctions.instanceFor(region: 'us-central1').httpsCallable('nkCompletePasswordChange').call({'newPassword': password});
      // A new authentication, not merely a refreshed token, is required by the server.
      await FirebaseAuth.instance.signOut();
    } on FirebaseFunctionsException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Changement non confirmé. Contactez l’administrateur.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Changement non confirmé. Contactez l’administrateur.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Changement obligatoire')),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      const Text('Définissez votre mot de passe personnel. Après validation, reconnectez-vous avec votre nouveau mot de passe.'),
      const SizedBox(height: 16),
      TextField(controller: _password, obscureText: true, enableSuggestions: false, autocorrect: false, enabled: !_busy, decoration: const InputDecoration(labelText: 'Nouveau mot de passe')),
      TextField(controller: _confirm, obscureText: true, enableSuggestions: false, autocorrect: false, enabled: !_busy, decoration: const InputDecoration(labelText: 'Confirmer le mot de passe')),
      if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(_error!, style: const TextStyle(color: Colors.red))),
      const SizedBox(height: 16),
      FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Validation en cours…' : 'Valider et se reconnecter')),
      TextButton(onPressed: _busy ? null : () async { await FirebaseAuth.instance.signOut(); }, child: const Text('Se déconnecter')),
    ]),
  );
}
