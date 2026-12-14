import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/purchase_service.dart';

class ItemPurchaseHistoryScreen extends StatelessWidget {
  final String itemId;
  final String itemName;

  const ItemPurchaseHistoryScreen({
    super.key,
    required this.itemId,
    required this.itemName,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Historique - $itemName'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: PurchaseService.streamItemPurchases(itemId),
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

          // Calcul des statistiques
          int totalQty = 0;
          double totalValue = 0;
          for (final doc in docs) {
            final data = doc.data();
            totalQty += (data['quantity'] as num?)?.toInt() ?? 0;
            totalValue += (data['totalAmount'] as num?)?.toDouble() ?? 0;
          }
          final avgPrice = totalQty > 0 ? totalValue / totalQty : 0;

          return Column(
            children: [
              // Résumé
              Card(
                margin: const EdgeInsets.all(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Total acheté:', style: TextStyle(fontWeight: FontWeight.bold)),
                          Text('$totalQty'),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Valeur totale:', style: TextStyle(fontWeight: FontWeight.bold)),
                          Text('${totalValue.toStringAsFixed(0)} FCFA'),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Prix moyen:', style: TextStyle(fontWeight: FontWeight.bold)),
                          Text('${avgPrice.toStringAsFixed(0)} FCFA/unité'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Liste des achats
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  separatorBuilder: (_, __) => const Divider(),
                  itemBuilder: (context, i) {
                    final data = docs[i].data();
                    final date = (data['purchaseDate'] as Timestamp?)?.toDate();
                    final qty = (data['quantity'] as num?)?.toInt() ?? 0;
                    final unitPrice = (data['unitPrice'] as num?)?.toDouble() ?? 0;
                    final total = (data['totalAmount'] as num?)?.toDouble() ?? 0;
                    final supplier = data['supplier'] as String?;
                    final invoice = data['invoiceNumber'] as String?;

                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${date?.day}/${date?.month}/${date?.year}',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.green.shade100,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${total.toStringAsFixed(0)} FCFA',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text('$qty unités à ${unitPrice.toStringAsFixed(0)} FCFA/unité'),
                            if (supplier != null) Text('Fournisseur: $supplier'),
                            if (invoice != null) Text('Facture: $invoice'),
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