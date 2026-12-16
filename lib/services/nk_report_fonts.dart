import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

/// Bundled Unicode fonts: no network access at PDF generation time.
class NkReportFonts {
  final pw.Font regular;
  final pw.Font bold;
  NkReportFonts._(this.regular, this.bold);
  static Future<NkReportFonts> load() async => NkReportFonts._(
    pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf')),
    pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf')),
  );
  pw.ThemeData get theme => pw.ThemeData.withFont(
    base: regular, bold: bold, italic: regular, boldItalic: bold,
  );
}
