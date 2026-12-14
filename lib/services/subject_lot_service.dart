import 'package:cloud_firestore/cloud_firestore.dart';
import 'business_api.dart';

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
    String? requestId,
  }) async {
    final result = await BusinessApi.call('nkEnterSubjectLot', {
      'buildingId': buildingId, 'strain': strain, 'qtyIn': qtyIn,
      'startAgeWeeks': startAgeWeeks, 'startAgeDays': startAgeDays,
      if (startedAtOverride != null) 'startedAtMs': startedAtOverride.millisecondsSinceEpoch,
      'requestId': requestId ?? BusinessApi.newRequestId(),
    });
    return result['lotId'] as String;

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
    String? requestId,
  }) async {
    await BusinessApi.call('nkOutSubjects', {
      'buildingId': buildingId, 'qty': qty, 'outKind': outKind,
      'note': note, 'saleInfo': saleInfo, 'requestId': requestId ?? BusinessApi.newRequestId(),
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
    String? requestId,
  }) async {
    await BusinessApi.call('nkTransferSubjects', {
      'fromBuildingId': fromBuildingId, 'toBuildingId': toBuildingId,
      'qty': qty, 'note': note, 'requestId': requestId ?? BusinessApi.newRequestId(),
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