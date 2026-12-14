import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/subject_lot_service.dart';
import '../services/business_api.dart';

class SubjectActiveLotEditScreen extends StatefulWidget {
  final String buildingId;
  final String buildingName;

  const SubjectActiveLotEditScreen({
    super.key,
    required this.buildingId,
    required this.buildingName,
  });

  @override
  State<SubjectActiveLotEditScreen> createState() => _SubjectActiveLotEditScreenState();
}

class _SubjectActiveLotEditScreenState extends State<SubjectActiveLotEditScreen> {
  final _strainCtrl = TextEditingController();
  final _weeksCtrl = TextEditingController(text: '0');
  final _daysCtrl = TextEditingController(text: '0');
  DateTime? _startedAt;

  bool _loading = true;
  bool _saving = false;
  String? _err;
  late final _requestId = BusinessApi.newRequestId();
  String _lotId = '';
  int _expectedQty = 0;
  Map<String, dynamic> _expectedMeta = {};

  int _i(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  void _snack(String msg, bool ok) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadCurrent();
  }

  @override
  void dispose() {
    _strainCtrl.dispose();
    _weeksCtrl.dispose();
    _daysCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCurrent() async {
    setState(() {
      _loading = true;
      _err = null;
    });

    try {
      final farmRef = FirebaseFirestore.instance
          .collection('farms')
          .doc(SubjectLotService.farmId);

      final snap = await farmRef
          .collection('building_active_lots')
          .doc(widget.buildingId)
          .get(const GetOptions(source: Source.server));

      if (!snap.exists || snap.data()?['active'] != true) {
        throw Exception("Aucun lot actif sur ce bâtiment.");
      }

      final data = snap.data() ?? {};
      _strainCtrl.text = (data['strain'] ?? '').toString();
      _weeksCtrl.text = ((data['startAgeWeeks'] is num) ? (data['startAgeWeeks'] as num).toInt() : 0).toString();
      _daysCtrl.text = ((data['startAgeDays'] is num) ? (data['startAgeDays'] as num).toInt() : 0).toString();

      final ts = data['startedAt'];
      _lotId = (data['lotId'] ?? '').toString();
      _expectedMeta = {'strain': _strainCtrl.text, 'startAgeWeeks': _i(_weeksCtrl), 'startAgeDays': _i(_daysCtrl), 'startedAtMs': ts is Timestamp ? ts.millisecondsSinceEpoch : null};
      final stock = await farmRef.collection('stocks_subjects').doc('BUILDING_${widget.buildingId}').get(const GetOptions(source: Source.server));
      final stockData = stock.data() ?? {};
      final n = stockData['totalOnHand'] ?? stockData['activeSubjects'] ?? stockData['currentQty'];
      if (n is! int || n < 0 || _lotId.isEmpty) throw Exception('Stock ou lot historique incohérent.');
      _expectedQty = n;
      if (!mounted) return;
      if (ts is Timestamp) {
        _startedAt = ts.toDate();
      }

      setState(() => _loading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _err = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _pickStartedAt() async {
    final initialDate = _startedAt ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _startedAt = DateTime(
          picked.year,
          picked.month,
          picked.day,
          initialDate.hour,
          initialDate.minute,
        );
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);

    try {
      // Validation
      final strain = _strainCtrl.text.trim();
      if (strain.isEmpty) throw Exception("La souche est obligatoire");

      final weeks = int.tryParse(_weeksCtrl.text.trim()) ?? -1;
      final days = int.tryParse(_daysCtrl.text.trim()) ?? -1;
      if (weeks < 0) throw Exception("Les semaines ne peuvent être négatives");
      if (days < 0 || days > 6) throw Exception("Les jours doivent être entre 0 et 6");

      await BusinessApi.call('nkEditActiveSubjectLot', {
        'buildingId': widget.buildingId, 'lotId': _lotId,
        'strain': strain, 'startAgeWeeks': weeks, 'startAgeDays': days,
        'totalOnHand': _expectedQty, 'expectedQty': _expectedQty,
        'expectedMeta': _expectedMeta, 'reason': '',
        'startedAtMs': _startedAt?.millisecondsSinceEpoch, 'requestId': _requestId,
      });

      _snack("✅ Lot actif mis à jour", true);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      _snack(e.toString(), false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Modifier lot actif - ${widget.buildingName}"),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _err != null
          ? Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 16),
              Text(_err!, style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadCurrent,
                child: const Text("Réessayer"),
              ),
            ],
          ),
        ),
      )
          : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    "Informations du lot",
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),

                  // Souche
                  TextField(
                    controller: _strainCtrl,
                    enabled: !_saving,
                    decoration: const InputDecoration(
                      labelText: "Souche *",
                      border: OutlineInputBorder(),
                      hintText: "Ex: ISA Brown, Hy-line",
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Âge de départ
                  const Text(
                    "Âge à l'arrivée",
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _weeksCtrl,
                          enabled: !_saving,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: "Semaines",
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _daysCtrl,
                          enabled: !_saving,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: "Jours (0-6)",
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Date de démarrage
                  ListTile(
                    leading: const Icon(Icons.calendar_today),
                    title: const Text("Date de démarrage"),
                    subtitle: Text(
                      _startedAt != null
                          ? "${_startedAt!.day}/${_startedAt!.month}/${_startedAt!.year}"
                          : "Non définie",
                    ),
                    trailing: const Icon(Icons.edit),
                    onTap: _saving ? null : _pickStartedAt,
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          // Statistiques du lot (optionnel)
          FutureBuilder<Map<String, dynamic>>(
            future: _getLotStats(),
            builder: (context, snap) {
              if (!snap.hasData) return const SizedBox();

              final stats = snap.data!;
              return Card(
                color: Colors.blue.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Statistiques",
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 8),
                      _buildStatRow("Sujets actifs", "${stats['activeSubjects']}"),
                      _buildStatRow("Mortalité totale", "${stats['totalMortality']}"),
                      if (stats['currentAge'] != null)
                        _buildStatRow("Âge actuel", stats['currentAge']),
                    ],
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 24),

          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save),
            label: Text(_saving ? "Enregistrement..." : "Enregistrer les modifications"),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.all(16),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w500)),
          Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Future<Map<String, dynamic>> _getLotStats() async {
    try {
      final lotId = await SubjectLotService.getActiveLotIdForBuilding(widget.buildingId);
      if (lotId == null) return {};

      final lotData = await SubjectLotService.getActiveLotData(widget.buildingId);
      if (lotData == null) return {};

      final activeSubjects = lotData['totalOnHand'] ?? lotData['activeSubjects'] ?? 0;
      final totalMortality = lotData['totalMortality'] ?? 0;

      // Calculer l'âge actuel
      String currentAge = "Inconnu";
      if (_startedAt != null) {
        final age = SubjectLotService.computeAge(
          startedAt: _startedAt!,
          startAgeWeeks: _i(_weeksCtrl),
          startAgeDays: _i(_daysCtrl),
        );
        currentAge = "${age['weeks']} sem, ${age['days']} j";
      }

      return {
        'activeSubjects': activeSubjects,
        'totalMortality': totalMortality,
        'currentAge': currentAge,
      };
    } catch (e) {
      return {};
    }
  }
}