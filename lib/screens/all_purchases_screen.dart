import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/purchase_service.dart';

class AllPurchasesScreen extends StatelessWidget {
  final String farmId;
  const AllPurchasesScreen({super.key, required this.farmId});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tous les achats'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: PurchaseService.streamAllPurchases(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Erreur: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final docs = snap.data!.docs;
          if (docs.isEmpty) {
            return const Center(child: Text('Aucun achat enregistré'));
          }

          // Statistiques globales
          double totalDepenses = 0;
          int totalItems = 0;
          for (final doc in docs) {
            final data = doc.data();
            totalDepenses += (data['totalAmount'] as num?)?.toDouble() ?? 0;
            totalItems += (data['quantity'] as num?)?.toInt() ?? 0;
          }

          return Column(
            children: [
              Card(
                margin: const EdgeInsets.all(12),
                color: Colors.blue.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Total dépenses:', style: TextStyle(fontWeight: FontWeight.bold)),
                          Text('${totalDepenses.toStringAsFixed(0)} FCFA'),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Total articles:', style: TextStyle(fontWeight: FontWeight.bold)),
                          Text('$totalItems'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final data = docs[i].data();
                    final date = (data['purchaseDate'] as Timestamp?)?.toDate();
                    final itemName = data['itemName'] ?? 'Inconnu';
                    final qty = (data['quantity'] as num?)?.toInt() ?? 0;
                    final unitPrice = (data['unitPrice'] as num?)?.toDouble() ?? 0;
                    final total = (data['totalAmount'] as num?)?.toDouble() ?? 0;
                    final supplier = data['supplier'] as String?;

                    return Card(
                      child: ListTile(
                        title: Text(itemName),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${date?.day}/${date?.month}/${date?.year} - $qty unités'),
                            if (supplier != null) Text('Fournisseur: $supplier'),
                          ],
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '${total.toStringAsFixed(0)} FCFA',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '${unitPrice.toStringAsFixed(0)} FCFA/u',
                              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                            ),
                          ],
                        ),
                      ),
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
}