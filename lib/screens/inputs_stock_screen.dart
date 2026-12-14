import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

class InputsStockScreen extends StatefulWidget {
  final String farmId;
  const InputsStockScreen({super.key, required this.farmId});

  @override
  State<InputsStockScreen> createState() => _InputsStockScreenState();
}

class _InputsStockScreenState extends State<InputsStockScreen> {
  final _db = FirebaseFirestore.instance;

  final _searchCtrl = TextEditingController();
  String _q = '';
  String _cat = 'TOUT';

  // Catégories proposées (tu peux en ajouter)
  static const _cats = <String>[
    'TOUT',
    'ALIMENT',
    'VETERINAIRE',
    'ALVEOLES_CARTON',
    'ALVEOLES_PLASTIQUE',
    'SCIURE',
    'COPEAUX',
    'DIVERS',
  ];

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
  String _asStr(dynamic v) => (v ?? '').toString();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  CollectionReference<Map<String, dynamic>> get _itemsRef =>
      _db.collection('farms').doc(widget.farmId).collection('items');

  DocumentReference<Map<String, dynamic>> _stockRef(String itemId) =>
      _db.collection('farms').doc(widget.farmId).collection('stocks_items').doc(itemId);

  Stream<QuerySnapshot<Map<String, dynamic>>> get _itemsStream {
    // On garde simple: on lit tout puis on filtre côté UI
    return _itemsRef.orderBy('name').limit(500).snapshots();
  }

