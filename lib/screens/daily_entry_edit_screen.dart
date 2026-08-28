import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/building.dart';
import '../services/item_service.dart';
import '../services/egg_stock_sync_service.dart';

class DailyEntryEditScreen extends StatefulWidget {
  final String farmId;
  final Building building;
  final String dailyEntryDocId;
  final String dateIso;

  const DailyEntryEditScreen({
    super.key,
    required this.farmId,
    required this.building,
    required this.dailyEntryDocId,
    required this.dateIso,
  });

  @override
  State<DailyEntryEditScreen> createState() => _DailyEntryEditScreenState();
}

class _VetItemLine {
  String? itemId;
  final TextEditingController qtyCtrl = TextEditingController(text: '0');
  final TextEditingController unitCtrl = TextEditingController(text: 'unité');

  void dispose() {
    qtyCtrl.dispose();
    unitCtrl.dispose();
  }
}

class _DailyEntryEditScreenState extends State<DailyEntryEditScreen> {
  final _db = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;

  bool _saving = false;
  String? _message;

  // --- Production (bons œufs) : alvéoles + isolés
  final Map<String, TextEditingController> _alvCtrls = {
    'SMALL': TextEditingController(),
    'MEDIUM': TextEditingController(),
    'LARGE': TextEditingController(),
    'XL': TextEditingController(),
  };
  final Map<String, TextEditingController> _isoCtrls = {
    'SMALL': TextEditingController(),
    'MEDIUM': TextEditingController(),
    'LARGE': TextEditingController(),
    'XL': TextEditingController(),
  };

  // --- Casses : alvéoles + isolés
  final _brokenAlvCtrl = TextEditingController(text: "0");
  final _brokenIsoCtrl = TextEditingController(text: "0");
  final _brokenNoteCtrl = TextEditingController();

  // --- Eau
  String _waterMode = 'MANUAL';
  final _waterLitersCtrl = TextEditingController(text: "0");
  final _waterNoteCtrl = TextEditingController();

  // --- Mortalité
  final _mortQtyCtrl = TextEditingController(text: "0");
  final _mortCauseCtrl = TextEditingController();
  final _mortNoteCtrl = TextEditingController();

  // --- Aliments
  String? _selectedFeedItemId;
  final _feedBagsCtrl = TextEditingController(text: "0");

  // --- Alvéoles
  String? _selectedTrayItemId;
  final _trayCartonsCtrl = TextEditingController(text: "0");
  final _trayTraysCtrl = TextEditingController(text: "0");

