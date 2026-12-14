import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/egg_stock_sync_service.dart';
import '../services/transfer_service.dart';

class EggTransferFarmToDepotScreen extends StatefulWidget {
  final String farmId;
  const EggTransferFarmToDepotScreen({super.key, required this.farmId});

  @override
  State<EggTransferFarmToDepotScreen> createState() => _EggTransferFarmToDepotScreenState();
}

class _EggTransferFarmToDepotScreenState extends State<EggTransferFarmToDepotScreen> {
  final _db = FirebaseFirestore.instance;

  static const _grades = <String>['SMALL', 'MEDIUM', 'LARGE', 'XL'];

  String? _selectedDepotId;
  String? _selectedDepotName;

  final Map<String, TextEditingController> _cartonsCtrls = {
    for (final g in _grades) g: TextEditingController(),
  };
  final Map<String, TextEditingController> _traysCtrls = {
    for (final g in _grades) g: TextEditingController(),
  };
  final Map<String, TextEditingController> _isolatedCtrls = {
    for (final g in _grades) g: TextEditingController(),
  };

  final TextEditingController _brokenTotalCtrl = TextEditingController(text: '0');

  DateTime _selectedDate = DateUtils.dateOnly(DateTime.now());
  final _regularizationReasonCtrl = TextEditingController();

  String _dateIso(DateTime date) => date.toIso8601String().substring(0, 10);
  bool get _isRegularization => _dateIso(_selectedDate) != _dateIso(DateTime.now());

