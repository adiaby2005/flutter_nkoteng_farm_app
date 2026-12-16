import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:nkoteng_farm_app/services/nk13_demo_report.dart';
import 'package:nkoteng_farm_app/services/nk12_period_export.dart';
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('NK13 demo: données fictives, jour incomplet et export marqué',(){
    final r=Nk13DemoReport.create();
    expect(r['demo'],true);expect(r['phase'],'DEMO');
    expect(r['production']['production'],isNull);expect(r['production']['completeDays'],2);
    final rows=Nk12PeriodExport.rows(r);expect(rows[1]['production'],isNull);expect(rows[1]['inflow'],0);
    final csv=utf8.decode(Nk12PeriodExport.csv(r));expect(csv,contains('DEMONSTRATION - DONNEES FICTIVES'));expect(csv,contains('"Mode";"Date"'));
    expect(Nk13DemoReport.create(),equals(r));
  });
  test('NK13 format français, état et absence distincte de zéro',(){
    expect(Nk12PeriodExport.formatted(6500),'6\u202f500');
    expect(Nk12PeriodExport.formatted(-4000),'-4\u202f000');
    expect(Nk12PeriodExport.formatted(12.5),'12,5');
    expect(Nk12PeriodExport.formatted(0.0),'0');
    expect(Nk12PeriodExport.formatted(null),'N/D');
    expect(Nk12PeriodExport.statusLabel('INCOMPLETE'),'Incomplet');
  });
  test('NK13 demo: PDF local sans Firebase',()async{
    final bytes=await Nk12PeriodExport.pdf(Nk13DemoReport.create());
    expect(String.fromCharCodes(bytes.take(4)),'%PDF');expect(bytes.length,greaterThan(1000));
  });
}
