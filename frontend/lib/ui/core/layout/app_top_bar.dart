import 'package:flutter/material.dart';

import '../../../data/repositories/accounts_repository.dart';
import '../../../data/repositories/auth_repository.dart';
import '../../../data/services/core_django_client.dart';
import '../l10n/app_localizations.dart';
import '../l10n/locale_controller.dart';
import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import '../theme/background_picker_dialog.dart';
import '../theme/theme_controller.dart';

/// Gmail-inspired global top bar with menu toggle, pill search bar, and user avatar.
class AppTopBar extends StatelessWidget {
  const AppTopBar({
    super.key,
    required this.accountsRepository,
    required this.authRepository,
    required this.themeController,
    required this.localeController,
    required this.onMenuPressed,
    required this.onOpenSettings,
    required this.onSearchSubmitted,
    this.coreDjangoClient,
    this.isCompact = false,
  });

  final AccountsRepository accountsRepository;
  final AuthRepository authRepository;
  final ThemeController themeController;
  final LocaleController localeController;
  final VoidCallback onMenuPressed;
  final VoidCallback onOpenSettings;
  final ValueChanged<String> onSearchSubmitted;
  final CoreDjangoClient? coreDjangoClient;
  final bool isCompact;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;

    if (isCompact) {
      return _CompactGmailSearchHeader(
        authRepository: authRepository,
        themeController: themeController,
        localeController: localeController,
        coreDjangoClient: coreDjangoClient,
        onMenuPressed: onMenuPressed,
        onOpenSettings: onOpenSettings,
        onSearchSubmitted: onSearchSubmitted,
      );
    }

    final theme = Theme.of(context);
    return Container(
      height: AppTokens.topBarHeight,
      color:
          Colors.transparent, //semantic.shellBackdrop.withValues(alpha: 0.0),
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.space12),
      child: Row(
        children: [
          SizedBox(
            width: 244,
            child: Row(
              children: [
                IconButton(
                  tooltip: context.t('Alternar menu principal'),
                  onPressed: onMenuPressed,
                  icon: const Icon(Icons.menu_rounded),
                ),
                const SizedBox(width: AppTokens.space4),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                  ),
                  child: Icon(
                    Icons.insights_rounded,
                    color: theme.colorScheme.onPrimary,
                    size: 19,
                  ),
                ),
                const SizedBox(width: AppTokens.space12),
                Expanded(
                  child: Text(
                    'Analytical Tools',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: _PillSearchField(onSubmitted: onSearchSubmitted),
              ),
            ),
          ),
          const SizedBox(width: AppTokens.space12),
          ListenableBuilder(
            listenable: accountsRepository,
            builder: (context, _) {
              final active = accountsRepository.activeAccount;
              final accounts = accountsRepository.accounts;
              if (active == null || accounts.isEmpty) {
                return const SizedBox.shrink();
              }

              return SizedBox(
                width: 210,
                child: DropdownMenu<String>(
                  key: ValueKey('top-account-${active.id}-${accounts.length}'),
                  width: 210,
                  menuHeight: 300,
                  enableSearch: true,
                  enableFilter: true,
                  requestFocusOnTap: true,
                  initialSelection: active.id,
                  textStyle: theme.textTheme.labelMedium,
                  inputDecorationTheme: InputDecorationTheme(
                    isDense: true,
                    filled: true,
                    fillColor: semantic.searchSurface,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.space12,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppTokens.radiusPill),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  dropdownMenuEntries: [
                    for (final account in accounts)
                      DropdownMenuEntry(
                        value: account.id,
                        label: account.name,
                      ),
                  ],
                  onSelected: (value) {
                    if (value != null) {
                      accountsRepository.selectActiveAccount(value);
                    }
                  },
                ),
              );
            },
          ),
          const SizedBox(width: AppTokens.space4),
          IconButton(
            tooltip: context.t('Escolher imagem de fundo'),
            onPressed: () => BackgroundPickerDialog.show(
              context,
              themeController: themeController,
              coreDjangoClient: coreDjangoClient,
            ),
            icon: const Icon(Icons.wallpaper_outlined),
          ),
          _LanguageMenuButton(localeController: localeController),
          ListenableBuilder(
            listenable: themeController,
            builder: (context, _) => IconButton(
              tooltip: context.t('Alternar tema claro/escuro'),
              onPressed: themeController.toggleLightDark,
              icon: Icon(
                themeController.isDark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
            ),
          ),
          IconButton(
            tooltip: context.t('Configurações'),
            onPressed: onOpenSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: AppTokens.space4),
          _UserAvatarMenu(
            authRepository: authRepository,
            onOpenSettings: onOpenSettings,
          ),
        ],
      ),
    );
  }
}

class _CompactGmailSearchHeader extends StatelessWidget {
  const _CompactGmailSearchHeader({
    required this.authRepository,
    required this.themeController,
    required this.localeController,
    required this.onMenuPressed,
    required this.onOpenSettings,
    required this.onSearchSubmitted,
    this.coreDjangoClient,
  });

  final AuthRepository authRepository;
  final ThemeController themeController;
  final LocaleController localeController;
  final VoidCallback onMenuPressed;
  final CoreDjangoClient? coreDjangoClient;
  final VoidCallback onOpenSettings;
  final ValueChanged<String> onSearchSubmitted;

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;

