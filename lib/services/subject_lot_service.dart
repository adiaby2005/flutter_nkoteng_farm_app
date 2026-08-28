import 'package:cloud_firestore/cloud_firestore.dart';

class SubjectLotService {
  // Identifiant de ferme aligné sur la base de données Firestore
  static const String farmId = "farm_nkoteng";

  static DocumentReference<Map<String, dynamic>> _farmRef() =>
      FirebaseFirestore.instance.collection('farms').doc(farmId);

  // ===========================================================================
  // 1. LECTURES & STATUTS
  // ===========================================================================

  /// Vérifie si un bâtiment possède un lot actif
  static Future<bool> hasActiveLot(String buildingId) async {
    final snap = await _farmRef()
        .collection('building_active_lots')
        .doc(buildingId)
        .get();
    return snap.exists && (snap.data()?['active'] == true);
  }

  /// Récupère l'ID du lot actif d'un bâtiment
  static Future<String?> getActiveLotIdForBuilding(String buildingId) async {
    final snap = await _farmRef()
        .collection('building_active_lots')
        .doc(buildingId)
        .get();
    if (snap.exists && snap.data()?['active'] == true) {
      return snap.data()?['lotId'] as String?;
    }
    return null;
  }

  /// Récupère les données complètes du lot actif d'un bâtiment
  static Future<Map<String, dynamic>?> getActiveLotData(String buildingId) async {
    final lotId = await getActiveLotIdForBuilding(buildingId);
    if (lotId == null) return null;

    final lotSnap = await _farmRef().collection('subjects_lots').doc(lotId).get();
    return lotSnap.data();
  }

  // ===========================================================================
  // 2. ENTRÉE DE LOT (LOT ENTRY)
  // ===========================================================================

  /// Entrée d'un nouveau lot et initialisation synchrone des 3 collections
  static Future<String> enterLotStrict({
    required String buildingId,
    required String strain,
    required int qtyIn,
    required int startAgeWeeks,
    required int startAgeDays,
    DateTime? startedAtOverride,
  }) async {
    final db = FirebaseFirestore.instance;
    final lotRef = _farmRef().collection('subjects_lots').doc();
    final activeRef = _farmRef().collection('building_active_lots').doc(buildingId);
    final stockRef = _farmRef().collection('stocks_subjects').doc('BUILDING_$buildingId');
    final movementRef = _farmRef().collection('subjects_movements').doc();

    final now = FieldValue.serverTimestamp();
    final startedTs = startedAtOverride != null
        ? Timestamp.fromDate(startedAtOverride)
        : now;

    await db.runTransaction((tx) async {
      final activeSnap = await tx.get(activeRef);
      if (activeSnap.exists && activeSnap.data()?['active'] == true) {
        throw Exception("Un lot actif existe déjà dans ce bâtiment.");
      }

      tx.set(lotRef, {
        'lotId': lotRef.id,
        'buildingId': buildingId,
        'strain': strain,
        'initialQty': qtyIn,
        'totalOnHand': qtyIn,
        'startAgeWeeks': startAgeWeeks,
        'startAgeDays': startAgeDays,
        'startedAt': startedTs,
        'createdAt': now,
        'updatedAt': now,
      });

      tx.set(activeRef, {
        'active': true,
        'lotId': lotRef.id,
        'buildingId': buildingId,
        'strain': strain,
        'startAgeWeeks': startAgeWeeks,
        'startAgeDays': startAgeDays,
        'startedAt': startedTs,
        'updatedAt': now,
      });

      tx.set(stockRef, {
        'buildingId': buildingId,
        'totalOnHand': qtyIn,
        'updatedAt': now,
      }, SetOptions(merge: true));

      tx.set(movementRef, {
        'type': 'LOT_ENTRY',
        'lotId': lotRef.id,
        'buildingId': buildingId,
        'qty': qtyIn,
        'createdAt': now,
        'source': 'mobile_app',
      });
    });

    return lotRef.id;
  }

  // ===========================================================================
  // 3. SORTIES DE SUJETS (MORTALITÉ, VENTE, REFORME)
  // ===========================================================================

