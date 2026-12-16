import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:nkoteng_farm_app/services/nk13_demo_report.dart';
import 'package:nkoteng_farm_app/services/nk12_period_export.dart';
void main(){
  test('NK13 demo: données fictives, jour incomplet et export marqué',(){
    final r=Nk13DemoReport.create();
    expect(r['demo'],true);expect(r['phase'],'DEMO');
    expect(r['production']['production'],isNull);expect(r['production']['completeDays'],2);
    final rows=Nk12PeriodExport.rows(r);expect(rows[1]['production'],isNull);expect(rows[1]['inflow'],0);
    final csv=utf8.decode(Nk12PeriodExport.csv(r));expect(csv,contains('DEMONSTRATION - DONNEES FICTIVES'));expect(csv,contains('"Mode";"Date"'));
    expect(Nk13DemoReport.create(),equals(r));
  });
  test('NK13 demo: PDF local sans Firebase',()async{
    final bytes=await Nk12PeriodExport.pdf(Nk13DemoReport.create());
    expect(String.fromCharCodes(bytes.take(4)),'%PDF');expect(bytes.length,greaterThan(1000));
  });
}
