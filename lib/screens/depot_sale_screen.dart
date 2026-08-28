// depot_sale_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class DepotSaleScreen extends StatefulWidget {
  final String farmId;
  final String depotId;
  final String depotName;

  const DepotSaleScreen({
    super.key,
    required this.farmId,
    required this.depotId,
    required this.depotName,
  });

  @override
  State<DepotSaleScreen> createState() => _DepotSaleScreenState();
}

class _DepotSaleScreenState extends State<DepotSaleScreen> {
  final _db = FirebaseFirestore.instance;

  static const _grades = <String>['SMALL', 'MEDIUM', 'LARGE', 'XL'];

  // Carton = 12 alvéoles, alvéole = 30 œufs
  static const int _eggsPerTray = 30;
  static const int _traysPerCarton = 12;
  static const int _eggsPerCarton = _eggsPerTray * _traysPerCarton; // 360

  // date iso
  DateTime _date = DateTime.now();

  String _iso(DateTime d) =>
      "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";

  // Client (dropdown + free text)
  String? _selectedCustomerId;
  String _selectedCustomerName = "";
  final _manualCustomerCtrl = TextEditingController();

  // Lignes par calibre: cartons + prix unitaire/carton
  final Map<String, TextEditingController> _cartonsCtrls = {
    for (final g in _grades) g: TextEditingController(text: "0")
  };
  final Map<String, TextEditingController> _puCtrls = {
    for (final g in _grades) g: TextEditingController(text: "0")
  };

  // Encaissement au moment de la vente
  bool _withPayment = false;
  final _paidCtrl = TextEditingController(text: "0");

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    print('🔧 [DEPOT_SALE] ===== INITIALISATION =====');
    print('🔧 [DEPOT_SALE] farmId: ${widget.farmId}');
    print('🔧 [DEPOT_SALE] depotId: ${widget.depotId}');
    print('🔧 [DEPOT_SALE] depotName: ${widget.depotName}');

    // Vérifier le chemin Firestore
    final testRef = FirebaseFirestore.instance
        .collection('farms')
        .doc(widget.farmId)
        .collection('customers');
    print('🔧 [DEPOT_SALE] Chemin clients: ${testRef.path}');

