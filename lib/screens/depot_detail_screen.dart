import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'depot_form_screen.dart';
import 'depot_receipt_screen.dart';
import 'depot_recoveries_screen.dart';
import 'depot_sale_screen.dart';
import 'depot_sales_history_screen.dart';
import 'depot_stock_adjustment_screen.dart';

/// DepotDetailScreen
/// - Affiche les infos du dépôt
/// - Menu dépôt (vente, recouvrements, historique, réception, ajustements...)
/// - + Ajout : Cession / Vente de casses (en alvéoles), enregistrées dans `depot_sales`
///   et met à jour le stock du dépôt (brokenTotalEggs).
class DepotDetailScreen extends StatefulWidget {
  final String depotId;
  final String depotName;
  final String farmId;

  const DepotDetailScreen({
    super.key,
    required this.depotId,
    required this.depotName,
    this.farmId = 'farm_nkoteng',
  });

  @override
  State<DepotDetailScreen> createState() => _DepotDetailScreenState();
}

class _DepotDetailScreenState extends State<DepotDetailScreen> {
  final _db = FirebaseFirestore.instance;

  static const int _eggsPerTray = 30;
  static const int _traysPerCarton = 12;

  String _asStr(dynamic v) => (v ?? '').toString();
  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
  Map<String, dynamic> _asMap(dynamic v) => (v is Map<String, dynamic>) ? v : <String, dynamic>{};

  DocumentReference<Map<String, dynamic>> get _farmRef =>
      _db.collection('farms').doc(widget.farmId);

  DocumentReference<Map<String, dynamic>> get _depotRef =>
      _farmRef.collection('depots').doc(widget.depotId);

  /// Stock dépôt: farms/{farmId}/stocks_eggs/DEPOT_{depotId}
  DocumentReference<Map<String, dynamic>> get _depotStockRef =>
      _farmRef.collection('stocks_eggs').doc('DEPOT_${widget.depotId}');

  Map<String, int> _ctiFromEggs(int eggs) {
    if (eggs < 0) eggs = 0;
    final perCarton = _traysPerCarton * _eggsPerTray; // 360
    final cartons = eggs ~/ perCarton;
    final rem1 = eggs % perCarton;
    final trays = rem1 ~/ _eggsPerTray;
    final isolated = rem1 % _eggsPerTray;
    return {'cartons': cartons, 'trays': trays, 'isolated': isolated};
  }