  /// Sortie de sujets (Gère outKind, note et saleInfo)
  static Future<void> outStrict({
    required String buildingId,
    required int qty,
    required String outKind,
    String? note,
    Map<String, dynamic>? saleInfo,
  }) async {
    final db = FirebaseFirestore.instance;
    final activeRef = _farmRef().collection('building_active_lots').doc(buildingId);
    final stockRef = _farmRef().collection('stocks_subjects').doc('BUILDING_$buildingId');
    final movementRef = _farmRef().collection('subjects_movements').doc();

    final now = FieldValue.serverTimestamp();

    await db.runTransaction((tx) async {
      final activeSnap = await tx.get(activeRef);
      if (!activeSnap.exists || activeSnap.data()?['active'] != true) {
        throw Exception("Aucun lot actif dans ce bâtiment.");
      }

      final lotId = activeSnap.data()?['lotId'] as String?;
      if (lotId == null || lotId.isEmpty) {
        throw Exception("ID du lot actif manquant.");
      }

      final lotRef = _farmRef().collection('subjects_lots').doc(lotId);
      final lotSnap = await tx.get(lotRef);
      final stockSnap = await tx.get(stockRef);

      final currentStockQty = (stockSnap.data()?['totalOnHand'] is num)
          ? (stockSnap.data()?['totalOnHand'] as num).toInt()
          : 0;

      if (currentStockQty < qty) {
        throw Exception("Stock insuffisant ($currentStockQty disponibles).");
      }

      final newQty = currentStockQty - qty;

      tx.set(stockRef, {'totalOnHand': newQty, 'updatedAt': now}, SetOptions(merge: true));
      if (lotSnap.exists) {
        tx.set(lotRef, {'totalOnHand': newQty, 'updatedAt': now}, SetOptions(merge: true));
      }

      final movementData = <String, dynamic>{
        'type': 'OUT_$outKind',
        'outKind': outKind,
        'lotId': lotId,
        'buildingId': buildingId,
        'qty': qty,
        'note': note ?? '',
        'createdAt': now,
        'source': 'mobile_app',
      };

      if (saleInfo != null && saleInfo.isNotEmpty) {
        movementData['saleInfo'] = saleInfo;
      }

      tx.set(movementRef, movementData);
    });
  }

  // ===========================================================================
  // 4. TRANSFERTS DE SUJETS INTER-BÂTIMENTS
  // ===========================================================================

  /// Transfert de sujets d'un bâtiment A vers un bâtiment B
  static Future<void> transferStrict({
    required String fromBuildingId,
    required String toBuildingId,
    required int qty,
    String? note,
  }) async {
    final db = FirebaseFirestore.instance;

    final fromActiveRef = _farmRef().collection('building_active_lots').doc(fromBuildingId);
    final toActiveRef = _farmRef().collection('building_active_lots').doc(toBuildingId);

    final fromStockRef = _farmRef().collection('stocks_subjects').doc('BUILDING_$fromBuildingId');
    final toStockRef = _farmRef().collection('stocks_subjects').doc('BUILDING_$toBuildingId');

    final movementRef = _farmRef().collection('subjects_movements').doc();
    final now = FieldValue.serverTimestamp();

    await db.runTransaction((tx) async {
      final fromActiveSnap = await tx.get(fromActiveRef);
      final toActiveSnap = await tx.get(toActiveRef);

      if (!fromActiveSnap.exists || fromActiveSnap.data()?['active'] != true) {
        throw Exception("Le bâtiment d'origine n'a pas de lot actif.");
      }
      if (!toActiveSnap.exists || toActiveSnap.data()?['active'] != true) {
        throw Exception("Le bâtiment de destination n'a pas de lot actif.");
      }

      final fromLotId = fromActiveSnap.data()?['lotId'] as String;
      final toLotId = toActiveSnap.data()?['lotId'] as String;

      final fromLotRef = _farmRef().collection('subjects_lots').doc(fromLotId);
      final toLotRef = _farmRef().collection('subjects_lots').doc(toLotId);

      final fromStockSnap = await tx.get(fromStockRef);
      final toStockSnap = await tx.get(toStockRef);

      final fromStockQty = (fromStockSnap.data()?['totalOnHand'] is num)
          ? (fromStockSnap.data()?['totalOnHand'] as num).toInt()
          : 0;
      final toStockQty = (toStockSnap.data()?['totalOnHand'] is num)
          ? (toStockSnap.data()?['totalOnHand'] as num).toInt()
          : 0;

      if (fromStockQty < qty) {
        throw Exception("Stock d'origine insuffisant ($fromStockQty disponibles).");
      }

      final newFromQty = fromStockQty - qty;
      final newToQty = toStockQty + qty;

      tx.set(fromStockRef, {'totalOnHand': newFromQty, 'updatedAt': now}, SetOptions(merge: true));
      tx.set(fromLotRef, {'totalOnHand': newFromQty, 'updatedAt': now}, SetOptions(merge: true));

      tx.set(toStockRef, {'totalOnHand': newToQty, 'updatedAt': now}, SetOptions(merge: true));
      tx.set(toLotRef, {'totalOnHand': newToQty, 'updatedAt': now}, SetOptions(merge: true));

      tx.set(movementRef, {
        'type': 'TRANSFER',
        'fromBuildingId': fromBuildingId,
        'toBuildingId': toBuildingId,
        'fromLotId': fromLotId,
        'toLotId': toLotId,
        'qty': qty,
        'note': note ?? '',
        'createdAt': now,
        'source': 'mobile_app',
      });
    });
  }

