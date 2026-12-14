import 'package:material_ui/material_ui.dart';

// L'inscription autonome est suspendue (NK02A).
class RegisterScreen extends StatelessWidget {
  const RegisterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Création de compte')),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Contactez l’administrateur pour obtenir un compte.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
