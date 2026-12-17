import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class RealInputsScreen extends StatefulWidget{
  const RealInputsScreen({super.key});
  @override State<RealInputsScreen> createState()=>_RealInputsScreenState();
}
class _RealInputsScreenState extends State<RealInputsScreen>{
  bool _busy=false;
  String? _error, _today, _openingDate;
  List<Map<String,dynamic>> _rows=[];
  final _ids=<String,String>{};
  @override void initState(){super.initState();_load();}
  Future<void> _load()async{
    setState((){_busy=true;_rows=[];_error=null;});
    try{final r=await BusinessApi.call('nkRealInputsState',{});if(mounted){setState((){_rows=(r['rows'] as List).map((x)=>Map<String,dynamic>.from(x as Map)).toList();_today=r['today'] as String?;_openingDate=r['openingDate'] as String?;});}}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  Future<void> _operation(Map<String,dynamic> item,bool purchase)async{
    if(_today==null||_openingDate==null){setState(()=>_error='Actualisez après mise à jour du serveur.');return;}
    final today=DateTime.parse(_today!);
    final cutoff=DateTime.parse(_openingDate!).add(const Duration(days:1));
    final window=today.subtract(const Duration(days:31));
    final first=cutoff.isAfter(window)?cutoff:window;
    if(first.isAfter(today)){setState(()=>_error='Aucune date réelle autorisée.');return;}
    String day=_today!;
    final q=TextEditingController(),price=TextEditingController(),note=TextEditingController(),supplier=TextEditingController();
    final form=GlobalKey<FormState>();
    Map<String,dynamic>? payload;
    try{
      payload=await showDialog<Map<String,dynamic>>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,update)=>AlertDialog(title:Text('${purchase?'Achat':'Ajustement'} : ${item['name']}'),content:SizedBox(width:420,child:Form(key:form,child:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
        if(purchase)ListTile(title:Text('Date comptable : $day (Cameroun)'),trailing:const Icon(Icons.calendar_today),onTap:()async{final picked=await showDatePicker(context:ctx,initialDate:DateTime.parse(day),firstDate:first,lastDate:today);if(ctx.mounted&&picked!=null){update(()=>day=picked.toIso8601String().substring(0,10));}})else Text('Date comptable : $day (Cameroun)'),TextFormField(controller:q,keyboardType:const TextInputType.numberWithOptions(decimal:true,signed:true),decoration:InputDecoration(labelText:purchase?'Quantité achetée (entier)':'Variation signée (${item['unitLabel']})'),validator:(v){final n=num.tryParse((v??'').replaceAll(',','.'));if(n==null||!n.isFinite||n==0||(purchase&&(n<0||n!=n.round()))){return 'Quantité invalide';}return null;}),
        if(purchase)...[TextFormField(controller:price,keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:const InputDecoration(labelText:'Prix unitaire FCFA'),validator:(v){final n=double.tryParse((v??'').replaceAll(',','.'));return n==null||!n.isFinite||n<=0?'Prix positif requis':null;}),TextFormField(controller:supplier,decoration:const InputDecoration(labelText:'Fournisseur'))],
        TextFormField(controller:note,maxLength:500,decoration:InputDecoration(labelText:!purchase||day!=_today?'Motif obligatoire':'Notes'),validator:(v)=>(!purchase||day!=_today)&&(v??'').trim().isEmpty?'Motif obligatoire':null),
      ])))),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Annuler')),FilledButton(onPressed:(){if(!form.currentState!.validate()){return;}final n=num.parse(q.text.replaceAll(',','.'));Navigator.pop(ctx,<String,dynamic>{'itemId':item['id'],if(purchase)...{'quantity':n.toInt(),'unitPrice':double.parse(price.text.replaceAll(',','.')),'purchaseDateMs':DateTime.parse('${day}T12:00:00+01:00').millisecondsSinceEpoch,'supplier':supplier.text.trim(),'invoiceNumber':'','notes':note.text.trim()}else...{'delta':n,'reason':note.text.trim()}});},child:const Text('Valider'))])));
    }finally{q.dispose();price.dispose();note.dispose();supplier.dispose();}
    if(!mounted||payload==null){return;}
    final fn=purchase?'nkRealAddPurchase':'nkRealAdjustItemStock';final key='$fn:${jsonEncode(payload)}';final requestId=_ids.putIfAbsent(key,BusinessApi.newRequestId);
    setState((){_busy=true;_error=null;});
    try{await BusinessApi.call(fn,{...payload,'requestId':requestId});_ids.remove(key);if(!mounted){return;}ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Opération confirmée.')));await _load();}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Intrants réels et achats'),actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Stocks courants uniquement. Les prix et achats de formation ne sont pas inclus dans cet écran.'),if(_busy)const LinearProgressIndicator(),if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),if(!_busy&&_rows.isEmpty)const Text('Aucun intrant actif.'),for(final item in _rows)Card(child:ListTile(title:Text('${item['name']}'),subtitle:Text('Stock : ${item['quantity']??'Non renseigné'} ${item['unitLabel']}'),trailing:Wrap(children:[IconButton(tooltip:'Acheter',onPressed:_busy?null:()=>_operation(item,true),icon:const Icon(Icons.add_shopping_cart)),IconButton(tooltip:'Ajuster',onPressed:_busy?null:()=>_operation(item,false),icon:const Icon(Icons.tune))]))),
  ]));
}
