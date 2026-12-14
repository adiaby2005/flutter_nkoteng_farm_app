import 'dart:developer' as developer;
import 'package:cloud_firestore/cloud_firestore.dart';

class ActiveLotService {
  static const String farmId = 'farm_nkoteng';
  static final _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _farmRef() =>
      _db.collection('farms').doc(farmId);

  static DocumentReference<Map<String, dynamic>> _activeRef(String buildingId) =>
      _farmRef().collection('building_active_lots').doc(buildingId);

  /// ✅ Retourne le lotId du lot actif du bâtiment, ou null.
  /// Supporte aussi l'ancien champ activeLotId (legacy).
  static Future<String?> getActiveLotIdForBuilding(String buildingId) async {
    final snap = await _activeRef(buildingId)
        .get(const GetOptions(source: Source.server));

    if (!snap.exists) return null;
    final data = snap.data();
    if (data == null) return null;

    final active = data['active'] == true;
    if (!active) return null;

    final lotId = (data['lotId'] ?? '').toString().trim();
    if (lotId.isNotEmpty) return lotId;

    // legacy fallback
    final legacy = (data['activeLotId'] ?? '').toString().trim();
    return legacy.isNotEmpty ? legacy : null;
  }

  /// ✅ Récupère les données complètes du lot actif d'un bâtiment
  static Future<Map<String, dynamic>?> getActiveLotData(String buildingId) async {
    final lotId = await getActiveLotIdForBuilding(buildingId);
    if (lotId == null) return null;

    // Essayer subjects_lots d'abord
    var lotSnap = await _farmRef()
        .collection('subjects_lots')
        .doc(lotId)
        .get(const GetOptions(source: Source.server));

    // Si pas trouvé, essayer lots
    if (!lotSnap.exists) {
      lotSnap = await _farmRef()
          .collection('lots')
          .doc(lotId)
          .get(const GetOptions(source: Source.server));
    }

    if (!lotSnap.exists) return null;
    return lotSnap.data();
  }

  /// ✅ Récupère le nombre de sujets actifs dans le lot actif d'un bâtiment
  /// 🔥 CORRIGÉ : Donne la priorité à totalOnHand
  static Future<int> getActiveSubjectsCount(String buildingId) async {
    try {
      final lotData = await getActiveLotData(buildingId);
      if (lotData == null) return 0;

      // PRIORITÉ 1 : totalOnHand
      if (lotData.containsKey('totalOnHand')) {
        final val = _asInt(lotData['totalOnHand']);
        if (val > 0) return val;
      }

      // PRIORITÉ 2 : activeSubjects
      if (lotData.containsKey('activeSubjects')) {
        final val = _asInt(lotData['activeSubjects']);
        if (val > 0) return val;
      }

      // PRIORITÉ 3 : currentQty
      if (lotData.containsKey('currentQty')) {
        final val = _asInt(lotData['currentQty']);
        if (val > 0) return val;
      }

      // PRIORITÉ 4 : initialQuantity
      if (lotData.containsKey('initialQuantity')) {
        return _asInt(lotData['initialQuantity']);
      }

      return 0;
    } catch (e) {
      developer.log('Erreur getActiveSubjectsCount:', error: e.runtimeType);
      return 0;
    }
  }

  /// ✅ Calcule l'âge actuel du lot actif
  static Map<String, int> computeLotAge({
    required DateTime startedAt,
    required int startAgeWeeks,
    required int startAgeDays,
  }) {
    final now = DateTime.now();
    final difference = now.difference(startedAt);

    // Convertir la différence en jours
    int totalDays = difference.inDays;

    // Ajouter l'âge de départ
    totalDays += (startAgeWeeks * 7) + startAgeDays;

    final weeks = totalDays ~/ 7;
    final days = totalDays % 7;

    return {'weeks': weeks, 'days': days};
  }

  /// ✅ Récupère l'âge formaté du lot actif
  static Future<String> getActiveLotAge(String buildingId) async {
    try {
      final lotData = await getActiveLotData(buildingId);
      if (lotData == null) return "Âge inconnu";

      Timestamp? startedAt;
      if (lotData['startedAt'] is Timestamp) {
        startedAt = lotData['startedAt'] as Timestamp;
      }

      if (startedAt == null) return "Âge inconnu";

      final startAgeWeeks = _asInt(lotData['startAgeWeeks']);
      final startAgeDays = _asInt(lotData['startAgeDays']);

      final age = computeLotAge(
        startedAt: startedAt.toDate(),
        startAgeWeeks: startAgeWeeks,
        startAgeDays: startAgeDays,
      );

      return "${age['weeks']} semaines, ${age['days']} jours";
    } catch (e) {
      return "Âge inconnu";
    }
  }

