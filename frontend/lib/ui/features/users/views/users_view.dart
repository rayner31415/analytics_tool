import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/models/managed_user.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/app_dropdown_menu.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../view_models/users_view_model.dart';

import '../../../core/l10n/app_localizations.dart';
/// User directory & access-control management screen.
class UsersView extends StatefulWidget {
  const UsersView({
    super.key,
    required this.viewModel,
  });

  final UsersViewModel viewModel;

  @override
  State<UsersView> createState() => _UsersViewState();
}

class _UsersViewState extends State<UsersView> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _searchController.text = widget.viewModel.searchQuery;
    widget.viewModel.addListener(_syncSearchQuery);
    if (widget.viewModel.totalCount == 0 && !widget.viewModel.isLoading) {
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

  Future<void> _openInviteDialog() async {
    final nameController = TextEditingController();
    final emailController = TextEditingController();
    var selectedRole = UserRole.analyst;
    final formKey = GlobalKey<FormState>();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(AppLocalizations.tr('Convidar novo usuário')),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: nameController,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.tr('Nome completo'),
                      hintText: 'Ex.: João Silva',
                    ),
                    validator: (value) => (value == null || value.trim().isEmpty)
                        ? 'Informe o nome'
                        : null,
                  ),
                  const SizedBox(height: AppTokens.space12),
                  TextFormField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: AppLocalizations.tr('E-mail corporativo'),
                      hintText: 'joao@empresa.com',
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
                  AppDropdownMenu<UserRole>(
                    initialSelection: selectedRole,
                    labelText: AppLocalizations.tr('Papel (RBAC)'),
                    entries: [
                      for (final role in UserRole.values)
                        DropdownMenuEntry(value: role, label: role.label),
                    ],
                    onSelected: (value) {
                      if (value != null) {
                        setDialogState(() => selectedRole = value);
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
              child: Text(AppLocalizations.tr('Enviar convite')),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await widget.viewModel.inviteUser(
        name: nameController.text,
        email: emailController.text,
        role: selectedRole,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Convite enviado para ${emailController.text.trim()}'),
          ),
        );
      }
    }

    nameController.dispose();
    emailController.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final vm = widget.viewModel;
        final users = vm.filteredUsers;

        return LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < AppTokens.compactMaxWidth;
            final pagePadding = isCompact
                ? AppTokens.pagePaddingCompact
                : AppTokens.pagePaddingWide;

            return SingleChildScrollView(
              padding: pagePadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageHeader(
                    title: AppLocalizations.tr('Gestão de Usuários'),
                    subtitle:
                        AppLocalizations.tr('Gerencie membros, papéis de acesso (RBAC) e status das contas'),
                    actions: [
                      OutlinedButton.icon(
                        onPressed:
                            vm.isLoading ? null : () => vm.load(forceRefresh: true),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(AppLocalizations.tr('Atualizar')),
                      ),
                      FilledButton.icon(
                        onPressed: vm.isMutating ? null : _openInviteDialog,
                        icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
                        label: Text(AppLocalizations.tr('Convidar usuário')),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.space20),
                  Wrap(
                    spacing: AppTokens.space12,
                    runSpacing: AppTokens.space12,
                    children: [
                      _SummaryChipCard(label: AppLocalizations.tr('Total'), value: '${vm.totalCount}'),
                      _SummaryChipCard(label: AppLocalizations.tr('Ativos'), value: '${vm.activeCount}'),
                      _SummaryChipCard(
                        label: AppLocalizations.tr('Convidados'),
                        value: '${vm.invitedCount}',
                      ),
                      _SummaryChipCard(
                        label: AppLocalizations.tr('Suspensos'),
                        value: '${vm.suspendedCount}',
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.space16),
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
                              hintText: AppLocalizations.tr('Buscar por nome, e-mail ou conta...'),
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: vm.searchQuery.isNotEmpty
                                  ? IconButton(
                                      onPressed: () {
                                        _searchController.clear();
                                        vm.setSearchQuery('');
                                      },
                                      icon: const Icon(Icons.close_rounded),
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        AppDropdownMenu<UserRole?>(
                          width: 200,
                          initialSelection: vm.roleFilter,
                          hintText: AppLocalizations.tr('Todos os papéis'),
                          entries: [
                            DropdownMenuEntry<UserRole?>(
                              value: null,
                              label: AppLocalizations.tr('Todos os papéis'),
                            ),
                            for (final role in UserRole.values)
                              DropdownMenuEntry<UserRole?>(
                                value: role,
                                label: role.label,
                              ),
                          ],
                          onSelected: vm.setRoleFilter,
                        ),
                        FilterChip(
                          label: Text(AppLocalizations.tr('Somente ativos')),
                          selected: vm.statusFilter == UserStatus.active,
                          onSelected: (selected) => vm.setStatusFilter(
                            selected ? UserStatus.active : null,
                          ),
                        ),
                        FilterChip(
                          label: Text(AppLocalizations.tr('Suspensos')),
                          selected: vm.statusFilter == UserStatus.suspended,
                          onSelected: (selected) => vm.setStatusFilter(
                            selected ? UserStatus.suspended : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.space16),
                  if (vm.isLoading && vm.totalCount == 0)
                    const SizedBox(
                      height: 360,
                      child: ListSkeleton(
                        itemCount: 6,
                        showTrailing: true,
                      ),
                    )
                  else if (vm.errorMessage != null)
                    EmptyStateView(
                      icon: Icons.error_outline_rounded,
                      title: AppLocalizations.tr('Erro ao carregar usuários'),
                      message: vm.errorMessage!,
                      actionLabel: 'Tentar novamente',
                      onAction: () => vm.load(forceRefresh: true),
                    )
                  else if (users.isEmpty)
                    EmptyStateView(
                      icon: Icons.person_search_rounded,
                      title: AppLocalizations.tr('Nenhum usuário encontrado'),
                      message:
                          AppLocalizations.tr('Ajuste os filtros ou limpe a busca para visualizar toda a equipe.'),
                      actionLabel: 'Limpar filtros',
                      onAction: () {
                        _searchController.clear();
                        vm.clearFilters();
                      },
                    )
                  else if (isCompact)
                    _CompactUsersList(
                      users: users,
                      onOpenDetail: (id) => context.go('/users/$id'),
                    )
                  else
                    _WideUsersTable(
                      users: users,
                      onOpenDetail: (id) => context.go('/users/$id'),
                      onToggleStatus: vm.toggleUserStatus,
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

class _SummaryChipCard extends StatelessWidget {
  const _SummaryChipCard({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTokens.space20,
          vertical: AppTokens.space12,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$label: ', style: theme.textTheme.bodyMedium),
            Text(value, style: theme.textTheme.titleMedium),
          ],
        ),
      ),
    );
  }
}

class _WideUsersTable extends StatelessWidget {
  const _WideUsersTable({
    required this.users,
    required this.onOpenDetail,
    required this.onToggleStatus,
  });

  final List<ManagedUser> users;
  final ValueChanged<String> onOpenDetail;
  final ValueChanged<ManagedUser> onToggleStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SectionCard(
      padding: const EdgeInsets.all(AppTokens.space12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 780),
          child: DataTable(
            columns: [
              DataColumn(label: Text(AppLocalizations.tr('Usuário'))),
              DataColumn(label: Text(AppLocalizations.tr('Conta'))),
              DataColumn(label: Text(AppLocalizations.tr('Papel'))),
              DataColumn(label: Text(AppLocalizations.tr('Status'))),
              DataColumn(label: Text(AppLocalizations.tr('Último acesso'))),
              DataColumn(label: Text(AppLocalizations.tr('Ações'))),
            ],
            rows: [
              for (final user in users)
                DataRow(
                  cells: [
                    DataCell(
                      InkWell(
                        onTap: () => onOpenDetail(user.id),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 16,
                              child: Text(
                                user.initials,
                                style: theme.textTheme.labelMedium,
                              ),
                            ),
                            const SizedBox(width: AppTokens.space12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(user.name, style: theme.textTheme.labelLarge),
                                Text(user.email, style: theme.textTheme.bodySmall),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    DataCell(Text(user.accountName)),
                    DataCell(Text(user.role.label)),
                    DataCell(_UserStatusBadge(status: user.status)),
                    DataCell(Text(user.lastActiveLabel)),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: AppLocalizations.tr('Ver detalhes'),
                            onPressed: () => onOpenDetail(user.id),
                            icon: const Icon(Icons.open_in_new_rounded, size: 18),
                          ),
                          IconButton(
                            tooltip: user.status == UserStatus.suspended
                                ? 'Reativar usuário'
                                : 'Suspender usuário',
                            onPressed: () => onToggleStatus(user),
                            icon: Icon(
                              user.status == UserStatus.suspended
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.block_rounded,
                              size: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactUsersList extends StatelessWidget {
  const _CompactUsersList({
    required this.users,
    required this.onOpenDetail,
  });

  final List<ManagedUser> users;
  final ValueChanged<String> onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final user in users) ...[
          Card(
            child: ListTile(
              onTap: () => onOpenDetail(user.id),
              leading: CircleAvatar(child: Text(user.initials)),
              title: Text(user.name, style: theme.textTheme.titleMedium),
              subtitle: Text('${user.email}\n${user.accountName} • ${user.role.label}'),
              isThreeLine: true,
              trailing: _UserStatusBadge(status: user.status),
            ),
          ),
          const SizedBox(height: AppTokens.space12),
        ],
      ],
    );
  }
}

class _UserStatusBadge extends StatelessWidget {
  const _UserStatusBadge({required this.status});

  final UserStatus status;

  @override
  Widget build(BuildContext context) {
    return StatusBadge(
      label: status.label,
      tone: switch (status) {
        UserStatus.active => BadgeTone.success,
        UserStatus.invited => BadgeTone.info,
        UserStatus.suspended => BadgeTone.danger,
      },
    );
  }
}

