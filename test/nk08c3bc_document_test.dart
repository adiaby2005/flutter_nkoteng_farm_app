import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:nkoteng_farm_app/services/daily_report_document.dart';

// Local test fixture, never read/written to Firebase.
final sample = <String,dynamic>{
  'date':'2026-12-14', 'revision':1, 'source':'Exemple non validé dans Firebase.',
  'sections':[
    {'title':'01 - Souche et âge','headers':['Bâtiment','Souche','Âge'],'rows':[['P1','Hy-Line','42 sem. + 6 j'],['P2','Hy-Line','42 sem. + 6 j'],['PT','Hy-Line','42 sem. + 6 j']]},
    {'title':'02 à 05 - Mortalité, effectifs et consommations','headers':['Zone','Mortalité','Aliment (sacs)','Eau (L)'],'rows':[['A1','0','4','400'],['A2','0','5','400'],['B1','0','5','500'],['B2','0','5','500'],['C','0','3,5','500'],['Total','0','22,5','2300']]},
    {'title':'03 - Effectifs déclarés','headers':['P1','P2','PT','Total'],'rows':[['4353','4350','1933','10636']]},
    {'title':'06 et 07 - Entrées et stock aliments déclarés','lines':['Entrées : non renseignées ; stock : 70,5 sacs.']},
    {'title':'08 à 10 - Production et taux de ponte','headers':['Calibre (oeufs)','P1','P2','PT','Total'],'rows':[['P','182','566','131','879'],['M','2257','2185','765','5207'],['G','600','625','420','1645'],['GS','13','16','12','41'],['C récupérables','15','18','7','40'],['Gâtés','0','0','0','0'],['Total','3067','3410','1335','7812'],['Taux de ponte','70,46 %','78,39 %','69,06 %','73,45 %']]},
    {'title':'08 - Production totale','lines':['260 alv. + 12 oeufs']},
    {'title':'11 à 13 - Sorties et stock magasin déclarés','headers':['Calibre','Sorties (oeufs)','Stock (oeufs)'],'rows':[['P','0','2241'],['M','0','10921'],['G','0','3933'],['GS','0','721'],['C récupérables','60','51'],['Total','60','17867']]},
    {'title':'12 - Stock magasin','lines':['595 alv. + 17 oeufs']},
    {'title':'14 à 17 - Pertes, traitements, observations, besoins','lines':['14. Souris : 0 ; autres pertes : 0 oeufs.','15. Traitements : eau simple.','16. Alvéoles : 30 paquets ; caisses non renseignées.','17. Besoins : bottes pour les fermiers.']},
  ]
};
void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('PDF : conversion exacte en alvéoles et unités, sans modifier les sources', () {
    expect(DailyReportDocument.eggQuantity(0), '0 + 0');
    expect(DailyReportDocument.eggQuantity('29'), '0 + 29');
    expect(DailyReportDocument.eggQuantity(30), '1 + 0');
    expect(DailyReportDocument.eggQuantity(17867), '595 + 17');
    expect(DailyReportDocument.eggQuantity('Non renseigné'), 'Non renseigné');
    expect(DailyReportDocument.eggQuantity('2,5'), '2,5');
    final sections = DailyReportDocument.pdfSections(sample);
    expect(sections[4]['rows'][0], ['P','6 + 2','18 + 26','4 + 11','29 + 9']);
    expect(sections[4]['rows'][6], ['Total','102 + 7','113 + 20','44 + 15','260 + 12']);
    expect(sections[4]['rows'][7], ['Taux de ponte','70,46 %','78,39 %','69,06 %','73,45 %']);
    expect(sections[6]['rows'][5], ['Total','2 + 0','595 + 17']);
    expect(sections[8]['lines'][0], contains('Souris : 0 + 0 ; autres pertes : 0 + 0'));
    final altered = {...sample, 'sections': [
      ...(sample['sections'] as List).take(8),
      {'title': '14 à 17 - Pertes', 'lines': ['14. Souris : 31 ; autres pertes : 60 oeufs.']}
    ]};
    expect(DailyReportDocument.pdfSections(altered).last['lines'][0],
      contains('Souris : 1 + 1 ; autres pertes : 2 + 0')); 
    expect(sections[1]['rows'][4], ['C','0','3,5','500']);
    expect(sections[2]['rows'][0], ['4353','4350','1933','10636']);
    expect((sample['sections'] as List)[4]['rows'][0][1], '182');
  });
  test('texte WhatsApp : mêmes valeurs et rubriques que le modèle',(){final text=DailyReportDocument.text(sample);expect(text,contains('7812'));expect(text,contains('17867'));expect(text,contains('Besoins'));expect(text,contains('non validé'));
  });
  test('PDF : génère une maquette locale contrôlable sans Firebase',() async {final bytes=await DailyReportDocument.pdf(sample);expect(String.fromCharCodes(bytes.take(4)), '%PDF');expect(bytes.length,greaterThan(1000));final f=File('build/nk-report-preview.pdf');await f.parent.create(recursive:true);await f.writeAsBytes(bytes);});
}
