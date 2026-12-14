import 'package:cloud_firestore/cloud_firestore.dart';
import 'business_api.dart';

class PurchaseService {
  static const String farmId = 'farm_nkoteng';
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _farmRef() =>
      _db.collection('farms').doc(farmId);

  static CollectionReference<Map<String, dynamic>> _purchasesCol() =>
      _farmRef().collection('purchases');

  static CollectionReference<Map<String, dynamic>> _itemsCol() =>
      _farmRef().collection('items');

  static DocumentReference<Map<String, dynamic>> _stockRef(String itemId) =>
      _farmRef().collection('stocks_items').doc(itemId);

  /// Enregistre un nouvel achat et met à jour le stock
  static Future<void> addPurchase({
    required String itemId,
    required int quantity,
    required double unitPrice,
    required DateTime purchaseDate,
    String? supplier,
    String? invoiceNumber,
    String? notes,
    String source = 'mobile_app',
    String? requestId,
  }) async {
    await BusinessApi.call('nkAddPurchase', {'itemId':itemId,'quantity':quantity,'unitPrice':unitPrice,'purchaseDateMs':purchaseDate.millisecondsSinceEpoch,'supplier':supplier,'invoiceNumber':invoiceNumber,'notes':notes,'requestId':requestId??BusinessApi.newRequestId()});
  }

  /// Récupère l'historique des achats d'un item
  static Stream<QuerySnapshot<Map<String, dynamic>>> streamItemPurchases(String itemId) {
    return _purchasesCol()
        .where('itemId', isEqualTo: itemId)
        .orderBy('purchaseDate', descending: true)
        .snapshots();
  }

  /// Récupère tous les achats (pour admin)
  static Stream<QuerySnapshot<Map<String, dynamic>>> streamAllPurchases() {
    return _purchasesCol()
        .orderBy('purchaseDate', descending: true)
        .snapshots();
  }

  /// Calcule le prix moyen pondéré d'un item
  static Future<double> getAveragePrice(String itemId) async {
    final purchases = await _purchasesCol()
        .where('itemId', isEqualTo: itemId)
        .get();

    if (purchases.docs.isEmpty) return 0.0;

    double totalValue = 0;
    int totalQty = 0;

    for (final doc in purchases.docs) {
      final data = doc.data();
      final qty = (data['quantity'] as num?)?.toInt() ?? 0;
      final price = (data['unitPrice'] as num?)?.toDouble() ?? 0.0;

      totalValue += qty * price;
      totalQty += qty;
    }

    return totalQty > 0 ? totalValue / totalQty : 0.0;
  }

  /// Récupère le dernier achat d'un item
  static Future<Map<String, dynamic>?> getLastPurchase(String itemId) async {
    final purchases = await _purchasesCol()
        .where('itemId', isEqualTo: itemId)
        .orderBy('purchaseDate', descending: true)
        .limit(1)
        .get();

    if (purchases.docs.isEmpty) return null;
    return purchases.docs.first.data();
  }
}