import 'package:cloud_firestore/cloud_firestore.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import '../services/business_api.dart';
import '../services/purchase_service.dart';

class ItemPurchaseScreen extends StatefulWidget {
  final String itemId;
  final String itemName;
  final String unitLabel;

  const ItemPurchaseScreen({
    super.key,
    required this.itemId,
    required this.itemName,
    required this.unitLabel,
  });

  @override
  State<ItemPurchaseScreen> createState() => _ItemPurchaseScreenState();
}

class _ItemPurchaseScreenState extends State<ItemPurchaseScreen> {
  final _quantityCtrl = TextEditingController(text: '1');
  final _unitPriceCtrl = TextEditingController();
  final _supplierCtrl = TextEditingController();
  final _invoiceCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  DateTime _purchaseDate = DateTime.now();
  bool _saving = false;
  String? _requestId, _fingerprint;
  String? _message;

  @override
  void dispose() {
    _quantityCtrl.dispose();
    _unitPriceCtrl.dispose();
    _supplierCtrl.dispose();
    _invoiceCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  int _parseInt(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;
  double _parseDouble(TextEditingController c) => double.tryParse(c.text.trim()) ?? 0.0;

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _purchaseDate,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _purchaseDate = picked);
    }
  }

  Future<void> _save() async {
    final quantity = _parseInt(_quantityCtrl);
    if (quantity <= 0) {
      setState(() => _message = "Quantité doit être > 0");
      return;
    }

    final unitPrice = _parseDouble(_unitPriceCtrl);
    if (unitPrice <= 0) {
      setState(() => _message = "Prix unitaire doit être > 0");
      return;
    }

    setState(() {
      _saving = true;
      _message = null;
    });

    try {
      final fp=jsonEncode([widget.itemId,quantity,unitPrice,_purchaseDate.millisecondsSinceEpoch,_supplierCtrl.text.trim(),_invoiceCtrl.text.trim(),_notesCtrl.text.trim()]);
      if(_fingerprint!=fp){_fingerprint=fp;_requestId=BusinessApi.newRequestId();}
      await PurchaseService.addPurchase(
        requestId:_requestId,
        itemId: widget.itemId,
        quantity: quantity,
        unitPrice: unitPrice,
        purchaseDate: _purchaseDate,
        supplier: _supplierCtrl.text.trim(),
        invoiceNumber: _invoiceCtrl.text.trim(),
        notes: _notesCtrl.text.trim(),
      );

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('✅ Achat enregistré')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() => _message = "Erreur: $e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final totalAmount = _parseInt(_quantityCtrl) * _parseDouble(_unitPriceCtrl);

    return Scaffold(
      appBar: AppBar(
        title: Text('Achat - ${widget.itemName}'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Informations d\'achat',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 16),

                  // Quantité
                  TextField(
                    controller: _quantityCtrl,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Quantité',
                      suffixText: widget.unitLabel,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Prix unitaire
                  TextField(
                    controller: _unitPriceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Prix unitaire (FCFA)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Total calculé
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.blue.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total:', style: TextStyle(fontWeight: FontWeight.bold)),
                        Text('${totalAmount.toStringAsFixed(0)} FCFA',
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Date d'achat
                  ListTile(
                    leading: const Icon(Icons.calendar_today),
                    title: const Text('Date d\'achat'),
                    subtitle: Text('${_purchaseDate.day}/${_purchaseDate.month}/${_purchaseDate.year}'),
                    trailing: const Icon(Icons.edit),
                    onTap: _pickDate,
                  ),
                  const Divider(),

                  // Fournisseur
                  TextField(
                    controller: _supplierCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Fournisseur (optionnel)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // N° facture
                  TextField(
                    controller: _invoiceCtrl,
                    decoration: const InputDecoration(
                      labelText: 'N° Facture (optionnel)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Notes
                  TextField(
                    controller: _notesCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Notes (optionnel)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),

          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.shopping_cart),
            label: Text(_saving ? 'Enregistrement...' : 'Enregistrer l\'achat'),
          ),

          if (_message != null) ...[
            const SizedBox(height: 12),
            Text(_message!, style: const TextStyle(color: Colors.red)),
          ],
        ],
      ),
    );
  }
}