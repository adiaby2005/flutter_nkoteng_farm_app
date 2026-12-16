import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

/// Diagnostic administratif en lecture seule. Ne déclenche aucune bascule.
class CommercialPreflightScreen extends StatefulWidget {
  const CommercialPreflightScreen({super.key});

  @override
  State<CommercialPreflightScreen> createState() => _CommercialPreflightScreenState();
}

class _CommercialPreflightScreenState extends State<CommercialPreflightScreen> {
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _report;
  String get _json => const JsonEncoder.withIndent('  ').convert(_report);

  Future<void> _check() async {
    setState(() { _busy = true; _error = null; _report = null; });
    try {
      final report = await BusinessApi.call('nkCommercialPreflight', {});
      if (mounted) { setState(() => _report = report); }
    } catch (e) {
      if (mounted) { setState(() => _error = '$e'); }
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _json));
    if (!mounted) { return; }
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Rapport copié.')));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Diagnostic avant bascule')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Contrôle des stocks, livraisons, créances et affectations historiques. Aucune donnée ne sera modifiée.'),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: _busy ? null : _check, icon: const Icon(Icons.fact_check), label: const Text('Lancer le diagnostic')),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
      if (_report != null) ...[
        const SizedBox(height: 12),
        Text(_report!['reviewRequired'] == true ? 'Rapprochement requis avant bascule.' : 'Aucune anomalie détectée dans les données contrôlées. Validation manuelle toujours requise.', style: TextStyle(color: _report!['reviewRequired'] == true ? Colors.red : Colors.green)),
        OutlinedButton.icon(onPressed: _copy, icon: const Icon(Icons.copy), label: const Text('Copier le rapport complet')),
        SelectableText(_json),
      ],
    ]),
  );
}
