import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../services/subject_lot_service.dart';
import '../services/business_api.dart';

class ActiveLotEditScreen extends StatefulWidget {
  final String buildingId;
  final String buildingName;

  const ActiveLotEditScreen({
    super.key,
    required this.buildingId,
    required this.buildingName,
  });

  @override
  State<ActiveLotEditScreen> createState() => _ActiveLotEditScreenState();
}

class _ActiveLotEditScreenState extends State<ActiveLotEditScreen> {
  final _strainCtrl = TextEditingController();
  final _subjectsCtrl = TextEditingController(text: '0');
  final _ageWeeksCtrl = TextEditingController(text: '0');
  final _ageDaysCtrl = TextEditingController(text: '0');

  DateTime? _startedAtOverride;

  bool _loading = true;
  bool _saving = false;
  String _lotId = '';
  int _expectedQty = 0;
  Map<String, dynamic> _expectedMeta = {};
  final _reasonCtrl = TextEditingController();
  late final _requestId = BusinessApi.newRequestId();

  int _i(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  void _snack(String msg, bool ok) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red),
    );
  }

  DocumentReference<Map<String, dynamic>> get _activeRef =>
      FirebaseFirestore.instance
          .collection('farms')
          .doc(SubjectLotService.farmId)
          .collection('building_active_lots')
          .doc(widget.buildingId);

  DocumentReference<Map<String, dynamic>> get _subjectsStockRef =>
      FirebaseFirestore.instance
          .collection('farms')
          .doc(SubjectLotService.farmId)
          .collection('stocks_subjects')
          .doc('BUILDING_${widget.buildingId}');

  String _asStr(dynamic v) => (v ?? '').toString();
  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;

  @override
  void initState() {
    super.initState();
    _loadActiveLot();
  }

  Future<void> _loadActiveLot() async {
    setState(() => _loading = true);
    try {
      final snap = await _activeRef.get(const GetOptions(source: Source.server));
      final data = snap.data();
      if (data == null || data['active'] != true) {
        _snack("Aucun lot actif dans ce bâtiment.", false);
        if (mounted) Navigator.pop(context);
        return;
      }

      _lotId = _asStr(data['lotId']);
      _strainCtrl.text = _asStr(data['strain']);
      _ageWeeksCtrl.text = _asInt(data['startAgeWeeks']).toString();
      _ageDaysCtrl.text = _asInt(data['startAgeDays']).toString();

      final ts = data['startedAt'];
      if (ts is Timestamp) _startedAtOverride = ts.toDate();

      // Charger le stock exact depuis stocks_subjects
      final stockSnap = await _subjectsStockRef.get(const GetOptions(source: Source.server));
      final stockQty = _asInt(stockSnap.data()?['totalOnHand'] ?? stockSnap.data()?['activeSubjects'] ?? stockSnap.data()?['currentQty']);
      _subjectsCtrl.text = stockQty.toString();
      _expectedQty = stockQty;
      _expectedMeta = {'strain': _strainCtrl.text, 'startAgeWeeks': _i(_ageWeeksCtrl), 'startAgeDays': _i(_ageDaysCtrl), 'startedAtMs': ts is Timestamp ? ts.millisecondsSinceEpoch : null};

    } catch (e) {
      _snack("Erreur chargement: $e", false);
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();

    final d = await showDatePicker(
      context: context,
      initialDate: _startedAtOverride ?? now,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 2),
    );
    if (!mounted || d == null) return;

    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startedAtOverride ?? now),
    );
    if (!mounted || t == null) return;

    setState(() {
      _startedAtOverride = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    });
  }

  Future<void> _save() async {
    if (_saving) return;

    final strain = _strainCtrl.text.trim();
    final totalOnHand = int.tryParse(_subjectsCtrl.text.trim()) ?? -1;
    final w = int.tryParse(_ageWeeksCtrl.text.trim()) ?? -1;
    final d = int.tryParse(_ageDaysCtrl.text.trim()) ?? -1;

    if (strain.isEmpty) {
      _snack("Souche obligatoire.", false);
      return;
    }
    if (totalOnHand < 0) {
      _snack("Nombre de sujets invalide.", false);
      return;
    }
    if (w < 0 || d < 0 || d > 6) {
      _snack("Âge invalide (jours 0..6).", false);
      return;
    }

    setState(() => _saving = true);
    try {
      await BusinessApi.call('nkEditActiveSubjectLot', {
        'buildingId': widget.buildingId, 'lotId': _lotId,
        'strain': strain, 'startAgeWeeks': w, 'startAgeDays': d,
        'totalOnHand': totalOnHand, 'expectedQty': _expectedQty,
        'expectedMeta': _expectedMeta, 'reason': _reasonCtrl.text.trim(),
        'startedAtMs': _startedAtOverride?.millisecondsSinceEpoch,
        'requestId': _requestId,
      });

      _snack("✅ Lot actif et stock synchronisés", true);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _snack("Échec de mise à jour : $e", false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _strainCtrl.dispose();
    _subjectsCtrl.dispose();
    _ageWeeksCtrl.dispose();
    _ageDaysCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Modifier lot - ${widget.buildingName}"),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _strainCtrl,
            decoration: const InputDecoration(
              labelText: "Souche (ex: ISA Brown)",
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _subjectsCtrl,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: "Nombre de sujets actifs (Stock)",
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.pets),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _ageWeeksCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: "Âge (semaines)",
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _ageDaysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: "Âge (jours 0..6)",
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Optionnel : date de démarrage",
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _startedAtOverride == null
                        ? "Aucun changement (conserve startedAt actuel)"
                        : "Nouveau startedAt : $_startedAtOverride",
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _pickDateTime,
                    icon: const Icon(Icons.calendar_month),
                    label: const Text("Choisir date/heure"),
                  ),
                  if (_startedAtOverride != null)
                    TextButton(
                      onPressed: () =>
                          setState(() => _startedAtOverride = null),
                      child: const Text("Annuler le changement"),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(controller: _reasonCtrl, maxLength: 500, decoration: const InputDecoration(labelText: 'Motif (obligatoire si stock modifié)')),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
              height: 18,
              width: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
                : const Icon(Icons.save),
            label: Text(_saving ? "Enregistrement..." : "Enregistrer"),
          ),
        ],
      ),
    );
  }
}