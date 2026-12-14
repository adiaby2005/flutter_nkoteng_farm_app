import 'package:cloud_firestore/cloud_firestore.dart';

class BuildingStock {
  final DocumentReference ref;
  final String id;
  Map<String, int> stock;
  Map<String, int> toDeduct = {};

  BuildingStock(this.ref, this.id, this.stock);

  int get total => stock.values.fold(0, (a, b) => a + b);
}

class TransferService {
  static const String farmId = 'farm_nkoteng';
  static final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const List<String> _grades = ['SMALL', 'MEDIUM', 'LARGE', 'XL'];

  static DocumentReference<Map<String, dynamic>> _farmRef() =>
      _db.collection('farms').doc(farmId);

  static Future<List<BuildingStock>> _getBuildingsWithStock(Transaction tx) async {
    final buildingsSnap = await _farmRef().collection('buildings').get();
    final List<BuildingStock> result = [];

    for (final building in buildingsSnap.docs) {
      final stockRef = _farmRef()
          .collection('stocks_eggs')
          .doc('BUILDING_${building.id}');

      final stockSnap = await tx.get(stockRef);
      if (!stockSnap.exists) continue;

      final data = stockSnap.data()!;
      final eggsByGrade = data['eggsByGrade'] as Map? ?? {};

      final stock = <String, int>{};
      for (final grade in _grades) {
        stock[grade] = eggsByGrade[grade] as int? ?? 0;
      }

      // Ne garder que les bâtiments avec du stock
      if (stock.values.any((v) => v > 0)) {
        result.add(BuildingStock(stockRef, building.id, stock));
      }
    }

    return result;
  }

  static int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;

  /// Transfère des œufs de la ferme vers un dépôt
  /// Retourne un Map avec les déductions par bâtiment
  static Future<Map<String, dynamic>> transferToDepot({
    required String depotId,
    required String depotName,
    required Map<String, int> goodOutByGrade,
    required int brokenOut,
    required String dateIso,
    String regularizationReason = '',
    String source = 'mobile_app',
  }) async {
    print('🔄 [TRANSFER] Début du transfert vers $depotName');

    final farmRef = _farmRef();
    final farmGlobalRef = farmRef.collection('stocks_eggs').doc('FARM_GLOBAL');
    final transferRef = farmRef.collection('egg_movements').doc();
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final parsed = DateTime.tryParse(dateIso);
    final reason = regularizationReason.trim();
    if (parsed == null ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dateIso) ||
        parsed.toIso8601String().substring(0, 10) != dateIso ||
        dateIso.compareTo(today) > 0) {
      return {'success': false, 'error': 'Date de livraison invalide ou future.'};
    }
    if (dateIso != today && reason.isEmpty) {
      return {'success': false, 'error': 'Motif de régularisation obligatoire.'};
    }

    final goodTotalOut = goodOutByGrade.values.fold<int>(0, (a, b) => a + b);

    // Clé d'idempotency
    final key = 'TRANSFER|$farmId|$dateIso|$depotId|$goodTotalOut|$brokenOut';
    final lockRef = farmRef.collection('idempotency').doc(key);

