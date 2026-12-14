import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../models/building.dart';
import '../services/business_api.dart';

class CloseSubjectLotScreen extends StatefulWidget {
  final Building building;
  const CloseSubjectLotScreen({super.key,required this.building});
  @override
  State<CloseSubjectLotScreen> createState()=>_CloseSubjectLotScreenState();
}
class _CloseSubjectLotScreenState extends State<CloseSubjectLotScreen> {
  final _reason=TextEditingController();
  String? _lotId,_requestId,_lastReason,_error;
  bool _busy=false,_loading=true;
  @override void initState(){super.initState();_load();}
  @override void dispose(){_reason.dispose();super.dispose();}
  Future<void> _load() async {
    try{final s=await FirebaseFirestore.instance.collection('farms').doc('farm_nkoteng').collection('building_active_lots').doc(widget.building.id).get(const GetOptions(source:Source.server));final d=s.data();if(d?['active']!=true||d?['lotId'] is! String)throw Exception('Aucun lot actif.');if(mounted)setState(()=>_lotId=d!['lotId'] as String);}
    catch(e){if(mounted)setState(()=>_error='$e');}finally{if(mounted)setState(()=>_loading=false);}
  }
  Future<void> _close() async {
    if(_busy||_lotId==null)return;
    final r=_reason.text.trim();if(r.isEmpty){setState(()=>_error='Motif obligatoire.');return;}
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Confirmer la clôture'),content:const Text('Le lot doit être vide. Son historique sera conservé.'),actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Annuler')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Clôturer'))]));
    if(ok!=true||!mounted)return;setState((){_busy=true;_error=null;});
    try{if(_lastReason!=r){_lastReason=r;_requestId=BusinessApi.newRequestId();}await BusinessApi.call('nkCloseSubjectLot',{'buildingId':widget.building.id,'lotId':_lotId,'reason':r,'requestId':_requestId});if(mounted){ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Lot clôturé'),backgroundColor:Colors.green));Navigator.pop(context,true);}}
    catch(e){if(mounted)setState(()=>_error='$e');}finally{if(mounted)setState(()=>_busy=false);}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('Clôture – ${widget.building.name}')),body:Padding(padding:const EdgeInsets.all(16),child:_loading?const Center(child:CircularProgressIndicator()):ListView(children:[const Text('Le lot ne peut être clôturé que si aucun sujet ne reste dans le bâtiment.'),const SizedBox(height:16),TextField(controller:_reason,enabled:!_busy&&_lotId!=null,decoration:const InputDecoration(labelText:'Motif de clôture',border:OutlineInputBorder())),const SizedBox(height:16),FilledButton(onPressed:_busy||_lotId==null?null:_close,child:Text(_busy?'Clôture en cours...':'Clôturer le lot')),if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red))])));
}
