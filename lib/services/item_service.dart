import 'dart:developer' as developer;
import 'package:cloud_firestore/cloud_firestore.dart';

class ItemService {
  static const String farmId = 'farm_nkoteng';
  static final _db = FirebaseFirestore.instance;
  static final Map<String, String> _itemNameCache = {};

  static Future<String> getItemName(String itemId) async {
    if (itemId.isEmpty) return 'Inconnu';

    // Vérifier le cache
    if (_itemNameCache.containsKey(itemId)) {
      return _itemNameCache[itemId]!;
    }

    try {
      final doc = await _db
          .collection('farms')
          .doc(farmId)
          .collection('items')
          .doc(itemId)
          .get();

      if (doc.exists) {
        final name = doc.data()?['name']?.toString() ?? itemId;
        _itemNameCache[itemId] = name;
        return name;
      }
    } catch (e) {
      developer.log('Erreur récupération item :', error: e.runtimeType);
    }

    return itemId; // Fallback à l'ID
  }

  static Stream<String> streamItemName(String itemId) {
    if (itemId.isEmpty) return Stream.value('Inconnu');

    return _db
        .collection('farms')
        .doc(farmId)
        .collection('items')
        .doc(itemId)
        .snapshots()
        .map((snap) {
      if (snap.exists) {
        final name = snap.data()?['name']?.toString() ?? itemId;
        _itemNameCache[itemId] = name;
        return name;
      }
      return itemId;
    });
  }
}