import 'dart:developer' as developer;
import 'package:material_ui/material_ui.dart';
import '../services/dashboard_service.dart';
import 'package:fl_chart/fl_chart.dart'; // Ajoutez cette dépendance dans pubspec.yaml

class AdminDashboardScreen extends StatefulWidget {
  const AdminDashboardScreen({super.key});

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  bool _loading = true;
  Map<String, dynamic> _eggsStats = {};
  List<Map<String, dynamic>> _production7Days = [];
  List<Map<String, dynamic>> _mortality7Days = [];
  double _totalSales = 0;
  double _totalExpenses = 0;
  double _totalPurchases = 0;
  Map<String, dynamic> _recoveries = {};
  List<Map<String, dynamic>> _criticalStocks = [];
  int _totalSubjects = 0;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    setState(() => _loading = true);

    try {
      final eggsStats = await DashboardService.getEggsStats();
      final production7Days = await DashboardService.getLast7DaysProduction();
      final mortality7Days = await DashboardService.getLast7DaysMortality();
      final totalSales = await DashboardService.getTotalSales();
      final totalExpenses = await DashboardService.getTotalExpenses();
      final totalPurchases = await DashboardService.getTotalPurchases();
      final recoveries = await DashboardService.getRecoveriesStats();
      final criticalStocks = await DashboardService.getCriticalStocks();
      final totalSubjects = await DashboardService.getTotalSubjects();

      setState(() {
        _eggsStats = eggsStats;
        _production7Days = production7Days;
        _mortality7Days = mortality7Days;
        _totalSales = totalSales;
        _totalExpenses = totalExpenses;
        _totalPurchases = totalPurchases;
        _recoveries = recoveries;
        _criticalStocks = criticalStocks;
        _totalSubjects = totalSubjects;
        _loading = false;
      });
    } catch (e) {
      developer.log('Erreur chargement dashboard:', error: e.runtimeType);
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard Admin'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadDashboardData,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
        onRefresh: _loadDashboardData,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              // Résumé rapide
              _buildQuickSummary(),
              const SizedBox(height: 12),

              // Graphique production
              _buildProductionChart(),
              const SizedBox(height: 12),

              // Graphique mortalité
              _buildMortalityChart(),
              const SizedBox(height: 12),

              // Statistiques financières
              _buildFinancialStats(),
              const SizedBox(height: 12),

              // Stocks critiques
              _buildCriticalStocks(),
              const SizedBox(height: 12),

              // Recouvrements
              _buildRecoveriesCard(),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickSummary() {
    final goodTotal = _eggsStats['totalGood'] ?? 0;
    final brokenTotal = _eggsStats['totalBroken'] ?? 0;
    final byGrade = _eggsStats['byGrade'] as Map? ?? {};

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Résumé ferme',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),

            // Ligne 1
            Row(
              children: [
                Expanded(
                  child: _buildStatItem(
                    icon: Icons.egg,
                    value: '$goodTotal',
                    label: 'Œufs bons',
                    color: Colors.orange,
                  ),
                ),
                Expanded(
                  child: _buildStatItem(
                    icon: Icons.egg_alt,
                    value: '$brokenTotal',
                    label: 'Œufs cassés',
                    color: Colors.red,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Ligne 2
            Row(
              children: [
                Expanded(
                  child: _buildStatItem(
                    icon: Icons.pets,
                    value: '$_totalSubjects',
                    label: 'Sujets',
                    color: Colors.green,
                  ),
                ),
                Expanded(
                  child: _buildStatItem(
                    icon: Icons.shopping_cart,
                    value: '${_criticalStocks.length}',
                    label: 'Stocks critiques',
                    color: Colors.red,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Détail par calibre
            const Text(
              'Répartition par calibre:',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                _buildGradeChip('SMALL', byGrade['SMALL'] ?? 0, Colors.blue),
                _buildGradeChip('MEDIUM', byGrade['MEDIUM'] ?? 0, Colors.green),
                _buildGradeChip('LARGE', byGrade['LARGE'] ?? 0, Colors.orange),
                _buildGradeChip('XL', byGrade['XL'] ?? 0, Colors.purple),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem({
    required IconData icon,
    required String value,
    required String label,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGradeChip(String grade, int value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            grade,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            value.toString(),
            style: const TextStyle(fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildProductionChart() {
    if (_production7Days.isEmpty) {
      return const SizedBox();
    }

    final maxProduction = _production7Days.map((e) => e['production'] as int).reduce((a, b) => a > b ? a : b).toDouble();
    final maxY = maxProduction * 1.1; // 10% de marge

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Production des 7 derniers jours',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 200,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: maxY,
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        return BarTooltipItem(
                          '${_production7Days[groupIndex]['date']}\n${rod.toY} œufs',
                          const TextStyle(color: Colors.white),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    show: true,
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) {
                          if (value.toInt() >= 0 && value.toInt() < _production7Days.length) {
                            return Text(_production7Days[value.toInt()]['date']);
                          }
                          return const Text('');
                        },
                      ),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  barGroups: List.generate(_production7Days.length, (i) {
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: _production7Days[i]['production'].toDouble(),
                          color: Colors.blue,
                          width: 16,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(4),
                            topRight: Radius.circular(4),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMortalityChart() {
    if (_mortality7Days.isEmpty) {
      return const SizedBox();
    }

    final maxMortality = _mortality7Days.map((e) => e['mortality'] as int).reduce((a, b) => a > b ? a : b).toDouble();
    final maxY = maxMortality * 1.1;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Mortalité des 7 derniers jours',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 200,
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  maxY: maxY,
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        return BarTooltipItem(
                          '${_mortality7Days[groupIndex]['date']}\n${rod.toY} sujets',
                          const TextStyle(color: Colors.white),
                        );
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    show: true,
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) {
                          if (value.toInt() >= 0 && value.toInt() < _mortality7Days.length) {
                            return Text(_mortality7Days[value.toInt()]['date']);
                          }
                          return const Text('');
                        },
                      ),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  barGroups: List.generate(_mortality7Days.length, (i) {
                    return BarChartGroupData(
                      x: i,
                      barRods: [
                        BarChartRodData(
                          toY: _mortality7Days[i]['mortality'].toDouble(),
                          color: Colors.red,
                          width: 16,
                          borderRadius: const BorderRadius.only(
                            topLeft: Radius.circular(4),
                            topRight: Radius.circular(4),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinancialStats() {
    final profit = _totalSales - (_totalExpenses + _totalPurchases);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Finances',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),

            // Ventes
            ListTile(
              leading: const Icon(Icons.point_of_sale, color: Colors.green),
              title: const Text('Total ventes'),
              trailing: Text(
                '${_totalSales.toStringAsFixed(0)} FCFA',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.green,
                ),
              ),
            ),

            // Achats intrants
            ListTile(
              leading: const Icon(Icons.shopping_cart, color: Colors.orange),
              title: const Text('Achats intrants'),
              trailing: Text(
                '${_totalPurchases.toStringAsFixed(0)} FCFA',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.orange,
                ),
              ),
            ),

            // Dépenses
            ListTile(
              leading: const Icon(Icons.receipt, color: Colors.red),
              title: const Text('Dépenses diverses'),
              trailing: Text(
                '${_totalExpenses.toStringAsFixed(0)} FCFA',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                ),
              ),
            ),

            const Divider(),

            // Bénéfice
            ListTile(
              leading: Icon(
                profit >= 0 ? Icons.trending_up : Icons.trending_down,
                color: profit >= 0 ? Colors.green : Colors.red,
              ),
              title: const Text(
                'Résultat net',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              trailing: Text(
                '${profit.toStringAsFixed(0)} FCFA',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: profit >= 0 ? Colors.green : Colors.red,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCriticalStocks() {
    if (_criticalStocks.isEmpty) {
      return const SizedBox();
    }

    return Card(
      color: Colors.red.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.warning_amber, color: Colors.red),
                const SizedBox(width: 8),
                const Text(
                  'Stocks critiques',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ..._criticalStocks.map((stock) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(stock['name']),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.red,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${stock['qty']} ${stock['unit']}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildRecoveriesCard() {
    final totalDue = _recoveries['totalDue'] ?? 0;
    final unpaidCount = _recoveries['unpaidCount'] ?? 0;
    final partialCount = _recoveries['partialCount'] ?? 0;

    if (totalDue == 0) return const SizedBox();

    return Card(
      color: Colors.orange.shade50,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.currency_exchange, color: Colors.orange),
                const SizedBox(width: 8),
                const Text(
                  'Recouvrements',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ListTile(
              title: const Text('Total à recouvrer'),
              trailing: Text(
                '${totalDue.toStringAsFixed(0)} FCFA',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.orange,
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: _buildRecoveryBadge(
                    'Impayés',
                    '$unpaidCount',
                    Colors.red,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildRecoveryBadge(
                    'Partiels',
                    '$partialCount',
                    Colors.orange,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecoveryBadge(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }
}