import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/egg_stock_sync_service.dart';

class FarmStockScreen extends StatefulWidget {
  final String farmId;
  const FarmStockScreen({super.key, required this.farmId});

  @override
  State<FarmStockScreen> createState() => _FarmStockScreenState();
}

class _FarmStockScreenState extends State<FarmStockScreen> {
  final _db = FirebaseFirestore.instance;
  bool _syncing = false;

  static const _grades = <String>['SMALL', 'MEDIUM', 'LARGE', 'XL'];
  static const int _eggsPerTray = 30;
  static const int _traysPerCarton = 12;

  DocumentReference<Map<String, dynamic>> get _globalRef => _db
      .collection('farms')
      .doc(widget.farmId)
      .collection('stocks_eggs')
      .doc('FARM_GLOBAL');

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;

  Map<String, dynamic> _asMap(dynamic v) =>
      (v is Map<String, dynamic>) ? v : <String, dynamic>{};

  Map<String, int> _normalizeGrades(dynamic v) {
    final m = _asMap(v);
    return {
      for (final g in _grades) g: _asInt(m[g]),
    };
  }

  int _sumGrades(Map<String, int> m) {
    int s = 0;
    for (final g in _grades) {
      s += _asInt(m[g]);
    }
    return s;
  }

  Map<String, int> _ctiFromEggs(int eggs) {
    if (eggs < 0) eggs = 0;
    final perCarton = _traysPerCarton * _eggsPerTray;
    final cartons = eggs ~/ perCarton;
    final rem1 = eggs % perCarton;
    final trays = rem1 ~/ _eggsPerTray;
    final isolated = rem1 % _eggsPerTray;
    return {'cartons': cartons, 'trays': trays, 'isolated': isolated};
  }

  Widget _kv(String k, String v) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$k : ', style: const TextStyle(fontWeight: FontWeight.w600)),
        Text(v),
      ],
    );
  }

  Widget _gradeCard({required String grade, required int eggs}) {
    final cti = _ctiFromEggs(eggs);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(grade, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _kv('Dispo', '${cti['cartons']} c / ${cti['trays']} a / ${cti['isolated']} i'),
                _kv('Total', '$eggs œufs'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _syncStocks() async {
    setState(() => _syncing = true);

    try {
      final result = await EggStockSyncService.syncFarmGlobal();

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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erreur: $e'), backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Stock ferme'),
        actions: [
          IconButton(
            tooltip: 'Synchroniser les stocks',
            onPressed: _syncing ? null : _syncStocks,
            icon: _syncing
                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'Actualiser',
            onPressed: () => setState(() {}),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _globalRef.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Erreur: ${snap.error}'),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final data = snap.data!.data() ?? <String, dynamic>{};
          final eggsByGrade = _normalizeGrades(data['eggsByGrade']);
          final goodTotal = _sumGrades(eggsByGrade);
          final brokenTotal = _asInt(data['brokenTotalEggs']);

          final lastSync = data['lastSync'] as Timestamp?;
          final syncTime = lastSync != null
              ? '${lastSync.toDate().day}/${lastSync.toDate().month} ${lastSync.toDate().hour}:${lastSync.toDate().minute}'
              : 'Jamais';

          return RefreshIndicator(
            onRefresh: () async => setState(() {}),
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Card(
                  color: Colors.blue.shade50,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Résumé', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 8),
                        Text('Dernière synchro: $syncTime'),
                        const Divider(height: 18),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            _kv('Total œufs', '$goodTotal'),
                            _kv('CTI œufs', '${_ctiFromEggs(goodTotal)['cartons']} c / ${_ctiFromEggs(goodTotal)['trays']} a / ${_ctiFromEggs(goodTotal)['isolated']} i'),
                          ],
                        ),
                        const Divider(height: 18),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            _kv('Total casses', '$brokenTotal'),
                            _kv('CTI casses', '${_ctiFromEggs(brokenTotal)['cartons']} c / ${_ctiFromEggs(brokenTotal)['trays']} a / ${_ctiFromEggs(brokenTotal)['isolated']} i'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                // Détail par calibre
                ..._grades.map((g) => _gradeCard(
                  grade: g,
                  eggs: eggsByGrade[g] ?? 0,
                )),

                const SizedBox(height: 24),
              ],
            ),
          );
        },
      ),
    );
  }
}