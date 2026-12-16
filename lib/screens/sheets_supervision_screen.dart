import 'package:material_ui/material_ui.dart';
import '../services/business_api.dart';

class SheetsSupervisionScreen extends StatefulWidget {
  const SheetsSupervisionScreen({super.key});
  @override
  State<SheetsSupervisionScreen> createState() => _SheetsSupervisionScreenState();
}

class _SheetsSupervisionScreenState extends State<SheetsSupervisionScreen> {
  static const labels = {
    'daily': 'Rapports journaliers — file',
    'events': 'Opérations métier — file',
    'dailyDelivery': 'Rapports — livraisons',
    'eventDelivery': 'Opérations — livraisons',
  };
  String _kind = 'daily';
  bool _busy = false;
  String? _error;
  String? _next;
  Map<String, dynamic>? _page;
  int _generation = 0;
  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load({String? cursor}) async {
    final generation = ++_generation;
    setState(() { _busy = true; _error = null; });
    try {
      final result = await BusinessApi.call('nkSheetsSyncPage', {
        'kind': _kind, 'limit': 40, if (cursor != null) 'cursor': cursor,
      });
      if (!mounted || generation != _generation) return;
      setState(() { _page = result; _next = result['nextCursor'] as String?; _busy = false; });
    } catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() { _error = e.toString(); _page = null; _next = null; _busy = false; });
    }
  }

  Future<void> _inspect(Map<String,dynamic> row) async {
    final kind=_kind;
    setState(() { _busy=true; _error=null; });
    try {
      final r=await BusinessApi.call('nkSheetsInspectSource',{'kind':kind,'id':row['id']});
      if(!mounted) { return; }
      await showDialog<void>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Revalidation de la source'),content:SingleChildScrollView(child:Text('${r['status']}\n${(r['review'] as List).join('\n')}\n\nAucune écriture autorisée.')),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Fermer'))]));
    } catch(e) { if(mounted) { setState(()=>_error='$e'); } }
    finally { if(mounted) { setState(()=>_busy=false); } }
  }

  String _label(String status) => const {
    'PENDING_REVIEW': 'En attente', 'SYNCED': 'Synchronisé',
    'NEEDS_REVIEW': 'À rapprocher', 'UNCERTAIN': 'Résultat incertain',
    'CLAIMED': 'Réservé', 'ARMED': 'Écriture préparée',
    'STALE_SOURCE': 'Source périmée', 'RETRYABLE_READ_ERROR': 'Lecture à réessayer',
  }[status] ?? status;
  Color _color(String status) => status == 'SYNCED' ? Colors.green :
      ['UNCERTAIN','NEEDS_REVIEW','STALE_SOURCE','RETRYABLE_READ_ERROR'].contains(status) ? Colors.red : Colors.blueGrey;

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final rows = (page?['rows'] as List? ?? []).map((x) => Map<String,dynamic>.from(x as Map)).toList();
    final counts = Map<String,dynamic>.from(page?['pageCounts'] as Map? ?? {});
    return Scaffold(
      appBar: AppBar(title: const Text('Synchronisation Google Sheets'), actions: [
        IconButton(tooltip: 'Actualiser', onPressed: _busy ? null : () => _load(), icon: const Icon(Icons.refresh)),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Lecture seule — aucune synchronisation déclenchée depuis cet écran.'),
        if (page != null) ...[
          Text('Phase : ${page['phase']}'),
          if (page['eventLockActive'] == true) const Text('Réservation commune active : vérifier les livraisons avant toute reprise.', style: TextStyle(color: Colors.red)),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(initialValue: _kind, decoration: const InputDecoration(labelText: 'File à consulter'),
          items: labels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
          onChanged: _busy ? null : (v) { if (v != null) { setState(() { _kind=v; _page=null; _next=null; }); _load(); } }),
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: const TextStyle(color: Colors.red))),
        if (!_busy && page != null) ...[
          const SizedBox(height: 12),
          const Text('Compteurs de la page uniquement — pas de totaux globaux.'),
          Wrap(spacing: 8, children: counts.entries.map((e) => Chip(label: Text('${_label(e.key)} : ${e.value}'))).toList()),
          if (rows.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('Aucun élément sur cette page.')),
          for (final r in rows) Card(child: ListTile(
            title: Text('${r['date'] ?? 'Date non disponible'} — ${_label('${r['status']}')}', style: TextStyle(color: _color('${r['status']}'))),
            subtitle: Text('${r['kind'] ?? 'Livraison'}\n${r['id']}\n${(r['review'] as List? ?? []).join(' · ')}${r['manualRecovery'] == true ? '\nContrôle manuel requis' : ''}'),
            isThreeLine: true,
            onTap: page['phase']=='LIVE' && ['daily','events'].contains(_kind) ? ()=>_inspect(r) : null,
          )),
          if (_next != null) OutlinedButton(onPressed: () => _load(cursor: _next), child: const Text('Page suivante')),
          TextButton(onPressed: () => _load(), child: const Text('Première page')),
        ],
      ]),
    );
  }
}
