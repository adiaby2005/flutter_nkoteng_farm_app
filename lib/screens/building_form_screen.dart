import 'package:material_ui/material_ui.dart';
import '../models/building.dart';
import '../services/business_api.dart';

class BuildingFormScreen extends StatefulWidget {
  final Building? building;
  const BuildingFormScreen({super.key, this.building});
  @override
  State<BuildingFormScreen> createState() => _BuildingFormScreenState();
}
class _BuildingFormScreenState extends State<BuildingFormScreen> {
  late final _name = TextEditingController(text: widget.building?.name ?? '');
  late final _capacity = TextEditingController(text: widget.building?.capacity.toString() ?? '');
  late final _requestId = BusinessApi.newRequestId();
  bool _busy = false;
  String? _error;
  @override
  void dispose() { _name.dispose(); _capacity.dispose(); super.dispose(); }
  Future<void> _save() async {
    if (_busy) return;
    final capacity = int.tryParse(_capacity.text.trim());
    if (_name.text.trim().isEmpty || capacity == null || capacity <= 0) {
      setState(() => _error = 'Nom et capacité positive obligatoires.'); return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await BusinessApi.call('nkSaveBuilding', {'buildingId': widget.building?.id, 'name': _name.text.trim(), 'capacity': capacity, 'expectedName': widget.building?.name, 'expectedCapacity': widget.building?.capacity, 'requestId': _requestId});
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.building == null ? 'Nouveau bâtiment' : 'Modifier bâtiment')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      TextField(controller: _name, enabled: !_busy, maxLength: 120, decoration: const InputDecoration(labelText: 'Nom du bâtiment')),
      TextField(controller: _capacity, enabled: !_busy, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Capacité en sujets')),
      const SizedBox(height: 16),
      if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
      FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Enregistrement…' : 'Enregistrer')),
    ]),
  );
}
