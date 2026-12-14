import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

/// Historique des transferts Ferme -> Dépôt (stock œufs).
/// Source: farms/{farmId}/egg_movements (type=TRANSFER_FARM_TO_DEPOT)
/// Badge: RECEIVED / PENDING
class EggTransfersHistoryScreen extends StatefulWidget {
  final String farmId;
  const EggTransfersHistoryScreen({super.key, required this.farmId});

  @override
  State<EggTransfersHistoryScreen> createState() => _EggTransfersHistoryScreenState();
}

class _EggTransfersHistoryScreenState extends State<EggTransfersHistoryScreen> {
  final _db = FirebaseFirestore.instance;

  static const _grades = <String>['SMALL', 'MEDIUM', 'LARGE', 'XL'];

  // Carton = 12 alvéoles, Alvéole = 30 œufs
  static const int _eggsPerTray = 30;
  static const int _traysPerCarton = 12;

  String _statusFilter = 'ALL'; // ALL | PENDING | RECEIVED

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
  Map<String, dynamic> _asMap(dynamic v) => (v is Map<String, dynamic>) ? v : <String, dynamic>{};

  Map<String, int> _ctiFromEggs(int eggs) {
    if (eggs < 0) eggs = 0;
    final perCarton = _traysPerCarton * _eggsPerTray;
    final cartons = eggs ~/ perCarton;
    final rem1 = eggs % perCarton;
    final trays = rem1 ~/ _eggsPerTray;
    final isolated = rem1 % _eggsPerTray;
    return {'cartons': cartons, 'trays': trays, 'isolated': isolated};
  }

  Color _badgeColor(String status) {
    switch (status) {
      case 'RECEIVED':
        return Colors.green;
      case 'PENDING':
      default:
        return Colors.orange;
    }
  }

  String _shortId(String s) => (s.length <= 6) ? s : s.substring(0, 6);

  Stream<QuerySnapshot<Map<String, dynamic>>> _stream() {
    Query<Map<String, dynamic>> q = _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('egg_movements')
        .where('type', isEqualTo: 'TRANSFER_FARM_TO_DEPOT')
        .orderBy('sentAt', descending: true);

    if (_statusFilter != 'ALL') {
      q = q.where('status', isEqualTo: _statusFilter);
    }
    return q.snapshots();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historique transferts'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Tous'),
                  selected: _statusFilter == 'ALL',
                  onSelected: (_) => setState(() => _statusFilter = 'ALL'),
                ),
                ChoiceChip(
                  label: const Text('En attente'),
                  selected: _statusFilter == 'PENDING',
                  onSelected: (_) => setState(() => _statusFilter = 'PENDING'),
                ),
                ChoiceChip(
                  label: const Text('Reçus'),
                  selected: _statusFilter == 'RECEIVED',
                  onSelected: (_) => setState(() => _statusFilter = 'RECEIVED'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _stream(),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Padding(padding: const EdgeInsets.all(16), child: Text('Erreur: ${snap.error}')));
                }
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                final docs = snap.data!.docs;
                if (docs.isEmpty) return const Center(child: Text('Aucun transfert'));

                return ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemBuilder: (context, i) {
                    final d = docs[i];
                    final data = d.data();
                    final status = (data['status'] ?? 'PENDING').toString();

                    // ✅ Correction : Récupérer les informations du dépôt
                    final to = data['to'] as Map? ?? {};
                    final depotName = to['name']?.toString() ?? '';
                    final depotId = to['id']?.toString() ?? '';

                    final sentAt = (data['sentAt'] is Timestamp) ? (data['sentAt'] as Timestamp).toDate() : null;
                    final receivedAt = (data['receivedAt'] is Timestamp) ? (data['receivedAt'] as Timestamp).toDate() : null;

                    // ✅ Correction : Utiliser goodByGrade (pas goodSentByGrade)
                    final goodByGrade = _asMap(data['goodByGrade']);

                    // ✅ Fallback vers goodOutByGrade si nécessaire
                    if (goodByGrade.isEmpty) {
                      final goodOutByGrade = _asMap(data['goodOutByGrade']);
                      if (goodOutByGrade.isNotEmpty) {
                        goodByGrade.addAll(goodOutByGrade);
                      }
                    }

                    final goodTotal = _asInt(data['goodTotalEggs']);

                    // ✅ Correction : Récupérer les casses (peut être un nombre ou un map)
                    int brokenTotal = 0;
                    final brokenOut = data['brokenOut'];
                    if (brokenOut is int) {
                      brokenTotal = brokenOut;
                    } else if (brokenOut is Map) {
                      brokenTotal = _asInt(brokenOut['totalBrokenEggs']);
                    }

                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    depotName.isNotEmpty ? depotName : 'Dépôt ${_shortId(depotId)}',
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: _badgeColor(status).withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(color: _badgeColor(status).withValues(alpha: 0.6)),
                                  ),
                                  child: Text(
                                    status == 'RECEIVED' ? 'Reçu' : 'En attente',
                                    style: TextStyle(fontWeight: FontWeight.w700, color: _badgeColor(status)),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              children: [
                                if ((data['date'] ?? '').toString().isNotEmpty)
                                  _kv('Date effective', data['date'].toString()),
                                if (sentAt != null) _kv('Saisi le', _fmtDate(sentAt)),
                                if ((data['regularizationReason'] ?? '').toString().isNotEmpty)
                                  _kv('Motif', data['regularizationReason'].toString()),
                                if (receivedAt != null) _kv('Reçu', _fmtDate(receivedAt)),
                                _kv('ID', _shortId(d.id)),
                              ],
                            ),
                            const Divider(height: 18),
                            // ✅ Affichage par grade avec CTI
                            for (final g in _grades) ...[
                              if (_asInt(goodByGrade[g]) > 0)
                                _gradeLine(g, _asInt(goodByGrade[g])),
                            ],
                            const SizedBox(height: 8),
                            if (goodTotal > 0) _kv('Total œufs', '$goodTotal'),
                            if (brokenTotal > 0) _kv('Casses', '$brokenTotal'),
                          ],
                        ),
                      ),
                    );
                  },
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemCount: docs.length,
                );
              },
            ),
          ),
        ],
      ),
    );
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

  String _fmtDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  Widget _gradeLine(String grade, int eggs) {
    final cti = _ctiFromEggs(eggs);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 70, child: Text(grade, style: const TextStyle(fontWeight: FontWeight.w700))),
          Expanded(
            child: Text(
              '${cti['cartons']} c / ${cti['trays']} a / ${cti['isolated']} i  ($eggs œufs)',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}