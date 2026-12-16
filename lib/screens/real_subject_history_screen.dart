import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class RealSubjectHistoryScreen extends StatefulWidget {
  final String buildingId, name;
  const RealSubjectHistoryScreen({super.key,required this.buildingId,required this.name});
  @override
  State<RealSubjectHistoryScreen> createState()=>_RealSubjectHistoryScreenState();
}
class _RealSubjectHistoryScreenState extends State<RealSubjectHistoryScreen> {
  final List<Map<String,dynamic>> _rows=[];
  String? _next,_error;
  bool _busy=false,_loaded=false;
  @override void initState(){super.initState();_load();}
  Future<void> _load({bool reset=false}) async {
    if(_busy){return;}
    setState((){_busy=true;_error=null;if(reset){_rows.clear();_next=null;_loaded=false;}});
    try{final r=await BusinessApi.call('nkRealSubjectHistory',{'buildingId':widget.buildingId,'after':_next,'limit':30});if(mounted){setState((){_rows.addAll((r['rows'] as List).map((x)=>Map<String,dynamic>.from(x as Map)));_next=r['next'] as String?;_loaded=true;});}}
    catch(e){if(mounted){setState(()=>_error='$e');}}
    finally{if(mounted){setState(()=>_busy=false);}}
  }
  @override Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:Text('Mouvements — ${widget.name}'),actions:[IconButton(onPressed:_busy?null:()=>_load(reset:true),icon:const Icon(Icons.refresh))]),body:ListView(padding:const EdgeInsets.all(16),children:[
    const Text('Mouvements réels uniquement. Pagination par référence ; les mouvements hors périmètre ne sont pas affichés.'),
    if(_busy)const LinearProgressIndicator(),
    if(_error!=null)Text(_error!,style:const TextStyle(color:Colors.red)),
    if(_loaded&&_rows.isEmpty&&_next==null)const Text('Aucun mouvement réel dans ce périmètre.'),
    for(final r in _rows) Card(child:ListTile(title:Text('${r['date']} — ${_types[r['type']]??r['type']}'),subtitle:Text('${r['note']}\nQuantité : ${r['qty']}\nEffectif : ${r['beforeCount']} → ${r['afterCount']}${r['targetAfter']!=null?' ; destination : ${r['targetBefore']} → ${r['targetAfter']}':''}'),trailing:r['saleInfo'] is Map?Text('${(r['saleInfo'] as Map)['totalAmount']} FCFA'):null)),
    if(_next!=null||_error!=null)OutlinedButton(onPressed:_busy?null:()=>_load(),child:const Text('Charger la suite / réessayer')),
  ]));
}
const _types={'LOT_ENTRY':'Entrée','OUT_SALE':'Vente','OUT_REFORM':'Réforme','TRANSFER':'Transfert','EDIT_ACTIVE_LOT':'Correction','CLOSE_LOT':'Clôture'};
