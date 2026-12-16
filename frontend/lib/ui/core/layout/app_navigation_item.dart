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
    label: 'SQL Editor',
    icon: Icons.code_outlined,
    selectedIcon: Icons.code_rounded,
    path: '/sql-editor',
  ),
  AppNavigationItem(
    label: 'Formulários',
    icon: Icons.dynamic_form_outlined,
    selectedIcon: Icons.dynamic_form_rounded,
    path: '/forms-demo',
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
    label: 'Live WS',
    icon: Icons.bolt_outlined,
    selectedIcon: Icons.bolt_rounded,
    path: '/live-perspective',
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
    label: 'Relatórios',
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
    label: 'Configurações',
    icon: Icons.tune_outlined,
    selectedIcon: Icons.tune_rounded,
    path: '/settings',
  ),
];

