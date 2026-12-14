import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/subject_lot_service.dart';
import 'subject_active_lot_edit_screen.dart';

class BuildingSelectionScreen extends StatelessWidget {
  const BuildingSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final farmRef = FirebaseFirestore.instance
        .collection('farms')
        .doc(SubjectLotService.farmId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Choisir un bâtiment'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: farmRef.collection('buildings').orderBy('name').snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.error_outline, size: 48, color: Colors.red),
                    const SizedBox(height: 16),
                    Text('Erreur: ${snap.error}'),
                  ],
                ),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final buildings = snap.data!.docs;

          if (buildings.isEmpty) {
            return const Center(
              child: Text('Aucun bâtiment trouvé'),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: buildings.length,
            itemBuilder: (context, index) {
              final building = buildings[index];
              final buildingId = building.id;
              final buildingData = building.data();
              final buildingName = buildingData['name']?.toString() ?? buildingId;

              return Card(
                child: FutureBuilder<bool>(
                  future: SubjectLotService.hasActiveLot(buildingId),
                  builder: (context, hasActiveSnap) {
                    final hasActive = hasActiveSnap.data ?? false;

                    return ListTile(
                      leading: Icon(
                        Icons.home_work,
                        color: hasActive ? Colors.green : Colors.grey,
                      ),
                      title: Text(buildingName),
                      subtitle: FutureBuilder<String>(
                        future: _getActiveLotInfo(buildingId),
                        builder: (context, infoSnap) {
                          if (!infoSnap.hasData) {
                            return const Text('Chargement...');
                          }
                          return Text(
                            infoSnap.data!,
                            style: TextStyle(
                              color: infoSnap.data!.contains('Aucun')
                                  ? Colors.grey
                                  : Colors.green,
                            ),
                          );
                        },
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: hasActive
                          ? () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SubjectActiveLotEditScreen(
                              buildingId: buildingId,
                              buildingName: buildingName,
                            ),
                          ),
                        );
                      }
                          : null, // Désactivé si pas de lot actif
                    );
                  },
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
      if (lotData == null) return 'Lot actif (ID: $lotId)';

      final strain = lotData['strain']?.toString() ?? 'Inconnue';
      return 'Lot actif: $strain';
    } catch (e) {
      return 'Erreur chargement';
    }
  }
}