  Future<Map<String, int>> _loadStocksOnce(List<String> itemIds) async {
    final out = <String, int>{};
    // lecture batch simple (pas d’IN pour éviter index / limite)
    for (final id in itemIds) {
      final s = await _stockRef(id).get(const GetOptions(source: Source.serverAndCache));
      if (s.exists) out[id] = _asInt(s.data()?['qty']);
    }
    return out;
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _dialogCreateItem() async {
    final nameCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'unité');
    String cat = _cats.firstWhere((x) => x != 'TOUT', orElse: () => 'DIVERS');
    final qtyCtrl = TextEditingController(text: '0');

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('Nouvel intrant'),
          content: SingleChildScrollView(
            child: Column(
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nom', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: cat,
                  decoration: const InputDecoration(labelText: 'Catégorie', border: OutlineInputBorder()),
                  items: _cats.where((c) => c != 'TOUT').map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                  onChanged: (v) => cat = v ?? cat,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: unitCtrl,
                  decoration: const InputDecoration(labelText: 'Unité (ex: sac, flacon, pièce)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Stock initial', border: OutlineInputBorder()),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) {
                  _toast('Nom requis');
                  return;
                }
                final qty = int.tryParse(qtyCtrl.text.trim()) ?? 0;
                final now = FieldValue.serverTimestamp();
                final doc = _itemsRef.doc();

                await _db.runTransaction((tx) async {
                  tx.set(doc, {
                    'name': name,
                    'category': cat,
                    'unit': unitCtrl.text.trim().isEmpty ? 'unité' : unitCtrl.text.trim(),
                    'active': true,
                    'createdAt': now,
                    'updatedAt': now,
                  });
                  tx.set(_stockRef(doc.id), {
                    'itemId': doc.id,
                    'qty': qty < 0 ? 0 : qty,
                    'updatedAt': now,
                    'source': 'mobile_app',
                  }, SetOptions(merge: true));
                });

                if (ctx.mounted) Navigator.pop(ctx);
                _toast('Intrant créé ✅');
              },
              child: const Text('Créer'),
            ),
          ],
        );
      },
    );

    nameCtrl.dispose();
    unitCtrl.dispose();
    qtyCtrl.dispose();
  }

  Future<void> _dialogAdjustStock({
    required String itemId,
    required String name,
    required String unit,
    required int currentQty,
  }) async {
    final deltaCtrl = TextEditingController(text: '0');
    bool isIn = true;

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: Text('Ajuster stock - $name'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Stock actuel: $currentQty $unit'),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<bool>(
                      initialValue: isIn,
                      decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Type'),
                      items: const [
                        DropdownMenuItem(value: true, child: Text('Entrée (+)')),
                        DropdownMenuItem(value: false, child: Text('Sortie (-)')),
                      ],
                      onChanged: (v) => isIn = v ?? true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: deltaCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(border: OutlineInputBorder(), labelText: 'Quantité'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            ElevatedButton(
              onPressed: () async {
                final delta = int.tryParse(deltaCtrl.text.trim()) ?? 0;
                if (delta <= 0) {
                  _toast('Quantité > 0 requise');
                  return;
                }
                final signed = isIn ? delta : -delta;
                final now = FieldValue.serverTimestamp();

                await _db.runTransaction((tx) async {
                  final sRef = _stockRef(itemId);
                  final sSnap = await tx.get(sRef);

                  int qty = 0;
                  if (sSnap.exists) qty = _asInt(sSnap.data()?['qty']);
                  final newQty = (qty + signed);
                  if (newQty < 0) {
                    throw Exception('Stock insuffisant (résultat négatif)');
                  }

                  tx.set(sRef, {
                    'itemId': itemId,
                    'updatedAt': now,
                    'source': 'mobile_app',
                  }, SetOptions(merge: true));
                  tx.update(sRef, {'qty': newQty});
                });

                if (ctx.mounted) Navigator.pop(ctx);
                _toast('Stock mis à jour ✅');
              },
              child: const Text('Enregistrer'),
            ),
          ],
        );
      },
    );

    deltaCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Intrants / Stocks'),
        actions: [
          IconButton(
            tooltip: 'Ajouter intrant',
            onPressed: _dialogCreateItem,
            icon: const Icon(Icons.add),
          )
        ],
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _itemsStream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Padding(padding: const EdgeInsets.all(16), child: Text('Erreur: ${snap.error}')));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());

          final docs = snap.data!.docs;

          // Filtrage côté UI
          final filtered = docs.where((d) {
            final data = d.data();
            final active = data['active'] == true;
            if (!active) return false;

            final name = _asStr(data['name']).toLowerCase();
            final cat = _asStr(data['category']);

            final okQ = _q.isEmpty || name.contains(_q.toLowerCase());
            final okCat = (_cat == 'TOUT') || cat == _cat;
            return okQ && okCat;
          }).toList();

          final ids = filtered.map((e) => e.id).toList();

          return FutureBuilder<Map<String, int>>(
            future: _loadStocksOnce(ids),
            builder: (context, stockSnap) {
              final stocks = stockSnap.data ?? <String, int>{};

              return RefreshIndicator(
                onRefresh: () async {
                  setState(() {});
                },
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    // Search + category
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            TextField(
                              controller: _searchCtrl,
                              decoration: InputDecoration(
                                labelText: 'Rechercher',
                                border: const OutlineInputBorder(),
                                suffixIcon: IconButton(
                                  icon: const Icon(Icons.clear),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _q = '');
                                  },
                                ),
                              ),
                              onChanged: (v) => setState(() => _q = v.trim()),
                            ),
                            const SizedBox(height: 10),
                            DropdownButtonFormField<String>(
                              initialValue: _cat,
                              decoration: const InputDecoration(labelText: 'Catégorie', border: OutlineInputBorder()),
                              items: _cats.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(),
                              onChanged: (v) => setState(() => _cat = v ?? 'TOUT'),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 10),

                    if (filtered.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: Text('Aucun intrant trouvé.')),
                      ),

                    for (final d in filtered) ...[
                      Builder(builder: (context) {
                        final data = d.data();
                        final name = _asStr(data['name']);
                        final cat = _asStr(data['category']);
                        final unit = _asStr(data['unit']).isEmpty ? 'unité' : _asStr(data['unit']);
                        final qty = stocks[d.id] ?? 0;

                        return Card(
                          child: ListTile(
                            title: Text(name, style: const TextStyle(fontWeight: FontWeight.w800)),
                            subtitle: Text('Catégorie: $cat'),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('$qty', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                                Text(unit, style: TextStyle(color: Colors.grey.shade700)),
                              ],
                            ),
                            onTap: () => _dialogAdjustStock(
                              itemId: d.id,
                              name: name,
                              unit: unit,
                              currentQty: qty,
                            ),
                          ),
                        );
                      }),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}
