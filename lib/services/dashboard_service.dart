import 'dart:developer' as developer;
import 'package:cloud_firestore/cloud_firestore.dart';

class DashboardService {
  static const String farmId = 'farm_nkoteng';
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _farmRef() =>
      _db.collection('farms').doc(farmId);

  // Helper pour conversion sécurisée en int
  static int _toInt(dynamic value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return 0;
  }

  // =========================
  // STATISTIQUES ŒUFS
  // =========================

  /// Récupère le stock total d'œufs
  static Future<Map<String, dynamic>> getEggsStats() async {
    try {
      final globalSnap = await _farmRef()
          .collection('stocks_eggs')
          .doc('FARM_GLOBAL')
          .get();

      if (!globalSnap.exists) {
        return {
          'totalGood': 0,
          'totalBroken': 0,
          'byGrade': {'SMALL': 0, 'MEDIUM': 0, 'LARGE': 0, 'XL': 0}
        };
      }

      final data = globalSnap.data()!;
      final eggsByGrade = data['eggsByGrade'] as Map? ?? {};

      return {
        'totalGood': _toInt(data['goodTotalEggs']),
        'totalBroken': _toInt(data['brokenTotalEggs']),
        'byGrade': {
          'SMALL': _toInt(eggsByGrade['SMALL']),
          'MEDIUM': _toInt(eggsByGrade['MEDIUM']),
          'LARGE': _toInt(eggsByGrade['LARGE']),
          'XL': _toInt(eggsByGrade['XL']),
        }
      };
    } catch (e) {
      developer.log('Erreur getEggsStats:', error: e.runtimeType);
      return {
        'totalGood': 0,
        'totalBroken': 0,
        'byGrade': {'SMALL': 0, 'MEDIUM': 0, 'LARGE': 0, 'XL': 0}
      };
    }
  }

  /// Récupère la production des 7 derniers jours
  static Future<List<Map<String, dynamic>>> getLast7DaysProduction() async {
    try {
      final now = DateTime.now();
      final List<Map<String, dynamic>> result = [];

      for (int i = 6; i >= 0; i--) {
        final date = now.subtract(Duration(days: i));
        final dateIso = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

        final entriesSnap = await _farmRef()
            .collection('daily_entries')
            .where('date', isEqualTo: dateIso)
            .get();

        int totalProduction = 0;
        int totalBroken = 0;

        for (final doc in entriesSnap.docs) {
          final data = doc.data();
          final eggs = data['eggs'] as Map? ?? {};
          final goodByGrade = eggs['goodByGrade'] as Map? ?? {};

          totalProduction += _toInt(goodByGrade['SMALL']) +
              _toInt(goodByGrade['MEDIUM']) +
              _toInt(goodByGrade['LARGE']) +
              _toInt(goodByGrade['XL']);
          totalBroken += _toInt(eggs['brokenTotalEggs']);
        }

        result.add({
          'date': '${date.day}/${date.month}',
          'production': totalProduction,
          'broken': totalBroken,
          'timestamp': date,
        });
      }

      return result;
    } catch (e) {
      developer.log('Erreur getLast7DaysProduction:', error: e.runtimeType);
      return [];
    }
  }

  // =========================
  // STATISTIQUES SUJETS
  // =========================

  /// Récupère le nombre total de sujets
  static Future<int> getTotalSubjects() async {
    try {
      final buildingsSnap = await _farmRef()
          .collection('buildings')
          .get();

      int total = 0;
      for (final building in buildingsSnap.docs) {
        final stockSnap = await _farmRef()
            .collection('stocks_subjects')
            .doc('BUILDING_${building.id}')
            .get();

        if (stockSnap.exists) {
          final data = stockSnap.data()!;
          total += _toInt(data['totalOnHand']) + _toInt(data['activeSubjects']);
        }
      }
      return total;
    } catch (e) {
      developer.log('Erreur getTotalSubjects:', error: e.runtimeType);
      return 0;
    }
  }

