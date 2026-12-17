import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

const _accounts = {'CASH':'Espèces','MOBILE_MONEY':'Mobile Money','BANK_TRANSFER':'Banque'};
const _expenses = ['ELECTRICITE','EAU','GAZ','CARBURANT','TRANSPORT','MAINTENANCE','EQUIPEMENT','SALAIRE','FORMATION','FRAIS_ADMINISTRATIFS','LOYER','ASSURANCE','TELEPHONE_INTERNET','PUBLICITE','TRAVAUX'];
const _kinds = {'EXPENSE':'Dépense','OTHER_RECEIPT':'Autre recette','TRANSFER':'Transfert interne','PURCHASE_PAYMENT':'Paiement achat','SUBJECT_RECEIPT':'Encaissement vente de volailles','WHOLESALE_RECEIPT':'Règlement distributeur','OPENING':'Ouverture','DEBT_PAYMENT':'Règlement dette historique','ADVANCE_CREATE':'Nouvelle avance','ADVANCE_JUSTIFY':'Justification avance','ADVANCE_REFUND':'Remboursement avance','REVERSE_MANUAL':'Contrepassation','REVERSE_WHOLESALE':'Annulation règlement distributeur'};

class TreasuryScreen extends StatefulWidget {
  const TreasuryScreen({super.key});
  @override State<TreasuryScreen> createState()=>_TreasuryScreenState();
}
class _TreasuryScreenState extends State<TreasuryScreen> {
  Map<String,dynamic>? _state;
  Map<String,dynamic>? _pending;
  String? _pendingFn,_error;
  bool _busy=false;
  String _listKind='journal';
  String? _cursor;
  bool _pageLoaded=false;
  final List<Map<String,dynamic>> _rows=[];
  static const _lists={'journal':'Journal','purchases':'Achats à régler','subjects':'Ventes de volailles à encaisser','debts':'Dettes historiques','advances':'Avances sur travaux'};
  Future<void> _page({bool reset=false}) async {
    if(_busy){return;}
    setState((){_busy=true;_error=null;if(reset){_rows.clear();_cursor=null;_pageLoaded=false;}});
    try{final r=await BusinessApi.call('nkTreasuryPage',{'kind':_listKind,'limit':40,if(_cursor!=null)'cursor':_cursor});
      if(!mounted){return;}setState((){_rows.addAll((r['rows'] as List).map((v)=>Map<String,dynamic>.from(v as Map)));_cursor=r['nextCursor'] as String?;_pageLoaded=true;});}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _chooseList(String k)async{setState(()=>_listKind=k);await _page(reset:true);}

  @override void initState(){super.initState();_load();}
  Future<void> _load() async {
    setState((){_busy=true;_error=null;_state=null;_rows.clear();_cursor=null;_pageLoaded=false;});
    try{final r=await BusinessApi.call('nkTreasuryState',{'paged':true});if(mounted){setState(()=>_state=r);}}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
    if(mounted&&_state?['phase']=='LIVE'){await _page(reset:true);}
  }
  Future<void> _send(String fn,Map<String,dynamic> payload)async{
    setState((){_busy=true;_error=null;_pendingFn=fn;_pending=payload;});
    try{await BusinessApi.call(fn,payload);if(!mounted){return;}setState((){_pending=null;_pendingFn=null;});await _load();}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _opening()async{
    final fields={for(final k in _accounts.keys)k:TextEditingController()};
    final note=TextEditingController();final form=GlobalKey<FormState>();
    bool confirmed=false;
    Map<String,dynamic>? p;
    try{p=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:const Text('Ouverture de trésorerie'),content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text('Clôture commune : ${_state!['openingDate']}'),
      for(final k in _accounts.keys)TextFormField(controller:fields[k],keyboardType:TextInputType.number,decoration:InputDecoration(labelText:'${_accounts[k]} (FCFA)'),validator:(v){final n=int.tryParse(v??'');return n==null||n<0?'Solde explicite obligatoire, même zéro':null;}),
      TextFormField(controller:note,maxLength:500,decoration:const InputDecoration(labelText:'Justification de l’ouverture'),validator:(v)=>(v??'').trim().isEmpty?'Motif obligatoire':null),
      CheckboxListTile(value:confirmed,onChanged:(v)=>update(()=>confirmed=v==true),title:const Text('Je confirme les soldes physiques à cette date.')),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Annuler')),FilledButton(onPressed:!confirmed?null:(){if(!form.currentState!.validate()){return;}Navigator.pop(ctx,{'date':_state!['openingDate'],'balances':{for(final k in fields.keys)k:int.parse(fields[k]!.text)},'note':note.text.trim(),'confirmed':true,'requestId':BusinessApi.newRequestId()});},child:const Text('Confirmer l’ouverture'))])));}
    finally{for(final f in fields.values){f.dispose();}note.dispose();}
    if(mounted&&p!=null){await _send('nkOpenTreasury',p);}
  }
  Future<Map<String,dynamic>?> _obligationRow(String label)async{
    final party=TextEditingController(),ref=TextEditingController(),amount=TextEditingController();final form=GlobalKey<FormState>();
    try{return await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>AlertDialog(title:Text(label),content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      TextFormField(controller:party,maxLength:160,decoration:const InputDecoration(labelText:'Tiers / bénéficiaire'),validator:(v)=>(v??'').trim().isEmpty?'Obligatoire':null),
      TextFormField(controller:ref,maxLength:160,decoration:const InputDecoration(labelText:'Référence justificative'),validator:(v)=>(v??'').trim().isEmpty?'Obligatoire':null),
      TextFormField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Reste dû / non justifié (FCFA)'),validator:(v){final n=int.tryParse(v??'');return n==null||n<=0?'Montant positif requis':null;}),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Annuler')),FilledButton(onPressed:(){if(!form.currentState!.validate()){return;}Navigator.pop(ctx,{'id':BusinessApi.newRequestId(),'party':party.text.trim(),'reference':ref.text.trim(),'amount':int.parse(amount.text)});},child:const Text('Ajouter'))]));}
    finally{party.dispose();ref.dispose();amount.dispose();}
  }
  Future<void> _openObligations()async{
    final debts=<Map<String,dynamic>>[],advances=<Map<String,dynamic>>[];final note=TextEditingController();final form=GlobalKey<FormState>();bool confirmed=false;Map<String,dynamic>? payload;
    try{payload=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:const Text('Dettes et avances à la clôture'),content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text('Clôture : ${_state!['openingDate']}. Aucun effet sur la caisse.'),
      for(final group in [debts,advances])...[Text(identical(group,debts)?'Dettes fournisseurs':'Avances non justifiées'),
        for(final row in group)ListTile(title:Text('${row['party']}'),subtitle:Text('${row['reference']} — ${row['amount']} F'),trailing:IconButton(onPressed:()=>update(()=>group.remove(row)),icon:const Icon(Icons.delete_outline))),
        OutlinedButton(onPressed:group.length>=100?null:()async{final row=await _obligationRow(identical(group,debts)?'Dette fournisseur':'Avance');if(ctx.mounted&&row!=null){update(()=>group.add(row));}},child:const Text('Ajouter une pièce'))],
      TextFormField(controller:note,maxLength:500,decoration:const InputDecoration(labelText:'Motif et rapprochement'),validator:(v)=>(v??'').trim().isEmpty?'Motif obligatoire':null),
      CheckboxListTile(value:confirmed,onChanged:(v)=>update(()=>confirmed=v==true),title:const Text('Je confirme les listes exhaustives, même si elles sont vides.')),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Annuler')),FilledButton(onPressed:!confirmed?null:(){if(!form.currentState!.validate()){return;}Navigator.pop(ctx,{'date':_state!['openingDate'],'debts':debts,'advances':advances,'note':note.text.trim(),'confirmed':true,'requestId':BusinessApi.newRequestId()});},child:const Text('Confirmer'))])));}
    finally{note.dispose();}
    if(mounted&&payload!=null){await _send('nkOpenTreasuryObligations',payload);}
  }
  Future<void> _extension(String kind,{Map<String,dynamic>? source})async{
    final amount=TextEditingController(),note=TextEditingController(),reference=TextEditingController(),party=TextEditingController(),work=TextEditingController();final form=GlobalKey<FormState>();
    String account='CASH';bool confirmed=false;final reversal=kind=='REVERSE_MANUAL',justify=kind=='ADVANCE_JUSTIFY',create=kind=='ADVANCE_CREATE';
    final today=DateTime.now().toUtc().add(const Duration(hours:1)).toIso8601String().substring(0,10);
    final cutoff=DateTime.parse(_state!['openingDate'] as String).add(const Duration(days:1));
    final sourceDay=DateTime.tryParse('${source?['date']??''}');
    final first=sourceDay!=null&&sourceDay.isAfter(cutoff)?sourceDay:cutoff;
    if(first.isAfter(DateTime.parse(today))){amount.dispose();note.dispose();reference.dispose();party.dispose();work.dispose();setState(()=>_error='Aucune date autorisée.');return;}
    DateTime day=DateTime.parse(today);Map<String,dynamic>? payload;
    try{payload=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:Text(_kinds[kind]!),content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      ListTile(title:const Text('Date comptable'),subtitle:Text(day.toIso8601String().substring(0,10)),trailing:const Icon(Icons.calendar_month),onTap:()async{final picked=await showDatePicker(context:ctx,initialDate:day,firstDate:first,lastDate:DateTime.parse(today));if(ctx.mounted&&picked!=null){update(()=>day=picked);}}),if(source!=null)Text('${source['party']??source['note']??source['type']} — ${source['remaining']??source['amount']} F'),
      if(reversal)const Text('Annulation du flux manuel uniquement. L’écriture originale sera conservée.',style:TextStyle(color:Colors.red)),
      if(create)...[TextFormField(controller:party,maxLength:160,decoration:const InputDecoration(labelText:'Bénéficiaire'),validator:(v)=>(v??'').trim().isEmpty?'Obligatoire':null),TextFormField(controller:work,maxLength:160,decoration:const InputDecoration(labelText:'Référence travaux'),validator:(v)=>(v??'').trim().isEmpty?'Obligatoire':null)],
      if(!reversal)...[if(!justify)DropdownButtonFormField<String>(initialValue:account,decoration:const InputDecoration(labelText:'Compte'),items:_accounts.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:(v)=>update(()=>account=v!)),
      TextFormField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Montant FCFA'),validator:(v){final n=int.tryParse(v??'');return n==null||n<=0||(source!=null&&n>(source['remaining'] as num))?'Montant invalide':null;}),
      TextFormField(controller:reference,maxLength:160,decoration:InputDecoration(labelText:justify?'Justificatif':'Référence du paiement'),validator:(v)=>(justify||account!='CASH')&&(v??'').trim().isEmpty?'Référence obligatoire':null)],
      TextFormField(controller:note,maxLength:500,decoration:const InputDecoration(labelText:'Motif'),validator:(v)=>(v??'').trim().isEmpty?'Motif obligatoire':null),
      CheckboxListTile(value:confirmed,onChanged:(v)=>update(()=>confirmed=v==true),title:const Text('Je confirme cette opération.')),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Annuler')),FilledButton(onPressed:!confirmed?null:(){if(!form.currentState!.validate()){return;}Navigator.pop(ctx,{'kind':kind,'date':day.toIso8601String().substring(0,10),'note':note.text.trim(),'confirmed':true,'requestId':BusinessApi.newRequestId(),if(!reversal)'amount':int.parse(amount.text),if(!reversal&&!justify)'account':account,if(!reversal)'reference':reference.text.trim(),if(create)'party':party.text.trim(),if(create)'workReference':work.text.trim(),if(source!=null)'sourceId':source['id'],if(source!=null&&!reversal)'expectedRevision':source['revision']});},child:const Text('Valider'))])));}
    finally{amount.dispose();note.dispose();reference.dispose();party.dispose();work.dispose();}
    if(mounted&&payload!=null){await _send('nkPostTreasuryExtension',payload);}
  }
  Future<void> _correctExpense(Map<String,dynamic> row)async{
    final amount=TextEditingController(),note=TextEditingController();final form=GlobalKey<FormState>();
    final first=DateTime.parse(_state!['openingDate'] as String).add(const Duration(days:1));
    final last=DateTime.parse(DateTime.now().toUtc().add(const Duration(hours:1)).toIso8601String().substring(0,10));
    final original=DateTime.parse(row['date'] as String);DateTime day=original;bool confirmed=false;
    Map<String,dynamic>? payload;
    try{payload=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:const Text('Corriger / annuler la dépense'),content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      Text('Original : ${row['amount']} F — ${row['date']}\n${row['note']??''}'),
      TextFormField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Montant correct (0 = annulation)'),validator:(v){final n=int.tryParse(v??'');return n==null||n<0?'Montant explicite requis':null;}),
      ListTile(title:const Text('Date comptable corrigée'),subtitle:Text(day.toIso8601String().substring(0,10)),trailing:const Icon(Icons.calendar_month),onTap:()async{final picked=await showDatePicker(context:ctx,initialDate:day,firstDate:first,lastDate:last);if(ctx.mounted&&picked!=null)update(()=>day=picked);}),
      TextFormField(controller:note,maxLength:500,decoration:const InputDecoration(labelText:'Motif obligatoire'),validator:(v)=>(v??'').trim().isEmpty?'Motif obligatoire':null),
      CheckboxListTile(value:confirmed,onChanged:(v)=>update(()=>confirmed=v==true),title:const Text('Je confirme la rectification comptable, sans nouveau paiement réel.')),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Revoir')),FilledButton(onPressed:!confirmed?null:(){if(!form.currentState!.validate())return;final n=int.parse(amount.text);Navigator.pop(ctx,{'kind':'CORRECT_FINANCIAL','target':'EXPENSE','sourceId':row['id'],'expectedAmount':row['amount'],'expectedDate':row['date'],'amount':n,'date':(n==0?original:day).toIso8601String().substring(0,10),'note':note.text.trim(),'confirmed':true,'requestId':BusinessApi.newRequestId()});},child:const Text('Confirmer la rectification'))])));}
    finally{amount.dispose();note.dispose();}
    if(mounted&&payload!=null)await _send('nkPostTreasuryExtension',payload);
  }
  Widget _rowTile(Map<String,dynamic> row,bool enabled){
    if(_listKind=='purchases'||_listKind=='subjects'){return ListTile(title:Text('${row['label']}'),subtitle:Text('${row['date']} — reste ${row['remaining']} FCFA'),trailing:const Icon(Icons.chevron_right),onTap:enabled?()=>_operation(row['kind'] as String,source:row):null);}
    if(_listKind=='debts'||_listKind=='advances'){final outstanding=(row['remaining'] as num? ?? 0)>0;return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[ListTile(title:Text('${row['party']}'),subtitle:Text('${row['reference']} — reste ${row['remaining']} F / ${row['amount']} F')),if(enabled&&outstanding)...[if(_listKind=='debts')TextButton(onPressed:()=>_extension('DEBT_PAYMENT',source:row),child:const Text('Régler')),if(_listKind=='advances')Wrap(children:[TextButton(onPressed:()=>_extension('ADVANCE_JUSTIFY',source:row),child:const Text('Justifier')),TextButton(onPressed:()=>_extension('ADVANCE_REFUND',source:row),child:const Text('Rembourser'))])]]);}
    final excluded=row['correctionExcluded']==true;
    final correctable=enabled&&!excluded&&row['type']=='EXPENSE'&&row['source']==null;
    final reversible=enabled&&!excluded&&['OTHER_RECEIPT','TRANSFER'].contains(row['type'])&&row['source']==null;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[ListTile(title:Text('${_kinds[row['type']]??row['type']}${excluded?' — neutralisée':''}'),subtitle:Text('${row['date']} — ${row['note']??''}'),trailing:Text(row['amount']==null?'—':'${row['amount']} F')),if(correctable)TextButton(onPressed:()=>_correctExpense(row),child:const Text('Corriger / annuler')),if(reversible)TextButton(onPressed:()=>_extension('REVERSE_MANUAL',source:row),child:const Text('Annuler cette écriture (contrepassation)'))]);
  }
  Future<void> _operation(String kind,{Map? source})async{
    final amount=TextEditingController(),note=TextEditingController(),reference=TextEditingController();final form=GlobalKey<FormState>();
    String account='CASH',to='BANK_TRANSFER',category=kind=='EXPENSE'?_expenses.first:'FIENTE';bool confirmed=false;
    final today=DateTime.now().toUtc().add(const Duration(hours:1)).toIso8601String().substring(0,10);
    final sourceDay=DateTime.tryParse('${source?['date']??''}');
    final cutoff=DateTime.parse(_state!['openingDate'] as String).add(const Duration(days:1));
    final first=sourceDay!=null&&sourceDay.isAfter(cutoff)?sourceDay:cutoff;
    if(first.isAfter(DateTime.parse(today))){amount.dispose();note.dispose();reference.dispose();setState(()=>_error='Aucune date de règlement autorisée.');return;}
    DateTime day=DateTime.parse(today);Map<String,dynamic>? p;
    try{p=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:Text(_kinds[kind]!),content:SingleChildScrollView(child:Form(key:form,child:Column(mainAxisSize:MainAxisSize.min,children:[
      if(source!=null)Text('${source['label']} — reste : ${source['remaining']} FCFA'),
      ListTile(title:Text(day.toIso8601String().substring(0,10)),trailing:const Icon(Icons.calendar_month),onTap:()async{final picked=await showDatePicker(context:ctx,initialDate:day,firstDate:first,lastDate:DateTime.parse(today));if(ctx.mounted&&picked!=null){update(()=>day=picked);}}),
      DropdownButtonFormField<String>(initialValue:account,decoration:const InputDecoration(labelText:'Compte'),items:_accounts.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:(v)=>update(()=>account=v!)),
      if(kind=='TRANSFER')DropdownButtonFormField<String>(initialValue:to,decoration:const InputDecoration(labelText:'Compte destinataire'),items:_accounts.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:(v)=>update(()=>to=v!)),
      if(kind=='EXPENSE'||kind=='OTHER_RECEIPT')DropdownButtonFormField<String>(initialValue:category,isExpanded:true,decoration:const InputDecoration(labelText:'Catégorie'),items:(kind=='EXPENSE'?_expenses:['FIENTE','AUTRE_HORS_VENTES_GEREES']).map((v)=>DropdownMenuItem(value:v,child:Text(v.replaceAll('_',' ')))).toList(),onChanged:(v)=>update(()=>category=v!)),
      TextFormField(controller:amount,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Montant FCFA'),validator:(v){final n=int.tryParse(v??'');return n==null||n<=0||(source!=null&&n>(source['remaining'] as num))?'Montant invalide':null;}),
      TextFormField(controller:reference,maxLength:120,decoration:const InputDecoration(labelText:'Référence du paiement'),validator:(v)=>account!='CASH'&&(v??'').trim().isEmpty?'Référence obligatoire':null),
      TextFormField(controller:note,maxLength:500,decoration:const InputDecoration(labelText:'Libellé ou motif'),validator:(v)=>(v??'').trim().isEmpty?'Libellé obligatoire':null),
      CheckboxListTile(value:confirmed,onChanged:(v)=>update(()=>confirmed=v==true),title:const Text('Je confirme que le flux financier a réellement eu lieu.')),
    ]))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Annuler')),FilledButton(onPressed:!confirmed||(kind=='TRANSFER'&&account==to)?null:(){if(!form.currentState!.validate()){return;}Navigator.pop(ctx,{'kind':kind,'date':day.toIso8601String().substring(0,10),'account':account,'amount':int.parse(amount.text),'reference':reference.text.trim(),'note':note.text.trim(),'confirmed':true,'requestId':BusinessApi.newRequestId(),if(kind=='EXPENSE'||kind=='OTHER_RECEIPT')'category':category,if(kind=='TRANSFER')'toAccount':to,if(source!=null)'sourceId':source['id']});},child:const Text('Valider'))])));}
    finally{amount.dispose();note.dispose();reference.dispose();}
    if(mounted&&p!=null){await _send('nkPostTreasury',p);}
  }
  @override Widget build(BuildContext context){final s=_state,ledger=s?['ledger'] as Map?,enabled=!_busy&&_pending==null;
    return Scaffold(appBar:AppBar(title:const Text('Trésorerie de la ferme'),actions:[IconButton(onPressed:enabled?_load:null,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
      if(_busy)const LinearProgressIndicator(),if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
      if(_pending!=null)...[const Text('Opération non confirmée : réessayer avec la même référence avant toute nouvelle saisie.',style:TextStyle(color:Colors.red)),FilledButton(onPressed:_busy?null:()=>_send(_pendingFn!,_pending!),child:const Text('Réessayer')),TextButton(onPressed:_busy?null:()async{final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Abandonner la requête ?'),content:const Text('Vérifiez ensuite le journal et le solde avant de ressaisir un paiement.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Annuler')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Abandonner'))]));if(mounted&&yes==true){setState((){_pending=null;_pendingFn=null;});await _load();}} ,child:const Text('Abandonner et actualiser'))],
      if(s!=null)...[
        Text('Phase : ${s['phase']}'),const Text('Périmètre : trésorerie réelle. Les listes sont paginées par identifiant, sans total partiel.'),
        if(ledger!=null)...[Text('Solde global : ${ledger['total']} FCFA',style:Theme.of(context).textTheme.headlineSmall),for(final k in _accounts.keys)ListTile(title:Text(_accounts[k]!),trailing:Text('${(ledger['balances'] as Map)[k]} F'))],
        if(s['phase']=='FROZEN'&&ledger==null)FilledButton(onPressed:enabled?_opening:null,child:const Text('Initialiser les soldes')),
        if(s['phase']=='FROZEN'&&ledger!=null&&s['obligations']==null)FilledButton(onPressed:enabled?_openObligations:null,child:const Text('Initialiser les dettes et avances')),
        if(s['obligations']!=null)Text('Dettes et avances d’ouverture confirmées : ${(s['obligations'] as Map)['debtCount']} dettes, ${(s['obligations'] as Map)['advanceCount']} avances.'),
        if(s['phase']=='TRAINING')const Text('Consultation uniquement. Aucun mouvement réel autorisé.'),
        if(s['phase']=='LIVE'&&ledger!=null)...[
          for(final kind in ['EXPENSE','OTHER_RECEIPT','TRANSFER'])OutlinedButton(onPressed:enabled?()=>_operation(kind):null,child:Text(_kinds[kind]!)),
          OutlinedButton(onPressed:enabled?()=>_extension('ADVANCE_CREATE'):null,child:const Text('Nouvelle avance sur travaux')),
          const Divider(),const Text('Journal et pièces financières'),
          DropdownButtonFormField<String>(initialValue:_listKind,items:_lists.entries.map((e)=>DropdownMenuItem(value:e.key,child:Text(e.value))).toList(),onChanged:enabled?(v){if(v!=null){_chooseList(v);}}:null),
          if(_pageLoaded&&_rows.isEmpty)const Text('Aucune pièce sur cette page.'),
          for(final row in _rows)_rowTile(row,enabled),
          if(_cursor!=null)OutlinedButton(onPressed:enabled?()=>_page():null,child:const Text('Page suivante')),
          if(!_pageLoaded)OutlinedButton(onPressed:enabled?()=>_page(reset:true):null,child:const Text('Charger la liste')),

        ],
      ],
    ]));
  }
}
