import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/building.dart';
import '../services/active_lot_service.dart';
import '../services/egg_stock_sync_service.dart';

class DailyEntryScreen extends StatefulWidget {
  final Building building;

  const DailyEntryScreen({super.key, required this.building});

  @override
  State<DailyEntryScreen> createState() => _DailyEntryScreenState();
}

class _DailyEntryScreenState extends State<DailyEntryScreen> {
  static const String _farmId = 'farm_nkoteng';

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  DateTime _date = DateTime.now();

  // Eggs by grade: SMALL/MEDIUM/LARGE/XL
  final _smallTraysCtrl = TextEditingController(text: '0');
  final _smallIsolatedCtrl = TextEditingController(text: '');
  final _mediumTraysCtrl = TextEditingController(text: '0');
  final _mediumIsolatedCtrl = TextEditingController(text: '');
  final _largeTraysCtrl = TextEditingController(text: '0');
  final _largeIsolatedCtrl = TextEditingController(text: '');
  final _xlTraysCtrl = TextEditingController(text: '0');
  final _xlIsolatedCtrl = TextEditingController(text: '');

  // broken eggs
  final _brokenTraysCtrl = TextEditingController(text: '0');
  final _brokenIsolatedCtrl = TextEditingController(text: '');

  // feed
  String? _selectedFeedItemId;
  String? _feedUnit;
  final _feedBagsCtrl = TextEditingController(text: '0');

  static const double _defaultFeedKgPerBirdPerDay = 0.12;
  double? _feedEstimatedKg;
  int? _feedStockOnHand;

  // trays
  String? _selectedTrayItemId;
  final _trayCartonsCtrl = TextEditingController(text: '0');
  final _trayTraysCtrl = TextEditingController(text: '0');
  int? _trayStockOnHand;

  // water
  String _waterMode = 'MANUAL';
  final _waterLitersCtrl = TextEditingController(text: '0');
  final _waterNoteCtrl = TextEditingController();

  // vet
  bool _noVetTreatment = true;
  final _vetNoteCtrl = TextEditingController();
  final List<_VetLine> _vetLines = [];
  List<_VetItem> _vetItems = const [];
  List<_VetItem> _feedItems = const [];
  List<_VetItem> _trayItems = const [];
  bool _loadingVetItems = false;

