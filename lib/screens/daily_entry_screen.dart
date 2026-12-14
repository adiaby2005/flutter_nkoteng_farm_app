import 'dart:math';
import 'dart:convert';
import '../services/business_api.dart';
import '../services/quantity_decimal.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../models/building.dart';
import '../services/active_lot_service.dart';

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
  double? _feedStockOnHand;
  String? _dailyRequestId;
  String? _dailyFingerprint;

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
  int _strictInt(TextEditingController c) {
    final t=c.text.trim();
    if(t.isEmpty) return 0;
    final q=int.tryParse(t);
    if(q==null || q<0) throw const FormatException('Quantité entière positive attendue.');
    return q;
  }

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
          _feedStockOnHand = ((data?['qtyOnHand'] ?? data?['qty']) as num?)?.toDouble() ?? 0;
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
    setState(() => _saving = true);
    try {
      final isolated=[_smallIsolatedCtrl,_mediumIsolatedCtrl,_largeIsolatedCtrl,_xlIsolatedCtrl,_brokenIsolatedCtrl];
      for(final c in isolated) {
        if(_strictInt(c)>29) throw const FormatException('Œufs isolés : maximum 29.');
      }
      final eggs = <String,int>{'SMALL':_strictInt(_smallTraysCtrl)*30+_strictInt(_smallIsolatedCtrl),'MEDIUM':_strictInt(_mediumTraysCtrl)*30+_strictInt(_mediumIsolatedCtrl),'LARGE':_strictInt(_largeTraysCtrl)*30+_strictInt(_largeIsolatedCtrl),'XL':_strictInt(_xlTraysCtrl)*30+_strictInt(_xlIsolatedCtrl)};
      final broken=_strictInt(_brokenTraysCtrl)*30+_strictInt(_brokenIsolatedCtrl);
      final bags=DecimalQuantity.parse(_feedBagsCtrl.text);
      final cartons=_strictInt(_trayCartonsCtrl), trays=_strictInt(_trayTraysCtrl);
      final liters=_strictInt(_waterLitersCtrl), mort=_strictInt(_mortalityQtyCtrl);
      final vetItems=<Map<String,dynamic>>[];
      if(!_noVetTreatment) {
        for(final line in _vetLines) {
          final qty=_strictInt(line.qtyCtrl);
          if(qty>0) vetItems.add({'itemId':line.itemId,'qtyUsed':qty});
        }
      }
      final sections=<String,dynamic>{
        if(eggs.values.any((q)=>q>0)||broken>0) 'eggs':{'goodByGrade':eggs,'brokenTotalEggs':broken},
        if(bags>0) 'feed':{'feedItemId':_selectedFeedItemId,'bags50':bags},
        if(cartons>0||trays>0) 'traysUsage':{'itemId':_selectedTrayItemId,'cartons':cartons,'trays':trays},
        if(liters>0||_waterNoteCtrl.text.trim().isNotEmpty) 'water':{'mode':_waterMode,'liters':liters,'note':_waterNoteCtrl.text.trim()},
        if(mort>0||_mortalityCauseCtrl.text.trim().isNotEmpty||_mortalityNoteCtrl.text.trim().isNotEmpty) 'mortality':{'qty':mort,'cause':_mortalityCauseCtrl.text.trim(),'note':_mortalityNoteCtrl.text.trim()},
        if(!_noVetTreatment && (vetItems.isNotEmpty||_vetNoteCtrl.text.trim().isNotEmpty)) 'vet':{'none':false,'items':vetItems,'note':_vetNoteCtrl.text.trim()},
      };
      // Une absence de saisie ne remet pas une rubrique existante à zéro.
      // « Aucun traitement » est enregistré seulement s'il n'y a pas déjà de traitement.
      if(_noVetTreatment) sections['vet']={'none':true,'items':<dynamic>[],'note':''};
      final payload=<String,dynamic>{'buildingId':widget.building.id,'date':_dateIso(_date),'mode':'entry','sections':sections};
      final fp=jsonEncode(payload);
      if(_dailyFingerprint!=fp){_dailyFingerprint=fp;_dailyRequestId=BusinessApi.newRequestId();}
      await BusinessApi.call('nkSaveDailyReport',{...payload,'requestId':_dailyRequestId});
      if(!mounted) return;
      _dailyRequestId=null;_dailyFingerprint=null;
      _clearEggsInputs();_feedBagsCtrl.text='0';_trayCartonsCtrl.text='0';_trayTraysCtrl.text='0';_waterLitersCtrl.text='0';_waterNoteCtrl.clear();_mortalityQtyCtrl.text='0';_mortalityCauseCtrl.clear();_mortalityNoteCtrl.clear();
      for(final l in _vetLines){l.qtyCtrl.text='0';}_vetNoteCtrl.clear();
      _snack('Saisie enregistrée',ok:true);
      if(_selectedFeedItemId!=null) await _refreshItemStockOnHand(_selectedFeedItemId!,isFeed:true);
      if(_selectedTrayItemId!=null) await _refreshItemStockOnHand(_selectedTrayItemId!,isFeed:false);
    } catch(e) { _snack('Erreur : $e',ok:false); }
    finally {if(mounted)setState(()=>_saving=false);}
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
                _snack("Saisie antérieure : utilisez Modifier pour corriger une rubrique existante", ok: true);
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
              subtitle: Text(isToday ? "Aujourd'hui" : "Saisie antérieure"),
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
          const Text("Saisissez le total de sacs consommés pour cette journée (virgule ou point, jusqu’à trois décimales)."),
          const SizedBox(height: 8),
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
                          'Stock disponible: ${DecimalQuantity.display(_feedStockOnHand)} ${_feedUnit ?? "sacs"}',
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
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: "Sacs consommés (ex : 1,75)",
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