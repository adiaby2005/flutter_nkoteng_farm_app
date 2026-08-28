import 'package:cloud_firestore/cloud_firestore.dart';

class EggStockSyncService {
  static const String farmId = 'farm_nkoteng';
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _farmRef() =>
      _db.collection('farms').doc(farmId);

  static DocumentReference<Map<String, dynamic>> _farmGlobalRef() =>
      _farmRef().collection('stocks_eggs').doc('FARM_GLOBAL');

  static CollectionReference<Map<String, dynamic>> _buildingsStockCol() =>
      _farmRef().collection('stocks_eggs');

  /// Recalcule FARM_GLOBAL à partir de tous les BUILDING_*
  /// C'est la SEULE source de vérité pour le stock ferme
  static Future<Map<String, dynamic>> syncFarmGlobal() async {
    print('🔄 Synchronisation FARM_GLOBAL à partir des bâtiments...');

    try {
      // Récupérer TOUS les documents stocks_eggs
      final stocksSnap = await _buildingsStockCol().get();

      if (stocksSnap.docs.isEmpty) {
        print('⚠️ Aucun stock bâtiment trouvé');
        return {'success': false, 'error': 'Aucun bâtiment trouvé'};
      }

      // Initialiser les totaux
      Map<String, int> totalByGrade = {
        'SMALL': 0,
        'MEDIUM': 0,
        'LARGE': 0,
        'XL': 0,
      };
      int totalBroken = 0;
      int buildingCount = 0;

      // Somme de tous les bâtiments
      for (final doc in stocksSnap.docs) {
        final docId = doc.id;

        // Ne prendre que les documents BUILDING_
        if (!docId.startsWith('BUILDING_')) continue;

        final data = doc.data();
        buildingCount++;

        final eggsByGrade = data['eggsByGrade'] as Map? ?? {};
        totalByGrade['SMALL'] = totalByGrade['SMALL']! + (eggsByGrade['SMALL'] as int? ?? 0);
        totalByGrade['MEDIUM'] = totalByGrade['MEDIUM']! + (eggsByGrade['MEDIUM'] as int? ?? 0);
        totalByGrade['LARGE'] = totalByGrade['LARGE']! + (eggsByGrade['LARGE'] as int? ?? 0);
        totalByGrade['XL'] = totalByGrade['XL']! + (eggsByGrade['XL'] as int? ?? 0);

        totalBroken += data['brokenTotalEggs'] as int? ?? 0;
      }

      final calculatedTotal = totalByGrade.values.fold(0, (a, b) => a + b);

      print('📊 Bâtiments trouvés: $buildingCount');
      print('📊 Total calculé: $calculatedTotal');
      print('📊 Par grade: $totalByGrade');
      print('📊 Total casses: $totalBroken');

      // ✅ ÉCRASER FARM_GLOBAL avec les valeurs calculées
      await _farmGlobalRef().set({
        'eggsByGrade': totalByGrade,
        'goodTotalEggs': calculatedTotal,
        'brokenTotalEggs': totalBroken,
        'updatedAt': FieldValue.serverTimestamp(),
        'lastSync': FieldValue.serverTimestamp(),
        'source': 'sync_from_buildings',
        'buildingsCount': buildingCount,
      });

      print('✅ FARM_GLOBAL synchronisé: $calculatedTotal œufs, $totalBroken casses');
      return {
        'success': true,
        'total': calculatedTotal,
        'broken': totalBroken,
        'buildings': buildingCount,
        'message': 'Synchronisation réussie'
      };
    } catch (e) {
      print('❌ Erreur synchronisation: $e');
      return {'success': false, 'error': e.toString()};
    }
  }
}