    return Container(
      color: Colors.transparent,
      padding: const EdgeInsets.fromLTRB(
        AppTokens.space12,
        AppTokens.space8,
        AppTokens.space12,
        AppTokens.space8,
      ),
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: AppTokens.space4),
        decoration: BoxDecoration(
          color: semantic.searchSurface,
          borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: AppLocalizations.tr('Abrir menu'),
              onPressed: onMenuPressed,
              icon: const Icon(Icons.menu_rounded),
            ),
            Expanded(
              child: TextField(
                textInputAction: TextInputAction.search,
                onSubmitted: onSearchSubmitted,
                decoration: InputDecoration(
                  hintText: AppLocalizations.tr('Pesquisar no Pulse'),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: AppTokens.space8,
                    vertical: AppTokens.space8,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: context.t('Escolher imagem de fundo'),
              onPressed: () => BackgroundPickerDialog.show(
                context,
                themeController: themeController,
                coreDjangoClient: coreDjangoClient,
              ),
              icon: const Icon(Icons.wallpaper_outlined, size: 20),
            ),
            _LanguageMenuButton(
              localeController: localeController,
              iconSize: 20,
            ),
            ListenableBuilder(
              listenable: themeController,
              builder: (context, _) => IconButton(
                tooltip: AppLocalizations.tr('Alternar tema'),
                onPressed: themeController.toggleLightDark,
                icon: Icon(
                  themeController.isDark
                      ? Icons.light_mode_outlined
                      : Icons.dark_mode_outlined,
                  size: 20,
                ),
              ),
            ),
            _UserAvatarMenu(
              authRepository: authRepository,
              onOpenSettings: onOpenSettings,
            ),
          ],
        ),
      ),
    );
  }
}

class _PillSearchField extends StatefulWidget {
  const _PillSearchField({required this.onSubmitted});

  final ValueChanged<String> onSubmitted;

  @override
  State<_PillSearchField> createState() => _PillSearchFieldState();
}

class _PillSearchFieldState extends State<_PillSearchField> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final semantic = context.semanticColors;

    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: semantic.searchSurface,
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.space8),
      child: Row(
        children: [
          IconButton(
            tooltip: AppLocalizations.tr('Pesquisar'),
            onPressed: () => widget.onSubmitted(_controller.text),
            icon: const Icon(Icons.search_rounded, size: 20),
          ),
          Expanded(
            child: TextField(
              key: const ValueKey('global_search_field'),
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: widget.onSubmitted,
              decoration: InputDecoration(
                hintText: context.t('Pesquisar métricas, usuários ou contas...'),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.space4,
                  vertical: AppTokens.space8,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: AppLocalizations.tr('Limpar busca'),
            onPressed: () {
              _controller.clear();
              widget.onSubmitted('');
            },
            icon: const Icon(Icons.tune_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

class _UserAvatarMenu extends StatelessWidget {
  const _UserAvatarMenu({
    required this.authRepository,
    required this.onOpenSettings,
  });

  final AuthRepository authRepository;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: authRepository,
      builder: (context, _) {
        final user = authRepository.currentUser;
        if (user == null) return const SizedBox.shrink();

        return PopupMenuButton<String>(
          tooltip: '${context.t('Conta do usuário')} (${user.name})',
          offset: const Offset(0, 46),
          onSelected: (value) {
            if (value == 'settings') {
              onOpenSettings();
            } else if (value == 'logout') {
              authRepository.signOut();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              enabled: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(user.name, style: theme.textTheme.labelLarge),
                  Text(user.email, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const PopupMenuDivider(),
            PopupMenuItem(
              value: 'settings',
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 18),
                  SizedBox(width: AppTokens.space8),
                  Text(AppLocalizations.tr('Configurações')),
                ],
              ),
            ),
            PopupMenuItem(
              value: 'logout',
              child: Row(
                children: [
                  const Icon(Icons.logout_rounded, size: 18),
                  const SizedBox(width: AppTokens.space8),
                  Text(context.t('Sair')),
                ],
              ),
            ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTokens.space4),
            child: CircleAvatar(
              radius: 17,
              backgroundColor: theme.colorScheme.primary,
              child: Text(
                user.initials,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onPrimary,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LanguageMenuButton extends StatelessWidget {
  const _LanguageMenuButton({
    required this.localeController,
    this.iconSize,
  });

  final LocaleController localeController;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: localeController,
      builder: (context, _) {
        final current = localeController.languageCode;
        return PopupMenuButton<String>(
          tooltip: context.t('Alterar idioma'),
          initialValue: current,
          onSelected: localeController.setLanguageCode,
          itemBuilder: (context) => [
            for (final code in const ['pt', 'en', 'es'])
              PopupMenuItem<String>(
                value: code,
                child: Row(
                  children: [
                    Icon(
                      current == code
                          ? Icons.check_rounded
                          : Icons.translate_rounded,
                      size: 18,
                    ),
                    const SizedBox(width: AppTokens.space8),
                    Text(AppLocalizations.languageName(code)),
                  ],
                ),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.translate_rounded, size: iconSize ?? 20),
                const SizedBox(width: 4),
                Text(
                  current.toUpperCase(),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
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
