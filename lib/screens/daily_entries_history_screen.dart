import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/quantity_decimal.dart';

import '../models/building.dart';
import 'daily_entry_detail_screen.dart';

class DailyEntriesHistoryScreen extends StatefulWidget {
  final Building building;
  final String farmId;

  const DailyEntriesHistoryScreen({
    super.key,
    required this.building,
    this.farmId = 'farm_nkoteng',
  });

  @override
  State<DailyEntriesHistoryScreen> createState() =>
      _DailyEntriesHistoryScreenState();
}

class _DailyEntriesHistoryScreenState extends State<DailyEntriesHistoryScreen> {
  final _db = FirebaseFirestore.instance;

  bool _loading = false;
  String? _error;

  // Filtre de dates (optionnel)
  DateTime? _fromDate;
  DateTime? _toDate;

  // Pagination
  static const int _pageSize = 20;
  DocumentSnapshot<Map<String, dynamic>>? _lastDoc;
  bool _hasMore = true;

  final List<QueryDocumentSnapshot<Map<String, dynamic>>> _rows = [];

  String _dateIso(DateTime d) {
    return "${d.year.toString().padLeft(4, '0')}-"
        "${d.month.toString().padLeft(2, '0')}-"
        "${d.day.toString().padLeft(2, '0')}";
  }

  DateTime _startOfDay(DateTime d) => DateTime(d.year, d.month, d.day);
  DateTime _endOfDay(DateTime d) => DateTime(d.year, d.month, d.day, 23, 59, 59);

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Query<Map<String, dynamic>> _baseQuery() {
    Query<Map<String, dynamic>> q = _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('daily_entries')
        .where('buildingId', isEqualTo: widget.building.id);

    // Filtre de période (date ISO en string)
    if (_fromDate != null) {
      q = q.where('date', isGreaterThanOrEqualTo: _dateIso(_fromDate!));
    }
    if (_toDate != null) {
      q = q.where('date', isLessThanOrEqualTo: _dateIso(_toDate!));
    }

    return q.orderBy('date', descending: true);
  }

  Future<void> _refresh() async {
    setState(() {
      _loading = true;
      _error = null;
      _rows.clear();
      _lastDoc = null;
      _hasMore = true;
    });

    try {
      await _loadMore();
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadMore() async {
    if (!_hasMore) return;

    Query<Map<String, dynamic>> q = _baseQuery().limit(_pageSize);
    if (_lastDoc != null) {
      q = q.startAfterDocument(_lastDoc!);
    }

    final snap = await q.get();
    if (snap.docs.isEmpty) {
      setState(() => _hasMore = false);
      return;
    }

    setState(() {
      _rows.addAll(snap.docs);
      _lastDoc = snap.docs.last;
      if (snap.docs.length < _pageSize) _hasMore = false;
    });
  }

  Future<void> _pickFromDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _fromDate ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null) {
      setState(() => _fromDate = _startOfDay(picked));
      await _refresh();
    }
  }

  Future<void> _pickToDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _toDate ?? now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null) {
      setState(() => _toDate = _endOfDay(picked));
      await _refresh();
    }
  }

  Future<void> _clearFilters() async {
    setState(() {
      _fromDate = null;
      _toDate = null;
    });
    await _refresh();
  }

  String _summaryLine(Map<String, dynamic> data) {
    final eggs = data['eggs'] as Map<String, dynamic>? ?? {};
    final goodByGrade = eggs['goodByGrade'] as Map<String, dynamic>? ?? {};
    final brokenTotal = eggs['brokenTotalEggs'] as int? ?? 0;

    final feed = data['feed'] as Map<String, dynamic>? ?? {};
    final water = data['water'] as Map<String, dynamic>? ?? {};
    final mort = data['mortality'] as Map<String, dynamic>? ?? {};
    final trays = data['traysUsage'] as Map<String, dynamic>? ?? {};
    final vet = data['vet'] as Map<String, dynamic>? ?? {};

    // Calculer le total des bons œufs
    int totalEggs = 0;
    for (final g in ['SMALL', 'MEDIUM', 'LARGE', 'XL']) {
      totalEggs += goodByGrade[g] as int? ?? 0;
    }

    final feedBags = feed['bags50'] as num? ?? 0;
    final waterL = water['liters'] as int? ?? 0;
    final mortQty = mort['qty'] as int? ?? 0;
    final traysQty = trays['qtyTrays'] as int? ?? 0;

    final bool vetNone = vet['none'] == true;
    final bool vetHasItems = vet['items'] != null && (vet['items'] as List).isNotEmpty;

    final parts = <String>[];
    if (totalEggs > 0) parts.add("Ponte $totalEggs");
    if (brokenTotal > 0) parts.add("Casses $brokenTotal");
    if (feedBags > 0) parts.add("Alim ${DecimalQuantity.display(feedBags)} sacs");
    if (waterL > 0) parts.add("Eau $waterL L");
    if (traysQty > 0) parts.add("Alvéoles $traysQty");
    if (mortQty > 0) parts.add("Mort $mortQty");
    if (vetNone) {
      parts.add("Véto: aucun");
    } else if (vetHasItems) {
      parts.add("Véto: oui");
    }

    return parts.isEmpty ? "Aucune donnée saisie" : parts.join(" • ");
  }

  @override
  Widget build(BuildContext context) {
    final title = "Historique – ${widget.building.name}";

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
            tooltip: "Rafraîchir",
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: _loading ? null : _pickFromDate,
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    _fromDate == null ? "Du" : "Du ${_dateIso(_fromDate!)}",
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _loading ? null : _pickToDate,
                  icon: const Icon(Icons.calendar_month),
                  label: Text(
                    _toDate == null ? "Au" : "Au ${_dateIso(_toDate!)}",
                  ),
                ),
                TextButton(
                  onPressed: (_loading || (_fromDate == null && _toDate == null))
                      ? null
                      : _clearFilters,
                  child: const Text("Effacer filtre"),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          Expanded(
            child: _error != null
                ? Center(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  "Erreur: $_error",
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            )
                : ListView.separated(
              itemCount: _rows.length + 1,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                if (index == _rows.length) {
                  if (_loading && _rows.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  if (!_hasMore) {
                    return Padding(
                      padding: const EdgeInsets.all(16),
                      child: Center(
                        child: Text(
                          _rows.isEmpty
                              ? "Aucun jour agrégé pour l’instant.\nUtilise “Importer l'historique” ou fais des saisies avec “Enregistrer tout”."
                              : "Fin de liste",
                          textAlign: TextAlign.center,
                        ),
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.all(16),
                    child: Center(
                      child: OutlinedButton.icon(
                        onPressed: _loading
                            ? null
                            : () async {
                          setState(() => _loading = true);
                          try {
                            await _loadMore();
                          } catch (e) {
                            setState(() => _error = e.toString());
                          } finally {
                            if (mounted) setState(() => _loading = false);
                          }
                        },
                        icon: const Icon(Icons.expand_more),
                        label: const Text("Charger plus"),
                      ),
                    ),
                  );
                }

                final doc = _rows[index];
                final data = doc.data();
                final date = (data['date'] ?? '').toString();
                final subtitle = _summaryLine(data);

                return ListTile(
                  title: Text(
                    date.isEmpty ? doc.id : date,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(subtitle),
                  trailing: Icon(
                    Icons.chevron_right,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => DailyEntryDetailScreen(
                          farmId: widget.farmId,
                          building: widget.building,
                          dailyEntryDocId: doc.id,
                          dateIso: date,
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
