import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/subject_lot_service.dart';
import 'subject_out_strict_screen.dart'; // ✅ IMPORT AJOUTÉ
import 'subject_transfer_strict_screen.dart';

class SubjectTransferScreen extends StatefulWidget {
  final String farmId;
  const SubjectTransferScreen({super.key, required this.farmId});

  @override
  State<SubjectTransferScreen> createState() => _SubjectTransferScreenState();
}

class _SubjectTransferScreenState extends State<SubjectTransferScreen> {
  final _db = FirebaseFirestore.instance;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Transfert de sujets'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _db
            .collection('farms')
            .doc(widget.farmId)
            .collection('buildings')
            .orderBy('name')
            .snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Erreur: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final buildings = snap.data!.docs;

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: buildings.length,
            itemBuilder: (context, index) {
              final building = buildings[index];
              final buildingId = building.id;
              final buildingData = building.data();
              final buildingName = buildingData['name']?.toString() ?? buildingId;

              return Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.home_work),
                      title: Text(buildingName),
                      subtitle: FutureBuilder<String>(
                        future: _getActiveLotInfo(buildingId),
                        builder: (context, snap) {
                          if (!snap.hasData) return const Text('Chargement...');
                          return Text(snap.data!);
                        },
                      ),
                    ),
                    OverflowBar(
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.exit_to_app),
                          label: const Text('Vente/Réforme'),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SubjectOutStrictScreen(
                                  buildingId: buildingId,
                                  buildingName: buildingName,
                                ),
                              ),
                            );
                          },
                        ),
                        ElevatedButton.icon(
                          icon: const Icon(Icons.swap_horiz),
                          label: const Text('Transférer'),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => SubjectTransferStrictScreen(
                                  fromBuildingId: buildingId,
                                  fromBuildingName: buildingName,
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<String> _getActiveLotInfo(String buildingId) async {
    try {
      final lotId = await SubjectLotService.getActiveLotIdForBuilding(buildingId);
      if (lotId == null) return 'Aucun lot actif';

      final lotData = await SubjectLotService.getActiveLotData(buildingId);
      if (lotData == null) return 'Lot actif: $lotId';

      final strain = lotData['strain']?.toString() ?? 'Inconnue';

      // Récupérer la quantité
      int qty = 0;
      if (lotData.containsKey('totalOnHand')) {
        qty = lotData['totalOnHand'] as int? ?? 0;
      } else if (lotData.containsKey('currentQty')) {
        qty = lotData['currentQty'] as int? ?? 0;
      } else if (lotData.containsKey('activeSubjects')) {
        qty = lotData['activeSubjects'] as int? ?? 0;
      }

      return 'Lot: $strain - $qty sujets';
    } catch (e) {
      return 'Erreur chargement';
    }
  }
}