  /// Récupère la mortalité des 7 derniers jours
  static Future<List<Map<String, dynamic>>> getLast7DaysMortality() async {
    try {
      final now = DateTime.now();
      final List<Map<String, dynamic>> result = [];

      for (int i = 6; i >= 0; i--) {
        final date = now.subtract(Duration(days: i));
        final dateIso = '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

        final mortSnap = await _farmRef()
            .collection('daily_mortality')
            .where('date', isEqualTo: dateIso)
            .get();

        int totalMortality = 0;
        for (final doc in mortSnap.docs) {
          totalMortality += _toInt(doc.data()['qty']);
        }

        result.add({
          'date': '${date.day}/${date.month}',
          'mortality': totalMortality,
        });
      }

      return result;
    } catch (e) {
      developer.log('Erreur getLast7DaysMortality:', error: e.runtimeType);
      return [];
    }
  }

  // =========================
  // STATISTIQUES FINANCIÈRES
  // =========================

  /// Récupère le total des ventes (dépôts)
  static Future<double> getTotalSales() async {
    try {
      final salesSnap = await _farmRef()
          .collection('depot_sales')
          .get();

      double total = 0;
      for (final doc in salesSnap.docs) {
        total += (doc.data()['totalAmount'] ?? 0).toDouble();
      }
      return total;
    } catch (e) {
      developer.log('Erreur getTotalSales:', error: e.runtimeType);
      return 0;
    }
  }

  /// Récupère le total des dépenses
  static Future<double> getTotalExpenses() async {
    try {
      final expensesSnap = await _farmRef()
          .collection('expenses')
          .get();

      double total = 0;
      for (final doc in expensesSnap.docs) {
        total += (doc.data()['amount'] ?? 0).toDouble();
      }
      return total;
    } catch (e) {
      developer.log('Erreur getTotalExpenses:', error: e.runtimeType);
      return 0;
    }
  }

  /// Récupère le total des achats d'intrants
  static Future<double> getTotalPurchases() async {
    try {
      final purchasesSnap = await _farmRef()
          .collection('purchases')
          .get();

      double total = 0;
      for (final doc in purchasesSnap.docs) {
        total += (doc.data()['totalAmount'] ?? 0).toDouble();
      }
      return total;
    } catch (e) {
      developer.log('Erreur getTotalPurchases:', error: e.runtimeType);
      return 0;
    }
  }

  /// Récupère les recouvrements (paiements en attente)
  static Future<Map<String, dynamic>> getRecoveriesStats() async {
    try {
      final salesSnap = await _farmRef()
          .collection('depot_sales')
          .where('paymentStatus', whereIn: ['UNPAID', 'PARTIAL'])
          .get();

      double totalDue = 0;
      int unpaidCount = 0;
      int partialCount = 0;

      for (final doc in salesSnap.docs) {
        final data = doc.data();
        final status = data['paymentStatus'];
        final due = (data['amountDue'] ?? 0).toDouble();

        totalDue += due;
        if (status == 'UNPAID') {
          unpaidCount++;
        } else if (status == 'PARTIAL') {
          partialCount++;
        }
      }

      return {
        'totalDue': totalDue,
        'unpaidCount': unpaidCount,
        'partialCount': partialCount,
      };
    } catch (e) {
      developer.log('Erreur getRecoveriesStats:', error: e.runtimeType);
      return {'totalDue': 0, 'unpaidCount': 0, 'partialCount': 0};
    }
  }

  // =========================
  // STATISTIQUES INTRANTS
  // =========================

  /// Récupère les stocks d'intrants critiques (bas)
  static Future<List<Map<String, dynamic>>> getCriticalStocks({int threshold = 10}) async {
    try {
      final itemsSnap = await _farmRef()
          .collection('items')
          .where('active', isEqualTo: true)
          .get();

      final List<Map<String, dynamic>> critical = [];

      for (final item in itemsSnap.docs) {
        final stockSnap = await _farmRef()
            .collection('stocks_items')
            .doc(item.id)
            .get();

        if (stockSnap.exists) {
          final data = stockSnap.data()!;
          final qty = ((data['qtyOnHand'] ?? data['qty']) as num?)?.toDouble() ?? 0;

          if (qty <= threshold) {
            critical.add({
              'id': item.id,
              'name': item.data()['name'] ?? 'Inconnu',
              'qty': qty,
              'unit': item.data()['unitLabel'] ?? 'unité',
            });
          }
        }
      }

      return critical;
    } catch (e) {
      developer.log('Erreur getCriticalStocks:', error: e.runtimeType);
      return [];
    }
  }
}