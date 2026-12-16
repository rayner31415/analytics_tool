import 'package:flutter/material.dart';

import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/page_header.dart';
import '../../../core/widgets/section_card.dart';
import '../view_models/settings_view_model.dart';

/// Settings screen for theme mode, user profile, and session termination.
class SettingsView extends StatelessWidget {
  const SettingsView({
    super.key,
    required this.viewModel,
  });

  final SettingsViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, _) {
        final user = viewModel.currentUser;
        final activeAccount = viewModel.activeAccount;

        return SingleChildScrollView(
          padding: AppTokens.pagePaddingWide,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  title: context.t('Configurações'),
                  subtitle: context.t(
                    'Preferências visuais, perfil autenticado e contexto de sessão',
                  ),
                ),
                const SizedBox(height: AppTokens.space24),
                SectionCard(
                  title: context.t('Idioma da Interface'),
                  subtitle: context.t(
                    'Escolha o idioma exibido em todo o sistema',
                  ),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'pt',
                        icon: Icon(Icons.translate_rounded),
                        label: Text('Português'),
                      ),
                      ButtonSegment(
                        value: 'en',
                        icon: Icon(Icons.translate_rounded),
                        label: Text('English'),
                      ),
                      ButtonSegment(
                        value: 'es',
                        icon: Icon(Icons.translate_rounded),
                        label: Text('Español'),
                      ),
                    ],
                    selected: {viewModel.languageCode},
                    onSelectionChanged: (selection) =>
                        viewModel.setLanguageCode(selection.first),
                  ),
                ),
                const SizedBox(height: AppTokens.space16),
                SectionCard(
                  title: context.t('Aparência e Tema'),
                  subtitle: context.t(
                    'Alterne entre modo claro, escuro ou automático do sistema',
                  ),
                  child: SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment(
                        value: ThemeMode.light,
                        icon: const Icon(Icons.light_mode_outlined),
                        label: Text(context.t('Claro')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.dark,
                        icon: const Icon(Icons.dark_mode_outlined),
                        label: Text(context.t('Escuro')),
                      ),
                      ButtonSegment(
                        value: ThemeMode.system,
                        icon: const Icon(Icons.settings_brightness_outlined),
                        label: Text(context.t('Sistema')),
                      ),
                    ],
                    selected: {viewModel.themeMode},
                    onSelectionChanged: (selection) =>
                        viewModel.setThemeMode(selection.first),
                  ),
                ),
                const SizedBox(height: AppTokens.space16),
                if (user != null)
                  SectionCard(
                    title: context.t('Perfil Autenticado'),
                    subtitle: context.t('Dados carregados pelo AuthRepository'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 24,
                              child: Text(user.initials),
                            ),
                            const SizedBox(width: AppTokens.space16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    user.name,
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  Text(
                                    '${user.email} • ${user.roleLabel}',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (activeAccount != null) ...[
                          const SizedBox(height: AppTokens.space16),
                          Text(
                            '${context.t('Workspace ativo')}: ${activeAccount.name} '
                            '(${activeAccount.plan.label})',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                        const SizedBox(height: AppTokens.space20),
                        OutlinedButton.icon(
                          onPressed: viewModel.signOut,
                          icon: const Icon(Icons.logout_rounded),
                          label: Text(context.t('Encerrar sessão')),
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

