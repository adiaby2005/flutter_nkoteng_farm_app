import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:developer' as developer;
import 'package:material_ui/material_ui.dart';

class SubjectSalesHistoryScreen extends StatefulWidget {
  final String farmId;
  const SubjectSalesHistoryScreen({super.key, required this.farmId});

  @override
  State<SubjectSalesHistoryScreen> createState() => _SubjectSalesHistoryScreenState();
}

class _SubjectSalesHistoryScreenState extends State<SubjectSalesHistoryScreen> {
  final _db = FirebaseFirestore.instance;
  String _filter = 'ALL'; // ALL, SALE, REFORM

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historique ventes / réformes'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Tous'),
                    selected: _filter == 'ALL',
                    onSelected: (_) => setState(() => _filter = 'ALL'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Ventes'),
                    selected: _filter == 'SALE',
                    onSelected: (_) => setState(() => _filter = 'SALE'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Text('Réformes'),
                    selected: _filter == 'REFORM',
                    onSelected: (_) => setState(() => _filter = 'REFORM'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db
            .collection('farms')
            .doc(widget.farmId)
            .collection('subjects_movements')
            .where('type', isEqualTo: 'OUT')
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Erreur: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          var docs = snap.data!.docs;

          // Filtrer par type (SALE ou REFORM)
          if (_filter != 'ALL') {
            docs = docs.where((d) {
              final data = d.data();
              return data['outKind'] == _filter;
            }).toList();
          }

          if (docs.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.history, size: 64, color: Colors.grey),
                  SizedBox(height: 16),
                  Text('Aucune opération trouvée'),
                ],
              ),
            );
          }

          // Calcul des statistiques
          double totalVentes = 0;
          int totalSujetsVendus = 0;
          int totalSujetsReformes = 0;

          for (final doc in docs) {
            final data = doc.data();
            final outKind = data['outKind'];
            final qty = (data['qty'] as num?)?.toInt() ?? 0;

            if (outKind == 'SALE') {
              totalSujetsVendus += qty;
              final saleInfo = data['saleInfo'] as Map?;
              if (saleInfo != null) {
                totalVentes += (saleInfo['totalAmount'] as num?)?.toDouble() ?? 0;
              }
            } else if (outKind == 'REFORM') {
              totalSujetsReformes += qty;
            }
          }

          return Column(
            children: [
              // Cartes de résumé
              Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: _buildStatCard(
                        title: 'Ventes',
                        value: totalSujetsVendus.toString(),
                        subValue: '${totalVentes.toStringAsFixed(0)} FCFA',
                        color: Colors.green,
                        icon: Icons.paid,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildStatCard(
                        title: 'Réformes',
                        value: totalSujetsReformes.toString(),
                        subValue: 'sujets',
                        color: Colors.orange,
                        icon: Icons.exit_to_app,
                      ),
                    ),
                  ],
                ),
              ),

              // Liste des opérations
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, index) {
                    final doc = docs[index];
                    final data = doc.data();
                    final outKind = data['outKind'];
                    final qty = (data['qty'] as num?)?.toInt() ?? 0;
                    final lotId = data['lotId'] ?? '';
                    final buildingId = data['buildingId'] ?? '';
                    final createdAt = (data['createdAt'] as Timestamp?)?.toDate();
                    final saleInfo = data['saleInfo'] as Map?;

                    return FutureBuilder<Map<String, String>>(
                      future: _getBuildingAndLotInfo(buildingId, lotId),
                      builder: (context, infoSnap) {
                        final buildingName = infoSnap.data?['buildingName'] ?? buildingId;
                        final strain = infoSnap.data?['strain'] ?? 'Inconnue';

                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: outKind == 'SALE'
                                            ? Colors.green.shade100
                                            : Colors.orange.shade100,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text(
                                        outKind == 'SALE' ? 'VENTE' : 'RÉFORME',
                                        style: TextStyle(
                                          color: outKind == 'SALE'
                                              ? Colors.green.shade700
                                              : Colors.orange.shade700,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        createdAt != null
                                            ? '${createdAt.day}/${createdAt.month}/${createdAt.year}'
                                            : 'Date inconnue',
                                        style: const TextStyle(color: Colors.grey),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  buildingName,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                Text('Lot: $strain'),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'Quantité: $qty sujets',
                                      style: const TextStyle(fontWeight: FontWeight.w500),
                                    ),
                                    if (outKind == 'SALE' && saleInfo != null)
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '${(saleInfo['totalAmount'] as num?)?.toInt() ?? 0} FCFA',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: Colors.green,
                                              fontSize: 16,
                                            ),
                                          ),
                                          if (saleInfo['buyerName'] != null)
                                            Text(
                                              'Acheteur: ${saleInfo['buyerName']}',
                                              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                                if (data['note'] != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                      'Note: ${data['note']}',
                                      style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStatCard({
    required String title,
    required String value,
    required String subValue,
    required Color color,
    required IconData icon,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Icon(icon, color: color),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
            Text(
              subValue,
              style: const TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Future<Map<String, String>> _getBuildingAndLotInfo(String buildingId, String lotId) async {
    final result = <String, String>{};

    try {
      // Récupérer le nom du bâtiment
      final buildingDoc = await _db
          .collection('farms')
          .doc(widget.farmId)
          .collection('buildings')
          .doc(buildingId)
          .get();

      if (buildingDoc.exists) {
        result['buildingName'] = buildingDoc.data()?['name'] ?? buildingId;
      }

      // Récupérer la souche du lot
      final lotDoc = await _db
          .collection('farms')
          .doc(widget.farmId)
          .collection('subjects_lots')
          .doc(lotId)
          .get();

      if (lotDoc.exists) {
        result['strain'] = lotDoc.data()?['strain'] ?? 'Inconnue';
      } else {
        // Essayer dans la collection 'lots'
        final lotDoc2 = await _db
            .collection('farms')
            .doc(widget.farmId)
            .collection('lots')
            .doc(lotId)
            .get();
        if (lotDoc2.exists) {
          result['strain'] = lotDoc2.data()?['strain'] ?? 'Inconnue';
        }
      }
    } catch (e) {
      developer.log('Erreur récupération infos:', error: e.runtimeType);
    }

    return result;
  }
}