    try {
      return await _db.runTransaction((tx) async {
        // Vérifier le lock
        final lockSnap = await tx.get(lockRef);
        if (lockSnap.exists) {
          throw Exception('Transfert déjà effectué');
        }

        // 1. Récupérer tous les bâtiments avec leur stock
        final buildings = await _getBuildingsWithStock(tx);

        // 2. Vérifier le stock total disponible
        int totalAvailable = 0;
        for (final building in buildings) {
          totalAvailable += building.total;
        }

        if (totalAvailable < goodTotalOut) {
          throw Exception(
              'Stock ferme insuffisant. Disponible: $totalAvailable, demandé: $goodTotalOut'
          );
        }

        // 3. Pour chaque grade, déduire intelligemment
        final Map<String, Map<String, int>> deductionsByBuilding = {};

        for (final grade in _grades) {
          int remainingToDeduct = goodOutByGrade[grade] ?? 0;
          if (remainingToDeduct == 0) continue;

          // Trier les bâtiments par stock décroissant pour ce grade
          final eligibleBuildings = buildings
              .where((b) => (b.stock[grade] ?? 0) > 0)
              .toList()
            ..sort((a, b) => (b.stock[grade] ?? 0).compareTo(a.stock[grade] ?? 0));

          if (eligibleBuildings.isEmpty) {
            throw Exception('Aucun bâtiment avec du stock pour le grade $grade');
          }

          for (final building in eligibleBuildings) {
            if (remainingToDeduct <= 0) break;

            final available = building.stock[grade] ?? 0;
            final toDeduct = available >= remainingToDeduct
                ? remainingToDeduct
                : available;

            if (toDeduct > 0) {
              // Enregistrer la déduction
              deductionsByBuilding.putIfAbsent(building.id, () => {});
              deductionsByBuilding[building.id]![grade] =
                  (deductionsByBuilding[building.id]![grade] ?? 0) + toDeduct;

              // Mettre à jour le stock temporaire pour les calculs suivants
              building.stock[grade] = available - toDeduct;
              remainingToDeduct -= toDeduct;
            }
          }

          // Vérifier qu'on a tout déduit
          if (remainingToDeduct > 0) {
            throw Exception(
                'Stock insuffisant pour le grade $grade. '
                    'Manque $remainingToDeduct œufs après avoir vidé tous les bâtiments.'
            );
          }
        }

        // 4. Appliquer les déductions aux bâtiments
        final now = FieldValue.serverTimestamp();

        for (final entry in deductionsByBuilding.entries) {
          final buildingId = entry.key;
          final deductions = entry.value;

          final buildingStockRef = farmRef
              .collection('stocks_eggs')
              .doc('BUILDING_$buildingId');

          final updates = <String, dynamic>{
            'updatedAt': now,
          };

          for (final gradeEntry in deductions.entries) {
            updates['eggsByGrade.${gradeEntry.key}'] =
                FieldValue.increment(-gradeEntry.value);
            print('📊 [TRANSFER] Bâtiment $buildingId: -${gradeEntry.value} ${gradeEntry.key}');
          }

          tx.set(buildingStockRef, {'updatedAt': now}, SetOptions(merge: true));
          tx.update(buildingStockRef, updates);
        }

        // 5. Mettre à jour FARM_GLOBAL
        final farmUpdate = <String, dynamic>{
          'brokenTotalEggs': FieldValue.increment(-brokenOut),
          'updatedAt': now,
        };

        for (final grade in _grades) {
          final out = goodOutByGrade[grade] ?? 0;
          if (out != 0) {
            farmUpdate['eggsByGrade.$grade'] = FieldValue.increment(-out);
          }
        }

        tx.set(farmGlobalRef, {'updatedAt': now}, SetOptions(merge: true));
        tx.update(farmGlobalRef, farmUpdate);

        // 6. Créer le mouvement
        tx.set(transferRef, {
          'type': 'TRANSFER_FARM_TO_DEPOT',
          'status': 'PENDING_RECEIPT',
          'received': false,
          'farmId': farmId,
          'createdAt': now,
          'sentAt': now,
          'date': dateIso,
          'isRegularization': dateIso != today,
          if (reason.isNotEmpty) 'regularizationReason': reason,
          'from': {'kind': 'FARM', 'id': farmId, 'name': 'Ferme'},
          'to': {'kind': 'DEPOT', 'id': depotId, 'name': depotName},
          'goodByGrade': goodOutByGrade,
          'goodTotalEggs': goodTotalOut,
          'brokenOut': brokenOut,
          'deductionsByBuilding': deductionsByBuilding,
          'isReceivedAt': null,
        });

        // 7. Lock
        tx.set(lockRef, {
          'createdAt': now,
          'type': 'TRANSFER_FARM_TO_DEPOT',
          'status': 'PENDING_RECEIPT',
          'received': false,
          'transferId': transferRef.id,
        });

        print('✅ [TRANSFER] Transfert réussi');
        return {
          'success': true,
          'transferId': transferRef.id,
          'deductions': deductionsByBuilding,
        };
      });
    } catch (e) {
      print('❌ [TRANSFER] Erreur: $e');
      return {'success': false, 'error': e.toString()};
    }
  }
}