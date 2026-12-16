import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:nkoteng_farm_app/services/nk12_period_export.dart';

final sample=<String,dynamic>{'from':'2026-12-15','to':'2026-12-16','production':{'completeDays':1,'days':2,'production':null,'weightedRate':null},'finance':{'inflow':50,'outflow':20,'net':30},'rows':[{'date':'2026-12-15','status':'OK','production':61,'effectif':100,'feedBags':1.125,'inflow':50,'outflow':20,'net':30},{'date':'2026-12-16','status':'INCOMPLETE','production':null,'inflow':0,'outflow':0,'net':0}]};
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('NK12 CSV : séparateur Excel, BOM, décimales, absence distincte de zéro',(){final bytes=Nk12PeriodExport.csv(sample);expect(bytes.take(3),[0xef,0xbb,0xbf]);final text=utf8.decode(bytes);expect(text,contains('"1,125"'));expect(text,contains('"2026-12-16";"INCOMPLETE";""'));expect(text,contains('"0";"0";"0"'));expect(text,contains('"2026-12-15";"OK";"61"'));});
  test('NK12 PDF : document de période sans Firebase',()async{final bytes=await Nk12PeriodExport.pdf(sample);expect(String.fromCharCodes(bytes.take(4)),'%PDF');expect(bytes.length,greaterThan(1000));});
}
