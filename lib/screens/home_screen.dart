import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_profile.dart';
import 'admin_users_screen.dart';
import 'permission_profiles_screen.dart';
import 'commercial_preflight_screen.dart';
import 'farm_layout_screen.dart';
import 'farm_cutover_screen.dart';
import 'central_egg_inventory_screen.dart';
import 'daily_report_workspace_screen.dart';
import 'commercial_workspace_screen.dart';
import 'real_inputs_screen.dart';
import 'real_subjects_screen.dart';
import 'treasury_screen.dart';
import 'sheets_supervision_screen.dart';
import 'historical_archive_screen.dart';
import 'nk12_period_dashboard.dart';
import 'central_egg_loss_screen.dart';
import 'buildings_screen.dart';
import 'clients_screen.dart';
import 'depots_screen.dart';
import 'farm_stock_screen.dart';
import 'egg_transfer_farm_to_depot_screen.dart';
import 'egg_transfers_history_screen.dart';
import 'items_stock_screen.dart';
import 'subject_transfer_screen.dart';
import 'subjects_overview_screen.dart';
import 'all_purchases_screen.dart';
import 'subject_sales_history_screen.dart';
import 'building_selection_screen.dart';
import 'expenses_list_screen.dart';
import 'admin_dashboard_screen.dart'; // ✅ NOUVEAU : Dashboard Admin

class HomeScreen extends StatelessWidget {
  final UserProfile profile;
  const HomeScreen({super.key, required this.profile});