  Future<void> _pickTransferDate() async {
    final today = DateUtils.dateOnly(DateTime.now());
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isAfter(today) ? today : _selectedDate,
      firstDate: DateTime(2000),
      lastDate: today,
      helpText: 'Date effective de livraison',
    );
    if (!mounted || picked == null) return;
    setState(() {
      _selectedDate = DateUtils.dateOnly(picked);
      if (!_isRegularization) _regularizationReasonCtrl.clear();
    });
  }

  bool _saving = false;
  bool _loadingStock = true;
  bool _syncing = false;

  // Stock ferme (FARM_GLOBAL)
  Map<String, int> _farmGoodByGrade = {for (final g in _grades) g: 0};
  int _farmGoodTotal = 0;
  int _farmBrokenTotal = 0;
  String _lastSync = 'Inconnue';

  static const int _eggsPerTray = 30;
  static const int _traysPerCarton = 12;

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
  Map<String, dynamic> _asMap(dynamic v) => (v is Map<String, dynamic>) ? v : <String, dynamic>{};

  int _eggsFromCTI({required int cartons, required int trays, required int isolated}) {
    return cartons * _traysPerCarton * _eggsPerTray + trays * _eggsPerTray + isolated;
  }

  DocumentReference<Map<String, dynamic>> get _farmRef =>
      _db.collection('farms').doc(widget.farmId);

  DocumentReference<Map<String, dynamic>> get _farmGlobalRef =>
      _farmRef.collection('stocks_eggs').doc('FARM_GLOBAL');

  CollectionReference<Map<String, dynamic>> get _depotsCol =>
      _farmRef.collection('depots');

  @override
  void initState() {
    super.initState();
    _loadFarmStock();
  }

  @override
  void dispose() {
    for (final c in _cartonsCtrls.values) {
      c.dispose();
    }
    for (final c in _traysCtrls.values) {
      c.dispose();
    }
    for (final c in _isolatedCtrls.values) {
      c.dispose();
    }
    _brokenTotalCtrl.dispose();
    _regularizationReasonCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadFarmStock() async {
    setState(() => _loadingStock = true);
    try {
      final snap = await _farmGlobalRef.get();
      final data = snap.data() ?? <String, dynamic>{};

      final eggsByGrade = _asMap(data['eggsByGrade']);

      final lastSync = data['lastSync'] as Timestamp?;
      _lastSync = lastSync != null
          ? '${lastSync.toDate().day}/${lastSync.toDate().month} ${lastSync.toDate().hour}:${lastSync.toDate().minute}'
          : 'Jamais';

      setState(() {
        _farmGoodByGrade = {
          for (final g in _grades) g: _asInt(eggsByGrade[g])
        };
        _farmGoodTotal = _asInt(data['goodTotalEggs']);
        if (_farmGoodTotal == 0) {
          _farmGoodTotal = _farmGoodByGrade.values.fold(0, (a, b) => a + b);
        }
        _farmBrokenTotal = _asInt(data['brokenTotalEggs']);
      });
    } catch (e) {
      _showError('Erreur chargement stock: $e');
    } finally {
      if (mounted) setState(() => _loadingStock = false);
    }
  }

  Future<void> _syncStocks() async {
    setState(() => _syncing = true);

    try {
      final result = await EggStockSyncService.syncFarmGlobal();
      await _loadFarmStock();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result['success'] == true
                ? '✅ ${result['message'] ?? 'Synchronisation réussie'}'
                : '❌ Erreur: ${result['error']}'),
            backgroundColor: result['success'] == true ? Colors.green : Colors.red,
          ),
        );
      }
    } catch (e) {
      _showError('Erreur synchronisation: $e');
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.red)
    );
  }

  int _readCtrl(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  int? _readIsolatedValidated(TextEditingController c) {
    final raw = c.text.trim();
    if (raw.isEmpty) return 0;
    final v = int.tryParse(raw);
    if (v == null) return null;
    if (v < 0 || v > 29) return null;
    return v;
  }

  Map<String, int>? _computeGoodOutByGrade() {
    final out = <String, int>{};
    for (final g in _grades) {
      final cartons = _readCtrl(_cartonsCtrls[g]!);
      final trays = _readCtrl(_traysCtrls[g]!);
      final isolated = _readIsolatedValidated(_isolatedCtrls[g]!);
      if (isolated == null) return null;

      final eggs = _eggsFromCTI(cartons: cartons, trays: trays, isolated: isolated);
      out[g] = eggs;
    }
    return out;
  }

  Future<void> _submitTransfer() async {
    if (_isRegularization && _regularizationReasonCtrl.text.trim().isEmpty) {
      _showError('Renseignez le motif de régularisation.');
      return;
    }
    if (_selectedDepotId == null) {
      _showError("Choisissez un dépôt.");
      return;
    }

    final goodOutByGrade = _computeGoodOutByGrade();
    if (goodOutByGrade == null) {
      _showError("Isolés doivent être entre 0 et 29.");
      return;
    }

    final brokenOut = _asInt(int.tryParse(_brokenTotalCtrl.text.trim()) ?? 0);
    if (brokenOut < 0) {
      _showError("Casses: valeur invalide.");
      return;
    }

    final goodTotalOut = goodOutByGrade.values.fold<int>(0, (a, b) => a + b);

    if (goodTotalOut <= 0 && brokenOut <= 0) {
      _showError("Aucune quantité à transférer.");
      return;
    }

    // Vérification par grade avec FARM_GLOBAL
    for (final g in _grades) {
      final out = goodOutByGrade[g] ?? 0;
      final dispo = _farmGoodByGrade[g] ?? 0;
      if (out > dispo) {
        _showError("Stock insuffisant pour $g. Dispo: $dispo, demandé: $out");
        return;
      }
    }

    if (brokenOut > _farmBrokenTotal) {
      _showError("Stock casses insuffisant. Dispo: $_farmBrokenTotal, demandé: $brokenOut");
      return;
    }

    setState(() => _saving = true);

    try {
      // Utiliser le service de transfert
      final result = await TransferService.transferToDepot(
        depotId: _selectedDepotId!,
        depotName: _selectedDepotName ?? _selectedDepotId!,
        goodOutByGrade: goodOutByGrade,
        brokenOut: brokenOut,
        dateIso: _dateIso(_selectedDate),
        regularizationReason: _regularizationReasonCtrl.text.trim(),
      );

      if (!mounted) return;

      if (result['success'] == true) {
        // Recharger le stock
        await _loadFarmStock();
        if (!mounted) return;
        setState(() {
          _clearInputs();
          _selectedDate = DateUtils.dateOnly(DateTime.now());
          _regularizationReasonCtrl.clear();
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ Transfert effectué avec succès')),
        );
      } else {
        _showError('Erreur: ${result['error']}');
      }
    } catch (e) {
      _showError('Erreur transfert: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _clearInputs() {
    for (final g in _grades) {
      _cartonsCtrls[g]!.clear();
      _traysCtrls[g]!.clear();
      _isolatedCtrls[g]!.clear();
    }
    _brokenTotalCtrl.text = '0';
  }

  Widget _gradeInputBlock(String grade) {
    final dispoGood = _farmGoodByGrade[grade] ?? 0;
    final cartons = dispoGood ~/ (_traysPerCarton * _eggsPerTray);
    final rest = dispoGood % (_traysPerCarton * _eggsPerTray);
    final trays = rest ~/ _eggsPerTray;
    final isolated = rest % _eggsPerTray;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(grade, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Container(
              padding: const EdgeInsets.all(8),
              margin: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                'Stock ferme: $cartons c / $trays a / $isolated i ($dispoGood œufs)',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _cartonsCtrls[grade],
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Cartons',
                      hintText: '0',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _traysCtrls[grade],
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Alvéoles',
                      hintText: '0',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _isolatedCtrls[grade],
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Isolés (0-29)',
                      hintText: '0',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Transfert Ferme → Dépôt'),
        actions: [
          IconButton(
            tooltip: 'Synchroniser',
            onPressed: _syncing ? null : _syncStocks,
            icon: _syncing
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'Actualiser',
            onPressed: _loadingStock ? null : _loadFarmStock,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            color: Colors.green.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Stock ferme', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('Dernière synchro: $_lastSync', style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  if (_loadingStock)
                    const LinearProgressIndicator()
                  else ...[
                    Text('Bons œufs: $_farmGoodTotal', style: const TextStyle(fontWeight: FontWeight.w500)),
                    Text('Casses: $_farmBrokenTotal', style: const TextStyle(fontWeight: FontWeight.w500)),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          OutlinedButton.icon(
            onPressed: _saving ? null : _pickTransferDate,
            icon: const Icon(Icons.calendar_today),
            label: Text('Date effective : ${_dateIso(_selectedDate)}'),
          ),
          if (_isRegularization) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _regularizationReasonCtrl,
              enabled: !_saving,
              maxLength: 250,
              decoration: const InputDecoration(
                labelText: 'Motif de régularisation *',
                border: OutlineInputBorder(),
                helperText: 'Le stock est débité à la validation actuelle.',
              ),
            ),
          ],
          const SizedBox(height: 10),
          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _depotsCol.orderBy('name').snapshots(),
            builder: (context, snap) {
              if (snap.hasError) {
                return Card(
                  color: Colors.red.shade50,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text('Erreur dépôts: ${snap.error}'),
                  ),
                );
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final docs = snap.data!.docs;
              if (docs.isEmpty) {
                return const Card(
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text('Aucun dépôt trouvé'),
                  ),
                );
              }

              return DropdownButtonFormField<String>(
                initialValue: _selectedDepotId,
                decoration: const InputDecoration(
                  labelText: 'Dépôt destinataire',
                  border: OutlineInputBorder(),
                ),
                items: docs.map((d) {
                  final name = d.data()['name']?.toString() ?? d.id;
                  return DropdownMenuItem(
                    value: d.id,
                    child: Text(name),
                  );
                }).toList(),
                onChanged: _saving ? null : (v) {
                  final doc = docs.firstWhere((d) => d.id == v);
                  setState(() {
                    _selectedDepotId = v;
                    _selectedDepotName = doc.data()['name']?.toString() ?? doc.id;
                  });
                },
              );
            },
          ),

          const SizedBox(height: 12),

          ..._grades.map((g) => _gradeInputBlock(g)),

          const SizedBox(height: 12),

          Card(
            color: Colors.orange.shade50,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Casses à transférer', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _brokenTotalCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Nombre d\'œufs cassés',
                      hintText: '0',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Les casses sont suivies séparément.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          FilledButton.icon(
            onPressed: _saving ? null : _submitTransfer,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.local_shipping),
            label: Text(_saving ? 'Transfert...' : 'Effectuer le transfert'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.all(16),
            ),
          ),

          const SizedBox(height: 18),
        ],
      ),
    );
  }
}