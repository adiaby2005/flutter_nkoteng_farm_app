import 'package:cloud_firestore/cloud_firestore.dart';

class ExpenseService {
  static const String farmId = 'farm_nkoteng';
  static final FirebaseFirestore _db = FirebaseFirestore.instance;

  static DocumentReference<Map<String, dynamic>> _farmRef() =>
      _db.collection('farms').doc(farmId);

  static CollectionReference<Map<String, dynamic>> _expensesCol() =>
      _farmRef().collection('expenses');

  static const List<String> _expenseCategories = [
    'ÉLECTRICITÉ',
    'EAU',
    'GAZ',
    'CARBURANT',
    'TRANSPORT',
    'MAINTENANCE',
    'ÉQUIPEMENT',
    'SALAIRE',
    'FORMATION',
    'FRAIS VÉTÉRINAIRES',
    'FRAIS ADMINISTRATIFS',
    'LOYER',
    'ASSURANCE',
    'TÉLÉPHONE/INTERNET',
    'PUBLICITÉ',
    'AUTRE',
  ];

  static List<String> getCategories() => List.unmodifiable(_expenseCategories);

  /// Enregistre une nouvelle dépense
  static Future<void> addExpense({
    required DateTime expenseDate,
    required String category,
    required double amount,
    required String description,
    String? paymentMethod,
    String? supplier,
    String? invoiceNumber,
    String? notes,
    String source = 'mobile_app',
  }) async {
    if (amount <= 0) throw Exception("Le montant doit être > 0");
    if (category.trim().isEmpty) throw Exception("La catégorie est obligatoire");
    if (description.trim().isEmpty) throw Exception("La description est obligatoire");

    final expenseRef = _expensesCol().doc();
    final now = FieldValue.serverTimestamp();

    await expenseRef.set({
      'expenseDate': expenseDate,
      'category': category,
      'amount': amount,
      'description': description.trim(),
      'paymentMethod': paymentMethod?.trim().isEmpty ?? true ? null : paymentMethod?.trim(),
      'supplier': supplier?.trim().isEmpty ?? true ? null : supplier?.trim(),
      'invoiceNumber': invoiceNumber?.trim().isEmpty ?? true ? null : invoiceNumber?.trim(),
      'notes': notes?.trim().isEmpty ?? true ? null : notes?.trim(),
      'createdAt': now,
      'updatedAt': now,
      'source': source,
    });

    print('✅ Dépense enregistrée: ${amount} FCFA - $category');
  }

  /// Récupère toutes les dépenses
  static Stream<QuerySnapshot<Map<String, dynamic>>> streamAllExpenses() {
    return _expensesCol()
        .orderBy('expenseDate', descending: true)
        .snapshots();
  }

  /// Récupère les dépenses par catégorie
  static Stream<QuerySnapshot<Map<String, dynamic>>> streamExpensesByCategory(String category) {
    return _expensesCol()
        .where('category', isEqualTo: category)
        .orderBy('expenseDate', descending: true)
        .snapshots();
  }

  /// Récupère les dépenses pour une période
  static Future<List<Map<String, dynamic>>> getExpensesForPeriod({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final snapshot = await _expensesCol()
        .where('expenseDate', isGreaterThanOrEqualTo: startDate)
        .where('expenseDate', isLessThanOrEqualTo: endDate)
        .orderBy('expenseDate', descending: true)
        .get();

    return snapshot.docs.map((doc) => doc.data()).toList();
  }

  /// Calcule le total des dépenses pour une période
  static Future<double> getTotalForPeriod({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final expenses = await getExpensesForPeriod(startDate: startDate, endDate: endDate);

    double total = 0;
    for (final expense in expenses) {
      total += (expense['amount'] as num?)?.toDouble() ?? 0;
    }
    return total;
  }

  /// Calcule le total par catégorie
  static Future<Map<String, double>> getTotalByCategory() async {
    final snapshot = await _expensesCol().get();

    final Map<String, double> totals = {};

    for (final doc in snapshot.docs) {
      final data = doc.data();
      final category = data['category'] as String? ?? 'AUTRE';
      final amount = (data['amount'] as num?)?.toDouble() ?? 0;

      totals[category] = (totals[category] ?? 0) + amount;
    }

    return totals;
  }

  /// Supprime une dépense
  static Future<void> deleteExpense(String expenseId) async {
    await _expensesCol().doc(expenseId).delete();
    print('✅ Dépense supprimée: $expenseId');
  }

  /// Met à jour une dépense
  static Future<void> updateExpense({
    required String expenseId,
    required DateTime expenseDate,
    required String category,
    required double amount,
    required String description,
    String? paymentMethod,
    String? supplier,
    String? invoiceNumber,
    String? notes,
  }) async {
    if (amount <= 0) throw Exception("Le montant doit être > 0");
    if (category.trim().isEmpty) throw Exception("La catégorie est obligatoire");
    if (description.trim().isEmpty) throw Exception("La description est obligatoire");

    final now = FieldValue.serverTimestamp();

    await _expensesCol().doc(expenseId).update({
      'expenseDate': expenseDate,
      'category': category,
      'amount': amount,
      'description': description.trim(),
      'paymentMethod': paymentMethod?.trim().isEmpty ?? true ? null : paymentMethod?.trim(),
      'supplier': supplier?.trim().isEmpty ?? true ? null : supplier?.trim(),
      'invoiceNumber': invoiceNumber?.trim().isEmpty ?? true ? null : invoiceNumber?.trim(),
      'notes': notes?.trim().isEmpty ?? true ? null : notes?.trim(),
      'updatedAt': now,
    });

    print('✅ Dépense mise à jour: $expenseId');
  }
}