  void _go(BuildContext context, Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  Color _roleColor(String role) {
    switch (role) {
      case 'ADMIN':
        return Colors.red;
      case 'VETERINAIRE':
        return Colors.teal;
      case 'DEPOT':
        return Colors.indigo;
      case 'FERMIER':
      default:
        return Colors.green;
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('farms').doc(profile.farmId)
        .collection('commercial_cutover').doc('current').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError || !snapshot.hasData) {
          return Scaffold(appBar: AppBar(title: const Text('Nkoteng Farm App'), actions: [
            IconButton(onPressed: () async => FirebaseAuth.instance.signOut(), icon: const Icon(Icons.logout))]),
            body: Center(child: snapshot.hasError
              ? const Text('État de mise en service indisponible.', style: TextStyle(color: Colors.red))
              : const CircularProgressIndicator()));
        }
        final phase = snapshot.data!.exists ? (snapshot.data!.data()?['phase'] as String? ?? 'UNKNOWN') : 'TRAINING';
        return _buildHome(context, phase);
      });
  }

  Widget _buildHome(BuildContext context, String phase) {
    final locked = phase != 'TRAINING';
    final live = phase == 'LIVE';
    final farmId = profile.farmId;

    final items = <_MenuItem>[
      // Bâtiments
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Bâtiments',
          subtitle: 'Lots actifs, rapports journaliers',
          icon: Icons.home_work,
          onTap: () => _go(context, BuildingsScreen(canManage: profile.isAdmin || profile.isVet || profile.isFarmer)),
        ),

      // Gestion intrants/stocks
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Intrants & stocks',
          subtitle: 'Produits vétérinaires, aliments, alvéoles',
          icon: Icons.inventory_2,
          onTap: () => _go(context, ItemsStockScreen(farmId: farmId)),
        ),

      // Achats et suivi des prix
      if (profile.isAdmin || profile.isVet)
        _MenuItem(
          title: 'Achats & suivi des prix',
          subtitle: 'Enregistrer les achats, voir l\'historique',
          icon: Icons.shopping_cart,
          onTap: () => _go(context, AllPurchasesScreen(farmId: farmId)),
        ),

      // Dépenses diverses
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Dépenses',
          subtitle: 'Électricité, eau, transport, salaires...',
          icon: Icons.receipt,
          onTap: () => _go(context, const ExpensesListScreen()),
        ),

      // Sujets - Vue d'ensemble
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Sujets - Vue ferme',
          subtitle: 'Effectifs par bâtiment, lots actifs',
          icon: Icons.pets,
          onTap: () => _go(context, const SubjectsOverviewScreen()),
        ),

      // Modifier lot actif
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Modifier lot actif',
          subtitle: 'Modifier la souche, l\'âge de départ',
          icon: Icons.edit,
          onTap: () => _go(context, const BuildingSelectionScreen()),
        ),

      // Transfert de sujets
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Transfert de sujets',
          subtitle: 'Déplacer des sujets entre bâtiments',
          icon: Icons.swap_horiz,
          onTap: () => _go(context, SubjectTransferScreen(farmId: farmId)),
        ),

      // Historique ventes/réformes
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Historique ventes/réformes',
          subtitle: 'Suivi des ventes et réformes de sujets',
          icon: Icons.history_edu,
          onTap: () => _go(context, SubjectSalesHistoryScreen(farmId: farmId)),
        ),

      // Dépôts
      if (profile.isAdmin || profile.isDepot)
        _MenuItem(
          title: 'Dépôts',
          subtitle: 'Réception, ventes, historique, recouvrements',
          icon: Icons.store,
          onTap: () => _go(context, DepotsScreen(farmId: farmId)),
        ),

      // Clients
      if (profile.isAdmin || profile.isDepot)
        _MenuItem(
          title: 'Clients',
          subtitle: 'Créer / modifier / supprimer',
          icon: Icons.people,
          onTap: () => _go(context, ClientsScreen(farmId: farmId)),
        ),

      // Stock ferme
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Stock ferme (œufs)',
          subtitle: 'FARM_GLOBAL + calcul bâtiments',
          icon: Icons.egg_alt,
          onTap: () => _go(context, FarmStockScreen(farmId: farmId)),
        ),

      // Transfert ferme → dépôt
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(
          title: 'Transfert ferme → dépôt',
          subtitle: 'Par carton (stock conservé en œufs)',
          icon: Icons.local_shipping,
          onTap: () => _go(context, EggTransferFarmToDepotScreen(farmId: farmId)),
        ),

      // Historique transferts
      if (profile.isAdmin || profile.isFarmer || profile.isVet || profile.isDepot)
        _MenuItem(
          title: 'Historique transferts',
          subtitle: 'Suivi des transferts ferme → dépôt',
          icon: Icons.history,
          onTap: () => _go(context, EggTransfersHistoryScreen(farmId: farmId)),
        ),

      // ✅ Dashboard Admin (NOUVEAU)
      if (profile.isAdmin)
        _MenuItem(
          title: 'Dashboard Admin',
          subtitle: 'Vue d\'ensemble de la ferme',
          icon: Icons.dashboard,
          onTap: () => _go(context, const AdminDashboardScreen()),
        ),

      if (profile.isAdmin)
        _MenuItem(
          title: 'Diagnostic avant bascule',
          subtitle: 'Stocks, livraisons et créances historiques (lecture seule)',
          icon: Icons.fact_check,
          onTap: () => _go(context, const CommercialPreflightScreen()),
        ),

      if (profile.isAdmin)
        _MenuItem(
          title: 'Bâtiments et zones de suivi',
          subtitle: 'Correspondances P1, P2 et PT',
          icon: Icons.home_work,
          onTap: () => _go(context, const FarmLayoutScreen()),
        ),

      if (profile.isAdmin)
        _MenuItem(title: 'Assistant de mise en service', subtitle: 'Gel et inventaires d’ouverture', icon: Icons.checklist,
          onTap: () => _go(context, const FarmCutoverScreen())),

      // Admin - Utilisateurs
      if (profile.isAdmin)
        _MenuItem(
          title: 'Admin - Utilisateurs',
          subtitle: 'Gestion des profils',
          icon: Icons.admin_panel_settings,
          onTap: () => _go(context, const AdminUsersScreen()),
        ),

      if (profile.isAdmin)
        _MenuItem(
          title: 'Admin - Profils et permissions',
          subtitle: 'Habilitations et affectations',
          icon: Icons.security,
          onTap: () => _go(context, const PermissionProfilesScreen()),
        ),
    ];

    final liveItems = <_MenuItem>[
      if (profile.isAdmin)
        _MenuItem(title: 'Trésorerie de la ferme', subtitle: 'Recettes, dépenses et règlements', icon: Icons.account_balance_wallet, onTap: () => _go(context, const TreasuryScreen())),
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(title: 'Volailles — exploitation réelle', subtitle: 'Effectifs, lots, sorties et transferts', icon: Icons.pets, onTap: () => _go(context, const RealSubjectsScreen())),
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(title: 'Rapport journalier consolidé', subtitle: 'P1, P2, PT • PDF et WhatsApp', icon: Icons.fact_check, onTap: () => _go(context, const DailyReportWorkspaceScreen())),
      if (profile.isAdmin)
        _MenuItem(title: 'Magasin central', subtitle: 'Stock et inventaire physique', icon: Icons.inventory_2, onTap: () => _go(context, const CentralEggInventoryScreen())),
      if (profile.isAdmin)
        _MenuItem(title: 'Pertes du magasin', subtitle: 'Gâtés, souris, autres pertes', icon: Icons.remove_circle_outline, onTap: () => _go(context, const CentralEggLossScreen())),
      if (profile.isAdmin || profile.isFarmer || profile.isVet)
        _MenuItem(title: 'Intrants réels et achats', subtitle: 'Stock courant, achats et ajustements', icon: Icons.shopping_cart, onTap: () => _go(context, const RealInputsScreen())),
      if (profile.isAdmin || profile.isDepot)
        _MenuItem(title: 'Commerce et distributeurs', subtitle: 'Tarifs, livraisons, ventes et règlements', icon: Icons.store, onTap: () => _go(context, CommercialWorkspaceScreen(role: profile.role))),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nkoteng Farm App'),
        actions: [
          IconButton(
            tooltip: 'Déconnexion',
            onPressed: () async => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  const CircleAvatar(child: Icon(Icons.person)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          profile.displayName.isNotEmpty ? profile.displayName : 'Utilisateur',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 2),
                        Text(profile.email),
                        const SizedBox(height: 8),
                        Chip(
                          label: Text(profile.role),
                          backgroundColor: _roleColor(profile.role).withValues(alpha: 0.12),
                          side: BorderSide(color: _roleColor(profile.role).withValues(alpha: 0.5)),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (locked) Padding(padding: const EdgeInsets.all(12), child: Text(live ? 'EXPLOITATION — données réelles' : 'Mise en service : anciens circuits suspendus.', style: TextStyle(color: live ? Colors.green : Colors.red))),
          if (profile.isAdmin) Card(child: ListTile(
            leading: const Icon(Icons.sync), title: const Text('Synchronisation Google Sheets'),
            subtitle: const Text('Supervision des files — lecture seule'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _go(context, const SheetsSupervisionScreen()),
          )),
          if (profile.isAdmin) Card(child: ListTile(
            leading: const Icon(Icons.archive), title: const Text('Archives historiques'),
            subtitle: const Text('Import contrôlé et consultation'),
            onTap: () => _go(context, const HistoricalArchiveScreen()),
          )),
          if (profile.isAdmin && phase == 'TRAINING') Card(child: ListTile(
            leading: const Icon(Icons.dashboard), title: const Text('Tableau de bord — démonstration'),
            subtitle: const Text('Données fictives locales, PDF et CSV de test'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _go(context, const Nk12PeriodDashboard(demo: true)),
          )),
          if (profile.isAdmin && live) Card(child: ListTile(
            leading: const Icon(Icons.dashboard), title: const Text('Tableau de bord réel'),
            subtitle: const Text('Périodes, production, trésorerie, PDF et CSV'),
            onTap: () => _go(context, const Nk12PeriodDashboard()),
          )),
          if (live) ...liveItems.map((e) => Card(child: ListTile(leading: Icon(e.icon), title: Text(e.title), subtitle: Text(e.subtitle), trailing: const Icon(Icons.chevron_right), onTap: e.onTap))),
          ...items.where((e) => !locked || {'Assistant de mise en service','Admin - Utilisateurs','Admin - Profils et permissions'}.contains(e.title)).map(
                (e) => Card(
              child: ListTile(
                leading: Icon(e.icon),
                title: Text(e.title),
                subtitle: Text(e.subtitle),
                trailing: const Icon(Icons.chevron_right),
                onTap: e.onTap,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MenuItem {
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  _MenuItem({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });
}