// depots_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'depot_detail_screen.dart';
import 'depot_form_screen.dart';

class DepotsScreen extends StatelessWidget {
  final String farmId;
  const DepotsScreen({super.key, required this.farmId});

  FirebaseFirestore get _db => FirebaseFirestore.instance;

  String _asStr(dynamic v) => (v ?? '').toString();

  void _openCreateDepot(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const DepotFormScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final depotsCol = _db.collection('farms').doc(farmId).collection('depots');

    return Scaffold(
      appBar: AppBar(
        title: const Text('Dépôts'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Nouveau dépôt',
            onPressed: () => _openCreateDepot(context),
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: depotsCol.orderBy('name').snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Erreur: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final docs = snap.data!.docs;
          if (docs.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text('Aucun dépôt enregistré'),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () => _openCreateDepot(context),
                    icon: const Icon(Icons.add),
                    label: const Text('Créer un dépôt'),
                  ),
                ],
              ),
            );
          }

          return ListView.separated(
            itemCount: docs.length,
            separatorBuilder: (_, __) => const Divider(height: 0),
            itemBuilder: (context, i) {
              final d = docs[i];
              final depotId = d.id;
              final name = _asStr(d.data()['name']);
              final location = _asStr(d.data()['location']);

              return ListTile(
                leading: const Icon(Icons.warehouse_outlined),
                title: Text(name.isEmpty ? depotId : name),
                subtitle: location.isEmpty ? null : Text(location),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => DepotDetailScreen(
                        farmId: farmId,
                        depotId: depotId,
                        depotName: name.isEmpty ? depotId : name,
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openCreateDepot(context),
        icon: const Icon(Icons.add),
        label: const Text('Nouveau dépôt'),
      ),
    );
  }
}