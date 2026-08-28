import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../services/subject_lot_service.dart';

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

  DocumentReference<Map<String, dynamic>> _lotRef(String lotId) =>
      FirebaseFirestore.instance
          .collection('farms')
          .doc(SubjectLotService.farmId)
          .collection('subjects_lots')
          .doc(lotId);

  DocumentReference<Map<String, dynamic>> get _movementRef =>
      FirebaseFirestore.instance
          .collection('farms')
          .doc(SubjectLotService.farmId)
          .collection('subjects_movements')
          .doc();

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
      final snap = await _activeRef.get(const GetOptions(source: Source.serverAndCache));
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
      final stockSnap = await _subjectsStockRef.get();
      final stockQty = _asInt(stockSnap.data()?['totalOnHand']);
      _subjectsCtrl.text = stockQty.toString();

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
    if (d == null) return;

    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startedAtOverride ?? now),
    );
    if (t == null) return;

    setState(() {
      _startedAtOverride = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    });
  }

  Future<void> _save() async {
    if (_saving) return;

    final strain = _strainCtrl.text.trim();
    final totalOnHand = _i(_subjectsCtrl);
    final w = _i(_ageWeeksCtrl);
    final d = _i(_ageDaysCtrl);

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
      final now = FieldValue.serverTimestamp();
      final startedTs = _startedAtOverride != null ? Timestamp.fromDate(_startedAtOverride!) : null;

      await FirebaseFirestore.instance.runTransaction((tx) async {
        // 1. LECTURES (READS MUST BE FIRST)
        DocumentSnapshot<Map<String, dynamic>>? lSnap;
        DocumentReference<Map<String, dynamic>>? lRef;

        if (_lotId.isNotEmpty) {
          lRef = _lotRef(_lotId);
          lSnap = await tx.get(lRef);
        }

        final activeSnap = await tx.get(_activeRef);
        final activeBefore = activeSnap.data() ?? {};

        // 2. ÉCRITURES (WRITES)
        final updatePayload = <String, dynamic>{
          'strain': strain,
          'startAgeWeeks': w,
          'startAgeDays': d,
          'updatedAt': now,
        };
        if (startedTs != null) updatePayload['startedAt'] = startedTs;

        // Active lot doc
        tx.set(_activeRef, updatePayload, SetOptions(merge: true));

        // Lot maître subjects_lots
        if (lRef != null && lSnap != null && lSnap.exists) {
          final lotPayload = Map<String, dynamic>.from(updatePayload);
          lotPayload['totalOnHand'] = totalOnHand;
          tx.set(lRef, lotPayload, SetOptions(merge: true));
        }

        // Stock bâtiment
        tx.set(
          _subjectsStockRef,
          {
            'buildingId': widget.buildingId,
            'totalOnHand': totalOnHand,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );

        // Audit movement
        tx.set(_movementRef, {
          'type': 'EDIT_ACTIVE_LOT',
          'lotId': _lotId,
          'buildingId': widget.buildingId,
          'before': activeBefore,
          'after': {
            'strain': strain,
            'startAgeWeeks': w,
            'startAgeDays': d,
            'totalOnHand': totalOnHand,
            if (startedTs != null) 'startedAt': startedTs,
          },
          'createdAt': now,
          'source': 'mobile_app',
        });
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