  // --- Véto (multi-produits)
  bool _noVet = true;
  final List<_VetItemLine> _vetItemLines = [];
  final _vetNoteCtrl = TextEditingController();

  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _vetItemLines.add(_VetItemLine());
  }

  @override
  void dispose() {
    // Disposer les contrôleurs de production
    for (final c in _alvCtrls.values) {
      c.dispose();
    }
    for (final c in _isoCtrls.values) {
      c.dispose();
    }

    // Disposer les contrôleurs de casses
    _brokenAlvCtrl.dispose();
    _brokenIsoCtrl.dispose();
    _brokenNoteCtrl.dispose();

    // Disposer les contrôleurs d'eau
    _waterLitersCtrl.dispose();
    _waterNoteCtrl.dispose();

    // Disposer les contrôleurs de mortalité
    _mortQtyCtrl.dispose();
    _mortCauseCtrl.dispose();
    _mortNoteCtrl.dispose();

    // Disposer les contrôleurs d'aliments
    _feedBagsCtrl.dispose();

    // Disposer les contrôleurs d'alvéoles
    _trayCartonsCtrl.dispose();
    _trayTraysCtrl.dispose();

    // Disposer les contrôleurs vétérinaires
    for (final line in _vetItemLines) {
      line.dispose();
    }
    _vetNoteCtrl.dispose();

    super.dispose();
  }

  int _parseInt(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  bool _validateIsolated0to29(int v) => v >= 0 && v <= 29;

  Map<String, dynamic> _getMap(Map<String, dynamic> m, String key) {
    final v = m[key];
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    return <String, dynamic>{};
  }

  int _getInt(Map<String, dynamic> m, String key, [int def = 0]) {
    final v = m[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return def;
  }

  String _getStr(Map<String, dynamic> m, String key, [String def = ""]) {
    final v = m[key];
    if (v == null) return def;
    return v.toString();
  }

  void _setEggsToCtrls(String grade, int eggs) {
    final alv = eggs ~/ 30;
    final iso = eggs % 30;
    _alvCtrls[grade]!.text = alv.toString();
    _isoCtrls[grade]!.text = iso.toString();
  }

  int _eggsForGrade(String grade) {
    final alv = _parseInt(_alvCtrls[grade]!);
    final iso = _parseInt(_isoCtrls[grade]!);
    return (alv * 30) + iso;
  }

  Map<String, int> _newEggsByGrade() {
    return {
      'SMALL': _eggsForGrade('SMALL'),
      'MEDIUM': _eggsForGrade('MEDIUM'),
      'LARGE': _eggsForGrade('LARGE'),
      'XL': _eggsForGrade('XL'),
    };
  }

  int _sumEggs(Map<String, int> eggsByGrade) {
    int t = 0;
    for (final v in eggsByGrade.values) {
      t += v;
    }
    return t;
  }

  void _initFromDoc(Map<String, dynamic> entry) {
    if (_initialized) return;

    // Structure principale - eggs (production et casses)
    final eggs = _getMap(entry, 'eggs');
    final goodByGrade = _getMap(eggs, 'goodByGrade');

    // Bons œufs par calibre
    _setEggsToCtrls('SMALL', _getInt(goodByGrade, 'SMALL', 0));
    _setEggsToCtrls('MEDIUM', _getInt(goodByGrade, 'MEDIUM', 0));
    _setEggsToCtrls('LARGE', _getInt(goodByGrade, 'LARGE', 0));
    _setEggsToCtrls('XL', _getInt(goodByGrade, 'XL', 0));

    // Casses (total en œufs -> conversion en alvéoles + isolés)
    final brokenTotal = _getInt(eggs, 'brokenTotalEggs', 0);
    _brokenAlvCtrl.text = (brokenTotal ~/ 30).toString();
    _brokenIsoCtrl.text = (brokenTotal % 30).toString();
    _brokenNoteCtrl.text = _getStr(entry, 'brokenNote', "");

    // Eau
    final water = _getMap(entry, 'water');
    _waterMode = _getStr(water, 'mode', 'MANUAL');
    _waterLitersCtrl.text = _getInt(water, 'liters', 0).toString();
    _waterNoteCtrl.text = _getStr(water, 'note', "");

    // Aliments (feed)
    final feed = _getMap(entry, 'feed');
    if (feed.isNotEmpty) {
      _feedBagsCtrl.text = _getInt(feed, 'bags50', 0).toString();
      final feedId = _getStr(feed, 'feedItemId', '');
      _selectedFeedItemId = feedId.isEmpty ? null : feedId;
    }

    // Alvéoles (traysUsage)
    final trays = _getMap(entry, 'traysUsage');
    if (trays.isNotEmpty) {
      _trayCartonsCtrl.text = _getInt(trays, 'cartons', 0).toString();
      _trayTraysCtrl.text = _getInt(trays, 'trays', 0).toString();
      final trayId = _getStr(trays, 'itemId', '');
      _selectedTrayItemId = trayId.isEmpty ? null : trayId;
    }

    // Mortalité
    final mort = _getMap(entry, 'mortality');
    _mortQtyCtrl.text = _getInt(mort, 'qty', 0).toString();
    _mortCauseCtrl.text = _getStr(mort, 'cause', "");
    _mortNoteCtrl.text = _getStr(mort, 'note', "");

    // Vétérinaire (multi-produits)
    final vet = _getMap(entry, 'vet');
    if (vet.isEmpty || vet['none'] == true) {
      _noVet = true;
      _vetItemLines.clear();
      _vetItemLines.add(_VetItemLine());
      _vetNoteCtrl.text = "";
    } else {
      _noVet = false;
      _vetItemLines.clear();

      if (vet['items'] != null && vet['items'] is List) {
        final items = vet['items'] as List;
        for (final item in items) {
          if (item is Map<String, dynamic>) {
            final line = _VetItemLine();
            final itemId = _getStr(item, 'itemId', '');
            line.itemId = itemId.isEmpty ? null : itemId;
            line.qtyCtrl.text = _getInt(item, 'qtyUsed', 0).toString();
            line.unitCtrl.text = _getStr(item, 'unitLabel', 'unité');
            _vetItemLines.add(line);
          }
        }
      }

      _vetNoteCtrl.text = _getStr(vet, 'note', "");
    }

    _initialized = true;
  }

  void _validateInputs() {
    // isolés 0..29
    for (final g in ['SMALL', 'MEDIUM', 'LARGE', 'XL']) {
      final iso = _parseInt(_isoCtrls[g]!);
      if (!_validateIsolated0to29(iso)) {
        throw Exception("Œufs isolés (${_gradeFr(g)}) doit être entre 0 et 29.");
      }
      final alv = _parseInt(_alvCtrls[g]!);
      if (alv < 0) throw Exception("Alvéoles (${_gradeFr(g)}) négatives interdites.");
    }

    final bAlv = _parseInt(_brokenAlvCtrl);
    final bIso = _parseInt(_brokenIsoCtrl);
    if (bAlv < 0 || bIso < 0) throw Exception("Casses : valeurs négatives interdites.");
    if (!_validateIsolated0to29(bIso)) {
      throw Exception("Casses : œufs isolés doit être entre 0 et 29.");
    }

    final waterL = _parseInt(_waterLitersCtrl);
    if (waterL < 0) throw Exception("Eau : litres négatifs interdits.");

    final mortQty = _parseInt(_mortQtyCtrl);
    if (mortQty < 0) throw Exception("Mortalité : quantité négative interdite.");

    if (!_noVet) {
      for (final line in _vetItemLines) {
        final qty = _parseInt(line.qtyCtrl);
        if (qty < 0) throw Exception("Véto : quantité négative interdite.");
        if ((line.itemId ?? '').trim().isEmpty && qty > 0) {
          throw Exception("Véto : produit obligatoire si quantité > 0.");
        }
      }
    }
  }

  String _gradeFr(String g) {
    switch (g) {
      case 'SMALL':
        return "Petit calibre";
      case 'MEDIUM':
        return "Moyen calibre";
      case 'LARGE':
        return "Gros calibre";
      case 'XL':
        return "Très gros calibre";
      default:
        return g;
    }
  }

  Future<void> _saveCorrection(DocumentSnapshot<Map<String, dynamic>> entrySnap) async {
    setState(() {
      _saving = true;
      _message = null;
    });

    try {
      _validateInputs();

      final entryRef = _db
          .collection('farms')
          .doc(widget.farmId)
          .collection('daily_entries')
          .doc(widget.dailyEntryDocId);

      final buildingStockRef = _db
          .collection('farms')
          .doc(widget.farmId)
          .collection('stocks_eggs')
          .doc("BUILDING_${widget.building.id}");

      final adjRef = _db
          .collection('farms')
          .doc(widget.farmId)
          .collection('daily_entry_adjustments')
          .doc();

      final user = _auth.currentUser;

      // Nouvelle saisie avec conversion explicite en int
      final newEggsByGrade = _newEggsByGrade();
      final newGoodTotal = _sumEggs(newEggsByGrade).toInt();

      final newBrokenAlv = _parseInt(_brokenAlvCtrl).toInt();
      final newBrokenIso = _parseInt(_brokenIsoCtrl).toInt();
      final newBrokenTotal = ((newBrokenAlv * 30) + newBrokenIso).toInt();

      final newWater = {
        'mode': _waterMode,
        'liters': _parseInt(_waterLitersCtrl).toInt(),
        'note': _waterNoteCtrl.text.trim().isEmpty ? null : _waterNoteCtrl.text.trim(),
        'savedAt': FieldValue.serverTimestamp(),
      };

      final newMortality = {
        'qty': _parseInt(_mortQtyCtrl).toInt(),
        'cause': _mortCauseCtrl.text.trim().isEmpty ? null : _mortCauseCtrl.text.trim(),
        'note': _mortNoteCtrl.text.trim().isEmpty ? null : _mortNoteCtrl.text.trim(),
        'savedAt': FieldValue.serverTimestamp(),
      };

      final newFeed = _feedBagsCtrl.text.trim().isEmpty || _parseInt(_feedBagsCtrl) == 0
          ? FieldValue.delete()
          : {
        'feedItemId': _selectedFeedItemId,
        'bags50': _parseInt(_feedBagsCtrl).toInt(),
        'savedAt': FieldValue.serverTimestamp(),
      };

      final newTrays = (_trayCartonsCtrl.text.trim().isEmpty ||
          _trayTraysCtrl.text.trim().isEmpty ||
          (_parseInt(_trayCartonsCtrl) == 0 && _parseInt(_trayTraysCtrl) == 0))
          ? FieldValue.delete()
          : {
        'itemId': _selectedTrayItemId,
        'cartons': _parseInt(_trayCartonsCtrl).toInt(),
        'trays': _parseInt(_trayTraysCtrl).toInt(),
        'qtyTrays': ((_parseInt(_trayCartonsCtrl) * 12) + _parseInt(_trayTraysCtrl)).toInt(),
        'savedAt': FieldValue.serverTimestamp(),
      };

      final List<Map<String, dynamic>> vetItems = [];
      if (!_noVet) {
        for (final line in _vetItemLines) {
          final qty = _parseInt(line.qtyCtrl).toInt();
          if (qty > 0 && line.itemId != null && line.itemId!.isNotEmpty) {
            vetItems.add({
              'itemId': line.itemId,
              'qtyUsed': qty,
              'unitLabel': line.unitCtrl.text.trim().isEmpty ? 'unité' : line.unitCtrl.text.trim(),
            });
          }
        }
      }

      final newVet = _noVet || vetItems.isEmpty
          ? {'none': true, 'savedAt': FieldValue.serverTimestamp()}
          : {
        'none': false,
        'items': vetItems,
        'note': _vetNoteCtrl.text.trim().isEmpty ? null : _vetNoteCtrl.text.trim(),
        'savedAt': FieldValue.serverTimestamp(),
      };

      await _db.runTransaction((tx) async {
        // READS FIRST
        final freshEntrySnap = await tx.get(entryRef);
        if (!freshEntrySnap.exists) {
          throw Exception("Le rapport agrégé n'existe pas (daily_entries).");
        }
        final freshStockSnap = await tx.get(buildingStockRef);

        final before = freshEntrySnap.data() ?? <String, dynamic>{};
        final beforeEggs = _getMap(before, 'eggs');
        final beforeGoodByGrade = _getMap(beforeEggs, 'goodByGrade');

        // Anciennes valeurs avec conversion explicite en int
        final beforeEggsByGrade = <String, int>{
          'SMALL': _getInt(beforeGoodByGrade, 'SMALL', 0).toInt(),
          'MEDIUM': _getInt(beforeGoodByGrade, 'MEDIUM', 0).toInt(),
          'LARGE': _getInt(beforeGoodByGrade, 'LARGE', 0).toInt(),
          'XL': _getInt(beforeGoodByGrade, 'XL', 0).toInt(),
        };
        final beforeGoodTotal = _sumEggs(beforeEggsByGrade).toInt();
        final beforeBrokenTotal = _getInt(beforeEggs, 'brokenTotalEggs', 0).toInt();

        // DELTAS avec conversion explicite
        final deltaGoodTotal = (newGoodTotal - beforeGoodTotal).toInt();
        final deltaBrokenTotal = (newBrokenTotal - beforeBrokenTotal).toInt();

        // Stock snapshot du bâtiment
        final stock = freshStockSnap.data() ?? <String, dynamic>{};
        final stockEggsByGradeRaw = (stock['eggsByGrade'] is Map)
            ? Map<String, dynamic>.from(stock['eggsByGrade'] as Map)
            : <String, dynamic>{};

        final currentStockByGrade = <String, int>{
          'SMALL': _getInt(stockEggsByGradeRaw, 'SMALL', 0).toInt(),
          'MEDIUM': _getInt(stockEggsByGradeRaw, 'MEDIUM', 0).toInt(),
          'LARGE': _getInt(stockEggsByGradeRaw, 'LARGE', 0).toInt(),
          'XL': _getInt(stockEggsByGradeRaw, 'XL', 0).toInt(),
        };

        // Calcul des deltas par grade
        final deltaByGrade = <String, int>{};
        for (final g in ['SMALL', 'MEDIUM', 'LARGE', 'XL']) {
          final delta = ((newEggsByGrade[g] ?? 0) - (beforeEggsByGrade[g] ?? 0)).toInt();
          deltaByGrade[g] = delta;

          // Vérification que le stock ne deviendra pas négatif
          final newStock = (currentStockByGrade[g] ?? 0) + delta;
          if (newStock < 0) {
            throw Exception("Correction invalide: stock négatif sur $g.");
          }
        }

        print('📊 CORRECTION - DELTAS calculés:');
        print('   - SMALL: ${deltaByGrade['SMALL']} (${deltaByGrade['SMALL']?.runtimeType})');
        print('   - MEDIUM: ${deltaByGrade['MEDIUM']} (${deltaByGrade['MEDIUM']?.runtimeType})');
        print('   - LARGE: ${deltaByGrade['LARGE']} (${deltaByGrade['LARGE']?.runtimeType})');
        print('   - XL: ${deltaByGrade['XL']} (${deltaByGrade['XL']?.runtimeType})');
        print('   - BONS: $deltaGoodTotal (${deltaGoodTotal.runtimeType})');
        print('   - CASSES: $deltaBrokenTotal (${deltaBrokenTotal.runtimeType})');

        // WRITES - Mise à jour du BUILDING
        final updateEntry = <String, dynamic>{
          'date': widget.dateIso,
          'buildingId': widget.building.id,
          'eggs': {
            'goodByGrade': newEggsByGrade,
            'brokenTotalEggs': newBrokenTotal,
            'savedAt': FieldValue.serverTimestamp(),
          },
          'water': newWater,
          'mortality': newMortality,
          'feed': newFeed,
          'traysUsage': newTrays,
          'vet': newVet,
          'updatedAt': FieldValue.serverTimestamp(),
          'source': 'adjustment',
        };

        tx.set(entryRef, updateEntry, SetOptions(merge: true));

        // ✅ Mise à jour du stock du bâtiment avec incréments (même logique que daily_entry_screen)
        final Map<String, dynamic> stockUpdate = {
          'updatedAt': FieldValue.serverTimestamp(),
        };

        // Incrémenter tous les champs (même avec delta=0, ça ne fait rien)
        stockUpdate['eggsByGrade.SMALL'] = FieldValue.increment(deltaByGrade['SMALL']!);
        stockUpdate['eggsByGrade.MEDIUM'] = FieldValue.increment(deltaByGrade['MEDIUM']!);
        stockUpdate['eggsByGrade.LARGE'] = FieldValue.increment(deltaByGrade['LARGE']!);
        stockUpdate['eggsByGrade.XL'] = FieldValue.increment(deltaByGrade['XL']!);
        stockUpdate['brokenTotalEggs'] = FieldValue.increment(deltaBrokenTotal);

        if (!freshStockSnap.exists) {
          // Le document n'existe pas, le créer
          tx.set(buildingStockRef, {
            'eggsByGrade': {
              'SMALL': deltaByGrade['SMALL']! > 0 ? deltaByGrade['SMALL']! : 0,
              'MEDIUM': deltaByGrade['MEDIUM']! > 0 ? deltaByGrade['MEDIUM']! : 0,
              'LARGE': deltaByGrade['LARGE']! > 0 ? deltaByGrade['LARGE']! : 0,
              'XL': deltaByGrade['XL']! > 0 ? deltaByGrade['XL']! : 0,
            },
            'brokenTotalEggs': deltaBrokenTotal > 0 ? deltaBrokenTotal : 0,
            'updatedAt': FieldValue.serverTimestamp(),
            'source': 'adjustment',
            'buildingId': widget.building.id,
          });
        } else {
          // Mettre à jour avec les incréments
          tx.update(buildingStockRef, stockUpdate);
        }

        // ⚠️ NE PAS METTRE À JOUR FARM_GLOBAL ICI
        // La synchronisation se fera via le service après la transaction

        // Audit / traçabilité
        tx.set(adjRef, {
          'date': widget.dateIso,
          'buildingId': widget.building.id,
          'dailyEntryId': widget.dailyEntryDocId,
          'createdAt': FieldValue.serverTimestamp(),
          'user': {
            'uid': user?.uid,
            'email': user?.email,
          },
          'before': {
            'eggs': beforeEggs,
            'water': _getMap(before, 'water'),
            'mortality': _getMap(before, 'mortality'),
            'feed': _getMap(before, 'feed'),
            'traysUsage': _getMap(before, 'traysUsage'),
            'vet': _getMap(before, 'vet'),
          },
          'after': {
            'eggs': {
              'goodByGrade': newEggsByGrade,
              'brokenTotalEggs': newBrokenTotal,
            },
            'water': newWater,
            'mortality': newMortality,
            'feed': newFeed,
            'traysUsage': newTrays,
            'vet': newVet,
          },
          'delta': {
            'goodTotalEggs': deltaGoodTotal,
            'brokenTotalEggs': deltaBrokenTotal,
            'goodByGrade': deltaByGrade,
          },
        });
      });

      if (mounted) {
        setState(() => _message = "Correction enregistrée ✅");

        // ✅ SYNCHRONISATION AUTOMATIQUE
        final result = await EggStockSyncService.syncFarmGlobal();

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(result['success'] == true
                  ? '✅ Correction et synchronisation effectuées'
                  : '⚠️ Correction OK mais erreur sync: ${result['error']}'),
              backgroundColor: result['success'] == true ? Colors.green : Colors.orange,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      }

      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _message = "Erreur : ${e.toString()}");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _gradeRow(String label, String grade) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _alvCtrls[grade],
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Alvéoles',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _isoCtrls[grade],
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Œufs isolés (0..29)',
                  border: OutlineInputBorder(),
                ),
                enabled: !_saving,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Widget _vetLineRow(int index) {
    final line = _vetItemLines[index];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _db
                      .collection('farms')
                      .doc(widget.farmId)
                      .collection('items')
                      .where('active', isEqualTo: true)
                      .snapshots(),
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const SizedBox(
                        height: 56,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }

                    final items = snap.data!.docs;

                    return DropdownButtonFormField<String>(
                      value: line.itemId,
                      hint: const Text('Sélectionner un produit'),
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('-- Aucun --'),
                        ),
                        ...items.map((doc) {
                          final data = doc.data();
                          final name = data['name']?.toString() ?? doc.id;
                          return DropdownMenuItem(
                            value: doc.id,
                            child: Text(name),
                          );
                        }),
                      ],
                      onChanged: !_saving ? (value) {
                        setState(() {
                          line.itemId = value;
                        });
                      } : null,
                      decoration: const InputDecoration(
                        labelText: 'Produit',
                        border: OutlineInputBorder(),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 80,
                child: TextField(
                  controller: line.qtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Qté',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 80,
                child: TextField(
                  controller: line.unitCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Unité',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
              ),
              if (_vetItemLines.length > 1)
                IconButton(
                  icon: const Icon(Icons.remove_circle_outline, color: Colors.red),
                  onPressed: !_saving ? () {
                    setState(() {
                      final removed = _vetItemLines.removeAt(index);
                      removed.dispose();
                    });
                  } : null,
                ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entryRef = _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('daily_entries')
        .doc(widget.dailyEntryDocId);

    return Scaffold(
      appBar: AppBar(
        title: Text("Modifier – ${widget.dateIso}"),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: entryRef.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(
              child: Text(
                "Erreur: ${snap.error}",
                style: const TextStyle(color: Colors.red),
              ),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snap.data!.exists) {
            return const Center(child: Text("Rapport introuvable"));
          }

          final entry = snap.data!.data() ?? <String, dynamic>{};

          // init une seule fois
          if (!_initialized) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) setState(() => _initFromDoc(entry));
            });
          }

          final msg = _message;

          return Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              children: [
                Text(
                  "Bâtiment : ${widget.building.name}",
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text("Date : ${widget.dateIso}"),
                const Divider(height: 24),

                // PONTE
                Text("Ponte (bons œufs)", style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                _gradeRow("Petit calibre", 'SMALL'),
                _gradeRow("Moyen calibre", 'MEDIUM'),
                _gradeRow("Gros calibre", 'LARGE'),
                _gradeRow("Très gros calibre", 'XL'),

                const Divider(height: 24),

                // CASSES
                Text("Casses (collecte bâtiment)", style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _brokenAlvCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Alvéoles cassées',
                          border: OutlineInputBorder(),
                        ),
                        enabled: !_saving,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _brokenIsoCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Œufs isolés (0..29)',
                          border: OutlineInputBorder(),
                        ),
                        enabled: !_saving,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _brokenNoteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Note (optionnel)',
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),

                const Divider(height: 24),

                // EAU
                Text("Eau", style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Text("Manuel"),
                          Radio<String>(
                            value: 'MANUAL',
                            groupValue: _waterMode,
                            onChanged: _saving ? null : (value) {
                              setState(() {
                                _waterMode = value!;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          const Text("Estimé"),
                          Radio<String>(
                            value: 'ESTIMATE',
                            groupValue: _waterMode,
                            onChanged: _saving ? null : (value) {
                              setState(() {
                                _waterMode = value!;
                              });
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _waterLitersCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: "Litres",
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _waterNoteCtrl,
                  decoration: const InputDecoration(
                    labelText: "Note eau (optionnel)",
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),

                const Divider(height: 24),

                // ALIMENTS
                Text("Aliments", style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _db
                      .collection('farms')
                      .doc(widget.farmId)
                      .collection('items')
                      .where('active', isEqualTo: true)
                      .snapshots(),
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const SizedBox(
                        height: 56,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }

                    final items = snap.data!.docs.where((doc) {
                      final data = doc.data();
                      final type = (data['type'] ?? '').toString().toUpperCase();
                      final category = (data['category'] ?? '').toString().toUpperCase();
                      return type.contains('FEED') || category.contains('FEED') ||
                          type.contains('ALIMENT') || category.contains('ALIMENT');
                    }).toList();

                    return DropdownButtonFormField<String>(
                      value: _selectedFeedItemId,
                      hint: const Text('Sélectionner un aliment'),
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('-- Aucun --'),
                        ),
                        ...items.map((doc) {
                          final data = doc.data();
                          final name = data['name']?.toString() ?? doc.id;
                          return DropdownMenuItem(
                            value: doc.id,
                            child: Text(name),
                          );
                        }),
                      ],
                      onChanged: !_saving ? (value) {
                        setState(() {
                          _selectedFeedItemId = value;
                        });
                      } : null,
                      decoration: const InputDecoration(
                        labelText: 'Type d\'aliment',
                        border: OutlineInputBorder(),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _feedBagsCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: "Nombre de sacs",
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),

                const Divider(height: 24),

                // ALVÉOLES
                Text("Alvéoles", style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                  stream: _db
                      .collection('farms')
                      .doc(widget.farmId)
                      .collection('items')
                      .where('active', isEqualTo: true)
                      .snapshots(),
                  builder: (context, snap) {
                    if (!snap.hasData) {
                      return const SizedBox(
                        height: 56,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }

                    final items = snap.data!.docs.where((doc) {
                      final data = doc.data();
                      final name = (data['name'] ?? '').toString().toUpperCase();
                      final type = (data['type'] ?? '').toString().toUpperCase();
                      final category = (data['category'] ?? '').toString().toUpperCase();
                      return name.contains('ALV') || type.contains('ALV') ||
                          category.contains('ALV') || name.contains('TRAY');
                    }).toList();

                    return DropdownButtonFormField<String>(
                      value: _selectedTrayItemId,
                      hint: const Text('Type d\'alvéole'),
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem(
                          value: null,
                          child: Text('-- Aucun --'),
                        ),
                        ...items.map((doc) {
                          final data = doc.data();
                          final name = data['name']?.toString() ?? doc.id;
                          return DropdownMenuItem(
                            value: doc.id,
                            child: Text(name),
                          );
                        }),
                      ],
                      onChanged: !_saving ? (value) {
                        setState(() {
                          _selectedTrayItemId = value;
                        });
                      } : null,
                      decoration: const InputDecoration(
                        labelText: 'Type d\'alvéole',
                        border: OutlineInputBorder(),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _trayCartonsCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Cartons (12 alvéoles)',
                          border: OutlineInputBorder(),
                        ),
                        enabled: !_saving,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _trayTraysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Alvéoles unitaires',
                          border: OutlineInputBorder(),
                        ),
                        enabled: !_saving,
                      ),
                    ),
                  ],
                ),

                const Divider(height: 24),

                // MORTALITÉ
                Text("Mortalité", style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                TextField(
                  controller: _mortQtyCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: "Quantité",
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _mortCauseCtrl,
                  decoration: const InputDecoration(
                    labelText: "Cause (optionnel)",
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _mortNoteCtrl,
                  decoration: const InputDecoration(
                    labelText: "Note (optionnel)",
                    border: OutlineInputBorder(),
                  ),
                  enabled: !_saving,
                ),

                const Divider(height: 24),

                // VÉTO
                Text("Produits vétérinaires", style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 10),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _noVet,
                  onChanged: _saving
                      ? null
                      : (v) {
                    setState(() {
                      _noVet = v ?? true;
                      if (_noVet) {
                        _vetItemLines.clear();
                        _vetItemLines.add(_VetItemLine());
                        _vetNoteCtrl.clear();
                      }
                    });
                  },
                  title: const Text("Aucun traitement vétérinaire"),
                ),
                const SizedBox(height: 10),
                if (!_noVet) ...[
                  ...List.generate(_vetItemLines.length, (index) => _vetLineRow(index)),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: !_saving ? () {
                        setState(() {
                          _vetItemLines.add(_VetItemLine());
                        });
                      } : null,
                      icon: const Icon(Icons.add),
                      label: const Text("Ajouter un produit"),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _vetNoteCtrl,
                    decoration: const InputDecoration(
                      labelText: "Note globale (optionnel)",
                      border: OutlineInputBorder(),
                    ),
                    enabled: !_saving,
                  ),
                ],

                const SizedBox(height: 18),

                FilledButton.icon(
                  onPressed: _saving ? null : () => _saveCorrection(snap.data!),
                  icon: _saving
                      ? const SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                      : const Icon(Icons.save),
                  label: Text(_saving ? "Enregistrement..." : "Enregistrer la correction"),
                ),

                const SizedBox(height: 12),
                if (msg != null)
                  Text(
                    msg,
                    style: TextStyle(
                      color: msg.startsWith("Erreur") ? Colors.red : Colors.green,
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}