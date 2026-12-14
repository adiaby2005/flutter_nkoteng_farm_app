import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import '../services/expense_service.dart';

class ExpenseEntryScreen extends StatefulWidget {
  final String? expenseId; // Pour modification (optionnel)
  final Map<String, dynamic>? initialData; // Pour modification

  const ExpenseEntryScreen({
    super.key,
    this.expenseId,
    this.initialData,
  });

  @override
  State<ExpenseEntryScreen> createState() => _ExpenseEntryScreenState();
}

class _ExpenseEntryScreenState extends State<ExpenseEntryScreen> {
  final _formKey = GlobalKey<FormState>();

  // Contrôleurs
  final _amountCtrl = TextEditingController();
  final _descriptionCtrl = TextEditingController();
  final _paymentMethodCtrl = TextEditingController();
  final _supplierCtrl = TextEditingController();
  final _invoiceCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  DateTime _expenseDate = DateTime.now();
  String _selectedCategory = ExpenseService.getCategories().first;

  bool _saving = false;
  List<String> _categories = [];

  @override
  void initState() {
    super.initState();
    _categories = ExpenseService.getCategories();
    _loadInitialData();
  }

  void _loadInitialData() {
    if (widget.initialData != null) {
      final data = widget.initialData!;

      // Date
      if (data['expenseDate'] != null) {
        _expenseDate = (data['expenseDate'] as Timestamp).toDate();
      }

      // Catégorie
      if (data['category'] != null) {
        _selectedCategory = data['category'];
      }

      // Montant
      if (data['amount'] != null) {
        _amountCtrl.text = data['amount'].toString();
      }

      // Description
      if (data['description'] != null) {
        _descriptionCtrl.text = data['description'];
      }

      // Mode de paiement
      if (data['paymentMethod'] != null) {
        _paymentMethodCtrl.text = data['paymentMethod'];
      }

      // Fournisseur
      if (data['supplier'] != null) {
        _supplierCtrl.text = data['supplier'];
      }

      // N° facture
      if (data['invoiceNumber'] != null) {
        _invoiceCtrl.text = data['invoiceNumber'];
      }

      // Notes
      if (data['notes'] != null) {
        _notesCtrl.text = data['notes'];
      }
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _descriptionCtrl.dispose();
    _paymentMethodCtrl.dispose();
    _supplierCtrl.dispose();
    _invoiceCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _expenseDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _expenseDate = picked);
    }
  }

  Future<void> _save() async {
    if (_saving) return;

    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);

    try {
      final amount = double.tryParse(_amountCtrl.text.trim()) ?? 0;

      if (widget.expenseId == null) {
        // Nouvelle dépense
        await ExpenseService.addExpense(
          expenseDate: _expenseDate,
          category: _selectedCategory,
          amount: amount,
          description: _descriptionCtrl.text.trim(),
          paymentMethod: _paymentMethodCtrl.text.trim().isNotEmpty
              ? _paymentMethodCtrl.text.trim()
              : null,
          supplier: _supplierCtrl.text.trim().isNotEmpty
              ? _supplierCtrl.text.trim()
              : null,
          invoiceNumber: _invoiceCtrl.text.trim().isNotEmpty
              ? _invoiceCtrl.text.trim()
              : null,
          notes: _notesCtrl.text.trim().isNotEmpty
              ? _notesCtrl.text.trim()
              : null,
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('✅ Dépense enregistrée')),
          );
        }
      } else {
        // Modification
        await ExpenseService.updateExpense(
          expenseId: widget.expenseId!,
          expenseDate: _expenseDate,
          category: _selectedCategory,
          amount: amount,
          description: _descriptionCtrl.text.trim(),
          paymentMethod: _paymentMethodCtrl.text.trim().isNotEmpty
              ? _paymentMethodCtrl.text.trim()
              : null,
          supplier: _supplierCtrl.text.trim().isNotEmpty
              ? _supplierCtrl.text.trim()
              : null,
          invoiceNumber: _invoiceCtrl.text.trim().isNotEmpty
              ? _invoiceCtrl.text.trim()
              : null,
          notes: _notesCtrl.text.trim().isNotEmpty
              ? _notesCtrl.text.trim()
              : null,
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('✅ Dépense modifiée')),
          );
        }
      }

      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('❌ Erreur: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.expenseId != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? 'Modifier dépense' : 'Nouvelle dépense'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Date
            Card(
              child: ListTile(
                leading: const Icon(Icons.calendar_today),
                title: const Text('Date de la dépense'),
                subtitle: Text(
                  '${_expenseDate.day}/${_expenseDate.month}/${_expenseDate.year}',
                  style: const TextStyle(fontSize: 16),
                ),
                trailing: const Icon(Icons.edit),
                onTap: _saving ? null : _pickDate,
              ),
            ),
            const SizedBox(height: 12),

            // Catégorie
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Catégorie *',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _categories.map((category) {
                        final isSelected = _selectedCategory == category;
                        return ChoiceChip(
                          label: Text(category),
                          selected: isSelected,
                          onSelected: !_saving
                              ? (selected) {
                            if (selected) {
                              setState(() => _selectedCategory = category);
                            }
                          }
                              : null,
                          selectedColor: Colors.blue.shade100,
                          backgroundColor: Colors.grey.shade100,
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Montant
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextFormField(
                  controller: _amountCtrl,
                  keyboardType: TextInputType.number,
                  enabled: !_saving,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Le montant est obligatoire';
                    }
                    final amount = double.tryParse(value.trim());
                    if (amount == null || amount <= 0) {
                      return 'Montant invalide (doit être > 0)';
                    }
                    return null;
                  },
                  decoration: const InputDecoration(
                    labelText: 'Montant *',
                    prefixText: 'FCFA ',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Description
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextFormField(
                  controller: _descriptionCtrl,
                  enabled: !_saving,
                  maxLines: 2,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'La description est obligatoire';
                    }
                    return null;
                  },
                  decoration: const InputDecoration(
                    labelText: 'Description *',
                    hintText: 'Ex: Facture d\'électricité, Achat de matériel...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Mode de paiement (optionnel)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextFormField(
                  controller: _paymentMethodCtrl,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Mode de paiement (optionnel)',
                    hintText: 'Ex: Espèces, Carte, Virement...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Fournisseur (optionnel)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextFormField(
                  controller: _supplierCtrl,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Fournisseur (optionnel)',
                    hintText: 'Nom du fournisseur',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // N° facture (optionnel)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextFormField(
                  controller: _invoiceCtrl,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'N° Facture (optionnel)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Notes (optionnel)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: TextFormField(
                  controller: _notesCtrl,
                  enabled: !_saving,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Notes (optionnel)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Bouton d'enregistrement
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
                    : const Icon(Icons.save),
                label: Text(
                    _saving
                        ? 'Enregistrement...'
                        : (isEditing ? 'Modifier la dépense' : 'Enregistrer la dépense')
                ),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.all(16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}