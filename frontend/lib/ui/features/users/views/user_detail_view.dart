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
/// Sub-route (/users/:id) showing user permissions, account link, and actions.
class UserDetailView extends StatefulWidget {
  const UserDetailView({
    super.key,
    required this.userId,
    required this.viewModel,
  });

  final String userId;
  final UsersViewModel viewModel;

  @override
  State<UserDetailView> createState() => _UserDetailViewState();
}

class _UserDetailViewState extends State<UserDetailView> {
  @override
  void initState() {
    super.initState();
    if (widget.viewModel.findById(widget.userId) == null) {
      widget.viewModel.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final user = widget.viewModel.findById(widget.userId);

        if (widget.viewModel.isLoading && user == null) {
          return const DetailSkeleton(kpiCount: 3, showAvatar: true);
        }

        if (user == null) {
          return Padding(
            padding: AppTokens.pagePaddingWide,
            child: EmptyStateView(
              icon: Icons.person_off_outlined,
              title: AppLocalizations.tr('Usuário não encontrado'),
              message: 'O identificador "${widget.userId}" não foi localizado.',
              actionLabel: 'Voltar para usuários',
              onAction: () => context.go('/users'),
            ),
          );
        }

        return SingleChildScrollView(
          padding: AppTokens.pagePaddingWide,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => context.go('/users'),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(AppLocalizations.tr('Voltar para Usuários')),
                  ),
                ),
                const SizedBox(height: AppTokens.space12),
                PageHeader(
                  title: user.name,
                  subtitle: '${user.email} • Conta: ${user.accountName}',
                  actions: [
                    StatusBadge(
                      label: user.status.label,
                      tone: switch (user.status) {
                        UserStatus.active => BadgeTone.success,
                        UserStatus.invited => BadgeTone.info,
                        UserStatus.suspended => BadgeTone.danger,
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.space24),
                SectionCard(
                  title: AppLocalizations.tr('Permissões e Acesso'),
                  subtitle: AppLocalizations.tr('Altere o nível de permissão ou o status da conta'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(AppLocalizations.tr('Papel atribuído'), style: theme.textTheme.labelLarge),
                      const SizedBox(height: AppTokens.space8),
                      AppDropdownMenu<UserRole>(
                        width: 240,
                        initialSelection: user.role,
                        enabled: !widget.viewModel.isMutating,
                        entries: [
                          for (final role in UserRole.values)
                            DropdownMenuEntry(value: role, label: role.label),
                        ],
                        onSelected: (role) {
                          if (role != null) {
                            widget.viewModel.updateUserRole(user.id, role);
                          }
                        },
                      ),
                      const SizedBox(height: AppTokens.space20),
                      Wrap(
                        spacing: AppTokens.space12,
                        runSpacing: AppTokens.space12,
                        children: [
                          OutlinedButton.icon(
                            onPressed: widget.viewModel.isMutating
                                ? null
                                : () => widget.viewModel.toggleUserStatus(user),
                            icon: Icon(
                              user.status == UserStatus.suspended
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.block_rounded,
                            ),
                            label: Text(
                              user.status == UserStatus.suspended
                                  ? 'Reativar acesso'
                                  : 'Suspender acesso',
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                context.go('/accounts/${user.accountId}'),
                            icon: const Icon(Icons.apartment_rounded),
                            label: Text('Ver conta ${user.accountName}'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

