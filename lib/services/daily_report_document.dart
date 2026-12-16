import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'nk_report_fonts.dart';

/// The same validated presentation blocks are used for text and PDF.
class DailyReportDocument {
  static List<Map<String, dynamic>> sections(Map<String, dynamic> report) =>
      (report['sections'] as List).map((v) => Map<String, dynamic>.from(v as Map)).toList();
  static String text(Map<String, dynamic> report) {
    final b = StringBuffer('FERME COOP-CA DE3A\nRapport journalier - ${report['date']}\n${report['source']}\n');
    for (final s in sections(report)) {
      b.writeln('\n${s['title']}');
      if (s['headers'] is List) {
        final headers = s['headers'] as List;
        for (final raw in s['rows'] as List) {
          final row = raw as List;
          b.writeln(List.generate(row.length, (i) => '${headers[i]} : ${row[i]}').join(' | '));
        }
      } else {
        for (final line in s['lines'] as List) { b.writeln(line); }
      }
    }
    return b.toString();
  }
  /// PDF quantities only: one tray contains 30 eggs. No arithmetic on
  /// formatted strings, no rounding of invalid values, no mutation of report.
  static String eggQuantity(Object? value) {
    final n = int.tryParse('$value');
    if (n == null || n < 0) return '$value';
    return '${n ~/ 30} + ${n % 30}';
  }

  static List<Map<String, dynamic>> pdfSections(Map<String, dynamic> report) {
    return sections(report).map((s) {
      final headers = s['headers'];
      if (headers is List && headers.length == 5 &&
          headers.first == 'Calibre (oeufs)' && headers[1] == 'P1' &&
          headers[2] == 'P2' && headers[3] == 'PT' && headers[4] == 'Total') {
        return {...s, 'headers': ['Calibre', 'P1', 'P2', 'PT', 'Total'],
          'eggTable': true,
          'rows': [for (final raw in (s['rows'] as List).cast<List>())
            [for (var i=0; i<raw.length; i++)
              i==0 || raw[0]=='Taux de ponte' ? raw[i] : eggQuantity(raw[i])]]};
      }
      if (headers is List && headers.length == 3 &&
          headers[0] == 'Calibre' && headers[1] == 'Sorties (oeufs)' &&
          headers[2] == 'Stock (oeufs)') {
        return {...s, 'headers': ['Calibre', 'Sorties', 'Stock'],
          'eggTable': true,
          'rows': [for (final raw in (s['rows'] as List).cast<List>())
            [for (var i=0; i<raw.length; i++)
              i==0 ? raw[i] : eggQuantity(raw[i])]]};
      }
      if (s['lines'] is List && '${s['title']}'.startsWith('14 à 17 -')) {
        return {...s, 'lines': [for (final line in s['lines'] as List)
          '$line'.replaceFirstMapped(
            RegExp(r'^14\. Souris : (\d+) ; autres pertes : (\d+) oeufs\.$'),
            (m) => '14. Souris : ${eggQuantity(m[1])} ; autres pertes : ${eggQuantity(m[2])} (alv. + oeufs).')]};
      }
      return s;
    }).toList();
  }

  static Future<Uint8List> pdf(Map<String, dynamic> report) async {
    final fonts = await NkReportFonts.load();
    final doc = pw.Document(theme: fonts.theme);
    const green = PdfColor.fromInt(0xff21563c);
    const light = PdfColor.fromInt(0xffedf4ef);
    final normal = pw.TextStyle(font: fonts.regular, fontSize: 9);
    final bold = pw.TextStyle(font: fonts.bold, fontSize: 9);
    final white = pw.TextStyle(font: fonts.bold, color: PdfColors.white, fontSize: 9);
    final widgets = <pw.Widget>[
      pw.Center(child: pw.Text('FERME COOP-CA DE3A', style: pw.TextStyle(font: fonts.bold, fontSize: 18, color: green))),
      pw.Center(child: pw.Text('Rapport journalier - ${report['date']}', style: bold)),
      pw.SizedBox(height: 6), pw.Text('${report['source']}', style: normal),
    ];
    for (final s in pdfSections(report)) {
      widgets.add(pw.Padding(padding: const pw.EdgeInsets.only(top: 8, bottom: 4), child: pw.Text('${s['title']}', style: pw.TextStyle(font: fonts.bold, color: green, fontSize: 11))));
      if (s['headers'] is List) {
        if (s['eggTable'] == true) {
          widgets.add(pw.Padding(padding: const pw.EdgeInsets.only(bottom: 3),
            child: pw.Text('Quantités : alvéoles de 30 + oeufs isolés (ex. 6 + 2).', style: normal)));
        }
        final headers = s['headers'] as List;
        final allNumeric = headers.first == 'P1';
        final textColumns = headers.first == 'Bâtiment';
        bool left(int c) => textColumns || (c == 0 && !allNumeric);
        final rows = [headers, ...((s['rows'] as List).cast<List>())];
        // Identical cell padding and alignment in header/body. Equal column widths except label.
        widgets.add(pw.Table(columnWidths: {for (var i=0;i<headers.length;i++) i: pw.FlexColumnWidth(i==0 && !allNumeric ? 1.35 : 1.0)},
          children: [for (var r=0;r<rows.length;r++) pw.TableRow(repeat: r==0,
            decoration: pw.BoxDecoration(color:r==0?green:r.isEven?light:PdfColors.white),
            children:[for (var c=0;c<headers.length;c++) pw.Container(
              alignment:left(c)?pw.Alignment.centerLeft:pw.Alignment.centerRight,
              padding:const pw.EdgeInsets.symmetric(horizontal:7,vertical:4),
              child:pw.Text('${rows[r][c]}', textAlign:left(c)?pw.TextAlign.left:pw.TextAlign.right,
                style:r==0?white:rows[r][0]=='Total'?bold:normal))]) ]));
      } else {
        for (final line in s['lines'] as List) { widgets.add(pw.Padding(padding:const pw.EdgeInsets.only(bottom:3),child:pw.Text('$line',style:normal))); }
      }
    }
    doc.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(30),
      footer:(ctx)=>pw.Align(alignment:pw.Alignment.centerRight,child:pw.Text('NKOTENG FARM APP | ${ctx.pageNumber}/${ctx.pagesCount}',style:normal)),build:(_)=>widgets));
    return doc.save();
  }
}
