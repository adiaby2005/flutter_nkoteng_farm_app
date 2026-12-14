import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/expense_service.dart';
import 'expense_entry_screen.dart';

class ExpensesListScreen extends StatefulWidget {
  const ExpensesListScreen({super.key});

  @override
  State<ExpensesListScreen> createState() => _ExpensesListScreenState();
}

class _ExpensesListScreenState extends State<ExpensesListScreen> {
  String _selectedFilter = 'TOUS';
  final List<String> _filters = ['TOUS', ...ExpenseService.getCategories()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dépenses'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () async {
              final result = await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ExpenseEntryScreen(),
                ),
              );
              if (result == true) {
                setState(() {});
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Filtres horizontaux
            Container(
              height: 60,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: _filters.length,
                itemBuilder: (context, index) {
                  final filter = _filters[index];
                  final isSelected = _selectedFilter == filter;

                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(filter),
                      selected: isSelected,
                      onSelected: (selected) {
                        setState(() {
                          _selectedFilter = selected ? filter : 'TOUS';
                        });
                      },
                      selectedColor: Colors.blue.shade100,
                    ),
                  );
                },
              ),
            ),

            // Liste des dépenses
            Expanded(
              child: _buildExpensesList(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExpensesList() {
    Stream<QuerySnapshot<Map<String, dynamic>>> stream;

    if (_selectedFilter != 'TOUS') {
      stream = ExpenseService.streamExpensesByCategory(_selectedFilter);
    } else {
      stream = ExpenseService.streamAllExpenses();
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.error_outline, size: 48, color: Colors.red),
                  const SizedBox(height: 16),
                  Text(
                    'Erreur: ${snap.error}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.red),
                  ),
                ],
              ),
            ),
          );
        }

        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snap.data!.docs;

        if (docs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.receipt_long,
                  size: 80,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 16),
                Text(
                  'Aucune dépense',
                  style: TextStyle(
                    fontSize: 18,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Appuyez sur + pour ajouter',
                  style: TextStyle(color: Colors.grey.shade500),
                ),
              ],
            ),
          );
        }

        // Calcul du total
        double total = 0;
        final Map<String, double> categoryTotals = {};

        for (final doc in docs) {
          final data = doc.data();
          final amount = (data['amount'] as num?)?.toDouble() ?? 0;
          final category = data['category'] as String? ?? 'AUTRE';

          total += amount;
          categoryTotals[category] = (categoryTotals[category] ?? 0) + amount;
        }

        return Column(
          children: [
            // Carte de résumé
            Padding(
              padding: const EdgeInsets.all(12),
              child: Card(
                color: Colors.blue.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Total:',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '${total.toStringAsFixed(0)} FCFA',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue.shade700,
                            ),
                          ),
                        ],
                      ),
                      if (_selectedFilter == 'TOUS' && docs.length > 1) ...[
                        const Divider(height: 16),
                        ...categoryTotals.entries.map((entry) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(entry.key),
                                Text(
                                  '${entry.value.toStringAsFixed(0)} FCFA',
                                  style: const TextStyle(fontWeight: FontWeight.w500),
                                ),
                              ],
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // Liste des dépenses
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: docs.length,
                itemBuilder: (context, index) {
                  final doc = docs[index];
                  final data = doc.data();

                  final date = (data['expenseDate'] as Timestamp?)?.toDate();
                  final category = data['category'] as String? ?? 'AUTRE';
                  final amount = (data['amount'] as num?)?.toDouble() ?? 0;
                  final description = data['description'] as String? ?? '';
                  final paymentMethod = data['paymentMethod'] as String?;
                  final supplier = data['supplier'] as String?;
                  final invoiceNumber = data['invoiceNumber'] as String?;
                  final notes = data['notes'] as String?;

                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Theme(
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        leading: CircleAvatar(
                          backgroundColor: _getCategoryColor(category),
                          child: Text(
                            category.substring(0, 1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        title: Text(
                          description,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${date?.day}/${date?.month}/${date?.year} • $category'),
                            Text(
                              '${amount.toStringAsFixed(0)} FCFA',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.red,
                              ),
                            ),
                          ],
                        ),
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) async {
                            if (value == 'edit') {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ExpenseEntryScreen(
                                    expenseId: doc.id,
                                    initialData: data,
                                  ),
                                ),
                              );
                              setState(() {});
                            } else if (value == 'delete') {
                              _showDeleteDialog(context, doc.id);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'edit',
                              child: Row(
                                children: [
                                  Icon(Icons.edit, size: 18),
                                  SizedBox(width: 8),
                                  Text('Modifier'),
                                ],
                              ),
                            ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(Icons.delete, size: 18, color: Colors.red),
                                  SizedBox(width: 8),
                                  Text('Supprimer'),
                                ],
                              ),
                            ),
                          ],
                        ),
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (paymentMethod != null) ...[
                                  const Text(
                                    'Mode de paiement:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey,
                                    ),
                                  ),
                                  Text(paymentMethod),
                                  const SizedBox(height: 8),
                                ],
                                if (supplier != null) ...[
                                  const Text(
                                    'Fournisseur:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey,
                                    ),
                                  ),
                                  Text(supplier),
                                  const SizedBox(height: 8),
                                ],
                                if (invoiceNumber != null) ...[
                                  const Text(
                                    'N° Facture:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey,
                                    ),
                                  ),
                                  Text(invoiceNumber),
                                  const SizedBox(height: 8),
                                ],
                                if (notes != null) ...[
                                  const Text(
                                    'Notes:',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w500,
                                      color: Colors.grey,
                                    ),
                                  ),
                                  Text(notes),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  Color _getCategoryColor(String category) {
    switch (category) {
      case 'ÉLECTRICITÉ':
        return Colors.amber.shade700;
      case 'EAU':
        return Colors.blue.shade700;
      case 'GAZ':
        return Colors.orange.shade700;
      case 'CARBURANT':
        return Colors.deepOrange.shade700;
      case 'TRANSPORT':
        return Colors.purple.shade700;
      case 'MAINTENANCE':
        return Colors.brown.shade700;
      case 'ÉQUIPEMENT':
        return Colors.indigo.shade700;
      case 'SALAIRE':
        return Colors.green.shade700;
      case 'FORMATION':
        return Colors.teal.shade700;
      case 'FRAIS VÉTÉRINAIRES':
        return Colors.pink.shade700;
      case 'FRAIS ADMINISTRATIFS':
        return Colors.cyan.shade700;
      case 'LOYER':
        return Colors.deepPurple.shade700;
      case 'ASSURANCE':
        return Colors.lightBlue.shade700;
      case 'TÉLÉPHONE/INTERNET':
        return Colors.lightGreen.shade700;
      case 'PUBLICITÉ':
        return Colors.red.shade700;
      case 'AUTRE':
        return Colors.grey.shade700;
      default:
        return Colors.indigo.shade700;
    }
  }

  Future<void> _showDeleteDialog(BuildContext context, String expenseId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirmation'),
        content: const Text('Voulez-vous vraiment supprimer cette dépense ?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Annuler'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
            ),
            child: const Text('Supprimer'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await ExpenseService.deleteExpense(expenseId);
        if (mounted && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('✅ Dépense supprimée')),
          );
          setState(() {});
        }
      } catch (e) {
        if (mounted && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('❌ Erreur: $e')),
          );
        }
      }
    }
  }
}