import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';

class BusinessApi {
  static final _functions = FirebaseFunctions.instanceFor(region: 'us-central1');
  // Génère une référence locale, sans écriture Firestore.
  static String newRequestId() => FirebaseFirestore.instance.collection('business_requests').doc().id;
  static Future<Map<String, dynamic>> call(String name, Map<String, dynamic> payload) async {
    try {
      final response = await _functions.httpsCallable(name).call(payload);
      return Map<String, dynamic>.from(response.data as Map);
    } on FirebaseFunctionsException catch (e) {
      throw Exception(e.message ?? 'Opération non confirmée (${e.code}). Vérifiez avant de réessayer.');
    }
  }
}