  // mortality
  final _mortalityQtyCtrl = TextEditingController(text: '0');
  final _mortalityCauseCtrl = TextEditingController();
  final _mortalityNoteCtrl = TextEditingController();

  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _vetLines.add(_VetLine());
    _loadVetItems();
  }

  @override
  void dispose() {
    _smallTraysCtrl.dispose();
    _smallIsolatedCtrl.dispose();
    _mediumTraysCtrl.dispose();
    _mediumIsolatedCtrl.dispose();
    _largeTraysCtrl.dispose();
    _largeIsolatedCtrl.dispose();
    _xlTraysCtrl.dispose();
    _xlIsolatedCtrl.dispose();

    _brokenTraysCtrl.dispose();
    _brokenIsolatedCtrl.dispose();

    _feedBagsCtrl.dispose();
    _trayCartonsCtrl.dispose();
    _trayTraysCtrl.dispose();

    _waterLitersCtrl.dispose();
    _waterNoteCtrl.dispose();

    _vetNoteCtrl.dispose();
    for (final l in _vetLines) {
      l.dispose();
    }

    _mortalityQtyCtrl.dispose();
    _mortalityCauseCtrl.dispose();
    _mortalityNoteCtrl.dispose();

    super.dispose();
  }

  // =========================
  // Helpers de base
  // =========================
  String _dateIso(DateTime d) {
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year}-$m-$day';
  }

  int _parseInt(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  int _traysToEggs(int trays) => trays * 30;

  int _isolatedEggs(TextEditingController c) {
    final t = c.text.trim();
    if (t.isEmpty) return 0;
    return int.tryParse(t) ?? 0;
  }

  int _asInt(dynamic v) => (v is num) ? v.toInt() : int.tryParse('${v ?? 0}') ?? 0;
  String _asStr(dynamic v) => (v ?? '').toString();

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  bool _truthy(dynamic v) => v == true;

  bool _isFeedItem(Map<String, dynamic> d) {
    final type = (_asStr(d['type'])).toUpperCase();
    final category = (_asStr(d['category'])).toUpperCase();
    final kind = (_asStr(d['kind'])).toUpperCase();
    return _truthy(d['isFeed']) ||
        type == 'FEED' ||
        category == 'FEED' ||
        kind == 'FEED' ||
        type == 'ALIMENT' ||
        category == 'ALIMENT' ||
        kind == 'ALIMENT';
  }

  bool _isTrayItem(Map<String, dynamic> d) {
    final type = _asStr(d['type']).toUpperCase();
    final category = _asStr(d['category']).toUpperCase();
    final kind = _asStr(d['kind']).toUpperCase();
    final name = _asStr(d['name']).toUpperCase();
    bool has(String s) => s.contains('ALV') || s.contains('TRAY') || s.contains('ALVEOLE');
    return _truthy(d['isTray']) || has(type) || has(category) || has(kind) || has(name);
  }

  int _activeSubjectsFromStock(Map<String, dynamic> d) {
    if (d.containsKey('totalOnHand')) {
      final val = _asInt(d['totalOnHand']);
      if (val > 0) return val;
    }
    if (d.containsKey('activeSubjects')) {
      final val = _asInt(d['activeSubjects']);
      if (val > 0) return val;
    }
    if (d.containsKey('activeCount')) {
      final val = _asInt(d['activeCount']);
      if (val > 0) return val;
    }
    if (d.containsKey('qty')) {
      final val = _asInt(d['qty']);
      if (val > 0) return val;
    }
    if (d.containsKey('quantity')) {
      final val = _asInt(d['quantity']);
      if (val > 0) return val;
    }
    if (d.containsKey('count')) {
      final val = _asInt(d['count']);
      if (val > 0) return val;
    }
    if (d.containsKey('total')) {
      final val = _asInt(d['total']);
      if (val > 0) return val;
    }
    if (d.containsKey('totalSubjects')) {
      final val = _asInt(d['totalSubjects']);
      if (val > 0) return val;
    }
    return 0;
  }

  void _validateIsolated1to29OrEmpty(TextEditingController c, String label) {
    final t = c.text.trim();
    if (t.isEmpty) return;
    final v = int.tryParse(t);
    if (v == null || v < 1 || v > 29) {
      throw Exception("$label : les oeufs isolés doivent être entre 1 et 29 (ou vide).");
    }
  }

  DocumentReference<Map<String, dynamic>> _farmRef() => _db.collection('farms').doc(_farmId);

  DocumentReference<Map<String, dynamic>> _dailyEntryRef(String dateIso) {
    return _farmRef().collection('daily_entries').doc('${widget.building.id}_$dateIso');
  }

  void _snack(String msg, {required bool ok}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red),
    );
  }

  // =========================
  // Vet items list
  // =========================
  Future<void> _loadVetItems() async {
    setState(() => _loadingVetItems = true);
    try {
      final snap = await _farmRef()
          .collection('items')
          .get(const GetOptions(source: Source.serverAndCache));

      final items = <_VetItem>[];
      for (final d in snap.docs) {
        final data = d.data();
        final name = (data['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;

        final type = (data['type'] ?? '').toString().toUpperCase();
        final category = (data['category'] ?? '').toString().toUpperCase();
        final kind = (data['kind'] ?? '').toString().toUpperCase();
        final isVet = data['isVet'] == true;

        items.add(_VetItem(
          id: d.id,
          name: name,
          unitLabel: (data['unitLabel'] ?? '').toString().trim().isEmpty
              ? 'unité'
              : (data['unitLabel'] ?? '').toString().trim(),
          type: type,
          category: category,
          kind: kind,
          isVet: isVet ||
              type == 'VET' ||
              category == 'VET' ||
              kind == 'VET' ||
              category.contains('VET') ||
              type.contains('VET'),
        ));
      }

      final vetOnly = items.where((e) => e.isVet).toList();
      setState(() {
        _vetItems = vetOnly.isNotEmpty ? vetOnly : items;

        final feedOnly = items.where((e) {
          final d = {'type': e.type, 'category': e.category, 'kind': e.kind, 'isFeed': false};
          return _isFeedItem(d);
        }).toList();
        _feedItems = feedOnly;

        final trayOnly = items.where((e) {
          final d = {'type': e.type, 'category': e.category, 'kind': e.kind, 'isTray': false};
          return _isTrayItem(d);
        }).toList();
        _trayItems = trayOnly;
      });
    } catch (_) {
      setState(() => _vetItems = const []);
    } finally {
      if (mounted) setState(() => _loadingVetItems = false);
    }
  }

  Future<void> _refreshItemStockOnHand(String itemId, {required bool isFeed}) async {
    try {
      final farmRef = _db.collection('farms').doc(_farmId);
      final snap = await farmRef.collection('stocks_items').doc(itemId).get();
      final data = snap.data();
      final qty = snap.exists ? _asInt(data?['qtyOnHand']) : 0;
      final unit = (data?['unitLabel'] ?? '').toString();

      if (!mounted) return;
      setState(() {
        if (isFeed) {
          _feedStockOnHand = qty;
          _feedUnit = unit.isEmpty ? 'sacs' : unit;
        } else {
          _trayStockOnHand = qty;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (isFeed) {
          _feedStockOnHand = null;
          _feedUnit = null;
        } else {
          _trayStockOnHand = null;
        }
      });
    }
  }

  // =========================
  // Helper pour récupérer les sujets actifs
  // =========================
  Future<int> _getActiveSubjectsCount() async {
    try {
      final lotId = await ActiveLotService.getActiveLotIdForBuilding(widget.building.id);
      if (lotId != null && lotId.isNotEmpty) {
        final farmRef = _farmRef();
        var lotSnap = await farmRef.collection('subjects_lots').doc(lotId).get();

        if (!lotSnap.exists) {
          lotSnap = await farmRef.collection('lots').doc(lotId).get();
        }

        if (lotSnap.exists) {
          final lotData = lotSnap.data()!;
          if (lotData.containsKey('totalOnHand')) {
            return _asInt(lotData['totalOnHand']);
          } else if (lotData.containsKey('activeSubjects')) {
            return _asInt(lotData['activeSubjects']);
          } else if (lotData.containsKey('currentQty')) {
            return _asInt(lotData['currentQty']);
          }
        }
      }

      final farmRef = _farmRef();
      final stockSnap = await farmRef
          .collection('stocks_subjects')
          .doc('BUILDING_${widget.building.id}')
          .get();

      if (stockSnap.exists) {
        final stockData = stockSnap.data()!;
        if (stockData.containsKey('totalOnHand')) {
          return _asInt(stockData['totalOnHand']);
        } else if (stockData.containsKey('activeSubjects')) {
          return _asInt(stockData['activeSubjects']);
        }
      }

      return _asInt(widget.building.capacity);
    } catch (e) {
      print('Erreur _getActiveSubjectsCount: $e');
      return _asInt(widget.building.capacity);
    }
  }

  // =========================
  // Water estimate
  // =========================
  Future<int> _estimateWaterLiters() async {
    const litersPerHen = 0.25;
    final activeSubjects = await _getActiveSubjectsCount();
    return activeSubjects > 0 ? (activeSubjects * litersPerHen).round() : 0;
  }

  // =========================
  // Feed estimate
  // =========================
  Future<void> _estimateFeed() async {
    if (_selectedFeedItemId == null) return;
    try {
      final activeSubjects = await _getActiveSubjectsCount();
      if (activeSubjects > 0) {
        final kg = activeSubjects * _defaultFeedKgPerBirdPerDay;
        if (!mounted) return;
        setState(() => _feedEstimatedKg = kg);
        _showSnack("Estimation: ~${kg.toStringAsFixed(1)} kg pour $activeSubjects sujets");
      } else {
        _showSnack("Impossible d'estimer (aucun sujet actif)");
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _feedEstimatedKg = null);
    }
  }

  int _getActiveSubjectsFromLot(Map<String, dynamic> lotData) {
    if (lotData.containsKey('totalOnHand')) {
      return _asInt(lotData['totalOnHand']);
    } else if (lotData.containsKey('activeSubjects')) {
      return _asInt(lotData['activeSubjects']);
    } else if (lotData.containsKey('activeCount')) {
      return _asInt(lotData['activeCount']);
    } else if (lotData.containsKey('initialQuantity')) {
      final initial = _asInt(lotData['initialQuantity']);
      final mortality = _asInt(lotData['totalMortality']);
      return initial - mortality;
    }
    return 0;
  }

  Future<void> _loadVetStockForLine(_VetLine line, String itemId) async {
    try {
      final col = _farmRef().collection('stocks_items');

      final direct = await col.doc(itemId).get(const GetOptions(source: Source.serverAndCache));
      Map<String, dynamic>? data;
      if (direct.exists) {
        data = direct.data();
      } else {
        final q = await col
            .where('itemId', isEqualTo: itemId)
            .limit(1)
            .get(const GetOptions(source: Source.serverAndCache));
        if (q.docs.isNotEmpty) data = q.docs.first.data();
      }

      final qtyOnHand = (data?['qtyOnHand'] is num) ? (data!['qtyOnHand'] as num).toInt() : 0;
      final unit = (data?['unitLabel'] ?? '').toString().trim();

      if (!mounted) return;
      setState(() {
        line.stockOnHand = qtyOnHand;
        if (unit.isNotEmpty) line.unitLabel = unit;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        line.stockOnHand = null;
      });
    }
  }

  Future<void> _applyWaterEstimateIfNeeded() async {
    if (_waterMode != 'ESTIMATE') return;
    final liters = await _estimateWaterLiters();
    if (!mounted) return;
    setState(() {
      _waterLitersCtrl.text = liters.toString();
      if (_waterNoteCtrl.text.trim().isEmpty && liters > 0) {
        _waterNoteCtrl.text = "Estimation automatique";
      }
    });
  }

  void _clearEggsInputs() {
    _smallTraysCtrl.text = "0";
    _smallIsolatedCtrl.clear();
    _mediumTraysCtrl.text = "0";
    _mediumIsolatedCtrl.clear();
    _largeTraysCtrl.text = "0";
    _largeIsolatedCtrl.clear();
    _xlTraysCtrl.text = "0";
    _xlIsolatedCtrl.clear();
    _brokenTraysCtrl.text = "0";
    _brokenIsolatedCtrl.clear();
  }

  int _eggsForGrade(String grade) {
    switch (grade) {
      case 'SMALL':
        return _traysToEggs(_parseInt(_smallTraysCtrl)) + _isolatedEggs(_smallIsolatedCtrl);
      case 'MEDIUM':
        return _traysToEggs(_parseInt(_mediumTraysCtrl)) + _isolatedEggs(_mediumIsolatedCtrl);
      case 'LARGE':
        return _traysToEggs(_parseInt(_largeTraysCtrl)) + _isolatedEggs(_largeIsolatedCtrl);
      case 'XL':
        return _traysToEggs(_parseInt(_xlTraysCtrl)) + _isolatedEggs(_xlIsolatedCtrl);
      default:
        return 0;
    }
  }

  // =========================
  // Save all
  // =========================
  Future<void> _saveAll() async {
    if (_saving) return;

    final dateIso = _dateIso(_date);
    final selectedDate = _date;

    _validateIsolated1to29OrEmpty(_smallIsolatedCtrl, "SMALL");
    _validateIsolated1to29OrEmpty(_mediumIsolatedCtrl, "MEDIUM");
    _validateIsolated1to29OrEmpty(_largeIsolatedCtrl, "LARGE");
    _validateIsolated1to29OrEmpty(_xlIsolatedCtrl, "XL");
    _validateIsolated1to29OrEmpty(_brokenIsolatedCtrl, "Casses");

    setState(() => _saving = true);

    try {
      final isPastDate = selectedDate.isBefore(DateTime.now().subtract(const Duration(days: 1)));

      if (isPastDate) {
        await _handlePastDateEntry(dateIso, selectedDate);
      } else {
        await _executeNormalSave(dateIso);
      }

      _snack("✅ Saisie enregistrée", ok: true);
    } catch (e) {
      _snack("❌ Erreur: $e", ok: false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _executeNormalSave(String dateIso) async {
    print('🟡 Mode normal - sauvegarde pour $dateIso');

    final eggsRes = await _saveEggsAndBrokenDelta(dateIso);
    final feedRes = await _saveFeedDeltaSimple(dateIso);
    final trayRes = await _saveTrayUsage(dateIso);
    final waterRes = await _saveWaterIfAny(dateIso);
    final vetRes = await _saveVetDelta(dateIso);
    final mortRes = await _saveMortalitySafe(dateIso);

    final parts = <String>[
      if (eggsRes != null) eggsRes,
      if (feedRes != null) feedRes,
      if (trayRes != null) trayRes,
      if (waterRes != null) waterRes,
      if (vetRes != null) vetRes,
      if (mortRes != null) mortRes,
    ];
  }

  Future<void> _handlePastDateEntry(String dateIso, DateTime selectedDate) async {
    print('🟡 Mode rattrapage - sauvegarde pour $dateIso');

    final farmRef = _farmRef();
    final entryRef = _dailyEntryRef(dateIso);
    final buildingStockRef = farmRef.collection('stocks_eggs').doc('BUILDING_${widget.building.id}');

    final newSmall = _traysToEggs(_parseInt(_smallTraysCtrl)) + _isolatedEggs(_smallIsolatedCtrl);
    final newMedium = _traysToEggs(_parseInt(_mediumTraysCtrl)) + _isolatedEggs(_mediumIsolatedCtrl);
    final newLarge = _traysToEggs(_parseInt(_largeTraysCtrl)) + _isolatedEggs(_largeIsolatedCtrl);
    final newXl = _traysToEggs(_parseInt(_xlTraysCtrl)) + _isolatedEggs(_xlIsolatedCtrl);
    final newBroken = _traysToEggs(_parseInt(_brokenTraysCtrl)) + _isolatedEggs(_brokenIsolatedCtrl);
    final newGoodTotal = newSmall + newMedium + newLarge + newXl;

    print('📊 VALEURS À AJOUTER: +$newGoodTotal œufs');

    await _db.runTransaction((tx) async {
      final entrySnap = await tx.get(entryRef);
      if (entrySnap.exists) {
        throw Exception("⚠️ Cette date a déjà une saisie. Utilisez l'écran de modification.");
      }

      final buildingSnap = await tx.get(buildingStockRef);
      final buildingData = buildingSnap.data() ?? <String, dynamic>{};
      final currentEggs = buildingData['eggsByGrade'] as Map? ?? {};

      final currentSmall = _asInt(currentEggs['SMALL']);
      final currentMedium = _asInt(currentEggs['MEDIUM']);
      final currentLarge = _asInt(currentEggs['LARGE']);
      final currentXl = _asInt(currentEggs['XL']);
      final currentBroken = _asInt(buildingData['brokenTotalEggs']);

      print('📊 STOCK ACTUEL: $currentSmall, $currentMedium, $currentLarge, $currentXl, casses: $currentBroken');

      final newSmallTotal = currentSmall + newSmall;
      final newMediumTotal = currentMedium + newMedium;
      final newLargeTotal = currentLarge + newLarge;
      final newXlTotal = currentXl + newXl;
      final newBrokenTotal = currentBroken + newBroken;

      tx.set(
        entryRef,
        {
          'date': dateIso,
          'buildingId': widget.building.id,
          'eggs': {
            'goodByGrade': {
              'SMALL': newSmall,
              'MEDIUM': newMedium,
              'LARGE': newLarge,
              'XL': newXl,
            },
            'brokenTotalEggs': newBroken,
            'savedAt': FieldValue.serverTimestamp(),
          },
          'updatedAt': FieldValue.serverTimestamp(),
          'source': 'past_entry_catchup',
        },
        SetOptions(merge: true),
      );

      tx.set(
        buildingStockRef,
        {
          'eggsByGrade': {
            'SMALL': newSmallTotal,
            'MEDIUM': newMediumTotal,
            'LARGE': newLargeTotal,
            'XL': newXlTotal,
          },
          'brokenTotalEggs': newBrokenTotal,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });

    await _saveFeedDeltaSimple(dateIso);
    await _saveTrayUsage(dateIso);
    await _saveWaterIfAny(dateIso);
    await _saveVetDelta(dateIso);
    await _saveMortalitySafe(dateIso);

    _clearEggsInputs();
  }

  // =========================
  // EGGS + BROKEN - VERSION CORRIGÉE
  // =========================
  Future<String?> _saveEggsAndBrokenDelta(String dateIso) async {
    // Lecture des valeurs saisies avec conversion explicite en int
    final newSmall = (_traysToEggs(_parseInt(_smallTraysCtrl)) + _isolatedEggs(_smallIsolatedCtrl)).toInt();
    final newMedium = (_traysToEggs(_parseInt(_mediumTraysCtrl)) + _isolatedEggs(_mediumIsolatedCtrl)).toInt();
    final newLarge = (_traysToEggs(_parseInt(_largeTraysCtrl)) + _isolatedEggs(_largeIsolatedCtrl)).toInt();
    final newXl = (_traysToEggs(_parseInt(_xlTraysCtrl)) + _isolatedEggs(_xlIsolatedCtrl)).toInt();
    final newBroken = (_traysToEggs(_parseInt(_brokenTraysCtrl)) + _isolatedEggs(_brokenIsolatedCtrl)).toInt();
    final newGoodTotal = newSmall + newMedium + newLarge + newXl;

    print('📊 NOUVELLE SAISIE: $newSmall, $newMedium, $newLarge, $newXl = $newGoodTotal, casses: $newBroken');

    if (newGoodTotal < 0 || newBroken < 0) {
      throw Exception("Oeufs : valeurs négatives interdites.");
    }
    if (newGoodTotal == 0 && newBroken == 0) return null;

    final farmRef = _farmRef();
    final entryRef = _dailyEntryRef(dateIso);
    final buildingStockRef = farmRef.collection('stocks_eggs').doc('BUILDING_${widget.building.id}');

    int oldGoodTotal = 0, oldBroken = 0;
    int deltaGoodTotal = 0, deltaBroken = 0;
    int deltaSmall = 0, deltaMedium = 0, deltaLarge = 0, deltaXl = 0;

    await _db.runTransaction((tx) async {
      // Lecture de l'entrée existante
      final entrySnap = await tx.get(entryRef);
      final entry = entrySnap.data() ?? <String, dynamic>{};
      final eggs = (entry['eggs'] is Map) ? Map<String, dynamic>.from(entry['eggs'] as Map) : <String, dynamic>{};
      final oldGoodByGrade = (eggs['goodByGrade'] is Map)
          ? Map<String, dynamic>.from(eggs['goodByGrade'] as Map)
          : <String, dynamic>{};

      // Anciennes valeurs avec conversion explicite en int
      final oldSmall = (_asInt(oldGoodByGrade['SMALL'])).toInt();
      final oldMedium = (_asInt(oldGoodByGrade['MEDIUM'])).toInt();
      final oldLarge = (_asInt(oldGoodByGrade['LARGE'])).toInt();
      final oldXl = (_asInt(oldGoodByGrade['XL'])).toInt();
      oldBroken = (_asInt(eggs['brokenTotalEggs'])).toInt();
      oldGoodTotal = oldSmall + oldMedium + oldLarge + oldXl;

      print('📊 ANCIENNE SAISIE: $oldSmall, $oldMedium, $oldLarge, $oldXl = $oldGoodTotal, casses: $oldBroken');

      // Calcul des deltas avec conversion explicite en int
      deltaSmall = (newSmall - oldSmall).toInt();
      deltaMedium = (newMedium - oldMedium).toInt();
      deltaLarge = (newLarge - oldLarge).toInt();
      deltaXl = (newXl - oldXl).toInt();
      deltaBroken = (newBroken - oldBroken).toInt();
      deltaGoodTotal = (newGoodTotal - oldGoodTotal).toInt();

      print('📊 VALEURS DES DELTAS DANS LA TRANSACTION:');
      print('   - deltaSmall: $deltaSmall (${deltaSmall.runtimeType})');
      print('   - deltaMedium: $deltaMedium (${deltaMedium.runtimeType})');
      print('   - deltaLarge: $deltaLarge (${deltaLarge.runtimeType})');
      print('   - deltaXl: $deltaXl (${deltaXl.runtimeType})');
      print('   - deltaBroken: $deltaBroken (${deltaBroken.runtimeType})');
      print('   - deltaGoodTotal: $deltaGoodTotal (${deltaGoodTotal.runtimeType})');

      if (deltaSmall == 0 && deltaMedium == 0 && deltaLarge == 0 && deltaXl == 0 && deltaBroken == 0) {
        print('ℹ️ Aucun changement détecté');
        return;
      }

      // Lire le stock actuel du bâtiment
      final buildingSnap = await tx.get(buildingStockRef);
      final buildingData = buildingSnap.data() ?? <String, dynamic>{};
      final currentEggsByGrade = buildingData['eggsByGrade'] as Map? ?? {};

      print('📊 STOCK BÂTIMENT AVANT:');
      print('   - SMALL: ${_asInt(currentEggsByGrade['SMALL'])}');
      print('   - MEDIUM: ${_asInt(currentEggsByGrade['MEDIUM'])}');
      print('   - LARGE: ${_asInt(currentEggsByGrade['LARGE'])}');
      print('   - XL: ${_asInt(currentEggsByGrade['XL'])}');
      print('   - CASSES: ${_asInt(buildingData['brokenTotalEggs'])}');

      // ✅ Mise à jour du stock du bâtiment avec UPDATE au lieu de SET
      final Map<String, dynamic> stockUpdate = {
        'updatedAt': FieldValue.serverTimestamp(),
        'source': 'daily_entry',
        'buildingId': widget.building.id,
      };

      // Incrémenter tous les champs (même avec delta=0, ça ne fait rien)
      stockUpdate['eggsByGrade.SMALL'] = FieldValue.increment(deltaSmall);
      stockUpdate['eggsByGrade.MEDIUM'] = FieldValue.increment(deltaMedium);
      stockUpdate['eggsByGrade.LARGE'] = FieldValue.increment(deltaLarge);
      stockUpdate['eggsByGrade.XL'] = FieldValue.increment(deltaXl);
      stockUpdate['brokenTotalEggs'] = FieldValue.increment(deltaBroken);

      if (!buildingSnap.exists) {
        // Le document n'existe pas, le créer
        tx.set(buildingStockRef, {
          'eggsByGrade': {
            'SMALL': deltaSmall > 0 ? deltaSmall : 0,
            'MEDIUM': deltaMedium > 0 ? deltaMedium : 0,
            'LARGE': deltaLarge > 0 ? deltaLarge : 0,
            'XL': deltaXl > 0 ? deltaXl : 0,
          },
          'brokenTotalEggs': deltaBroken > 0 ? deltaBroken : 0,
          'updatedAt': FieldValue.serverTimestamp(),
          'source': 'daily_entry',
          'buildingId': widget.building.id,
        });
      } else {
        // Mettre à jour avec les incréments
        tx.update(buildingStockRef, stockUpdate);
      }

      // Mise à jour de l'entrée journalière
      tx.set(
        entryRef,
        {
          'date': dateIso,
          'buildingId': widget.building.id,
          'eggs': {
            'goodByGrade': {
              'SMALL': newSmall,
              'MEDIUM': newMedium,
              'LARGE': newLarge,
              'XL': newXl,
            },
            'brokenTotalEggs': newBroken,
            'savedAt': FieldValue.serverTimestamp(),
          },
          'updatedAt': FieldValue.serverTimestamp(),
          'source': 'mobile_app',
        },
        SetOptions(merge: true),
      );

      print('✅ Transaction effectuée pour BUILDING_${widget.building.id}');
    });

    _clearEggsInputs();

    // ✅ VÉRIFICATION POST-TRANSACTION (2 secondes après)
    Future.delayed(const Duration(seconds: 2), () async {
      print('🔍 VÉRIFICATION POST-TRANSACTION (2s après)');
      try {
        // Lire le bâtiment A
        final buildingASnap = await _farmRef()
            .collection('stocks_eggs')
            .doc('BUILDING_G3QPpQQVBZRQzSJ9UdKy')
            .get();

        if (buildingASnap.exists) {
          final data = buildingASnap.data()!;
          final eggs = data['eggsByGrade'] as Map? ?? {};
          print('📊 BÂTIMENT A:');
          print('   - SMALL: ${eggs['SMALL']}');
          print('   - MEDIUM: ${eggs['MEDIUM']}');
          print('   - LARGE: ${eggs['LARGE']}');
          print('   - XL: ${eggs['XL']}');
          print('   - CASSES: ${data['brokenTotalEggs']}');
        }

        // Lire le bâtiment B
        final buildingBSnap = await _farmRef()
            .collection('stocks_eggs')
            .doc('BUILDING_qTTyGOsmHxl3L5yQovsD')
            .get();

        if (buildingBSnap.exists) {
          final data = buildingBSnap.data()!;
          final eggs = data['eggsByGrade'] as Map? ?? {};
          print('📊 BÂTIMENT B:');
          print('   - SMALL: ${eggs['SMALL']}');
          print('   - MEDIUM: ${eggs['MEDIUM']}');
          print('   - LARGE: ${eggs['LARGE']}');
          print('   - XL: ${eggs['XL']}');
          print('   - CASSES: ${data['brokenTotalEggs']}');
        }

        // Calculer le total
        final totalSmall = (buildingASnap.data()?['eggsByGrade']?['SMALL'] ?? 0) +
            (buildingBSnap.data()?['eggsByGrade']?['SMALL'] ?? 0);
        final totalMedium = (buildingASnap.data()?['eggsByGrade']?['MEDIUM'] ?? 0) +
            (buildingBSnap.data()?['eggsByGrade']?['MEDIUM'] ?? 0);
        final totalLarge = (buildingASnap.data()?['eggsByGrade']?['LARGE'] ?? 0) +
            (buildingBSnap.data()?['eggsByGrade']?['LARGE'] ?? 0);
        final totalXl = (buildingASnap.data()?['eggsByGrade']?['XL'] ?? 0) +
            (buildingBSnap.data()?['eggsByGrade']?['XL'] ?? 0);

        print('📊 TOTAL FERME:');
        print('   - SMALL: $totalSmall');
        print('   - MEDIUM: $totalMedium');
        print('   - LARGE: $totalLarge');
        print('   - XL: $totalXl');
        print('   - TOTAL: ${totalSmall + totalMedium + totalLarge + totalXl}');

      } catch (e) {
        print('❌ Erreur vérification: $e');
      }
    });

    if (oldGoodTotal == 0 && oldBroken == 0) {
      return "Oeufs OK (+$newGoodTotal / cassés +$newBroken)";
    }
    return "Oeufs OK (maj Δ bon=$deltaGoodTotal / Δ cassés=$deltaBroken)";
  }

  // =========================
  // FEED
  // =========================
  Future<String?> _saveFeedDeltaSimple(String dateIso) async {
    final newItemId = _selectedFeedItemId;
    final newBags = _parseInt(_feedBagsCtrl).toInt();

    if (newItemId == null || newItemId.isEmpty) return null;
    if (newBags < 0) throw Exception("Aliments : quantité négative interdite.");
    if (newBags == 0) return null;

    final farmRef = _farmRef();
    final entryRef = _dailyEntryRef(dateIso);
    final stockRef = farmRef.collection('stocks_items').doc(newItemId);

    await _db.runTransaction((tx) async {
      final stockSnap = await tx.get(stockRef);
      final stock = stockSnap.data();
      final qtyOnHand = (stock?['qtyOnHand'] is num) ? (stock!['qtyOnHand'] as num).toInt() : 0;

      if (qtyOnHand < newBags) {
        throw Exception("Stock insuffisant: $qtyOnHand");
      }

      tx.set(
        stockRef,
        {
          'qtyOnHand': qtyOnHand - newBags,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );

      tx.set(
        entryRef,
        {
          'feed': {
            'feedItemId': newItemId,
            'bags50': newBags,
            'savedAt': FieldValue.serverTimestamp(),
          },
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    });

    _feedBagsCtrl.text = "0";
    return "Aliments OK (-$newBags)";
  }

  Future<String?> _saveTrayUsage(String dateIso) async {
    final cartons = _asInt(_trayCartonsCtrl.text).toInt();
    final trays = _asInt(_trayTraysCtrl.text).toInt();
    final totalTrays = (cartons * 12) + trays;

    if ((_selectedTrayItemId == null || _selectedTrayItemId!.isEmpty) && totalTrays > 0) {
      return "Veuillez sélectionner un type d'alvéole";
    }
    if (totalTrays <= 0) return null;

    final farmRef = _db.collection('farms').doc(_farmId);
    final entryRef = _dailyEntryRef(dateIso);
    final itemId = _selectedTrayItemId!;
    final stockRef = farmRef.collection('stocks_items').doc(itemId);

    await _db.runTransaction((tx) async {
      final stockSnap = await tx.get(stockRef);
      final entrySnap = await tx.get(entryRef);

      final stockData = stockSnap.data() ?? <String, dynamic>{};
      final onHand = _asInt(stockData['qtyOnHand']).toInt();

      final entryData = entrySnap.data() ?? <String, dynamic>{};
      final prev = (entryData['traysUsage'] as Map<String, dynamic>?) ?? <String, dynamic>{};
      final prevItemId = _asStr(prev['itemId']);
      final prevQty = _asInt(prev['qtyTrays']).toInt();

      Map<String, dynamic>? prevStockData;
      if (prevQty > 0 && prevItemId.isNotEmpty && prevItemId != itemId) {
        final prevStockSnap = await tx.get(farmRef.collection('stocks_items').doc(prevItemId));
        prevStockData = prevStockSnap.data();
      }

      final effectivePrevQty = (prevItemId == itemId) ? prevQty : 0;
      final delta = totalTrays - effectivePrevQty;

      if (delta > 0 && onHand < delta) {
        throw Exception("Stock d'alvéoles insuffisant (dispo=$onHand, demandé=$delta)");
      }

      final now = FieldValue.serverTimestamp();

      if (prevQty > 0 && prevItemId.isNotEmpty && prevItemId != itemId && prevStockData != null) {
        final prevOnHand = _asInt(prevStockData?['qtyOnHand']).toInt();
        final prevStockRef = farmRef.collection('stocks_items').doc(prevItemId);
        tx.set(
          prevStockRef,
          {
            'qtyOnHand': prevOnHand + prevQty,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );
      }

      tx.set(
        stockRef,
        {
          'qtyOnHand': onHand - delta,
          'updatedAt': now,
        },
        SetOptions(merge: true),
      );

      tx.set(
        entryRef,
        {
          'date': dateIso,
          'buildingId': widget.building.id,
          'traysUsage': {
            'itemId': itemId,
            'qtyTrays': totalTrays,
            'cartons': cartons,
            'trays': trays,
            'savedAt': now,
          },
          'updatedAt': now,
          'source': 'mobile_app',
        },
        SetOptions(merge: true),
      );
    });

    _trayCartonsCtrl.text = '0';
    _trayTraysCtrl.text = '0';
    await _refreshItemStockOnHand(itemId, isFeed: false);

    return "Alvéoles enregistrées (-$totalTrays)";
  }

  // =========================
  // WATER
  // =========================
  Future<String?> _saveWaterIfAny(String dateIso) async {
    final liters = _parseInt(_waterLitersCtrl).toInt();
    if (liters < 0) throw Exception("Eau : quantité négative interdite.");
    if (liters == 0 && _waterNoteCtrl.text.trim().isEmpty) return null;

    final farmRef = _farmRef();
    final entryRef = _dailyEntryRef(dateIso);

    final uniqueKey = ['WATER', _farmId, dateIso, widget.building.id, liters.toString(), _waterMode].join('|');
    final lockRef = farmRef.collection('idempotency').doc(uniqueKey);

    bool didWrite = false;

    await _db.runTransaction((tx) async {
      final lockSnap = await tx.get(lockRef);
      if (lockSnap.exists) {
        didWrite = false;
        return;
      }
      didWrite = true;

      tx.set(
        entryRef,
        {
          'water': {
            'mode': _waterMode,
            'liters': liters,
            'note': _waterNoteCtrl.text.trim().isEmpty ? null : _waterNoteCtrl.text.trim(),
            'savedAt': FieldValue.serverTimestamp(),
          },
          'updatedAt': FieldValue.serverTimestamp(),
          'source': 'mobile_app',
        },
        SetOptions(merge: true),
      );

      tx.set(lockRef, {'kind': 'DAILY_WATER', 'createdAt': FieldValue.serverTimestamp()});
    });

    if (!didWrite) return "Eau déjà enregistrée";

    _waterNoteCtrl.clear();
    _waterLitersCtrl.text = "0";
    return "Eau OK ($liters L)";
  }

  // =========================
  // VET
  // =========================
  Future<String?> _saveVetDelta(String dateIso) async {
    final farmRef = _farmRef();
    final entryRef = _dailyEntryRef(dateIso);

    final Map<String, int> newUsed = {};
    if (!_noVetTreatment) {
      for (final line in _vetLines) {
        final qty = _parseInt(line.qtyCtrl).toInt();
        if (qty < 0) throw Exception("Vétérinaire : quantité négative interdite.");
        if (qty == 0) continue;

        final itemId = line.itemId;
        if (itemId == null || itemId.isEmpty) {
          throw Exception("Vétérinaire : veuillez sélectionner un produit.");
        }
        newUsed[itemId] = (newUsed[itemId] ?? 0) + qty;
      }
    }

    final note = _noVetTreatment
        ? null
        : (_vetNoteCtrl.text.trim().isEmpty ? null : _vetNoteCtrl.text.trim());

    await _db.runTransaction((tx) async {
      final entrySnap = await tx.get(entryRef);
      final entry = entrySnap.data() ?? <String, dynamic>{};
      final vet = (entry['vet'] is Map) ? (entry['vet'] as Map) : <String, dynamic>{};
      final oldItems = (vet['items'] is List) ? (vet['items'] as List) : const <dynamic>[];

      final Map<String, int> oldUsed = {};
      for (final it in oldItems) {
        if (it is Map) {
          final id = (it['itemId'] ?? '').toString();
          final q = _asInt(it['qtyUsed']).toInt();
          if (id.isNotEmpty && q > 0) oldUsed[id] = (oldUsed[id] ?? 0) + q;
        }
      }

      final keys = <String>{...oldUsed.keys, ...newUsed.keys};

      bool anyDelta = false;
      final Map<String, int> deltaByItem = {};
      for (final k in keys) {
        final d = (newUsed[k] ?? 0) - (oldUsed[k] ?? 0);
        if (d != 0) anyDelta = true;
        deltaByItem[k] = d;
      }

      if (!anyDelta && ((_noVetTreatment && (oldUsed.isEmpty)) || (!_noVetTreatment && oldUsed.isNotEmpty))) {
        tx.set(
          entryRef,
          {
            'vet': {
              'none': _noVetTreatment,
              'items': _noVetTreatment
                  ? <dynamic>[]
                  : newUsed.entries
                  .map((e) => {'itemId': e.key, 'qtyUsed': e.value, 'unitLabel': 'unité'})
                  .toList(),
              'note': note,
              'savedAt': FieldValue.serverTimestamp(),
            },
            'updatedAt': FieldValue.serverTimestamp(),
            'source': 'mobile_app',
          },
          SetOptions(merge: true),
        );
        return;
      }

      final Map<String, int> currentQtys = {};
      final Map<String, Map<String, dynamic>> stockDataMap = {};

      for (final entryItem in deltaByItem.entries) {
        final itemId = entryItem.key;
        final delta = entryItem.value;
        if (delta == 0) continue;

        final stockRef = farmRef.collection('stocks_items').doc(itemId);
        final stockSnap = await tx.get(stockRef);
        final stockData = stockSnap.data();
        stockDataMap[itemId] = stockData ?? <String, dynamic>{};

        final currentQty = (stockData?['qtyOnHand'] is num)
            ? (stockData!['qtyOnHand'] as num).toInt()
            : 0;
        currentQtys[itemId] = currentQty;
      }

      for (final entryItem in deltaByItem.entries) {
        final itemId = entryItem.key;
        final delta = entryItem.value;
        if (delta == 0) continue;

        final currentQty = currentQtys[itemId]!;
        final newQty = currentQty - delta;
        if (newQty < 0) {
          throw Exception("Stock véto insuffisant pour '$itemId' : $currentQty dispo, besoin ${delta.abs()}.");
        }
      }

      final now = FieldValue.serverTimestamp();

      for (final entryItem in deltaByItem.entries) {
        final itemId = entryItem.key;
        final delta = entryItem.value;
        if (delta == 0) continue;

        final currentQty = currentQtys[itemId]!;
        final newQty = currentQty - delta;
        final stockRef = farmRef.collection('stocks_items').doc(itemId);

        tx.set(
          stockRef,
          {
            'qtyOnHand': newQty,
            'updatedAt': now,
          },
          SetOptions(merge: true),
        );

        final movRef = farmRef
            .collection('items_movements')
            .doc('VET_${widget.building.id}_${dateIso}_$itemId');

        tx.set(
          movRef,
          {
            'date': dateIso,
            'type': 'OUT',
            'itemId': itemId,
            'qty': newUsed[itemId] ?? 0,
            'unitLabel': stockDataMap[itemId]?['unitLabel'] ?? 'unité',
            'from': {'kind': 'FARM'},
            'to': {'kind': 'BUILDING', 'id': widget.building.id},
            'reason': 'VET_TREATMENT',
            'note': note,
            'createdAt': now,
            'updatedAt': now,
            'source': 'mobile_app',
          },
          SetOptions(merge: true),
        );
      }

      tx.set(
        entryRef,
        {
          'vet': {
            'none': _noVetTreatment,
            'items': _noVetTreatment
                ? <dynamic>[]
                : newUsed.entries
                .map((e) => {'itemId': e.key, 'qtyUsed': e.value, 'unitLabel': 'unité'})
                .toList(),
            'note': note,
            'savedAt': now,
          },
          'updatedAt': now,
          'source': 'mobile_app',
        },
        SetOptions(merge: true),
      );
    });

    for (final l in _vetLines) {
      l.qtyCtrl.text = "0";
    }
    _vetNoteCtrl.clear();

    if (_noVetTreatment) return "Véto: aucun (maj)";
    final total = newUsed.values.fold<int>(0, (a, b) => a + b);
    if (total == 0) return null;
    return "Véto OK (maj, total $total)";
  }

  // =========================
  // Mortality
  // =========================
  Future<String?> _saveMortalitySafe(String dateIso) async {
    final qty = _parseInt(_mortalityQtyCtrl).toInt();
    if (qty < 0) throw Exception("Mortalité : quantité négative interdite.");

    final hasAnyField =
        qty != 0 || _mortalityCauseCtrl.text.trim().isNotEmpty || _mortalityNoteCtrl.text.trim().isNotEmpty;
    if (!hasAnyField) return null;

    final farmRef = _farmRef();

    final activeLotSnap = await farmRef
        .collection('building_active_lots')
        .doc(widget.building.id)
        .get(const GetOptions(source: Source.serverAndCache));
    final activeLotData = activeLotSnap.data() ?? <String, dynamic>{};
    final lotId = _asStr(activeLotData['lotId']);
    final isActive = activeLotData['active'] == true;

    if (qty > 0 && (!isActive || lotId.isEmpty)) {
      throw Exception("Mortalité : aucun lot actif pour ce bâtiment.");
    }

    final mortRef = farmRef.collection('daily_mortality').doc('${dateIso}_${widget.building.id}');
    final subjectsStockRef = farmRef.collection('stocks_subjects').doc('BUILDING_${widget.building.id}');
    final lotSubjectsRef = lotId.isNotEmpty ? farmRef.collection('subjects_lots').doc(lotId) : null;

    await _db.runTransaction((tx) async {
      final prevMortSnap = await tx.get(mortRef);
      final subjSnap = await tx.get(subjectsStockRef);

      DocumentSnapshot<Map<String, dynamic>>? lotSnap;
      if (lotSubjectsRef != null) {
        lotSnap = await tx.get(lotSubjectsRef);
      }

      final prevMortData = prevMortSnap.data() ?? <String, dynamic>{};
      final prevQty = _asInt(prevMortData['qty']).toInt();

      final subjData = subjSnap.data() ?? <String, dynamic>{};

      int activeSubjects = 0;
      if (subjData.containsKey('totalOnHand')) {
        activeSubjects = _asInt(subjData['totalOnHand']).toInt();
      } else {
        activeSubjects = _activeSubjectsFromStock(subjData).toInt();
      }

      final delta = qty - prevQty;

      if (delta > 0 && activeSubjects < delta) {
        throw Exception("Mortalité : stock insuffisant ($activeSubjects sujets).");
      }

      if (lotSnap != null && lotSnap.exists && delta > 0) {
        final lotData = lotSnap.data()!;
        int lotActive = 0;

        if (lotData.containsKey('totalOnHand')) {
          lotActive = _asInt(lotData['totalOnHand']).toInt();
        } else if (lotData.containsKey('activeSubjects')) {
          lotActive = _asInt(lotData['activeSubjects']).toInt();
        } else if (lotData.containsKey('currentQty')) {
          lotActive = _asInt(lotData['currentQty']).toInt();
        }

        if (lotActive < delta) {
          throw Exception("Mortalité : stock lot insuffisant ($lotActive).");
        }
      }

      final now = FieldValue.serverTimestamp();

      tx.set(
        mortRef,
        {
          'date': dateIso,
          'buildingId': widget.building.id,
          'lotId': lotId,
          'qty': qty,
          'cause': _mortalityCauseCtrl.text.trim(),
          'note': _mortalityNoteCtrl.text.trim(),
          'updatedAt': now,
          'source': 'mobile_app',
        },
        SetOptions(merge: true),
      );

      if (delta != 0) {
        tx.set(subjectsStockRef, {'updatedAt': now}, SetOptions(merge: true));

        if (subjSnap.exists && subjData.containsKey('totalOnHand')) {
          final newTotal = activeSubjects - delta;
          tx.update(subjectsStockRef, {'totalOnHand': newTotal < 0 ? 0 : newTotal});
        } else if (subjSnap.exists && subjData.containsKey('activeSubjects')) {
          final newActive = activeSubjects - delta;
          tx.update(subjectsStockRef, {'activeSubjects': newActive < 0 ? 0 : newActive});
        } else {
          final newValue = activeSubjects - delta;
          tx.update(subjectsStockRef, {'activeSubjects': newValue < 0 ? 0 : newValue});
        }

        if (lotSubjectsRef != null && lotSnap != null && lotSnap.exists) {
          tx.set(lotSubjectsRef, {'updatedAt': now}, SetOptions(merge: true));
          final lotData = lotSnap.data() ?? <String, dynamic>{};

          int currentLotActive = 0;
          if (lotData.containsKey('totalOnHand')) {
            currentLotActive = _asInt(lotData['totalOnHand']).toInt();
            final newLotActive = currentLotActive - delta;
            tx.update(lotSubjectsRef, {'totalOnHand': newLotActive < 0 ? 0 : newLotActive});
          } else if (lotData.containsKey('activeSubjects')) {
            currentLotActive = _asInt(lotData['activeSubjects']).toInt();
            final newLotActive = currentLotActive - delta;
            tx.update(lotSubjectsRef, {'activeSubjects': newLotActive < 0 ? 0 : newLotActive});
          } else if (lotData.containsKey('currentQty')) {
            currentLotActive = _asInt(lotData['currentQty']).toInt();
            final newLotActive = currentLotActive - delta;
            tx.update(lotSubjectsRef, {'currentQty': newLotActive < 0 ? 0 : newLotActive});
          }

          int currentMortality = 0;
          if (lotData.containsKey('totalMortality')) {
            currentMortality = _asInt(lotData['totalMortality']).toInt();
            tx.update(lotSubjectsRef, {'totalMortality': currentMortality + delta});
          } else if (lotData.containsKey('mortalityTotal')) {
            currentMortality = _asInt(lotData['mortalityTotal']).toInt();
            tx.update(lotSubjectsRef, {'mortalityTotal': currentMortality + delta});
          } else {
            tx.update(lotSubjectsRef, {'totalMortality': delta});
          }

          final newLotActive = currentLotActive - delta;
          if (newLotActive <= 0) {
            final activeRef = farmRef.collection('building_active_lots').doc(widget.building.id);
            tx.update(activeRef, {
              'active': false,
              'deactivatedAt': now,
              'deactivatedReason': 'EMPTY'
            });
            tx.update(lotSubjectsRef, {'active': false});
          }
        }
      }
    });

    _mortalityQtyCtrl.text = "0";
    _mortalityCauseCtrl.clear();
    _mortalityNoteCtrl.clear();

    return "Mortalité OK (+$qty)";
  }

  // =========================
  // UI - Indicateurs de production
  // =========================
  Widget _buildProductionIndicators() {
    return FutureBuilder<int>(
      future: _getActiveSubjectsCount(),
      builder: (context, snap) {
        final activeSubjects = snap.data ?? 0;
        final totalEggsToday = _eggsForGrade('SMALL') +
            _eggsForGrade('MEDIUM') +
            _eggsForGrade('LARGE') +
            _eggsForGrade('XL');
        final brokenEggsToday = _traysToEggs(_parseInt(_brokenTraysCtrl)) +
            _isolatedEggs(_brokenIsolatedCtrl);
        final totalProduction = totalEggsToday + brokenEggsToday;

        double percentage = 0;
        if (activeSubjects > 0) {
          percentage = (totalProduction / activeSubjects) * 100;
        }

        return Card(
          color: Colors.blue.shade50,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Bons œufs saisis:', style: TextStyle(fontWeight: FontWeight.w600)),
                    Text('$totalEggsToday œufs'),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Œufs cassés saisis:', style: TextStyle(fontWeight: FontWeight.w600)),
                    Text('$brokenEggsToday œufs'),
                  ],
                ),
                const Divider(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Ponte journalière:', style: TextStyle(fontWeight: FontWeight.w600)),
                    Text('${percentage.toStringAsFixed(1)}% (${totalProduction}/${activeSubjects})',
                        style: TextStyle(
                          color: percentage > 90 ? Colors.green :
                          percentage > 70 ? Colors.orange : Colors.red,
                          fontWeight: FontWeight.bold,
                        )),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final dateIso = _dateIso(_date);
    final isToday = _dateIso(DateTime.now()) == dateIso;

    return Scaffold(
      appBar: AppBar(
        title: Text('Rapport journalier - ${widget.building.name}'),
        actions: [
          if (!isToday)
            IconButton(
              icon: const Icon(Icons.info_outline),
              onPressed: () {
                _snack("Mode rattrapage: les œufs seront AJOUTÉS au stock actuel", ok: true);
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.calendar_month),
              title: Text("Date: $dateIso"),
              subtitle: Text(isToday ? "Aujourd'hui" : "Mode rattrapage (cumul)"),
              onTap: _saving
                  ? null
                  : () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020, 1, 1),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _date = picked);
              },
            ),
          ),
          const SizedBox(height: 12),

          _sectionTitle("Ponte (bons oeufs)"),
          _gradeRow("SMALL", _smallTraysCtrl, _smallIsolatedCtrl),
          _gradeRow("MEDIUM", _mediumTraysCtrl, _mediumIsolatedCtrl),
          _gradeRow("LARGE", _largeTraysCtrl, _largeIsolatedCtrl),
          _gradeRow("XL", _xlTraysCtrl, _xlIsolatedCtrl),

          const SizedBox(height: 12),
          _sectionTitle("Casses"),
          _brokenRow(),

          const SizedBox(height: 12),

          // ✅ Indicateurs de production
          _buildProductionIndicators(),

          const SizedBox(height: 18),

          _sectionTitle("Eau"),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Text("Saisie manuelle"),
                      Radio<String>(
                        value: 'MANUAL',
                        groupValue: _waterMode,
                        onChanged: _saving ? null : (v) => setState(() => _waterMode = v!),
                      ),
                      const SizedBox(width: 16),
                      const Text("Estimation auto"),
                      Radio<String>(
                        value: 'ESTIMATE',
                        groupValue: _waterMode,
                        onChanged: _saving
                            ? null
                            : (v) async {
                          setState(() => _waterMode = v!);
                          await _applyWaterEstimateIfNeeded();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _waterLitersCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: _waterMode == 'MANUAL' ? "Litres consommés" : "Litres estimés",
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _waterNoteCtrl,
                    decoration: const InputDecoration(labelText: "Note (optionnel)"),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),

          _sectionTitle("Aliment"),
          _feedSectionWidget(),

          const SizedBox(height: 18),

          _sectionTitle("Alvéoles"),
          _traySectionWidget(),

          const SizedBox(height: 18),

          _sectionTitle("Produits vétérinaires"),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  SwitchListTile(
                    value: _noVetTreatment,
                    onChanged: _saving ? null : (v) => setState(() => _noVetTreatment = v),
                    title: const Text("Aucun traitement"),
                  ),
                  if (!_noVetTreatment) ...[
                    if (_loadingVetItems)
                      const LinearProgressIndicator(),
                    if (_vetItems.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 8),
                        child: Text(
                          "Aucun produit disponible",
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    for (int i = 0; i < _vetLines.length; i++) _vetLineRow(i),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _saving ? null : () => setState(() => _vetLines.add(_VetLine())),
                        icon: const Icon(Icons.add),
                        label: const Text("Ajouter produit"),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _vetNoteCtrl,
                      enabled: !_saving,
                      decoration: const InputDecoration(
                        labelText: "Note (optionnel)",
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),

          _sectionTitle("Mortalité"),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  TextField(
                    controller: _mortalityQtyCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: "Nombre de morts"),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _mortalityCauseCtrl,
                    decoration: const InputDecoration(labelText: "Cause (optionnel)"),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _mortalityNoteCtrl,
                    decoration: const InputDecoration(labelText: "Note (optionnel)"),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 18),

          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _saving ? null : _saveAll,
              icon: _saving
                  ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
                  : const Icon(Icons.save),
              label: Text(_saving ? "Enregistrement..." : "Enregistrer"),
            ),
          ),
          const SizedBox(height: 28),
        ],
      ),
    );
  }

  Widget _vetLineRow(int index) {
    final line = _vetLines[index];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: line.itemId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: "Produit",
                    border: OutlineInputBorder(),
                  ),
                  items: _vetItems
                      .map((it) => DropdownMenuItem<String>(
                    value: it.id,
                    child: Text(it.name),
                  ))
                      .toList(),
                  onChanged: _saving
                      ? null
                      : (v) {
                    setState(() {
                      line.itemId = v;
                      final it = _vetItems.where((e) => e.id == v).toList();
                      if (it.isNotEmpty) line.unitLabel = it.first.unitLabel;
                    });
                    if (v != null && v.isNotEmpty) {
                      _loadVetStockForLine(line, v);
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 100,
                child: TextField(
                  controller: line.qtyCtrl,
                  enabled: !_saving,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: "Qté",
                    helperText: line.unitLabel,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline),
                onPressed: _saving || _vetLines.length <= 1
                    ? null
                    : () {
                  setState(() {
                    final removed = _vetLines.removeAt(index);
                    removed.dispose();
                  });
                },
              ),
            ],
          ),

          // Affichage du stock pour le produit vétérinaire
          if (line.itemId != null && line.stockOnHand != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.orange.shade200),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.inventory, size: 14, color: Colors.orange.shade700),
                    const SizedBox(width: 4),
                    Text(
                      'Stock: ${line.stockOnHand} ${line.unitLabel}',
                      style: TextStyle(fontSize: 12, color: Colors.orange.shade700),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(t, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
    );
  }

  Widget _feedSectionWidget() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              value: (_selectedFeedItemId != null && _selectedFeedItemId!.isNotEmpty) ? _selectedFeedItemId : null,
              items: _feedItems
                  .map((e) => DropdownMenuItem<String>(
                value: e.id,
                child: Text(e.name),
              ))
                  .toList(),
              decoration: const InputDecoration(
                labelText: "Type d'aliment",
                border: OutlineInputBorder(),
              ),
              onChanged: (v) async {
                setState(() => _selectedFeedItemId = v);
                if (v != null) await _refreshItemStockOnHand(v, isFeed: true);
              },
            ),

            // Affichage du stock pour l'aliment sélectionné
            if (_selectedFeedItemId != null && _feedStockOnHand != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.inventory, size: 16, color: Colors.green.shade700),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Stock disponible: $_feedStockOnHand ${_feedUnit ?? "sacs"}',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _feedBagsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Quantité utilisée",
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: () async {
                    await _estimateFeed();
                    if (_feedEstimatedKg != null) {
                      _showSnack("Estimation: ~${_feedEstimatedKg!.toStringAsFixed(1)} kg");
                    }
                  },
                  icon: const Icon(Icons.auto_graph),
                  label: const Text("Estimer"),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _traySectionWidget() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<String>(
              value: (_selectedTrayItemId != null && _selectedTrayItemId!.isNotEmpty) ? _selectedTrayItemId : null,
              items: _trayItems
                  .map((e) => DropdownMenuItem<String>(
                value: e.id,
                child: Text(e.name),
              ))
                  .toList(),
              decoration: const InputDecoration(
                labelText: "Type d'alvéole",
                border: OutlineInputBorder(),
              ),
              onChanged: (v) async {
                setState(() => _selectedTrayItemId = v);
                if (v != null) await _refreshItemStockOnHand(v, isFeed: false);
              },
            ),

            // Affichage du stock pour le type d'alvéole sélectionné
            if (_selectedTrayItemId != null && _trayStockOnHand != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: Colors.blue.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.inventory, size: 16, color: Colors.blue.shade700),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Stock: $_trayStockOnHand alvéoles',
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _trayCartonsCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Cartons (12 alvéoles)",
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _trayTraysCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Alvéoles",
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _gradeRow(String label, TextEditingController trays, TextEditingController isolated) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox(width: 72, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700))),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: trays,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "Alvéoles",
                  helperText: "30 oeufs / alvéole",
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: isolated,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "Isolés",
                  helperText: "1..29",
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _brokenRow() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const SizedBox(width: 72, child: Text("Casse", style: TextStyle(fontWeight: FontWeight.w700))),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _brokenTraysCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: "Alvéoles"),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _brokenIsolatedCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: "Isolés",
                  helperText: "1..29",
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VetItem {
  final String id;
  final String name;
  final String unitLabel;
  final bool isVet;
  final String type;
  final String category;
  final String kind;

  const _VetItem({
    required this.id,
    required this.name,
    required this.unitLabel,
    required this.isVet,
    this.type = '',
    this.category = '',
    this.kind = '',
  });
}

class _VetLine {
  String? itemId;
  final TextEditingController qtyCtrl = TextEditingController(text: '0');
  int? stockOnHand;
  String unitLabel = 'unité';

  void dispose() => qtyCtrl.dispose();
}