import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

class DepotBrokenSaleScreen extends StatefulWidget {
  final String farmId;
  final String depotId;
  final String depotName;

  const DepotBrokenSaleScreen({
    super.key,
    required this.farmId,
    required this.depotId,
    required this.depotName,
  });

  @override
  State<DepotBrokenSaleScreen> createState() => _DepotBrokenSaleScreenState();
}

class _DepotBrokenSaleScreenState extends State<DepotBrokenSaleScreen> {
  final _db = FirebaseFirestore.instance;

  static const int _eggsPerTray = 30;

  final _traysCtrl = TextEditingController(text: "0");
  final _priceCtrl = TextEditingController(text: "0");
  final _paidCtrl = TextEditingController(text: "0");
  final _manualCustomerCtrl = TextEditingController();

  bool _withPayment = false;
  bool _saving = false;

  final DateTime _date = DateTime.now();

  String _iso(DateTime d) =>
      "${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}";

  int _i(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  void _snack(String msg, {bool ok = true}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), backgroundColor: ok ? Colors.green : Colors.red),
    );
  }

  Future<void> _save() async {
    if (_saving) return;

    final trays = _i(_traysCtrl);
    final unitPrice = _i(_priceCtrl);
    final paid = _withPayment ? _i(_paidCtrl) : 0;

    if (trays <= 0) {
      _snack("Nombre d’alvéoles invalide", ok: false);
      return;
    }

    final eggs = trays * _eggsPerTray;
    final totalAmount = trays * unitPrice;

    final depotStockRef = _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('stocks_eggs')
        .doc('DEPOT_${widget.depotId}');

    final saleRef = _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('depot_sales')
        .doc();

    final movementRef = _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('egg_movements')
        .doc(saleRef.id);

    setState(() => _saving = true);

    try {
      await _db.runTransaction((tx) async {
        final stockSnap = await tx.get(depotStockRef);
        final data = stockSnap.data() ?? {};
        final brokenTotal = (data['brokenTotalEggs'] ?? 0) as int;

        if (brokenTotal < eggs) {
          throw Exception("Stock de casses insuffisant");
        }

        final now = FieldValue.serverTimestamp();

        tx.update(depotStockRef, {
          'brokenTotalEggs': FieldValue.increment(-eggs),
          'updatedAt': now,
        });

        tx.set(saleRef, {
          'type': 'BROKEN_SALE',
          'date': _iso(_date),
          'depotId': widget.depotId,
          'depotName': widget.depotName,
          'broken': {
            'trays': trays,
            'eggs': eggs,
          },
          'unitPricePerTray': unitPrice,
          'totalAmount': totalAmount,
          'amountPaid': paid,
          'amountDue': totalAmount - paid,
          'paymentStatus':
          totalAmount == 0 ? 'PAID' : (paid >= totalAmount ? 'PAID' : 'PARTIAL'),
          'customer': {
            'kind': 'MANUAL',
            'name': _manualCustomerCtrl.text.isEmpty
                ? (unitPrice == 0 ? 'Cession gratuite' : 'Client non précisé')
                : _manualCustomerCtrl.text,
          },
          'createdAt': now,
          'source': 'mobile_app',
        });

        tx.set(movementRef, {
          'type': 'BROKEN_SALE',
          'direction': 'OUT',
          'eggs': eggs,
          'trays': trays,
          'totalAmount': totalAmount,
          'createdAt': now,
        });
      });

      _snack("Casses enregistrées");
      _traysCtrl.text = "0";
      _priceCtrl.text = "0";
      _paidCtrl.text = "0";
      _manualCustomerCtrl.clear();
      setState(() => _withPayment = false);
    } catch (e) {
      _snack(e.toString(), ok: false);
    } finally {
      setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stockStream = _db
        .collection('farms')
        .doc(widget.farmId)
        .collection('stocks_eggs')
        .doc('DEPOT_${widget.depotId}')
        .snapshots();

    return Scaffold(
      appBar: AppBar(title: Text("Casses dépôt – ${widget.depotName}")),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: stockStream,
        builder: (context, snap) {
          final brokenEggs = snap.data?.data()?['brokenTotalEggs'] ?? 0;
          final traysAvail = brokenEggs ~/ _eggsPerTray;

          return SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Card(
                  child: ListTile(
                    title: const Text("Stock casses"),
                    subtitle: Text("$traysAvail alvéoles ($brokenEggs œufs)"),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _traysCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: "Alvéoles à céder / vendre",
                    helperText: "Max: $traysAvail",
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _priceCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: "Prix par alvéole (0 = cession)",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _manualCustomerCtrl,
                  decoration: const InputDecoration(
                    labelText: "Bénéficiaire / Client",
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  value: _withPayment,
                  onChanged: (v) => setState(() => _withPayment = v),
                  title: const Text("Encaissement"),
                ),
                if (_withPayment)
                  TextField(
                    controller: _paidCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: "Montant encaissé",
                      border: OutlineInputBorder(),
                    ),
                  ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.save),
                    label: const Text("Enregistrer"),
                    onPressed: _saving ? null : _save,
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
