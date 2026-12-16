import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class CentralEggLossScreen extends StatefulWidget {
  const CentralEggLossScreen({super.key});
  @override
  State<CentralEggLossScreen> createState()=>_CentralEggLossScreenState();
}
class _CentralEggLossScreenState extends State<CentralEggLossScreen>{
  static const _labels={'SMALL':'Petits','MEDIUM':'Moyens','LARGE':'Gros','XL':'Super gros','BROKEN':'Cassés récupérables'};
  final _trays={for(final g in _labels.keys)g:TextEditingController(text:'0')};
  final _eggs={for(final g in _labels.keys)g:TextEditingController(text:'0')};
  final _reason=TextEditingController();
  final _form=GlobalKey<FormState>();
  String _category='RODENT',_date=DateTime.now().toUtc().add(const Duration(hours:1)).toIso8601String().substring(0,10);
  String? _error,_success,_fingerprint,_requestId;
  bool _busy=false;
  @override
  void dispose(){for(final c in [..._trays.values,..._eggs.values,_reason]){c.dispose();}super.dispose();}
  String? _check(String? v,int max){final n=int.tryParse(v??'');return n==null||n<0||n>max?'Entier entre 0 et $max':null;}
  Future<void> _pick()async{final today=DateTime.now().toUtc().add(const Duration(hours:1));final d=await showDatePicker(context:context,initialDate:DateTime.parse(_date),firstDate:DateTime(2000),lastDate:DateTime(today.year,today.month,today.day));if(mounted&&d!=null){setState(()=>_date=d.toIso8601String().substring(0,10));}}
  Future<void> _save()async{
    if(_busy||!_form.currentState!.validate()){return;}
    final q={for(final g in _labels.keys)g:int.parse(_trays[g]!.text)*30+int.parse(_eggs[g]!.text)};
    if(!q.values.any((n)=>n>0)||q.values.any((n)=>n>100000000)){setState(()=>_error='Quantité de perte invalide.');return;}
    final payload={'date':_date,'category':_category,'quantities':q,'reason':_reason.text.trim()};
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmer la sortie pour perte'),content:Text('${q.values.fold<int>(0,(a,b)=>a+b)} œufs seront déduits du magasin. Ne pas ressaisir les gâtés déjà déclarés lors de la ponte.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Annuler')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirmer'))]));
    if(!mounted||yes!=true){return;}
    final fp=jsonEncode(payload);if(fp!=_fingerprint){_fingerprint=fp;_requestId=BusinessApi.newRequestId();}
    setState((){_busy=true;_error=null;_success=null;});
    try{await BusinessApi.call('nkRecordCentralEggLoss',{...payload,'requestId':_requestId});if(!mounted){return;}for(final c in [..._trays.values,..._eggs.values]){c.text='0';}_reason.clear();_fingerprint=null;_requestId=null;setState(()=>_success='Perte enregistrée.');}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Pertes du magasin central')),body:Form(key:_form,child:ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Uniquement des œufs déjà en stock. Les gâtés constatés à la ponte sont exclus dès le rapport journalier.'),
    ListTile(title:const Text('Date de la perte'),subtitle:Text(_date),trailing:const Icon(Icons.calendar_month),onTap:_busy?null:_pick),
    DropdownButtonFormField<String>(initialValue:_category,decoration:const InputDecoration(labelText:'Nature de la perte'),items:const [DropdownMenuItem(value:'RODENT',child:Text('Souris')),DropdownMenuItem(value:'SPOILED',child:Text('Œufs gâtés en magasin')),DropdownMenuItem(value:'OTHER',child:Text('Autre perte'))],onChanged:_busy?null:(v){if(v!=null){setState(()=>_category=v);}}),
    for(final g in _labels.keys)...[const SizedBox(height:12),Text(_labels[g]!,style:const TextStyle(fontWeight:FontWeight.bold)),Row(children:[Expanded(child:TextFormField(controller:_trays[g],enabled:!_busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Alvéoles'),validator:(v)=>_check(v,3333333))),const SizedBox(width:10),Expanded(child:TextFormField(controller:_eggs[g],enabled:!_busy,keyboardType:TextInputType.number,decoration:const InputDecoration(labelText:'Œufs isolés'),validator:(v)=>_check(v,29)))])],
    TextFormField(controller:_reason,enabled:!_busy,maxLength:500,decoration:const InputDecoration(labelText:'Motif obligatoire'),validator:(v)=>(v??'').trim().isEmpty?'Motif obligatoire':null),
    if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),if(_success!=null)Text(_success!,style:const TextStyle(color:Colors.green)),if(_busy)const LinearProgressIndicator(),FilledButton(onPressed:_busy?null:_save,child:const Text('Enregistrer la perte')),
  ])));
}
