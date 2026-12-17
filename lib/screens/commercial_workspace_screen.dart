// NK09B/NK10A : écran candidat, non raccordé à HomeScreen avant la bascule.
import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

const _grades = ['SMALL', 'MEDIUM', 'LARGE', 'XL', 'BROKEN'];
const _gradeLabels = {'SMALL':'Small','MEDIUM':'Medium','LARGE':'Large','XL':'XL','BROKEN':'Cassés'};
const _methods = {'CASH':'Espèces','MOBILE_MONEY':'Mobile Money','BANK_TRANSFER':'Virement'};

class _Field {
  final String key, label, initial;
  final Map<String,String>? choices;
  const _Field(this.key,this.label,[this.initial='',this.choices]);
}

class CommercialWorkspaceScreen extends StatefulWidget {
  final String role;
  const CommercialWorkspaceScreen({super.key,required this.role});
  @override State<CommercialWorkspaceScreen> createState()=>_CommercialWorkspaceScreenState();
}

class _CommercialWorkspaceScreenState extends State<CommercialWorkspaceScreen> {
  String? _depotId;
  List<Map<String,dynamic>> _depots=[];
  Map<String,dynamic>? _state, _wholesaleTariff;
  String? _error;
  bool _loading=false;
  bool get _admin=>widget.role=='ADMIN';
  bool get _distributor=>widget.role=='DEPOT';
  static Map<String,dynamic> _map(dynamic v)=>v is Map?Map<String,dynamic>.from(v):<String,dynamic>{};
  static List<Map<String,dynamic>> _rows(dynamic v)=>(v is List?v:const []).map(_map).toList();
  String _day(){final n=DateTime.now().toUtc().add(const Duration(hours:1));return '${n.year.toString().padLeft(4,'0')}-${n.month.toString().padLeft(2,'0')}-${n.day.toString().padLeft(2,'0')}';}
  static const _statusLabels={'RECEIVED':'Reçue','RECEIVED_WITH_DISCREPANCIES':'Reçue avec écarts','PENDING_RECEIPT':'En attente de réception'};
  String _money(dynamic n)=>'${(n??0).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'),(_)=>' ')} FCFA';
  int _int(String? v,String label){final n=int.tryParse((v??'').trim());if(n==null)throw FormatException('$label : entier obligatoire.');return n;}
  Map<String,int> _vector(Map<String,String> f,String prefix,{List<String> grades=_grades})=>{for(final g in grades)g:_int(f['$prefix$g'],_gradeLabels[g]!)};
  Map<String,dynamic> _date(Map<String,String> v)=>{'date':v['date'],'regularizationReason':v['reason']??''};
  List<_Field> _dateFields()=>[_Field('date','Date effective (AAAA-MM-JJ)',_day()),const _Field('reason','Motif si saisie rétroactive')];
  List<_Field> _gradeFields(String prefix,String label,{Map<String,dynamic> initial=const {},List<String> grades=_grades})=>[for(final g in grades)_Field('$prefix$g','$label – ${_gradeLabels[g]}',(initial[g]??0).toString())];
  List<_Field> _paymentFields({String initial=''})=>[_Field('amount','Montant réglé (FCFA)',initial),const _Field('method','Mode de règlement','CASH',_methods),const _Field('reference','Référence (hors espèces obligatoire)')];
  Map<String,dynamic> _payment(Map<String,String> v,{int? maximum}){final amount=_int(v['amount'],'Montant');if(amount<0||(maximum!=null&&(amount==0||amount>maximum)))throw FormatException('Montant positif et inférieur ou égal au reste dû requis.');return {'amount':amount,'method':v['method'],'reference':v['reference']??''};}
  @override void initState(){super.initState();_refresh();}
  Future<void> _refresh() async {
    if(!mounted)return;
    setState((){_loading=true;_error=null;_state=null;_wholesaleTariff=null;});
    try{
      final rows=<Map<String,dynamic>>[]; String? cursor;
      do{final result=await BusinessApi.call('nkCommercialListDepots',{'limit':100,'after':cursor});rows.addAll(_rows(result['rows']));cursor=result['next'] as String?;}while(cursor!=null);
      if(!mounted)return;
      final selected=rows.any((d)=>d['id']==_depotId)?_depotId:(rows.isEmpty?null:rows.first['id'] as String);
      Map<String,dynamic>? state, gross;
      // La lecture des informations de détail est réservée aux rôles ADMIN/DEPOT.
      if(selected!=null&&(_admin||_distributor))state=await BusinessApi.call('nkCommercialState',{'depotId':selected});
      if(!_distributor)gross=_map((await BusinessApi.call('nkGetWholesaleTariff',{}))['tariff']);
      if(!mounted)return;
      setState((){_depots=rows;_depotId=selected;_state=state;_wholesaleTariff=gross;});
    }catch(e){if(mounted)setState((){_error=e.toString();_depots=[];_depotId=null;});}
    finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _choose(String? id)async{if(id==null)return;setState((){_depotId=id;_state=null;});await _refresh();}
  // Référence conservée dans la boîte de dialogue pour tout rejeu de la même requête.
  Future<void> _form(String title,List<_Field> fields,String function,Map<String,dynamic> Function(Map<String,String>) payload)async{
    final controllers={for(final f in fields)f.key:TextEditingController(text:f.initial)};
    final requestId=BusinessApi.newRequestId();
    bool busy=false; String? error;
    try{
      final saved=await showDialog<bool>(context:context,barrierDismissible:false,builder:(dialogContext)=>StatefulBuilder(builder:(ctx,update)=>PopScope(canPop:!busy,child:AlertDialog(
        title:Text(title),content:SizedBox(width:480,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          for(final f in fields)Padding(padding:const EdgeInsets.only(bottom:8),child:f.choices!=null?DropdownButtonFormField<String>(isExpanded:true,initialValue:controllers[f.key]!.text,decoration:InputDecoration(labelText:f.label),items:f.choices!.entries.map((x)=>DropdownMenuItem(value:x.key,child:Text(x.value))).toList(),onChanged:busy?null:(v){if(v!=null)controllers[f.key]!.text=v;}):TextField(controller:controllers[f.key],enabled:!busy,decoration:InputDecoration(labelText:f.label,suffixIcon:f.key=='date'?IconButton(icon:const Icon(Icons.calendar_today),onPressed:busy?null:()async{final now=DateTime.tryParse(_day())!;final raw=DateTime.tryParse(controllers[f.key]!.text);final first=DateTime(2000);final initial=raw==null||raw.isBefore(first)||raw.isAfter(now)?now:raw;final picked=await showDatePicker(context:ctx,initialDate:initial,firstDate:first,lastDate:now);if(picked!=null)controllers[f.key]!.text=picked.toIso8601String().substring(0,10);}):null))),
          if(error!=null)Text(error!,style:const TextStyle(color:Colors.red)),
          if(busy)const LinearProgressIndicator(),
        ]))),actions:[TextButton(onPressed:busy?null:()=>Navigator.pop(dialogContext,false),child:const Text('Annuler')),FilledButton(onPressed:busy?null:()async{
          update((){busy=true;error=null;});
          try{final values=controllers.map((k,v)=>MapEntry(k,v.text));final data=payload(values);if(['nkPayWholesale','nkRecoverRetail','nkPostTreasuryExtension'].contains(function)){final yes=await showDialog<bool>(context:ctx,barrierDismissible:false,builder:(confirmContext)=>AlertDialog(title:Text(function=='nkPostTreasuryExtension'?'Confirmer la rectification':'Confirmer le règlement'),content:Text(function=='nkPostTreasuryExtension'?'Original : ${_money(data['expectedAmount'])}\nMontant corrigé : ${_money(data['amount'])}\nDate : ${data['date']}\nMotif : ${data['note']}\nAucun transfert réel.':'${_money(data['amount'])} — ${_methods[data['method']]}\nDate : ${data['date']}\nRéférence : ${data['reference']}'),actions:[TextButton(onPressed:()=>Navigator.pop(confirmContext,false),child:const Text('Revoir')),FilledButton(onPressed:()=>Navigator.pop(confirmContext,true),child:const Text('Confirmer'))]));if(!dialogContext.mounted)return;if(yes!=true){update(()=>busy=false);return;}}await BusinessApi.call(function,{...data,'requestId':requestId});if(dialogContext.mounted)Navigator.pop(dialogContext,true);}
          catch(e){if(dialogContext.mounted)update((){busy=false;error=e.toString();});}
        },child:const Text('Valider'))],
      ))));
      if(saved==true&&mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Opération confirmée.')));await _refresh();}
    }finally{for(final c in controllers.values) {
      c.dispose();
    }}
  }
  Future<void> _tariff(bool wholesale)async{
    final current=wholesale?_wholesaleTariff??{}:_map(_state?['tariff']);
    await _form(wholesale?'Tarifs de gros':'Tarifs de détail',_gradeFields('p_','Prix par alvéole (FCFA)',initial:_map(current['prices'])),wholesale?'nkSaveWholesaleTariff':'nkSaveRetailTariff',(v)=>{if(!wholesale)'depotId':_depotId,'prices':_vector(v,'p_'),'expectedRevision':current['revision']??0});
  }
  Future<void> _dispatch()async{
    final t=_wholesaleTariff??{};if(t['revision']==null){_message('Tarif de gros à configurer.');return;}
    final p=_map(t['prices']);await _form('Expédier au prix de gros',[
      ..._grades.map((g)=>_Field('q_$g','Nombre d’œufs ${_gradeLabels[g]} — ${p[g]} F / alvéole','0')),..._dateFields(),
    ],'nkDispatchWholesale',(v)=>{'depotId':_depotId,'goodByGrade':_vector(v,'q_',grades:_grades.take(4).toList()),'brokenOut':_int(v['q_BROKEN'],'Cassés'),'pricePerTray':p,'tariffRevision':t['revision'],..._date(v)});
  }
  Future<void> _receive(Map<String,dynamic> row)async=>_form('Réception de la livraison',[
    ..._gradeFields('q_','Bons œufs reçus',initial:_map(row['quantities']),grades:_grades.take(4).toList()),..._gradeFields('b_','Casses récupérables pendant le transport',grades:_grades.take(4).toList()),_Field('original','Casses expédiées et reçues',(_map(row['quantities'])['BROKEN']??0).toString()),const _Field('responsibility','Responsabilité','NONE',{'NONE':'Conforme','FARM':'Ferme','DEPOT':'Dépôt','TRANSPORTER':'Transporteur'}),const _Field('note','Observation si écart'),..._dateFields(),
  ],'nkReceiveWholesale',(v)=>{'depotId':_depotId,'transferId':row['id'],'receivedByGrade':_vector(v,'q_',grades:_grades.take(4).toList()),'damagedByGrade':_vector(v,'b_',grades:_grades.take(4).toList()),'receivedOriginalBroken':_int(v['original'],'Casses'),'responsibility':v['responsibility'],'note':v['note'],..._date(v)});
  Future<void> _settle(Map<String,dynamic> row,bool wholesale)async=>_form('${wholesale?'Règlement à la ferme':'Recouvrement client'} — reste dû : ${_money(row['balanceDue'])}',[
    ..._paymentFields(),..._dateFields(),
  ],wholesale?'nkPayWholesale':'nkRecoverRetail',(v)=>{'depotId':_depotId,if(wholesale)'transferId':row['id'] else 'saleId':row['id'],..._payment(v,maximum:(row['balanceDue'] as num).toInt()),..._date(v)});
  Future<void> _correctWholesale(Map<String,dynamic> row)async=>_form('Rectifier le règlement de ${_money(row['amount'])}',[
    const _Field('amount','Montant réel (0 = annulation)'),_Field('date','Date comptable corrigée',row['date'].toString()),const _Field('note','Motif obligatoire — aucun nouveau transfert réel'),
  ],'nkPostTreasuryExtension',(v){final n=_int(v['amount'],'Montant');if(n<0)throw FormatException('Montant positif ou zéro requis.');if((v['note']??'').trim().isEmpty)throw FormatException('Motif obligatoire.');return {'kind':'CORRECT_FINANCIAL','target':'WHOLESALE','sourceId':row['id'],'expectedAmount':row['amount'],'expectedDate':row['date'],'amount':n,'date':n==0?row['date']:v['date'],'note':v['note'],'confirmed':true};});
  Future<void> _customer([Map<String,dynamic>? row])async=>_form(row==null?'Nouveau client':'Modifier le client',[
    _Field('name','Nom du client',(row?['name']??'').toString()),_Field('phone','Téléphone',(row?['phone']??'').toString()),
  ],'nkSaveRetailCustomer',(v)=>{'depotId':_depotId,'customerId':row?['id'],'expectedRevision':row?['revision']??0,'name':v['name'],'phone':v['phone']});
  Future<void> _sale()async{
    final selectedDepot=_depotId;
    try{final t=_map(_state?['tariff']);if(t['revision']==null){_message('Tarif de détail à configurer.');return;}final p=_map(t['prices']);
      final customers=<String,String>{'':'Client anonyme (comptant seulement)'};String? cursor;
      do{final page=await BusinessApi.call('nkCommercialList',{'depotId':selectedDepot,'kind':'customers','limit':100,'after':cursor});for(final r in _rows(page['rows'])){if(r['active']==true)customers[r['id'] as String]=(r['name']??r['id']).toString();}cursor=page['next'] as String?;}while(cursor!=null);
      if(!mounted||_depotId!=selectedDepot)return;
      await _form('Nouvelle vente au détail',[
        _Field('customer','Client','',customers),..._grades.map((g)=>_Field('q_$g','Nombre d’œufs ${_gradeLabels[g]} — ${p[g]} F / alvéole','0')),..._paymentFields(initial:'0'),..._dateFields(),
      ],'nkSellRetail',(v)=>{'depotId':_depotId,'customerId':v['customer']==''?null:v['customer'],'quantities':_vector(v,'q_'),'tariffRevision':t['revision'],'payment':_payment(v),..._date(v)});
    }catch(e){_message(e.toString());}
  }
  Future<void> _adjust()async=>_form('Régulariser le stock',[
    ..._gradeFields('d_','Variation signée en œufs'),if(_admin)..._gradeFields('c_','Valeur totale ajoutée (FCFA)'),const _Field('note','Motif obligatoire'),..._dateFields(),
  ],'nkAdjustDepotInventory',(v)=>{'depotId':_depotId,'delta':_vector(v,'d_'),'addedCosts':_admin?_vector(v,'c_'):<String,int>{},'note':v['note'],..._date(v)});
  void _message(String text){if(mounted)setState(()=>_error=text);}
  Future<void> _listing(String kind,String title)async{
    final selectedDepot=_depotId;
    try{final rows=<Map<String,dynamic>>[];String? cursor;do{final page=await BusinessApi.call('nkCommercialList',{'depotId':selectedDepot,'kind':kind,'limit':100,'after':cursor});rows.addAll(_rows(page['rows']));cursor=page['next'] as String?;}while(cursor!=null);if(!mounted||_depotId!=selectedDepot)return;
      final selected=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>AlertDialog(title:Text(title),content:SizedBox(width:480,child:rows.isEmpty?const Text('Aucune opération'):ListView(shrinkWrap:true,children:[for(final r in rows)ListTile(title:Text(kind=='wholesalePayments'?'Règlement ${_money(r['amount'])}${r['cancelled']==true?' — annulé/corrigé':''}':r['type']=='OPENING_BALANCE'?'Créance d’ouverture':(r['name']??r['customerName']??r['type']??r['id']).toString()),subtitle:Text('${r['date']??''} ${_statusLabels[r['logisticStatus']]??r['logisticStatus']??''}\n${r['invoiceAmount']!=null||r['total']!=null?'Total : ${_money(r['invoiceAmount']??r['total'])} · Reste : ${_money(r['balanceDue'])}':r['amount']!=null?'${_money(r['amount'])} · ${_methods[r['method']]??r['method']??''}\n${r['reference']??''}':r['phone']??''}'),trailing:kind=='deliveries'&&_admin&&(r['balanceDue']??0)>0?TextButton(onPressed:()=>Navigator.pop(ctx,r),child:const Text('Régler')):kind=='wholesalePayments'&&_admin&&r['cancelled']!=true?TextButton(onPressed:()=>Navigator.pop(ctx,r),child:const Text('Corriger')):null,onTap:()=>Navigator.pop(ctx,r))])),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fermer'))]));
      if(!mounted||selected==null||_depotId!=selectedDepot)return;
      if(kind=='wholesalePayments'&&_admin&&selected['cancelled']!=true){await _correctWholesale(selected);
      } else if(kind=='customers') {
        await _customer(selected);
      } else if(kind=='deliveries'&&selected['logisticStatus']=='PENDING_RECEIPT') {
        await _receive(selected);
      } else if(kind=='deliveries'&&_admin&&(selected['balanceDue']??0)>0) {
        await _settle(selected,true);
      } else if(kind=='sales'&&(selected['balanceDue']??0)>0) {
        await _settle(selected,false);
      }
    }catch(e){_message(e.toString());}
  }
  Widget _action(String title,IconData icon,VoidCallback action)=>Card(child:ListTile(leading:Icon(icon),title:Text(title),onTap:action));
  @override Widget build(BuildContext context){final q=_map(_state?['quantities']),costs=_map(_state?['costs']);return Scaffold(appBar:AppBar(title:const Text('Commerce — Ferme et distributeurs'),actions:[IconButton(onPressed:_loading?null:_refresh,icon:const Icon(Icons.refresh))]),body:_loading?const Center(child:CircularProgressIndicator()):ListView(padding:const EdgeInsets.all(12),children:[
    if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
    if(_depots.isEmpty)const Text('Aucun distributeur accessible.'),
    if(_depots.isNotEmpty)DropdownButtonFormField<String>(isExpanded:true,key:ValueKey(_depotId),initialValue:_depotId,decoration:const InputDecoration(labelText:'Distributeur'),items:_depots.map((d)=>DropdownMenuItem(value:d['id'] as String,child:Text(d['name'].toString()))).toList(),onChanged:_choose),
    if(_state!=null)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Text(_state?['openingDate']==null?'Inventaire non ouvert':'Inventaire ouvert le ${_state?['openingDate']}'),for(final g in _grades)Text('${_gradeLabels[g]} : ${q[g]??0} œufs${costs.isNotEmpty?' — ${_money(costs[g])}':''}')])),),
    if(_admin)_action('Tarifs de gros',Icons.price_change,()=>_tariff(true)),
    if(_depotId!=null)...[
      if(!_distributor)_action('Expédier vers le distributeur',Icons.local_shipping,_dispatch),
      if(_admin||_distributor)_action('Livraisons et réceptions',Icons.receipt_long,()=>_listing('deliveries','Livraisons de gros')),
      if(_admin||_distributor)_action('Règlements à la ferme',Icons.payments,()=>_listing('wholesalePayments','Règlements de gros')),
      if(_distributor)_action('Tarifs de détail',Icons.price_change,()=>_tariff(false)),
      if(_admin||_distributor)_action('Créer un client',Icons.person_add,()=>_customer()),
      if(_admin||_distributor)_action('Clients du distributeur',Icons.people,()=>_listing('customers','Clients')),
      if(_admin||_distributor)_action('Nouvelle vente au détail',Icons.shopping_cart,_sale),
      if(_admin||_distributor)_action('Ventes et recouvrements',Icons.history,()=>_listing('sales','Ventes au détail')),
      if(_admin||_distributor)_action('Historique encaissements clients',Icons.payments,()=>_listing('payments','Encaissements clients')),
      if(_admin||_distributor)_action('Régularisation du stock',Icons.inventory_2,_adjust),
    ]
  ]));}
}