  Widget _kv(String k, String v) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$k : ', style: const TextStyle(fontWeight: FontWeight.w600)),
        Flexible(child: Text(v)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final depotInfoStream = _depotRef.snapshots();
    final depotStockStream = _depotStockRef.snapshots();

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.depotName),
        actions: [
          IconButton(
            tooltip: 'Modifier dépôt',
            icon: const Icon(Icons.edit),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DepotFormScreen(depotId: widget.depotId),
                ),
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: depotInfoStream,
        builder: (context, depotSnap) {
          if (depotSnap.hasError) {
            return Center(child: Text('Erreur dépôt: ${depotSnap.error}'));
          }
          if (!depotSnap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final depotData = depotSnap.data!.data() ?? <String, dynamic>{};
          final location = _asStr(depotData['location']).isEmpty ? '-' : _asStr(depotData['location']);
          final active = depotData['active'] == true;

          return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: depotStockStream,
            builder: (context, stockSnap) {
              if (stockSnap.hasError) {
                return Center(child: Text('Erreur stock: ${stockSnap.error}'));
              }
              if (!stockSnap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final stockData = stockSnap.data!.data() ?? <String, dynamic>{};

              // Compat: certains docs stock ont goodByGrade, d'autres eggsByGrade.
              final goodByGrade = _asMap(stockData['goodByGrade']).isNotEmpty
                  ? _asMap(stockData['goodByGrade'])
                  : _asMap(stockData['eggsByGrade']);

              final goodTotal = _asInt(stockData['goodTotalEggs']);
              final brokenTotal = _asInt(stockData['brokenTotalEggs']);

              return LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: constraints.maxHeight),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Carte informations dépôt
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(widget.depotName,
                                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 6,
                                    children: [
                                      _kv('Localisation', location),
                                      _kv('Actif', active ? 'Oui' : 'Non'),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),

                          const SizedBox(height: 10),

                          // Carte stock
                          _buildStockCard(
                            goodByGrade: goodByGrade,
                            goodTotal: goodTotal,
                            brokenTotal: brokenTotal,
                          ),

                          const SizedBox(height: 10),

                          // Menu actions dépôt
                          Card(
                            child: Column(
                              children: [
                                ListTile(
                                  leading: const Icon(Icons.point_of_sale),
                                  title: const Text('Nouvelle vente'),
                                  subtitle: const Text('Vente par cartons / calibres + encaissement'),
                                  onTap: () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DepotSaleScreen(
                                          farmId: widget.farmId,
                                          depotId: widget.depotId,
                                          depotName: widget.depotName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                const Divider(height: 0),
                                ListTile(
                                  leading: const Icon(Icons.broken_image_outlined),
                                  title: const Text('Cession / vente de casses'),
                                  subtitle: const Text('Alvéoles cassées - prix 0 = cession gratuite'),
                                  onTap: () async {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DepotBrokenTraysSaleScreen(
                                          farmId: widget.farmId,
                                          depotId: widget.depotId,
                                          depotName: widget.depotName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                const Divider(height: 0),
                                ListTile(
                                  leading: const Icon(Icons.receipt_long),
                                  title: const Text('Recouvrements'),
                                  subtitle: const Text('Suivi des paiements'),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DepotRecoveriesScreen(
                                          farmId: widget.farmId,
                                          depotId: widget.depotId,
                                          depotName: widget.depotName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                const Divider(height: 0),
                                ListTile(
                                  leading: const Icon(Icons.history),
                                  title: const Text('Historique des ventes'),
                                  subtitle: const Text('Toutes les ventes + cessions'),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DepotSalesHistoryScreen(
                                          farmId: widget.farmId,
                                          depotId: widget.depotId,
                                          depotName: widget.depotName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                const Divider(height: 0),
                                ListTile(
                                  leading: const Icon(Icons.move_to_inbox),
                                  title: const Text('Réception dépôt'),
                                  subtitle: const Text('Réceptionner les transferts'),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DepotReceiptScreen(
                                          farmId: widget.farmId,
                                          depotId: widget.depotId,
                                          depotName: widget.depotName,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                const Divider(height: 0),
                                ListTile(
                                  leading: const Icon(Icons.tune),
                                  title: const Text('Ajustement stock'),
                                  subtitle: const Text('Correction manuelle (inventaire)'),
                                  onTap: () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => DepotStockAdjustmentScreen(
                                          farmId: widget.farmId,
                                          depotId: widget.depotId,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),

                          const SizedBox(height: 24),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildStockCard({
    required Map<String, dynamic> goodByGrade,
    required int goodTotal,
    required int brokenTotal,
  }) {
    final brokenCti = _ctiFromEggs(brokenTotal);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Stock dépôt', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),

            // Résumé du stock
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Bons œufs:', style: TextStyle(fontWeight: FontWeight.w600)),
                      Text('$goodTotal œufs'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Casses:', style: TextStyle(fontWeight: FontWeight.w600)),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text('$brokenTotal œufs'),
                          Text(
                            '${brokenCti['trays']} alvéoles, ${brokenCti['isolated']} isolés',
                            style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 16),
            const Text('Détail par calibre:', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),

            // Détail par grade
            ...['SMALL', 'MEDIUM', 'LARGE', 'XL'].map((grade) {
              final eggs = _asInt(goodByGrade[grade]);
              final cti = _ctiFromEggs(eggs);

              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  border: Border.all(color: Colors.grey.shade300),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 70,
                      child: Text(
                        grade,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${cti['cartons']} c / ${cti['trays']} a / ${cti['isolated']} i',
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                    Text(
                      '$eggs œufs',
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

/// Vente / Cession de casses en alvéoles
class DepotBrokenTraysSaleScreen extends StatefulWidget {
  final String farmId;
  final String depotId;
  final String depotName;

  const DepotBrokenTraysSaleScreen({
    super.key,
    required this.farmId,
    required this.depotId,
    required this.depotName,
  });

  @override
  State<DepotBrokenTraysSaleScreen> createState() => _DepotBrokenTraysSaleScreenState();
}

class _DepotBrokenTraysSaleScreenState extends State<DepotBrokenTraysSaleScreen> {
  final _db = FirebaseFirestore.instance;

  static const int _eggsPerTray = 30;
  static const int _traysPerCarton = 12;

  final _traysCtrl = TextEditingController(text: '0');
  final _unitPriceCtrl = TextEditingController(text: '0');
  final _customerFreeCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  bool _takePaymentNow = false;
  final _paidNowCtrl = TextEditingController(text: '0');

  bool _loading = false;
  String? _message;

  String? _selectedCustomerId;
  Map<String, dynamic>? _selectedCustomer;

  DocumentReference<Map<String, dynamic>> get _farmRef =>
      _db.collection('farms').doc(widget.farmId);

  DocumentReference<Map<String, dynamic>> get _depotStockRef =>
      _farmRef.collection('stocks_eggs').doc('DEPOT_${widget.depotId}');

  CollectionReference<Map<String, dynamic>> get _customersCol =>
      _farmRef.collection('customers');

  CollectionReference<Map<String, dynamic>> get _salesCol =>
      _farmRef.collection('depot_sales');

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
  Map<String, dynamic> _asMap(dynamic v) => (v is Map<String, dynamic>) ? v : <String, dynamic>{};

  int _parse(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  String _todayIso() {
    final now = DateTime.now();
    final y = now.year.toString().padLeft(4, '0');
    final m = now.month.toString().padLeft(2, '0');
    final d = now.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Map<String, int> _ctiFromEggs(int eggs) {
    if (eggs < 0) eggs = 0;
    final perCarton = _traysPerCarton * _eggsPerTray;
    final cartons = eggs ~/ perCarton;
    final rem1 = eggs % perCarton;
    final trays = rem1 ~/ _eggsPerTray;
    final isolated = rem1 % _eggsPerTray;
    return {'cartons': cartons, 'trays': trays, 'isolated': isolated};
  }

  @override
  void dispose() {
    _traysCtrl.dispose();
    _unitPriceCtrl.dispose();
    _customerFreeCtrl.dispose();
    _noteCtrl.dispose();
    _paidNowCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _message = null;
    });

    try {
      final trays = _parse(_traysCtrl);
      if (trays <= 0) throw Exception("Quantité invalide (alvéoles > 0).");

      final unitPrice = _parse(_unitPriceCtrl);
      if (unitPrice < 0) throw Exception("Prix unitaire invalide.");

      final freeName = _customerFreeCtrl.text.trim();
      final hasDropdown = _selectedCustomer != null;
      final hasFree = freeName.isNotEmpty;

      if (!hasDropdown && !hasFree) {
        throw Exception("Veuillez sélectionner un client ou saisir un client non enregistré.");
      }

      final customer = <String, dynamic>{
        'id': hasDropdown ? _selectedCustomerId : null,
        'name': hasDropdown ? (_selectedCustomer?['name'] ?? '') : freeName,
        'phone': hasDropdown ? (_selectedCustomer?['phone'] ?? '') : null,
        'isExternal': !hasDropdown,
      };

      final totalAmount = trays * unitPrice;
      int amountPaid = 0;
      if (_takePaymentNow) {
        amountPaid = _parse(_paidNowCtrl);
        if (amountPaid < 0) throw Exception("Montant encaissé invalide.");
        if (amountPaid > totalAmount) amountPaid = totalAmount;
      }
      final amountDue = totalAmount - amountPaid;

      String status;
      if (totalAmount == 0) {
        status = 'GIFT';
      } else if (amountPaid == 0) {
        status = 'UNPAID';
      } else if (amountPaid < totalAmount) {
        status = 'PARTIAL';
      } else {
        status = 'PAID';
      }

      final eggsOut = trays * _eggsPerTray;
      final saleRef = _salesCol.doc();

      await _db.runTransaction((tx) async {
        final stockSnap = await tx.get(_depotStockRef);
        final stockData = stockSnap.data() ?? <String, dynamic>{};
        final brokenTotal = _asInt(stockData['brokenTotalEggs']);

        if (brokenTotal < eggsOut) {
          final brokenCti = _ctiFromEggs(brokenTotal);
          throw Exception(
            "Stock casses insuffisant (dispo: ${brokenCti['trays']} alvéoles ≈ $brokenTotal œufs).",
          );
        }

        final nowTs = FieldValue.serverTimestamp();

        tx.set(saleRef, {
          'date': _todayIso(),
          'type': 'BROKEN',
          'from': {'kind': 'DEPOT', 'id': widget.depotId, 'name': widget.depotName},
          'customer': customer,
          'brokenTrays': trays,
          'brokenEggs': eggsOut,
          'unitPricePerTray': unitPrice,
          'totalAmount': totalAmount,
          'currency': 'XAF',
          'amountPaid': amountPaid,
          'amountDue': amountDue,
          'paymentStatus': status,
          'paid': status == 'PAID',
          'lastPaymentAt': amountPaid > 0 ? nowTs : null,
          'paidAt': status == 'PAID' ? nowTs : null,
          'payments': amountPaid > 0
              ? [
            {'amount': amountPaid, 'at': nowTs, 'method': 'INITIAL', 'note': 'Paiement à la cession/vente'}
          ]
              : [],
          'note': _noteCtrl.text.trim().isEmpty ? null : _noteCtrl.text.trim(),
          'createdAt': nowTs,
          'updatedAt': nowTs,
          'source': 'mobile_app',
        });

        tx.set(_depotStockRef, {
          'kind': 'DEPOT',
          'locationType': 'DEPOT',
          'locationId': widget.depotId,
          'refId': widget.depotId,
          'brokenTotalEggs': brokenTotal - eggsOut,
          'updatedAt': nowTs,
        }, SetOptions(merge: true));
      });

      setState(() => _message = "Cession/vente casses enregistrée ✅");

      _traysCtrl.text = '0';
      _unitPriceCtrl.text = '0';
      _customerFreeCtrl.clear();
      _noteCtrl.clear();
      _takePaymentNow = false;
      _paidNowCtrl.text = '0';
      _selectedCustomerId = null;
      _selectedCustomer = null;
    } catch (e) {
      setState(() => _message = "Erreur : ${e.toString()}");
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customersStream = _customersCol.where('active', isEqualTo: true).snapshots();

    return Scaffold(
      appBar: AppBar(title: const Text('Cession / vente casses')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Stock disponible
                  StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                    stream: _depotStockRef.snapshots(),
                    builder: (context, snap) {
                      final data = snap.data?.data() ?? <String, dynamic>{};
                      final broken = _asInt(data['brokenTotalEggs']);
                      final cti = _ctiFromEggs(broken);
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Stock casses dispo:', style: TextStyle(fontWeight: FontWeight.w700)),
                              Text('${cti['trays']} alvéoles ($broken œufs)'),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 10),

                  // Formulaire
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Quantité', style: TextStyle(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _traysCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Alvéoles à céder/vendre',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _unitPriceCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Prix unitaire (0 = cession)',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),

                          // Sélection client
                          StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                            stream: customersStream,
                            builder: (context, snap) {
                              final docs = snap.data?.docs ?? const [];
                              final items = docs
                                  .map(
                                    (d) => DropdownMenuItem<String>(
                                  value: d.id,
                                  child: Text('${d.data()['name'] ?? ''} (${d.data()['phone'] ?? ''})'),
                                ),
                              )
                                  .toList();

                              if (_selectedCustomerId != null &&
                                  !items.any((it) => it.value == _selectedCustomerId)) {
                                _selectedCustomerId = null;
                                _selectedCustomer = null;
                              }

                              return DropdownButtonFormField<String>(
                                value: _selectedCustomerId,
                                items: items,
                                decoration: const InputDecoration(
                                  labelText: 'Client enregistré',
                                  border: OutlineInputBorder(),
                                ),
                                onChanged: (id) {
                                  setState(() {
                                    _selectedCustomerId = id;
                                    if (id == null) {
                                      _selectedCustomer = null;
                                    } else {
                                      final doc = docs.firstWhere((d) => d.id == id);
                                      _selectedCustomer = doc.data();
                                    }
                                  });
                                },
                              );
                            },
                          ),

                          const SizedBox(height: 10),
                          TextField(
                            controller: _customerFreeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Ou client non enregistré',
                              border: OutlineInputBorder(),
                            ),
                          ),

                          const SizedBox(height: 10),
                          TextField(
                            controller: _noteCtrl,
                            maxLines: 2,
                            decoration: const InputDecoration(
                              labelText: 'Note (optionnel)',
                              border: OutlineInputBorder(),
                            ),
                          ),

                          const SizedBox(height: 10),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            value: _takePaymentNow,
                            title: const Text('Encaisser maintenant'),
                            onChanged: (v) => setState(() => _takePaymentNow = v),
                          ),
                          if (_takePaymentNow) ...[
                            const SizedBox(height: 6),
                            TextField(
                              controller: _paidNowCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Montant encaissé',
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  FilledButton.icon(
                    onPressed: _loading ? null : _save,
                    icon: _loading
                        ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.save),
                    label: Text(_loading ? 'Enregistrement...' : 'Enregistrer'),
                  ),

                  if (_message != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _message!,
                      style: TextStyle(
                        color: _message!.startsWith('Erreur') ? Colors.red : Colors.green,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],

                  const SizedBox(height: 24),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}