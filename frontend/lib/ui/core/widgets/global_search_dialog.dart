import 'package:flutter/material.dart';
import 'package:genui/genui.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../data/services/analytics_fastapi_client.dart';
import '../../../data/services/core_django_client.dart';
import 'dashboard_icon_picker.dart';

import '../l10n/app_localizations.dart';
import 'skeleton_loader.dart';
/// Modular system-wide search dialog powered by Flutter GenUI SDK.
class GlobalSearchDialog extends StatefulWidget {
  const GlobalSearchDialog({
    super.key,
    required this.initialQuery,
    required this.coreDjangoClient,
    required this.fastapiClient,
  });

  final String initialQuery;
  final CoreDjangoClient coreDjangoClient;
  final AnalyticsFastApiClient fastapiClient;

  @override
  State<GlobalSearchDialog> createState() => _GlobalSearchDialogState();
}

class _GlobalSearchDialogState extends State<GlobalSearchDialog> {
  late final SurfaceController _surfaceController;
  bool _loading = true;
  String? _error;

  List<Map<String, Object?>> _users = const [];
  List<Map<String, Object?>> _clients = const [];
  List<Map<String, Object?>> _dashboards = const [];
  List<Map<String, Object?>> _reports = const [];
  List<Map<String, Object?>> _bases = const [];

  @override
  void initState() {
    super.initState();
    _surfaceController = SurfaceController(
      catalogs: [Catalog(const [])],
    );
    _runSearch(widget.initialQuery);
  }

  @override
  void dispose() {
    _surfaceController.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = query.trim();
      final djangoFuture = widget.coreDjangoClient.globalSearch(q);
      final tablesFuture = widget.fastapiClient.getTables().catchError(
            (_) => <Map<String, Object?>>[],
          );

      final results = await Future.wait([djangoFuture, tablesFuture]);
      final djangoData = results[0] as Map<String, Object?>;
      final allTables = results[1] as List<Map<String, Object?>>;

      final matchingBases = allTables.where((t) {
        final name = (t['name'] ?? t['table'] ?? '').toString().toLowerCase();
        return name.contains(q.toLowerCase());
      }).map((t) {
        final name = (t['name'] ?? t['table'] ?? '').toString();
        return <String, Object?>{
          'id': name,
          'title': name,
          'subtitle': t['temporary'] == true ? 'CSV Temporário' : 'Base DuckDB',
        };
      }).toList();

      if (!mounted) return;
      setState(() {
        _users = (djangoData['users'] as List? ?? const [])
            .cast<Map<String, Object?>>();
        _clients = (djangoData['clients'] as List? ?? const [])
            .cast<Map<String, Object?>>();
        _dashboards = (djangoData['dashboards'] as List? ?? const [])
            .cast<Map<String, Object?>>();
        _reports = (djangoData['reports'] as List? ?? const [])
            .cast<Map<String, Object?>>();
        _bases = matchingBases;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _navigateTo(String route) {
    Navigator.of(context).pop();
    context.go(route);
  }

  Widget _buildSection(
    String title,
    IconData icon,
    List<Map<String, Object?>> items,
    void Function(Map<String, Object?> item) onTap, {
    IconData Function(Map<String, Object?> item)? itemIconBuilder,
  }) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(icon, size: 16),
              const SizedBox(width: 6),
              Text(
                '$title (${items.length})',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ],
          ),
        ),
        ...items.map(
          (item) => ListTile(
            dense: true,
            leading: Icon(
              itemIconBuilder != null ? itemIconBuilder(item) : icon,
              size: 18,
            ),
            title: Text('${item['title'] ?? ''}'),
            subtitle: Text('${item['subtitle'] ?? ''}'),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14),
            onTap: () => onTap(item),
          ),
        ),
        const Divider(height: 12),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final total = _users.length +
        _clients.length +
        _dashboards.length +
        _reports.length +
        _bases.length;

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.search_rounded),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Resultados para "${widget.initialQuery}"'),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        height: 440,
        child: _loading
            ? const ListSkeleton(itemCount: 7, dense: true)
            : _error != null
                ? Center(child: Text('Erro na busca: $_error'))
                : total == 0
                    ? Center(
                        child: Text(AppLocalizations.tr('Nenhum resultado encontrado.')),
                      )
                    : ListView(
                        children: [
                          _buildSection(
                            'Dashboards',
                            Icons.dashboard_rounded,
                            _dashboards,
                            (d) => _navigateTo(
                              '${AppRoutes.dashboardView}?id=${d['id']}',
                            ),
                            itemIconBuilder: (d) =>
                                dashboardIconFor(d['icon_name']),
                          ),
                          _buildSection(
                            'Relatórios',
                            Icons.collections_bookmark_rounded,
                            _reports,
                            (_) => _navigateTo(AppRoutes.reportBuilder),
                          ),
                          _buildSection(
                            'Bases (Data Lake)',
                            Icons.storage_rounded,
                            _bases,
                            (_) => _navigateTo('/analytics-explorer'),
                          ),
                          _buildSection(
                            'Clientes',
                            Icons.business_rounded,
                            _clients,
                            (_) => _navigateTo(AppRoutes.accounts),
                          ),
                          _buildSection(
                            'Usuários',
                            Icons.person_rounded,
                            _users,
                            (_) => _navigateTo(AppRoutes.users),
                          ),
                        ],
                      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(AppLocalizations.tr('Fechar')),
        ),
      ],
    );
  }
}