  // ===========================================================================
  // 5. MODIFICATIONS DE MÉTADONNÉES ET ÉDITIONS
  // ===========================================================================

  /// Mise à jour des métadonnées d'un lot actif
  static Future<void> updateActiveLotMeta({
    required String buildingId,
    required String strain,
    required int startAgeWeeks,
    required int startAgeDays,
    DateTime? startedAtOverride,
  }) async {
    final activeRef = _farmRef().collection('building_active_lots').doc(buildingId);
    final now = FieldValue.serverTimestamp();

    final activeSnap = await activeRef.get();
    if (!activeSnap.exists || activeSnap.data()?['active'] != true) {
      throw Exception("Aucun lot actif trouvé.");
    }

    final lotId = activeSnap.data()?['lotId'] as String?;
    final payload = <String, dynamic>{
      'strain': strain,
      'startAgeWeeks': startAgeWeeks,
      'startAgeDays': startAgeDays,
      'updatedAt': now,
    };

    if (startedAtOverride != null) {
      payload['startedAt'] = Timestamp.fromDate(startedAtOverride);
    }

    await activeRef.set(payload, SetOptions(merge: true));

    if (lotId != null && lotId.isNotEmpty) {
      final lotRef = _farmRef().collection('subjects_lots').doc(lotId);
      await lotRef.set(payload, SetOptions(merge: true));
    }
  }

  /// Alias de mise à jour stricte
  static Future<void> updateActiveLotStrict({
    required String buildingId,
    required String strain,
    required int startAgeWeeks,
    required int startAgeDays,
    DateTime? startedAtOverride,
  }) async {
    await updateActiveLotMeta(
      buildingId: buildingId,
      strain: strain,
      startAgeWeeks: startAgeWeeks,
      startAgeDays: startAgeDays,
      startedAtOverride: startedAtOverride,
    );
  }

  // ===========================================================================
  // 6. CLÔTURE & AJUSTEMENT DE LOTS
  // ===========================================================================

  /// Clôture du lot actif d'un bâtiment
  static Future<void> closeActiveLot({
    required String buildingId,
    String? reason,
  }) async {
    final db = FirebaseFirestore.instance;
    final activeRef = _farmRef().collection('building_active_lots').doc(buildingId);
    final stockRef = _farmRef().collection('stocks_subjects').doc('BUILDING_$buildingId');
    final movementRef = _farmRef().collection('subjects_movements').doc();
    final now = FieldValue.serverTimestamp();

    await db.runTransaction((tx) async {
      final activeSnap = await tx.get(activeRef);
      if (!activeSnap.exists || activeSnap.data()?['active'] != true) {
        throw Exception("Aucun lot actif à clôturer.");
      }

      final lotId = activeSnap.data()?['lotId'] as String;
      final lotRef = _farmRef().collection('subjects_lots').doc(lotId);

      tx.set(activeRef, {
        'active': false,
        'closedAt': now,
        'updatedAt': now,
      }, SetOptions(merge: true));

      tx.set(lotRef, {
        'status': 'CLOSED',
        'closedAt': now,
        'updatedAt': now,
        'closeReason': reason ?? 'MANUAL_CLOSE',
      }, SetOptions(merge: true));

      tx.set(stockRef, {
        'totalOnHand': 0,
        'updatedAt': now,
      }, SetOptions(merge: true));

      tx.set(movementRef, {
        'type': 'CLOSE_LOT',
        'lotId': lotId,
        'buildingId': buildingId,
        'reason': reason ?? 'MANUAL_CLOSE',
        'createdAt': now,
      });
    });
  }

  // ===========================================================================
  // 7. UTILITAIRES & CALCULS
  // ===========================================================================

  /// Calcul précis de l'âge d'un lot (en semaines et jours)
  static Map<String, int> computeAge({
    required DateTime startedAt,
    required int startAgeWeeks,
    required int startAgeDays,
  }) {
    final diffDays = DateTime.now().difference(startedAt).inDays;
    final totalStartDays = (startAgeWeeks * 7) + startAgeDays;
    final totalDays = totalStartDays + diffDays;

    return {
      'weeks': totalDays ~/ 7,
      'days': totalDays % 7,
    };
  }
}