    // Vérifier l'utilisateur connecté
    final user = FirebaseAuth.instance.currentUser;
    print('🔧 [DEPOT_SALE] Utilisateur connecté: ${user?.uid}');
    print('🔧 [DEPOT_SALE] =========================');
  }

  // Helpers
  int _asInt(dynamic v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse("${v ?? 0}") ?? 0;
  }

  Map<String, dynamic> _asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return <String, dynamic>{};
  }

  int _i(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  void _snack(String msg, {bool ok = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: ok ? Colors.green : Colors.red,
      ),
    );
  }

  @override
  void dispose() {
    _manualCustomerCtrl.dispose();
    _paidCtrl.dispose();
    for (final c in _cartonsCtrls.values) {
      c.dispose();
    }
    for (final c in _puCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(DateTime.now().year - 3),
      lastDate: DateTime(DateTime.now().year + 1),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Map<String, int> _ctiFromEggs(int eggs) {
    if (eggs < 0) eggs = 0;
    final cartons = eggs ~/ _eggsPerCarton;
    final rem = eggs % _eggsPerCarton;
    final trays = rem ~/ _eggsPerTray;
    final isolated = rem % _eggsPerTray;
    return {'cartons': cartons, 'trays': trays, 'isolated': isolated};
  }

  int _lineTotal(String grade) {
    final cartons = _i(_cartonsCtrls[grade]!);
    final pu = _i(_puCtrls[grade]!);
    if (cartons <= 0 || pu <= 0) return 0;
    return cartons * pu;
  }

  int _saleTotal() {
    int sum = 0;
    for (final g in _grades) {
      sum += _lineTotal(g);
    }
    return sum;
  }

  int _eggsSoldByGrade(String grade) {
    final cartons = _i(_cartonsCtrls[grade]!);
    if (cartons <= 0) return 0;
    return cartons * _eggsPerCarton;
  }

  Map<String, int> _soldCartonsByGrade() {
    final out = <String, int>{};
    for (final g in _grades) {
      final c = _i(_cartonsCtrls[g]!);
      out[g] = c < 0 ? 0 : c;
    }
    return out;
  }

  Map<String, int> _unitPriceByGrade() {
    final out = <String, int>{};
    for (final g in _grades) {
      final pu = _i(_puCtrls[g]!);
      out[g] = pu < 0 ? 0 : pu;
    }
    return out;
  }

  String _paymentStatus(int total, int paid) {
    if (total <= 0) return 'UNPAID';
    if (paid <= 0) return 'UNPAID';
    if (paid >= total) return 'PAID';
    return 'PARTIAL';
  }

  Future<void> _saveSale() async {
    if (_saving) return;

    final dateIso = _iso(_date);
    print('🟡 [VENTE] Début enregistrement - Date: $dateIso');

    // client resolution
    final manualName = _manualCustomerCtrl.text.trim();
    final hasDropdownCustomer = (_selectedCustomerId != null && _selectedCustomerId!.isNotEmpty);
    final hasManualCustomer = manualName.isNotEmpty;

    print('🟡 [VENTE] Client dropdown: $hasDropdownCustomer (${_selectedCustomerId})');
    print('🟡 [VENTE] Client manuel: $hasManualCustomer ($manualName)');

    if (!hasDropdownCustomer && !hasManualCustomer) {
      _snack("Veuillez sélectionner un client ou saisir un client non enregistré", ok: false);
      return;
    }

    // totals
    final totalAmount = _saleTotal();
    print('🟡 [VENTE] Total vente: $totalAmount XAF');

    if (totalAmount <= 0) {
      _snack("Veuillez saisir au moins une ligne de vente (cartons + PU)", ok: false);
      return;
    }

    final amountPaid = _withPayment ? _i(_paidCtrl) : 0;
    print('🟡 [VENTE] Montant encaissé: $amountPaid XAF');

    if (amountPaid < 0) {
      _snack("Montant encaissé invalide", ok: false);
      return;
    }
    if (amountPaid > totalAmount) {
      _snack("Encaissement > montant total", ok: false);
      return;
    }

    // prepare refs
    final farmRef = _db.collection('farms').doc(widget.farmId);
    final depotStockRef = farmRef.collection('stocks_eggs').doc('DEPOT_${widget.depotId}');
    final saleRef = farmRef.collection('depot_sales').doc();
    final movementRef = farmRef.collection('egg_movements').doc(saleRef.id);

    // idempotency lock
    final soldCartons = _soldCartonsByGrade();
    final prices = _unitPriceByGrade();
    final uniqueKey = [
      'DEPOT_SALE',
      widget.farmId,
      widget.depotId,
      dateIso,
      '${soldCartons['SMALL']}|${soldCartons['MEDIUM']}|${soldCartons['LARGE']}|${soldCartons['XL']}',
      '${prices['SMALL']}|${prices['MEDIUM']}|${prices['LARGE']}|${prices['XL']}',
      '$amountPaid',
      hasDropdownCustomer ? _selectedCustomerId! : manualName,
    ].join('|');

    final lockRef = farmRef.collection('idempotency').doc(uniqueKey);
    print('🟡 [VENTE] Clé idempotency: $uniqueKey');

    setState(() => _saving = true);

    try {
      await _db.runTransaction((tx) async {
        print('🟡 [VENTE] Début transaction');

        // lock
        final lockSnap = await tx.get(lockRef);
        if (lockSnap.exists) {
          print('❌ [VENTE] Transaction déjà effectuée (lock exists)');
          throw Exception("Vente déjà enregistrée (anti-doublon).");
        }

        // read stock depot
        final stockSnap = await tx.get(depotStockRef);
        if (!stockSnap.exists) {
          print('❌ [VENTE] Document stock dépôt inexistant');
          throw Exception("Stock dépôt introuvable");
        }

        final stockData = stockSnap.data()!;
        print('📊 [VENTE] Stock dépôt avant vente:');

        final eggsByGrade = _asMap(stockData['eggsByGrade']);
        final storedGoodTotal = _asInt(stockData['goodTotalEggs']);

        for (final g in _grades) {
          print('   - $g: ${eggsByGrade[g]} œufs');
        }
        print('   - Total bons: $storedGoodTotal');

        // validate availability
        int eggsSoldTotal = 0;
        final Map<String, int> eggsNeeded = {};

        for (final g in _grades) {
          final needEggs = _eggsSoldByGrade(g);
          if (needEggs <= 0) continue;

          final availEggs = _asInt(eggsByGrade[g]);
          print('🟡 [VENTE] $g: besoin $needEggs, dispo $availEggs');

          if (availEggs < needEggs) {
            final cti = _ctiFromEggs(availEggs);
            throw Exception(
              "Stock insuffisant ($g) : dispo ${cti['cartons']} c / ${cti['trays']} a / ${cti['isolated']} i "
                  "(${availEggs} œufs) — demandé ${needEggs} œufs (${needEggs ~/ _eggsPerCarton} cartons).",
            );
          }

          eggsNeeded[g] = needEggs;
          eggsSoldTotal += needEggs;
        }

        if (eggsSoldTotal <= 0) {
          throw Exception("Aucune quantité vendue.");
        }

        print('✅ [VENTE] Validation stock OK - Total œufs: $eggsSoldTotal');

        final now = FieldValue.serverTimestamp();

        // payment fields
        final status = _paymentStatus(totalAmount, amountPaid);
        final due = totalAmount - amountPaid;
        print('🟡 [VENTE] Statut paiement: $status, Reste dû: $due');

        // customer payload
        Map<String, dynamic> customer;
        if (hasDropdownCustomer) {
          customer = {
            'kind': 'REGISTERED',
            'id': _selectedCustomerId,
            'name': _selectedCustomerName,
          };
          print('🟡 [VENTE] Client enregistré: ${_selectedCustomerName}');
        } else {
          customer = {
            'kind': 'MANUAL',
            'id': null,
            'name': manualName,
          };
          print('🟡 [VENTE] Client manuel: $manualName');
        }

        // 1) Update depot stock
        tx.set(
          depotStockRef,
          {'updatedAt': now, 'source': 'depot_sale'},
          SetOptions(merge: true),
        );

        final stockUpdates = <String, dynamic>{
          'goodTotalEggs': FieldValue.increment(-eggsSoldTotal),
          'updatedAt': now,
        };

        for (final g in _grades) {
          final need = eggsNeeded[g] ?? 0;
          if (need > 0) {
            stockUpdates['eggsByGrade.$g'] = FieldValue.increment(-need);
          }
        }

        tx.update(depotStockRef, stockUpdates);
        print('✅ [VENTE] Stock dépôt mis à jour');

        // 2) Write sale doc
        tx.set(saleRef, {
          'farmId': widget.farmId,
          'depotId': widget.depotId,
          'depotName': widget.depotName,
          'date': dateIso,
          'soldCartonsByGrade': soldCartons,
          'unitPriceByGrade': prices,
          'totalAmount': totalAmount,
          'amountPaid': amountPaid,
          'amountDue': due,
          'paymentStatus': status,
          'customer': customer,
          'createdAt': now,
          'updatedAt': now,
          'source': 'mobile_app',
          'eggsSoldTotal': eggsSoldTotal,
          'stockGoodBefore': storedGoodTotal,
          'stockGoodAfter': storedGoodTotal - eggsSoldTotal,
        });
        print('✅ [VENTE] Document vente créé: ${saleRef.id}');

        // 3) Write movement doc
        tx.set(movementRef, {
          'type': 'SALE',
          'date': dateIso,
          'from': {'kind': 'DEPOT', 'id': widget.depotId, 'name': widget.depotName},
          'soldCartonsByGrade': soldCartons,
          'unitPriceByGrade': prices,
          'totalAmount': totalAmount,
          'amountPaid': amountPaid,
          'amountDue': due,
          'paymentStatus': status,
          'customer': customer,
          'createdAt': now,
          'updatedAt': now,
          'source': 'mobile_app',
          'eggsSoldTotal': eggsSoldTotal,
        });
        print('✅ [VENTE] Mouvement créé: ${movementRef.id}');

        // 4) lock
        tx.set(lockRef, {'kind': 'DEPOT_SALE', 'createdAt': now});
        print('✅ [VENTE] Lock créé');

        print('✅ [VENTE] Transaction réussie !');
      });

      _snack("✅ Vente enregistrée");
      print('✅ [VENTE] Vente terminée avec succès');

      // reset form
      for (final g in _grades) {
        _cartonsCtrls[g]!.text = "0";
        _puCtrls[g]!.text = "0";
      }
      _withPayment = false;
      _paidCtrl.text = "0";
      _selectedCustomerId = null;
      _selectedCustomerName = "";
      _manualCustomerCtrl.clear();
      setState(() {});

    } catch (e) {
      print('❌ [VENTE] ERREUR: $e');
      print('❌ [VENTE] Type erreur: ${e.runtimeType}');
      if (e is FirebaseException) {
        print('❌ [VENTE] Code Firebase: ${e.code}');
        print('❌ [VENTE] Message Firebase: ${e.message}');
      }
      _snack("❌ $e", ok: false);
    } finally {
      if (mounted) setState(() => _saving = false);
      print('🟡 [VENTE] Fin enregistrement');
    }
  }

  @override
  Widget build(BuildContext context) {
    final farmRef = _db.collection('farms').doc(widget.farmId);

    final customersStream = farmRef
        .collection('customers')
        .where('active', isEqualTo: true)
        .orderBy('name')
        .snapshots();

    final depotStockStream =
    farmRef.collection('stocks_eggs').doc('DEPOT_${widget.depotId}').snapshots();

    return Scaffold(
      appBar: AppBar(
        title: Text("Nouvelle vente — ${widget.depotName}"),
        actions: [
          TextButton.icon(
            onPressed: _pickDate,
            icon: const Icon(Icons.calendar_month),
            label: Text(_iso(_date)),
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: depotStockStream,
        builder: (context, stockSnap) {
          final stockData = stockSnap.data?.data() ?? <String, dynamic>{};
          final eggsByGrade = _asMap(stockData['eggsByGrade']);
          final goodTotal = _asInt(stockData['goodTotalEggs']);
          final brokenTotal = _asInt(stockData['brokenTotalEggs']);

          return SafeArea(
            child: LayoutBuilder(
              builder: (context, c) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(12),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: c.maxHeight),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Résumé stock dépôt
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text("Stock dépôt", style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 6,
                                  children: [
                                    Text("Bons œufs: $goodTotal"),
                                    Text("Casses: $brokenTotal"),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Client avec logs de débogage
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text("Client", style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 10),
                                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                                  stream: customersStream,
                                  builder: (context, snap) {
                                    // 🔍 LOGS DE DÉBOGAGE
                                    print('🔍 [CLIENTS] ===== DÉBOGAGE CLIENTS =====');
                                    print('🔍 [CLIENTS] Connection state: ${snap.connectionState}');
                                    print('🔍 [CLIENTS] Has data: ${snap.hasData}');
                                    print('🔍 [CLIENTS] Has error: ${snap.hasError}');

                                    if (snap.hasError) {
                                      print('❌ [CLIENTS] Error: ${snap.error}');
                                      print('❌ [CLIENTS] Error type: ${snap.error.runtimeType}');
                                      if (snap.error is FirebaseException) {
                                        final e = snap.error as FirebaseException;
                                        print('❌ [CLIENTS] FirebaseException code: ${e.code}');
                                        print('❌ [CLIENTS] FirebaseException message: ${e.message}');
                                      }
                                      return Text('Erreur: ${snap.error}', style: const TextStyle(color: Colors.red));
                                    }

                                    if (snap.connectionState == ConnectionState.waiting) {
                                      print('⏳ [CLIENTS] Chargement en cours...');
                                      return const SizedBox(
                                        height: 56,
                                        child: Center(child: CircularProgressIndicator()),
                                      );
                                    }

                                    if (!snap.hasData || snap.data!.docs.isEmpty) {
                                      print('⚠️ [CLIENTS] Aucun client trouvé dans la collection');
                                      return const Text(
                                        'Aucun client enregistré. Vous pouvez saisir un client manuellement.',
                                        style: TextStyle(color: Colors.grey),
                                      );
                                    }

                                    final docs = snap.data!.docs;
                                    print('✅ [CLIENTS] ${docs.length} clients chargés');

                                    // Afficher les IDs des clients pour vérification
                                    for (int i = 0; i < docs.length; i++) {
                                      final d = docs[i];
                                      final data = d.data();
                                      print('   [CLIENT $i] ID: ${d.id}, Name: ${data['name']}, Phone: ${data['phone']}, Active: ${data['active']}');
                                    }

                                    // Construire les items du dropdown
                                    final items = [
                                      const DropdownMenuItem<String>(
                                        value: null,
                                        child: Text('-- Sélectionner un client --'),
                                      ),
                                      ...docs.map((d) {
                                        final data = d.data();
                                        final name = (data['name'] ?? '').toString();
                                        final phone = (data['phone'] ?? '').toString();
                                        final displayName = name.isEmpty ? d.id : name;
                                        final displayText = phone.isNotEmpty ? '$displayName ($phone)' : displayName;

                                        return DropdownMenuItem<String>(
                                          value: d.id,
                                          child: Text(displayText, overflow: TextOverflow.ellipsis),
                                        );
                                      }).toList(),
                                    ];

                                    // Vérifier si la sélection actuelle est toujours valide
                                    if (_selectedCustomerId != null) {
                                      final stillExists = docs.any((d) => d.id == _selectedCustomerId);
                                      if (!stillExists) {
                                        print('⚠️ [CLIENTS] Client sélectionné ${_selectedCustomerId} n\'existe plus');
                                        _selectedCustomerId = null;
                                        _selectedCustomerName = "";
                                      }
                                    }

                                    return DropdownButtonFormField<String>(
                                      value: _selectedCustomerId,
                                      items: items,
                                      isExpanded: true,
                                      decoration: const InputDecoration(
                                        labelText: "Client enregistré",
                                        border: OutlineInputBorder(),
                                        hintText: 'Choisir un client',
                                      ),
                                      onChanged: (value) {
                                        print('🔍 [CLIENTS] Sélection changée: $value');
                                        setState(() {
                                          _selectedCustomerId = value;
                                          if (value == null) {
                                            _selectedCustomerName = "";
                                          } else {
                                            final selectedDoc = docs.firstWhere((d) => d.id == value);
                                            final data = selectedDoc.data();
                                            _selectedCustomerName = (data['name'] ?? '').toString();
                                            print('✅ [CLIENTS] Client sélectionné: ${_selectedCustomerName}');
                                          }
                                        });
                                      },
                                    );
                                  },
                                ),
                                const SizedBox(height: 12),
                                TextField(
                                  controller: _manualCustomerCtrl,
                                  decoration: const InputDecoration(
                                    labelText: "Client non enregistré (facultatif)",
                                    border: OutlineInputBorder(),
                                    hintText: 'Nom du client non enregistré',
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  "Astuce: si vous choisissez un client enregistré, laissez le champ manuel vide.",
                                  style: TextStyle(color: Colors.grey),
                                ),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 10),

                        // Lignes vente
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text("Détails vente", style: TextStyle(fontWeight: FontWeight.bold)),
                                const SizedBox(height: 8),

                                ..._grades.map((g) {
                                  final availEggs = _asInt(eggsByGrade[g]);
                                  final cti = _ctiFromEggs(availEggs);
                                  final cartonsAvail = cti['cartons'] ?? 0;

                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 10),
                                    child: _inputRow(
                                      grade: g,
                                      cartonsAvail: cartonsAvail,
                                      availEggs: availEggs,
                                      availCti: cti,
                                    ),
                                  );
                                }),

                                const Divider(height: 18),

                                // Total
                                Builder(builder: (context) {
                                  final total = _saleTotal();
                                  return Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          "Total vente",
                                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                        ),
                                      ),
                                      Text(
                                        "$total XAF",
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                      ),
                                    ],
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 10),

                        // Encaissement
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Switch(
                                      value: _withPayment,
                                      onChanged: (v) => setState(() => _withPayment = v),
                                    ),
                                    const SizedBox(width: 8),
                                    const Expanded(
                                      child: Text("Encaissement lors de la vente"),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                if (_withPayment)
                                  TextField(
                                    controller: _paidCtrl,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(
                                      labelText: "Montant encaissé (XAF)",
                                      border: OutlineInputBorder(),
                                    ),
                                  )
                                else
                                  const Text("Encaissement = 0 (vente à crédit ou recouvrement ultérieur)"),
                              ],
                            ),
                          ),
                        ),

                        const SizedBox(height: 14),

                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _saveSale,
                            icon: _saving
                                ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                                : const Icon(Icons.save),
                            label: Text(_saving ? "Enregistrement..." : "Enregistrer la vente"),
                          ),
                        ),

                        const SizedBox(height: 18),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }

  Widget _inputRow({
    required String grade,
    required int cartonsAvail,
    required int availEggs,
    required Map<String, int> availCti,
  }) {
    final cartonsCtrl = _cartonsCtrls[grade]!;
    final puCtrl = _puCtrls[grade]!;

    final lineTotal = _lineTotal(grade);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    grade,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  "$lineTotal XAF",
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // Stock info (CTI)
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                Text(
                  "Stock: ${availCti['cartons']} c / ${availCti['trays']} a / ${availCti['isolated']} i",
                  style: const TextStyle(color: Colors.grey),
                ),
                Text(
                  "(${availEggs} œufs)",
                  style: const TextStyle(color: Colors.grey),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Inputs
            LayoutBuilder(
              builder: (context, c) {
                final isNarrow = c.maxWidth < 420;

                final cartonsField = TextField(
                  controller: cartonsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: "Cartons vendus",
                    helperText: "Max: $cartonsAvail",
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                );

                final puField = TextField(
                  controller: puCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: "PU / carton (XAF)",
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                );

                if (isNarrow) {
                  return Column(
                    children: [
                      cartonsField,
                      const SizedBox(height: 10),
                      puField,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: cartonsField),
                    const SizedBox(width: 10),
                    Expanded(child: puField),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}