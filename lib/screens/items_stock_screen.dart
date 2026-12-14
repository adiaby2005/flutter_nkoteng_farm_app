import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../services/quantity_decimal.dart';
import '../services/business_api.dart';
import '../services/purchase_service.dart';
import 'item_purchase_screen.dart';
import 'item_purchase_history_screen.dart';
import 'all_purchases_screen.dart';

class ItemsStockScreen extends StatefulWidget {
  final String farmId;
  const ItemsStockScreen({super.key, required this.farmId});

  @override
  State<ItemsStockScreen> createState() => _ItemsStockScreenState();
}

class _ItemsStockScreenState extends State<ItemsStockScreen> {
  final _db = FirebaseFirestore.instance;

  String _query = '';

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
  String _asStr(dynamic v) => (v ?? '').toString();

  CollectionReference<Map<String, dynamic>> get _itemsCol =>
      _db.collection('farms').doc(widget.farmId).collection('items');

  DocumentReference<Map<String, dynamic>> _stockRef(String itemId) =>
      _db.collection('farms').doc(widget.farmId).collection('stocks_items').doc(itemId);

  Future<void> _openUpsertDialog({DocumentSnapshot<Map<String, dynamic>>? itemSnap}) async {
    final isEdit = itemSnap != null;
    final data = itemSnap?.data() ?? <String, dynamic>{};

    final nameCtrl = TextEditingController(text: _asStr(data['name']));
    final unitCtrl = TextEditingController(text: _asStr(data['unitLabel'] ?? data['unit']).isNotEmpty ? _asStr(data['unitLabel'] ?? data['unit']) : 'unité');
    final catCtrl = TextEditingController(text: _asStr(data['category']));
    final typeCtrl = TextEditingController(text: _asStr(data['type']));

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(isEdit ? 'Modifier intrant' : 'Nouvel intrant'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nom')),
              const SizedBox(height: 10),
              TextField(controller: catCtrl, decoration: const InputDecoration(labelText: 'Catégorie (ex: Aliment, Véto, Alvéoles, Sciure)')),
              const SizedBox(height: 10),
              TextField(controller: typeCtrl, decoration: const InputDecoration(labelText: 'Type (optionnel)')),
              const SizedBox(height: 10),
              TextField(controller: unitCtrl, enabled: !isEdit, decoration: const InputDecoration(labelText: 'Unité (ex: kg, sac, flacon, carton, pièce)')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Enregistrer')),
        ],
      ),
    );

    if (ok != true) return;

