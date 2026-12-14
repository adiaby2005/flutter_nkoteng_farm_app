import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

/// Réception dépôt
/// - Lit les transferts depuis farms/{farmId}/egg_movements
/// - On attend des docs de type TRANSFER_FARM_TO_DEPOT avec status=PENDING_RECEIPT
/// - IMPORTANT: la destination est stockée dans `to.id` (pas `depotId` top-level)
///
/// Stock dépôt cible: farms/{farmId}/stocks_eggs/DEPOT_{depotId}
///
/// Logique casses: sans calibre => uniquement brokenTotalEggs
class DepotReceiptScreen extends StatefulWidget {
  final String farmId;
  final String depotId;
  final String depotName;

  const DepotReceiptScreen({
    super.key,
    required this.farmId,
    required this.depotId,
    required this.depotName,
  });

  @override
  State<DepotReceiptScreen> createState() => _DepotReceiptScreenState();
}

class _DepotReceiptScreenState extends State<DepotReceiptScreen> {
  final _db = FirebaseFirestore.instance;

  static const List<String> _grades = ['SMALL', 'MEDIUM', 'LARGE', 'XL'];

  // Carton = 12 alvéoles, Alvéole = 30 œufs
  static const int _eggsPerTray = 30;
  static const int _traysPerCarton = 12;

  // Selected transfer id
  String? _selectedTransferId;

  // Controllers per grade: cartons / trays / isolated
  final Map<String, TextEditingController> _cCartons = {};
  final Map<String, TextEditingController> _cTrays = {};
  final Map<String, TextEditingController> _cIsolated = {};

