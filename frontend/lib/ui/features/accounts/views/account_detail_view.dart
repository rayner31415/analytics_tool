import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../domain/models/organization_account.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/empty_state_view.dart';
import '../../../core/widgets/skeleton_loader.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_card.dart';
import '../../../core/widgets/status_badge.dart';
import '../view_models/accounts_view_model.dart';

import '../../../core/l10n/app_localizations.dart';
/// Sub-route (/accounts/:id) showing account quota, billing tier, and controls.
class AccountDetailView extends StatefulWidget {
  const AccountDetailView({
    super.key,
    required this.accountId,
    required this.viewModel,
  });

  final String accountId;
  final AccountsViewModel viewModel;

  @override
  State<AccountDetailView> createState() => _AccountDetailViewState();
}

class _AccountDetailViewState extends State<AccountDetailView> {
  @override
  void initState() {
    super.initState();
    if (widget.viewModel.findById(widget.accountId) == null) {
      widget.viewModel.load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        final account = widget.viewModel.findById(widget.accountId);

        if (widget.viewModel.isLoading && account == null) {
          return const DetailSkeleton(kpiCount: 3, showAvatar: false);
        }

        if (account == null) {
          return Padding(
            padding: AppTokens.pagePaddingWide,
            child: EmptyStateView(
              icon: Icons.domain_disabled_rounded,
              title: AppLocalizations.tr('Conta não encontrada'),
              message: 'A organização "${widget.accountId}" não existe.',
              actionLabel: 'Voltar para contas',
              onAction: () => context.go('/accounts'),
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
                    onPressed: () => context.go('/accounts'),
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(AppLocalizations.tr('Voltar para Contas')),
                  ),
                ),
                const SizedBox(height: AppTokens.space12),
                PageHeader(
                  title: account.name,
                  subtitle: 'Slug: ${account.slug} • Região: ${account.region}',
                  actions: [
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
                const SizedBox(height: AppTokens.space24),
                SectionCard(
                  title: AppLocalizations.tr('Assinatura e Limites'),
                  subtitle: 'Responsável: ${account.ownerEmail}',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Plano ${account.plan.label} • '
                        '${account.activeSeats}/${account.plan.seatLimit} assentos ocupados',
                        style: Theme.of(context).textTheme.bodyLarge,
                      ),
                      const SizedBox(height: AppTokens.space8),
                      Text(
                        'Uso mensal: ${account.monthlyEventsUsed} / '
                        '${account.plan.monthlyEventQuota} eventos',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppTokens.space20),
                      Wrap(
                        spacing: AppTokens.space12,
                        runSpacing: AppTokens.space12,
                        children: [
                          FilledButton.icon(
                            onPressed: () {
                              widget.viewModel.selectActiveAccount(account.id);
                              context.go('/dashboard');
                            },
                            icon: const Icon(Icons.dashboard_rounded, size: 18),
                            label: Text(AppLocalizations.tr('Visualizar Dashboard desta conta')),
                          ),
                          OutlinedButton.icon(
                            onPressed: widget.viewModel.isMutating
                                ? null
                                : () => widget.viewModel.toggleStatus(account),
                            icon: Icon(
                              account.status == AccountStatus.suspended
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.pause_circle_outline_rounded,
                            ),
                            label: Text(
                              account.status == AccountStatus.suspended
                                  ? 'Reativar conta'
                                  : 'Suspender conta',
                            ),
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

