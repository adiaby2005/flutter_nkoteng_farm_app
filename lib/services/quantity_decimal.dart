/// Quantité d'aliments en sacs : point ou virgule, jusqu'à trois décimales.
class DecimalQuantity {
  static double parse(String raw) {
    final text = raw.trim().replaceAll(',', '.');
    if (text.isEmpty) return 0;
    if (!RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(text)) {
      throw const FormatException('Quantité : nombre positif, trois décimales maximum.');
    }
    final value = double.parse(text);
    if (!value.isFinite || value > 1000000000) {
      throw const FormatException('Quantité trop élevée.');
    }
    return value;
  }
  static String display(dynamic value) {
    final n = value is num ? value.toDouble() : double.tryParse('${value ?? 0}') ?? 0;
    if (!n.isFinite) return '0';
    return n.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
}
