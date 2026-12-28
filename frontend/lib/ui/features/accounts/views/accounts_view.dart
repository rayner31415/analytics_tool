import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/models/organization_account.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../view_models/accounts_view_model.dart';

import '../../../core/l10n/app_localizations.dart';
/// Multi-account / workspace directory and quota overview screen.
class AccountsView extends StatefulWidget {
  const AccountsView({
    super.key,
    required this.viewModel,
  });

  final AccountsViewModel viewModel;

  @override
  State<AccountsView> createState() => _AccountsViewState();
}

class _AccountsViewState extends State<AccountsView> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.viewModel.searchQuery;
    widget.viewModel.addListener(_syncSearchQuery);
    if (widget.viewModel.allAccounts.isEmpty && !widget.viewModel.isLoading) {
      widget.viewModel.load();
    }
  }

  void _syncSearchQuery() {
    if (_searchController.text != widget.viewModel.searchQuery) {
      _searchController.value = TextEditingValue(
        text: widget.viewModel.searchQuery,
        selection: TextSelection.collapsed(
          offset: widget.viewModel.searchQuery.length,
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.viewModel.removeListener(_syncSearchQuery);
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openCreateAccountDialog() async {
    final nameController = TextEditingController();
    final ownerController = TextEditingController();
    var selectedPlan = AccountPlan.growth;
    var selectedRegion = 'southamerica-east1';
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(AppLocalizations.tr('Nova conta / workspace')),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.tr('Nome da organização'),
                      hintText: 'Ex.: TechPay Brasil',
                    ),
                    validator: (value) => (value == null || value.trim().isEmpty)
                        ? 'Informe o nome da organização'
                        : null,
                  ),
                  const SizedBox(height: AppTokens.space12),
                  TextFormField(
                    controller: ownerController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.tr('E-mail do responsável'),
                      hintText: 'cto@empresa.com',
                    ),
                    validator: (value) {
                      final v = value?.trim() ?? '';
                      if (v.isEmpty || !v.contains('@')) {
                        return 'Informe um e-mail válido';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppTokens.space12),
                  AppDropdownMenu<AccountPlan>(
                    initialSelection: selectedPlan,
                    labelText: AppLocalizations.tr('Plano'),
                    entries: [
                      for (final plan in AccountPlan.values)
                        DropdownMenuEntry(value: plan, label: plan.label),
                    ],
                    onSelected: (value) {
                      if (value != null) {
                        setDialogState(() => selectedPlan = value);
                      }
                    },
                  ),
                  const SizedBox(height: AppTokens.space12),
                  AppDropdownMenu<String>(
                    initialSelection: selectedRegion,
                    labelText: AppLocalizations.tr('Região dos dados'),
                    entries: const [
                      DropdownMenuEntry(
                        value: 'southamerica-east1',
                        label: 'São Paulo (southamerica-east1)',
                      ),
                      DropdownMenuEntry(
                        value: 'us-east1',
                        label: 'EUA Leste (us-east1)',
                      ),
                      DropdownMenuEntry(
                        value: 'europe-west1',
                        label: 'Europa (europe-west1)',
                      ),
                    ],
                    onSelected: (value) {
                      if (value != null) {
                        setDialogState(() => selectedRegion = value);
                      }
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(AppLocalizations.tr('Cancelar')),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.of(context).pop(true);
                }
              },
              child: Text(AppLocalizations.tr('Criar conta')),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await widget.viewModel.createAccount(
        name: nameController.text,
        ownerEmail: ownerController.text,
        plan: selectedPlan,
        region: selectedRegion,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Conta "${nameController.text.trim()}" criada.')),
        );
      }
    }

    nameController.dispose();
    ownerController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        final accounts = vm.filteredAccounts;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < AppTokens.compactMaxWidth;
            final pagePadding = isCompact
                ? AppTokens.pagePaddingCompact
                : AppTokens.pagePaddingWide;
            final availableWidth = constraints.maxWidth -
                (isCompact ? AppTokens.space32 : AppTokens.space48);

            return SingleChildScrollView(
              padding: pagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: AppLocalizations.tr('Contas e Workspaces'),
                    subtitle:
                        AppLocalizations.tr('Administre organizações, planos, consumo de eventos e contexto ativo'),
                    actions: [
                      OutlinedButton.icon(
                        onPressed:
                            vm.isLoading ? null : () => vm.load(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(AppLocalizations.tr('Atualizar')),
                      ),
                      FilledButton.icon(
                        onPressed:
                            vm.isMutating ? null : _openCreateAccountDialog,
                        icon: const Icon(Icons.add_business_rounded, size: 18),
                        label: Text(AppLocalizations.tr('Nova conta')),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.space20),
                  SectionCard(
                    child: Wrap(
                      spacing: AppTokens.space12,
                      runSpacing: AppTokens.space12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 220,
                            maxWidth: 340,
                          ),
                          child: TextField(
                            controller: _searchController,
                            onChanged: vm.setSearchQuery,
                            decoration: InputDecoration(
                              hintText: AppLocalizations.tr('Filtrar contas por nome ou responsável...'),
                              prefixIcon: Icon(Icons.search_rounded),
                            ),
                          ),
                        ),
                        for (final status in AccountStatus.values)
                          FilterChip(
                            label: Text(status.label),
                            selected: vm.statusFilter == status,
                            onSelected: (selected) =>
                                vm.setStatusFilter(selected ? status : null),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.space16),
                  if (vm.isLoading && vm.allAccounts.isEmpty)
                    const SizedBox(
                      height: 360,
                      child: ListSkeleton(
                        itemCount: 6,
                        leadingCircle: false,
                        showTrailing: true,
                      ),
                    )
                  else if (vm.errorMessage != null)
                    EmptyStateView(
                      icon: Icons.error_outline_rounded,
                      title: AppLocalizations.tr('Erro ao carregar contas'),
                      message: vm.errorMessage!,
                      actionLabel: 'Tentar novamente',
                      onAction: () => vm.load(forceRefresh: true),
                    )
                  else if (accounts.isEmpty)
                    EmptyStateView(
                      icon: Icons.domain_disabled_rounded,
                      title: AppLocalizations.tr('Nenhuma conta encontrada'),
                      message: AppLocalizations.tr('Nenhuma organização corresponde ao filtro atual.'),
                      actionLabel: 'Limpar filtros',
                      onAction: () {
                        _searchController.clear();
                        vm.setSearchQuery('');
                        vm.setStatusFilter(null);
                      },
                    )
                  else
                    _AccountsGrid(
                      accounts: accounts,
                      activeAccountId: vm.activeAccount?.id,
                      availableWidth: availableWidth,
                      onSelectWorkspace: (account) {
                        vm.selectActiveAccount(account.id);
                        context.go('/dashboard');
                      },
                      onOpenDetails: (account) =>
                          context.go('/accounts/${account.id}'),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _AccountsGrid extends StatelessWidget {
  const _AccountsGrid({
    required this.accounts,
    required this.activeAccountId,
    required this.availableWidth,
    required this.onSelectWorkspace,
    required this.onOpenDetails,
  });

  final List<OrganizationAccount> accounts;
  final String? activeAccountId;
  final double availableWidth;
  final ValueChanged<OrganizationAccount> onSelectWorkspace;
  final ValueChanged<OrganizationAccount> onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final columns = availableWidth >= 900 ? 2 : 1;
    const spacing = AppTokens.space16;
    final cardWidth = (availableWidth - spacing * (columns - 1)) / columns;

    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final account in accounts)
          SizedBox(
            width: cardWidth > 260 ? cardWidth : availableWidth,
            child: _AccountCard(
              account: account,
              isActiveWorkspace: account.id == activeAccountId,
              onSelectWorkspace: () => onSelectWorkspace(account),
              onOpenDetails: () => onOpenDetails(account),
            ),
          ),
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.isActiveWorkspace,
    required this.onSelectWorkspace,
    required this.onOpenDetails,
  });

  final OrganizationAccount account;
  final bool isActiveWorkspace;
  final VoidCallback onSelectWorkspace;
  final VoidCallback onOpenDetails;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;
    final usagePercent = (account.quotaUsageRatio * 100).toStringAsFixed(0);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusLg),
        side: BorderSide(
          color: isActiveWorkspace
              ? theme.colorScheme.primary
              : semantic.borderSubtle,
          width: isActiveWorkspace ? 1.6 : 1,
        ),
      ),
      child: Padding(
        padding: AppTokens.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(account.name, style: theme.textTheme.titleLarge),
                      const SizedBox(height: AppTokens.space2),
                      Text(
                        '${account.slug} • ${account.ownerEmail}',
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.space8),
                StatusBadge(
                  label: account.status.label,
                  tone: switch (account.status) {
                    AccountStatus.active => BadgeTone.success,
                    AccountStatus.trial => BadgeTone.info,
                    AccountStatus.suspended => BadgeTone.danger,
                  },
                ),
              ],
            ),
            const SizedBox(height: AppTokens.space16),
            Wrap(
              spacing: AppTokens.space8,
              runSpacing: AppTokens.space8,
              children: [
                StatusBadge(
                  label: 'Plano ${account.plan.label}',
                  tone: BadgeTone.neutral,
                ),
                StatusBadge(
                  label: '${account.activeSeats}/${account.plan.seatLimit} assentos',
                  tone: BadgeTone.neutral,
                ),
                StatusBadge(
                  label: account.region,
                  tone: BadgeTone.neutral,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.space16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(AppLocalizations.tr('Cota mensal de eventos'), style: theme.textTheme.bodySmall),
                Text(
                  '$usagePercent%',
                  style: AppTypography.tabular(theme.textTheme.labelMedium),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.space8),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppTokens.radiusPill),
              child: LinearProgressIndicator(
                value: account.quotaUsageRatio,
                minHeight: 8,
                backgroundColor: semantic.surfaceSubtle,
              ),
            ),
            const SizedBox(height: AppTokens.space16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: onOpenDetails,
                  child: Text(AppLocalizations.tr('Detalhes')),
                ),
                const SizedBox(width: AppTokens.space8),
                FilledButton.tonal(
                  onPressed: isActiveWorkspace ? null : onSelectWorkspace,
                  child: Text(
                    isActiveWorkspace ? 'Workspace ativo' : 'Abrir dashboard',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