    final name = nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nom obligatoire.'), backgroundColor: Colors.red));
      return;
    }

    final ts=data['updatedAt'];
    try {
      await BusinessApi.call('nkSaveItem',{'itemId':itemSnap?.id,'name':name,'category':catCtrl.text.trim(),'type':typeCtrl.text.trim(),'unitLabel':unitCtrl.text.trim(),'expectedStamp':ts is Timestamp?'${ts.seconds}:${ts.nanoseconds}':ts?.toString(),'requestId':BusinessApi.newRequestId()});
      if(mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Intrant enregistré'),backgroundColor:Colors.green));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Erreur : $e'),backgroundColor:Colors.red));}
  }

  Future<void> _openAdjustDialog({required String itemId, required String name, required String unitLabel}) async {
    final qtyCtrl = TextEditingController(text: '0');
    final reasonCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Ajuster stock: $name'),
        content: SingleChildScrollView(
          child: Column(
            children: [
              const Text('Saisis une valeur positive (entrée) ou négative (sortie).'),
              const SizedBox(height: 10),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal:true,signed:true),
                decoration: InputDecoration(labelText: 'Variation', suffixText: unitLabel.isNotEmpty ? unitLabel : 'unité'),
              ),
              const SizedBox(height: 10),
              TextField(controller: reasonCtrl, decoration: const InputDecoration(labelText: 'Motif obligatoire')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Appliquer')),
        ],
      ),
    );

    if (ok != true) return;

    try {
      final raw=qtyCtrl.text.trim();
      final delta=raw.startsWith('-')?-DecimalQuantity.parse(raw.substring(1)):DecimalQuantity.parse(raw.startsWith('+')?raw.substring(1):raw);
      if(delta==0||reasonCtrl.text.trim().isEmpty) throw const FormatException('Variation non nulle et motif obligatoires.');
      await BusinessApi.call('nkAdjustItemStock',{'itemId':itemId,'delta':delta,'reason':reasonCtrl.text.trim(),'requestId':BusinessApi.newRequestId()});
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Stock mis à jour'),backgroundColor:Colors.green));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Erreur : $e. Vérifiez le stock avant de réessayer.'),backgroundColor:Colors.red));}
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Intrants & stocks'),
        actions: [
          IconButton(
            tooltip: 'Tous les achats',
            icon: const Icon(Icons.receipt_long),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AllPurchasesScreen(farmId: widget.farmId), // ✅ farmId passé ici
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Ajouter intrant',
            onPressed: () => _openUpsertDialog(),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Rechercher intrant'),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _itemsCol.where('active', isEqualTo: true).snapshots(),
              builder: (context, snap) {
                if (snap.hasError) return Center(child: Text('Erreur: ${snap.error}'));
                if (!snap.hasData) return const Center(child: CircularProgressIndicator());

                var docs = snap.data!.docs;
                if (q.isNotEmpty) {
                  docs = docs.where((d) => _asStr(d.data()['name']).toLowerCase().contains(q)).toList();
                }
                docs.sort((a, b) => _asStr(a.data()['name']).toLowerCase().compareTo(_asStr(b.data()['name']).toLowerCase()));

                if (docs.isEmpty) return const Center(child: Text('Aucun intrant'));

                return ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemBuilder: (context, i) {
                    final d = docs[i];
                    final data = d.data();
                    final name = _asStr(data['name']);
                    final unit = _asStr(data['unitLabel']);
                    final cat = _asStr(data['category']);
                    final type = _asStr(data['type']);

                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    name,
                                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Modifier',
                                  onPressed: () => _openUpsertDialog(itemSnap: d),
                                  icon: const Icon(Icons.edit),
                                ),
                              ],
                            ),
                            if (cat.isNotEmpty || type.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  [cat, type].where((e) => e.trim().isNotEmpty).join(' • '),
                                  style: TextStyle(color: Colors.grey.shade700),
                                ),
                              ),
                            const SizedBox(height: 10),
                            StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                              stream: _stockRef(d.id).snapshots(),
                              builder: (context, sSnap) {
                                final sData = sSnap.data?.data() ?? <String, dynamic>{};
                                final qty = DecimalQuantity.display(sData['qtyOnHand'] ?? sData['qty']);
                                return Column(
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            'Stock: $qty ${unit.isNotEmpty ? unit : ''}'.trim(),
                                            style: const TextStyle(fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.history),
                                          tooltip: 'Historique des achats',
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => ItemPurchaseHistoryScreen(
                                                  itemId: d.id,
                                                  itemName: name,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.add_shopping_cart),
                                          tooltip: 'Nouvel achat',
                                          onPressed: () async {
                                            await Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (_) => ItemPurchaseScreen(
                                                  itemId: d.id,
                                                  itemName: name,
                                                  unitLabel: unit,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                        FilledButton.icon(
                                          onPressed: () => _openAdjustDialog(itemId: d.id, name: name, unitLabel: unit),
                                          icon: const Icon(Icons.tune),
                                          label: const Text('Ajuster'),
                                        ),
                                      ],
                                    ),

                                    // Prix moyen
                                    FutureBuilder<double>(
                                      future: PurchaseService.getAveragePrice(d.id),
                                      builder: (context, priceSnap) {
                                        if (!priceSnap.hasData || priceSnap.data == 0) {
                                          return const SizedBox();
                                        }
                                        return Padding(
                                          padding: const EdgeInsets.only(top: 8),
                                          child: Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: Colors.green.shade50,
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(Icons.attach_money, size: 16, color: Colors.green.shade700),
                                                const SizedBox(width: 4),
                                                Expanded(
                                                  child: Text(
                                                    'Prix moyen: ${priceSnap.data!.toStringAsFixed(0)} FCFA/${unit}',
                                                    style: TextStyle(
                                                      color: Colors.green.shade700,
                                                      fontWeight: FontWeight.w500,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemCount: docs.length,
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}