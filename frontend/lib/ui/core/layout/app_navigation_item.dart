import 'package:flutter/material.dart';

/// Shared navigation destinations used across Sidebar, Rail, and BottomBar.
class AppNavigationItem {
  const AppNavigationItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.path,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String path;
}

const List<AppNavigationItem> appNavigationItems = [
  AppNavigationItem(
    label: 'Dashboard',
    icon: Icons.dashboard_outlined,
    selectedIcon: Icons.dashboard_rounded,
    path: '/dashboard',
  ),
  AppNavigationItem(
    label: 'Usuários',
    icon: Icons.group_outlined,
    selectedIcon: Icons.group_rounded,
    path: '/users',
  ),
  AppNavigationItem(
    label: 'Contas',
    icon: Icons.apartment_outlined,
    selectedIcon: Icons.apartment_rounded,
    path: '/accounts',
  ),
  AppNavigationItem(
    label: 'Administração',
    icon: Icons.admin_panel_settings_outlined,
    selectedIcon: Icons.admin_panel_settings_rounded,
    path: '/admin',
  ),
  AppNavigationItem(
    label: 'Data Lake',
    icon: Icons.analytics_outlined,
    selectedIcon: Icons.analytics_rounded,
    path: '/analytics-explorer',
  ),
  AppNavigationItem(
    label: 'Chat IA',
    icon: Icons.chat_bubble_outline_rounded,
    selectedIcon: Icons.chat_bubble_rounded,
    path: '/ai-chat',
  ),
  AppNavigationItem(
    label: 'Visual IA',
    icon: Icons.auto_awesome_outlined,
    selectedIcon: Icons.auto_awesome_rounded,
    path: '/visual-analytics',
  ),
  AppNavigationItem(
    label: 'Análises por Cliente',
    icon: Icons.bar_chart_outlined,
    selectedIcon: Icons.bar_chart_rounded,
    path: '/client-reports',
  ),
  AppNavigationItem(
    label: 'Montar Relatório',
    icon: Icons.collections_bookmark_outlined,
    selectedIcon: Icons.collections_bookmark_rounded,
    path: '/report-builder',
  ),
  AppNavigationItem(
    label: 'Canvas',
    icon: Icons.grid_view_outlined,
    selectedIcon: Icons.grid_view_rounded,
    path: '/dashboard-canvas',
  ),
  AppNavigationItem(
    label: 'Meus Dashboards',
    icon: Icons.view_quilt_outlined,
    selectedIcon: Icons.view_quilt_rounded,
    path: '/dashboards-list',
  ),
  AppNavigationItem(
    label: 'Auditoria',
    icon: Icons.security_outlined,
    selectedIcon: Icons.security_rounded,
    path: '/audit',
  ),
  AppNavigationItem(
    label: 'Servidor',
    icon: Icons.monitor_heart_outlined,
    selectedIcon: Icons.monitor_heart_rounded,
    path: '/server-monitor',
  ),
  AppNavigationItem(
    label: 'Inflação MV',
    icon: Icons.trending_up_outlined,
    selectedIcon: Icons.trending_up_rounded,
    path: '/inflation-builder',
  ),
  AppNavigationItem(
    label: 'Estatística',
    icon: Icons.functions_outlined,
    selectedIcon: Icons.functions_rounded,
    path: '/statistical-lab',
  ),
  AppNavigationItem(
    label: 'Repositório',
    icon: Icons.folder_outlined,
    selectedIcon: Icons.folder_rounded,
    path: '/repository',
  ),
  AppNavigationItem(
    label: 'Fontes API',
    icon: Icons.api_outlined,
    selectedIcon: Icons.api_rounded,
    path: '/api-sources',
  ),
  AppNavigationItem(
    label: 'Cargas ETL',
    icon: Icons.sync_outlined,
    selectedIcon: Icons.sync_rounded,
    path: '/data-sync',
  ),
  AppNavigationItem(
    label: 'Notebooks',
    icon: Icons.science_outlined,
    selectedIcon: Icons.science_rounded,
    path: '/notebooks',
  ),
  AppNavigationItem(
    label: 'Forecast LSTM',
    icon: Icons.show_chart_outlined,
    selectedIcon: Icons.show_chart_rounded,
    path: '/forecast',
  ),
  AppNavigationItem(
    label: 'Configurações',
    icon: Icons.tune_outlined,
    selectedIcon: Icons.tune_rounded,
    path: '/settings',
  ),
  AppNavigationItem(
    label: 'Perfis de Acesso',
    icon: Icons.shield_outlined,
    selectedIcon: Icons.shield_rounded,
    path: '/access-profiles',
  ),
];

/// Pairs a navigation item with its fixed [GoRouter] `StatefulShellBranch` index
/// so the sidebar display order can be freely customized without touching the router.
class OrderedNavEntry {
  const OrderedNavEntry({
    required this.branchIndex,
    required this.item,
  });

  final int branchIndex;
  final AppNavigationItem item;
}

/// Visual order of items in the navigation sidebar.
///
/// Simply reorder the route paths below to change the sidebar order.
/// Any route omitted from this list is automatically appended at the end
/// using its default order from [appNavigationItems].
const List<String> appNavigationOrder = [
  '/dashboard',
  '/dashboards-list',
  '/report-builder',
  '/client-reports',
  '/dashboard-canvas',
  '/visual-analytics',
  '/ai-chat',
  '/notebooks',
  '/forecast',
  '/statistical-lab',
  '/inflation-builder',
  '/analytics-explorer',
  '/repository',
  '/api-sources',
  '/data-sync',
  '/accounts',
  '/users',
  '/admin',
  '/access-profiles',
  '/audit',
  '/server-monitor',
  '/settings',
];

/// Returns [appNavigationItems] sorted according to [order], preserving each
/// item's original `GoRouter` [OrderedNavEntry.branchIndex].
List<OrderedNavEntry> buildOrderedNavigationItems({
  List<String> order = appNavigationOrder,
}) {
  final byPath = <String, OrderedNavEntry>{
    for (var i = 0; i < appNavigationItems.length; i++)
      appNavigationItems[i].path: OrderedNavEntry(
        branchIndex: i,
        item: appNavigationItems[i],
      ),
  };

  final result = <OrderedNavEntry>[];
  final added = <String>{};

  for (final path in order) {
    final entry = byPath[path];
    if (entry != null && added.add(path)) {
      result.add(entry);
    }
  }

  for (final item in appNavigationItems) {
    if (added.add(item.path)) {
      result.add(byPath[item.path]!);
    }
  }

  return result;
}