  /// ✅ Vérifie si un bâtiment a un lot actif
  static Future<bool> hasActiveLot(String buildingId) async {
    final lotId = await getActiveLotIdForBuilding(buildingId);
    return lotId != null;
  }

  /// ✅ Active un lot pour un bâtiment (transaction sécurisée)
  static Future<void> activateLot({
    required String buildingId,
    required String lotId,
    required String strain,
    required int startAgeWeeks,
    required int startAgeDays,
    required int initialQuantity,
  }) async {
    await _db.runTransaction((tx) async {
      // Désactiver l'ancien lot si existant
      final activeRef = _activeRef(buildingId);
      final oldActiveSnap = await tx.get(activeRef);

      if (oldActiveSnap.exists) {
        final oldLotId = oldActiveSnap.data()?['lotId'] ?? oldActiveSnap.data()?['activeLotId'];
        if (oldLotId != null && oldLotId.isNotEmpty) {
          // Essayer subjects_lots d'abord
          var oldLotRef = _farmRef().collection('subjects_lots').doc(oldLotId);
          var oldLotSnap = await tx.get(oldLotRef);

          if (oldLotSnap.exists) {
            tx.update(oldLotRef, {'active': false});
          } else {
            // Essayer lots
            oldLotRef = _farmRef().collection('lots').doc(oldLotId);
            oldLotSnap = await tx.get(oldLotRef);
            if (oldLotSnap.exists) {
              tx.update(oldLotRef, {'active': false});
            }
          }
        }
      }

      // Créer le nouveau lot dans "lots" (nouvelle structure)
      final lotRef = _farmRef().collection('lots').doc(lotId);
      final now = FieldValue.serverTimestamp();

      tx.set(lotRef, {
        'id': lotId,
        'buildingId': buildingId,
        'strain': strain,
        'startAgeWeeks': startAgeWeeks,
        'startAgeDays': startAgeDays,
        'initialQuantity': initialQuantity,
        'currentQty': initialQuantity,
        'totalOnHand': initialQuantity,  // ✅ AJOUTÉ
        'totalMortality': 0,
        'active': true,
        'startedAt': now,
        'updatedAt': now,
      }, SetOptions(merge: true));

      // Mettre à jour building_active_lots
      tx.set(activeRef, {
        'lotId': lotId,
        'buildingId': buildingId,
        'strain': strain,
        'startAgeWeeks': startAgeWeeks,
        'startAgeDays': startAgeDays,
        'initialQuantity': initialQuantity,
        'active': true,
        'startedAt': now,
        'updatedAt': now,
      }, SetOptions(merge: true));

      // Mettre à jour stocks_subjects
      final stockRef = _farmRef()
          .collection('stocks_subjects')
          .doc('BUILDING_$buildingId');

      tx.set(stockRef, {
        'totalOnHand': initialQuantity,
        'activeSubjects': initialQuantity,
        'updatedAt': now,
      }, SetOptions(merge: true));
    });
  }

  /// ✅ Désactive le lot actif d'un bâtiment
  static Future<void> deactivateLot(String buildingId) async {
    await _db.runTransaction((tx) async {
      final activeRef = _activeRef(buildingId);
      final activeSnap = await tx.get(activeRef);

      if (!activeSnap.exists) return;

      final data = activeSnap.data()!;
      final lotId = data['lotId'] ?? data['activeLotId'];

      if (lotId != null && lotId.isNotEmpty) {
        // Essayer subjects_lots d'abord
        var lotRef = _farmRef().collection('subjects_lots').doc(lotId);
        var lotSnap = await tx.get(lotRef);

        if (lotSnap.exists) {
          tx.update(lotRef, {'active': false});
        } else {
          // Essayer lots
          lotRef = _farmRef().collection('lots').doc(lotId);
          lotSnap = await tx.get(lotRef);
          if (lotSnap.exists) {
            tx.update(lotRef, {'active': false});
          }
        }
      }

      tx.update(activeRef, {'active': false});
    });
  }

  // Helper pour convertir en int (une seule définition)
  static int _asInt(dynamic v) {
    if (v == null) return 0;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v) ?? 0;
    return 0;
  }
}