  // Broken received (without grade): trays + isolated
  final TextEditingController _brokenTraysCtrl = TextEditingController(text: '0');
  final TextEditingController _brokenIsolatedCtrl = TextEditingController(text: '0');

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    for (final g in _grades) {
      _cCartons[g] = TextEditingController(text: '0');
      _cTrays[g] = TextEditingController(text: '0');
      _cIsolated[g] = TextEditingController(text: '0');
    }
  }

  @override
  void dispose() {
    for (final g in _grades) {
      _cCartons[g]?.dispose();
      _cTrays[g]?.dispose();
      _cIsolated[g]?.dispose();
    }
    _brokenTraysCtrl.dispose();
    _brokenIsolatedCtrl.dispose();
    super.dispose();
  }

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;

  Map<String, dynamic> _asMap(dynamic v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) {
      return v.map((k, val) => MapEntry('$k', val));
    }
    return <String, dynamic>{};
  }

  int _parse(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  int _ctiToEggs({required int cartons, required int trays, required int isolated}) {
    final eggs = cartons * _traysPerCarton * _eggsPerTray + trays * _eggsPerTray + isolated;
    return eggs < 0 ? 0 : eggs;
  }

  Map<String, int> _eggsToCti(int eggs) {
    if (eggs < 0) eggs = 0;
    final perCarton = _traysPerCarton * _eggsPerTray;
    final cartons = eggs ~/ perCarton;
    final rem1 = eggs % perCarton;
    final trays = rem1 ~/ _eggsPerTray;
    final isolated = rem1 % _eggsPerTray;
    return {'cartons': cartons, 'trays': trays, 'isolated': isolated};
  }

  DocumentReference<Map<String, dynamic>> _transferRef(String transferId) {
    return _db.collection('farms').doc(widget.farmId).collection('egg_movements').doc(transferId);
  }

  DocumentReference<Map<String, dynamic>> get _depotStockRef {
    return _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('stocks_eggs')
        .doc('DEPOT_${widget.depotId}');
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> get _pendingTransfersStream {
    return _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('egg_movements')
        .where('type', isEqualTo: 'TRANSFER_FARM_TO_DEPOT')
        .where('status', isEqualTo: 'PENDING_RECEIPT')
        .where('to.id', isEqualTo: widget.depotId)
        .orderBy('sentAt', descending: true)
        .limit(50)
        .snapshots();
  }

  String _fmtDate(dynamic ts) {
    try {
      if (ts is Timestamp) {
        final d = ts.toDate();
        return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      }
    } catch (_) {}
    return '';
  }

  Widget _kv(String k, String v) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$k : ', style: const TextStyle(fontWeight: FontWeight.w600)),
        Flexible(child: Text(v, overflow: TextOverflow.ellipsis)),
      ],
    );
  }

  void _prefillReceivedFromSent(Map<String, dynamic> sentByGrade, int sentBrokenTotal) {
    // Pré-remplissage en CTI sur base des œufs envoyés
    for (final g in _grades) {
      final eggs = _asInt(sentByGrade[g]);
      final cti = _eggsToCti(eggs);
      _cCartons[g]!.text = '${cti['cartons'] ?? 0}';
      _cTrays[g]!.text = '${cti['trays'] ?? 0}';
      _cIsolated[g]!.text = '${cti['isolated'] ?? 0}';
    }

    // ✅ Pré-remplissage des casses
    final brokenCti = _eggsToCti(sentBrokenTotal);
    _brokenTraysCtrl.text = '${brokenCti['trays'] ?? 0}';
    _brokenIsolatedCtrl.text = '${brokenCti['isolated'] ?? 0}';
  }

  Future<void> _saveReceipt({
    required String transferId,
    required Map<String, dynamic> transferData,
  }) async {
    if (_saving) return;

    // Sent (eggs) by grade from doc
    final sentByGrade =
    _asMap(transferData['goodOutByGrade']).isNotEmpty ? _asMap(transferData['goodOutByGrade']) : _asMap(transferData['goodByGrade']);

    // ✅ Correction : Récupérer les casses envoyées (peut être un int ou un map)
    int sentBrokenTotal = 0;
    final brokenOut = transferData['brokenOut'];
    if (brokenOut is int) {
      sentBrokenTotal = brokenOut;
    } else if (brokenOut is Map) {
      sentBrokenTotal = _asInt(brokenOut['totalBrokenEggs']);
    }

    // Received eggs by grade from CTI inputs
    final receivedByGrade = <String, int>{};
    int receivedGoodTotal = 0;

    for (final g in _grades) {
      final cartons = _parse(_cCartons[g]!);
      final trays = _parse(_cTrays[g]!);
      final isolated = _parse(_cIsolated[g]!);
      final eggs = _ctiToEggs(cartons: cartons, trays: trays, isolated: isolated);
      receivedByGrade[g] = eggs;
      receivedGoodTotal += eggs;
    }

    final receivedBroken =
    _ctiToEggs(cartons: 0, trays: _parse(_brokenTraysCtrl), isolated: _parse(_brokenIsolatedCtrl));

    // Basic validation: cannot be negative
    if (receivedGoodTotal < 0 || receivedBroken < 0) {
      _toast('Valeurs négatives interdites');
      return;
    }

    // Validation: received cannot exceed sent (per grade)
    for (final g in _grades) {
      final sent = _asInt(sentByGrade[g]);
      final rec = receivedByGrade[g] ?? 0;
      if (rec > sent) {
        _toast('Reçu ($g) > Envoyé ($g). Corrige la quantité.');
        return;
      }
    }
    if (receivedBroken > sentBrokenTotal) {
      _toast('Casses reçues > casses envoyées. Corrige la quantité.');
      return;
    }

    // Losses = sent - received
    final lossesByGrade = <String, int>{};
    for (final g in _grades) {
      lossesByGrade[g] = _asInt(sentByGrade[g]) - (receivedByGrade[g] ?? 0);
    }
    final brokenLoss = sentBrokenTotal - receivedBroken;

    setState(() => _saving = true);

    final transferRef = _transferRef(transferId);
    final depotStockRef = _depotStockRef;

    try {
      await _db.runTransaction((tx) async {
        // READS FIRST
        final tSnap = await tx.get(transferRef);
        if (!tSnap.exists) throw Exception("Transfert introuvable");
        final tData = tSnap.data() ?? <String, dynamic>{};

        if ((tData['status'] ?? '') != 'PENDING_RECEIPT') {
          throw Exception("Transfert déjà réceptionné (ou statut invalide)");
        }

        // Ensure depot stock doc exists
        final depotSnap = await tx.get(depotStockRef);

        final now = FieldValue.serverTimestamp();

        if (!depotSnap.exists) {
          tx.set(depotStockRef, {
            'createdAt': now,
            'updatedAt': now,
            'source': 'depot_receipt',
            'depotId': widget.depotId,
            'goodTotalEggs': 0,
            'brokenTotalEggs': 0,
            'eggsByGrade': {for (final g in _grades) g: 0},
          }, SetOptions(merge: true));
        } else {
          tx.set(depotStockRef, {
            'updatedAt': now,
            'source': 'depot_receipt',
            'depotId': widget.depotId,
          }, SetOptions(merge: true));
        }

        // UPDATE depot stock increments
        final Map<String, dynamic> depotUpdates = {
          'updatedAt': now,
          'goodTotalEggs': FieldValue.increment(receivedGoodTotal),
          'brokenTotalEggs': FieldValue.increment(receivedBroken),
        };
        for (final g in _grades) {
          depotUpdates['eggsByGrade.$g'] = FieldValue.increment(receivedByGrade[g] ?? 0);
        }
        tx.update(depotStockRef, depotUpdates);

        // UPDATE transfer status
        tx.update(transferRef, {
          'status': 'RECEIVED',
          'received': true,
          'receivedAt': now,
          'receivedByGrade': receivedByGrade,
          'receivedGoodTotalEggs': receivedGoodTotal,
          'receivedBrokenTotalEggs': receivedBroken,
          'lossesByGrade': lossesByGrade,
          'brokenLoss': brokenLoss,
          'updatedAt': now,
        });
      });

      _toast('Réception enregistrée ✅');
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      _toast('Erreur: $e');
      setState(() => _saving = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _ctiLine(String label, int eggs) {
    final cti = _eggsToCti(eggs);
    return Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
        Text('${cti['cartons']} c / ${cti['trays']} a / ${cti['isolated']} i  (=$eggs)'),
      ],
    );
  }

  Widget _gradeInputsRow(String grade) {
    final c1 = _cCartons[grade]!;
    final c2 = _cTrays[grade]!;
    final c3 = _cIsolated[grade]!;

    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      isDense: true,
    );

    return LayoutBuilder(
      builder: (context, cons) {
        final isNarrow = cons.maxWidth < 520;
        if (isNarrow) {
          return Column(
            children: [
              TextField(controller: c1, keyboardType: TextInputType.number, decoration: deco('Cartons')),
              const SizedBox(height: 10),
              TextField(controller: c2, keyboardType: TextInputType.number, decoration: deco('Alvéoles')),
              const SizedBox(height: 10),
              TextField(controller: c3, keyboardType: TextInputType.number, decoration: deco('Isolés')),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: TextField(controller: c1, keyboardType: TextInputType.number, decoration: deco('Cartons'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: c2, keyboardType: TextInputType.number, decoration: deco('Alvéoles'))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: c3, keyboardType: TextInputType.number, decoration: deco('Isolés'))),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Réception dépôt - ${widget.depotName}'),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _pendingTransfersStream,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Padding(padding: const EdgeInsets.all(16), child: Text('Erreur: ${snap.error}')));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());

          final docs = snap.data!.docs;

          if (_selectedTransferId == null && docs.isNotEmpty) {
            _selectedTransferId = docs.first.id;
            // prefill
            final data = docs.first.data();
            final sentByGrade =
            _asMap(data['goodOutByGrade']).isNotEmpty ? _asMap(data['goodOutByGrade']) : _asMap(data['goodByGrade']);

            // ✅ Récupérer les casses envoyées
            int sentBrokenTotal = 0;
            final brokenOut = data['brokenOut'];
            if (brokenOut is int) {
              sentBrokenTotal = brokenOut;
            } else if (brokenOut is Map) {
              sentBrokenTotal = _asInt(brokenOut['totalBrokenEggs']);
            }

            _prefillReceivedFromSent(sentByGrade, sentBrokenTotal);
          }

          final selectedDoc = (_selectedTransferId == null)
              ? null
              : docs.where((d) => d.id == _selectedTransferId).isNotEmpty
              ? docs.firstWhere((d) => d.id == _selectedTransferId)
              : null;

          final selectedData = selectedDoc?.data() ?? <String, dynamic>{};

          // Sent values
          final sentByGrade =
          _asMap(selectedData['goodOutByGrade']).isNotEmpty ? _asMap(selectedData['goodOutByGrade']) : _asMap(selectedData['goodByGrade']);

          // ✅ Correction : Récupérer les casses envoyées
          int sentBrokenTotal = 0;
          final brokenOut = selectedData['brokenOut'];
          if (brokenOut is int) {
            sentBrokenTotal = brokenOut;
          } else if (brokenOut is Map) {
            sentBrokenTotal = _asInt(brokenOut['totalBrokenEggs']);
          }

          final businessDate = (selectedData['date'] ?? '').toString();
          final dateLabel = businessDate.isNotEmpty
              ? businessDate
              : _fmtDate(selectedData['sentAt']);

          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Transfert à réceptionner', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<String>(
                            initialValue: _selectedTransferId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Sélectionner un transfert',
                              border: OutlineInputBorder(),
                            ),
                            items: docs
                                .map((d) {
                              final dd = d.data();
                              final lblDate = dd['date'] ?? _fmtDate(dd['sentAt']);
                              final shortId = d.id.length > 6 ? d.id.substring(0, 6) : d.id;
                              return DropdownMenuItem<String>(
                                value: d.id,
                                child: Text('$lblDate • $shortId'),
                              );
                            })
                                .toList(),
                            onChanged: (v) {
                              if (v == null) return;
                              setState(() {
                                _selectedTransferId = v;
                                final d = docs.firstWhere((x) => x.id == v).data();
                                final s =
                                _asMap(d['goodOutByGrade']).isNotEmpty ? _asMap(d['goodOutByGrade']) : _asMap(d['goodByGrade']);

                                // ✅ Récupérer les casses pour le pré-remplissage
                                int broken = 0;
                                final b = d['brokenOut'];
                                if (b is int) {
                                  broken = b;
                                } else if (b is Map) {
                                  broken = _asInt(b['totalBrokenEggs']);
                                }

                                _prefillReceivedFromSent(s, broken);
                              });
                            },
                          ),
                          const SizedBox(height: 10),
                          if (selectedDoc == null)
                            const Text('Aucun transfert sélectionné.')
                          else
                            Wrap(
                              spacing: 12,
                              runSpacing: 6,
                              children: [
                                _kv('ID', selectedDoc.id),
                                _kv('Date', dateLabel),
                                _kv('Statut', '${selectedData['status'] ?? ''}'),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Envoyé', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 10),
                          for (final g in _grades) _ctiLine(g, _asInt(sentByGrade[g])),
                          const Divider(height: 22),
                          _ctiLine('Casses', sentBrokenTotal),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Reçu (modifiable)', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 10),
                          for (final g in _grades) ...[
                            Text(g, style: const TextStyle(fontWeight: FontWeight.w800)),
                            const SizedBox(height: 8),
                            _gradeInputsRow(g),
                            const SizedBox(height: 14),
                            const Divider(height: 14),
                            const SizedBox(height: 8),
                          ],
                          const Text('Casses reçues (sans calibre)', style: TextStyle(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 8),
                          LayoutBuilder(
                            builder: (context, cons) {
                              final isNarrow = cons.maxWidth < 520;
                              InputDecoration deco(String label) => InputDecoration(
                                labelText: label,
                                border: const OutlineInputBorder(),
                                isDense: true,
                              );
                              if (isNarrow) {
                                return Column(
                                  children: [
                                    TextField(
                                      controller: _brokenTraysCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: deco('Alvéoles cassées'),
                                    ),
                                    const SizedBox(height: 10),
                                    TextField(
                                      controller: _brokenIsolatedCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: deco('Isolés cassés'),
                                    ),
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _brokenTraysCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: deco('Alvéoles cassées'),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextField(
                                      controller: _brokenIsolatedCtrl,
                                      keyboardType: TextInputType.number,
                                      decoration: deco('Isolés cassés'),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 12),

                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      icon: _saving
                          ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.check_circle),
                      label: Text(_saving ? 'Enregistrement...' : 'Enregistrer la réception'),
                      onPressed: (selectedDoc == null || _saving)
                          ? null
                          : () => _saveReceipt(transferId: selectedDoc.id, transferData: selectedData),
                    ),
                  ),

                  const SizedBox(height: 16),

                  if (docs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'Aucun transfert en attente de réception pour ce dépôt.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}