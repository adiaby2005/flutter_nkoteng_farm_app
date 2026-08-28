import 'package:cloud_firestore/cloud_firestore.dart';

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
  }) async {
    if (quantity <= 0) throw Exception("La quantité doit être > 0");
    if (unitPrice < 0) throw Exception("Le prix unitaire ne peut être négatif");

    final purchaseRef = _purchasesCol().doc();
    final stockRef = _stockRef(itemId);
    final now = FieldValue.serverTimestamp();

    // Récupérer le nom de l'item pour l'historique
    final itemSnap = await _itemsCol().doc(itemId).get();
    final itemName = itemSnap.exists ? (itemSnap.data()?['name'] ?? 'Inconnu') : 'Inconnu';
    final itemUnit = itemSnap.exists ? (itemSnap.data()?['unit'] ?? 'unité') : 'unité';

    await _db.runTransaction((tx) async {
      // Lire le stock actuel
      final stockSnap = await tx.get(stockRef);
      final stockData = stockSnap.data() ?? {};
      final currentQty = (stockData['qtyOnHand'] as num?)?.toInt() ??
          (stockData['qty'] as num?)?.toInt() ?? 0;

      // Mettre à jour le stock
      tx.set(
        stockRef,
        {
          'qtyOnHand': currentQty + quantity,
          'lastPurchaseDate': purchaseDate,
          'lastPurchasePrice': unitPrice,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      // Enregistrer l'achat
      tx.set(purchaseRef, {
        'itemId': itemId,
        'itemName': itemName,
        'itemUnit': itemUnit,
        'quantity': quantity,
        'unitPrice': unitPrice,
        'totalAmount': quantity * unitPrice,
        'purchaseDate': purchaseDate,
        'supplier': supplier?.trim().isEmpty ?? true ? null : supplier?.trim(),
        'invoiceNumber': invoiceNumber?.trim().isEmpty ?? true ? null : invoiceNumber?.trim(),
        'notes': notes?.trim().isEmpty ?? true ? null : notes?.trim(),
        'createdAt': now,
        'updatedAt': now,
        'source': source,
      });
    });

    print('✅ Achat enregistré: ${quantity} x ${itemName}');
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