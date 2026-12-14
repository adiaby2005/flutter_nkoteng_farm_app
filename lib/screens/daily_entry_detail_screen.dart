import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/quantity_decimal.dart';
import '../models/building.dart';
import '../services/item_service.dart';
import 'daily_entry_edit_screen.dart';

class DailyEntryDetailScreen extends StatelessWidget {
  final String farmId;
  final Building building;
  final String dailyEntryDocId;
  final String dateIso;

  const DailyEntryDetailScreen({
    super.key,
    required this.farmId,
    required this.building,
    required this.dailyEntryDocId,
    required this.dateIso,
  });

  @override
  Widget build(BuildContext context) {
    final entryRef = FirebaseFirestore.instance
        .collection('farms')
        .doc(farmId)
        .collection('daily_entries')
        .doc(dailyEntryDocId);

    return Scaffold(
      appBar: AppBar(
        title: Text("Rapport du $dateIso"),
        actions: [
          IconButton(
            icon: const Icon(Icons.edit),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DailyEntryEditScreen(
                    farmId: farmId,
                    building: building,
                    dailyEntryDocId: dailyEntryDocId,
                    dateIso: dateIso,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: entryRef.snapshots(),
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Text('Erreur: ${snap.error}'));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (!snap.data!.exists) {
            return const Center(child: Text('Rapport introuvable'));
          }

          final data = snap.data!.data() ?? {};

          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context, data),
                const SizedBox(height: 16),
                _buildEggsSection(context, data),
                const SizedBox(height: 16),
                _buildWaterSection(context, data),
                const SizedBox(height: 16),
                _buildFeedSection(context, data),
                const SizedBox(height: 16),
                _buildTraysSection(context, data),
                const SizedBox(height: 16),
                _buildVetSection(context, data),
                const SizedBox(height: 16),
                _buildMortalitySection(context, data),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildHeader(BuildContext context, Map<String, dynamic> data) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              building.name,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text('Date: ${data['date'] ?? dateIso}'),
            Text('Source: ${data['source'] ?? 'inconnue'}'),
            if (data['updatedAt'] != null)
              Text('Dernière mise à jour: ${_formatTimestamp(data['updatedAt'])}'),
          ],
        ),
      ),
    );
  }

  Widget _buildEggsSection(BuildContext context, Map<String, dynamic> data) {
    final eggs = data['eggs'] as Map<String, dynamic>? ?? {};
    final goodByGrade = eggs['goodByGrade'] as Map<String, dynamic>? ?? {};
    final brokenTotal = eggs['brokenTotalEggs'] as int? ?? 0;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Œufs', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            ...['SMALL', 'MEDIUM', 'LARGE', 'XL'].map((grade) {
              final eggsCount = goodByGrade[grade] as int? ?? 0;
              final trays = eggsCount ~/ 30;
              final isolated = eggsCount % 30;
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 80,
                      child: Text(
                        _gradeName(grade),
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                    Expanded(
                      child: Text('$eggsCount œufs ($trays alv. + $isolated isolés)'),
                    ),
                  ],
                ),
              );
            }),
            const Divider(),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Casses')),
                Expanded(child: Text('$brokenTotal œufs')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedSection(BuildContext context, Map<String, dynamic> data) {
    final feed = data['feed'] as Map<String, dynamic>? ?? {};
    final itemId = feed['feedItemId']?.toString() ?? '';

    if (feed.isEmpty) return const SizedBox();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Aliments', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Quantité')),
                Expanded(child: Text('${DecimalQuantity.display(feed['bags50'])} sacs')),
              ],
            ),
            if (itemId.isNotEmpty)
              FutureBuilder<String>(
                future: ItemService.getItemName(itemId),
                builder: (context, snap) {
                  return Row(
                    children: [
                      const SizedBox(width: 80, child: Text('Produit')),
                      Expanded(
                        child: Text(
                          snap.data ?? itemId,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVetSection(BuildContext context, Map<String, dynamic> data) {
    final vet = data['vet'] as Map<String, dynamic>? ?? {};

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Produits vétérinaires', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (vet['none'] == true)
              const Text('Aucun traitement')
            else if (vet['items'] != null) ...[
              ...(vet['items'] as List).map((item) {
                final itemId = item['itemId']?.toString() ?? '';
                final qty = item['qtyUsed'] ?? 0;
                final unit = item['unitLabel'] ?? 'unité';

                return FutureBuilder<String>(
                  future: ItemService.getItemName(itemId),
                  builder: (context, snap) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '• ${snap.data ?? itemId}',
                              style: const TextStyle(fontWeight: FontWeight.w500),
                            ),
                          ),
                          Text('$qty $unit'),
                        ],
                      ),
                    );
                  },
                );
              }),
              if (vet['note'] != null && vet['note'].toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('Note: ${vet['note']}'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildWaterSection(BuildContext context, Map<String, dynamic> data) {
    final water = data['water'] as Map<String, dynamic>? ?? {};

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Eau', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Mode')),
                Expanded(
                  child: Text(water['mode'] == 'ESTIMATE' ? 'Estimé' : 'Manuel'),
                ),
              ],
            ),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Litres')),
                Expanded(child: Text('${water['liters'] ?? 0} L')),
              ],
            ),
            if (water['note'] != null && water['note'].toString().isNotEmpty) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  const SizedBox(width: 80, child: Text('Note')),
                  Expanded(child: Text(water['note'])),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTraysSection(BuildContext context, Map<String, dynamic> data) {
    final trays = data['traysUsage'] as Map<String, dynamic>? ?? {};
    final itemId = trays['itemId']?.toString() ?? '';

    if (trays.isEmpty) return const SizedBox();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Alvéoles', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Cartons')),
                Expanded(child: Text('${trays['cartons'] ?? 0} (12 alv./carton)')),
              ],
            ),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Alvéoles')),
                Expanded(child: Text('${trays['trays'] ?? 0}')),
              ],
            ),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Total')),
                Expanded(child: Text('${trays['qtyTrays'] ?? 0} alvéoles')),
              ],
            ),
            if (itemId.isNotEmpty)
              FutureBuilder<String>(
                future: ItemService.getItemName(itemId),
                builder: (context, snap) {
                  return Row(
                    children: [
                      const SizedBox(width: 80, child: Text('Type')),
                      Expanded(
                        child: Text(
                          snap.data ?? itemId,
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMortalitySection(BuildContext context, Map<String, dynamic> data) {
    final mort = data['mortality'] as Map<String, dynamic>? ?? {};

    if (mort.isEmpty) return const SizedBox();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mortalité', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(width: 80, child: Text('Quantité')),
                Expanded(child: Text('${mort['qty'] ?? 0}')),
              ],
            ),
            if (mort['cause'] != null && mort['cause'].toString().isNotEmpty)
              Row(
                children: [
                  const SizedBox(width: 80, child: Text('Cause')),
                  Expanded(child: Text(mort['cause'])),
                ],
              ),
            if (mort['note'] != null && mort['note'].toString().isNotEmpty)
              Row(
                children: [
                  const SizedBox(width: 80, child: Text('Note')),
                  Expanded(child: Text(mort['note'])),
                ],
              ),
          ],
        ),
      ),
    );
  }

  String _gradeName(String grade) {
    switch (grade) {
      case 'SMALL': return 'Petits';
      case 'MEDIUM': return 'Moyens';
      case 'LARGE': return 'Gros';
      case 'XL': return 'XL';
      default: return grade;
    }
  }

  String _formatTimestamp(dynamic ts) {
    if (ts is Timestamp) {
      final date = ts.toDate();
      return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute}';
    }
    return '';
  }
}