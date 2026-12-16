import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_controller.dart';
import '../view_models/login_view_model.dart';

import '../../../core/l10n/app_localizations.dart';
/// Adaptive MVVM Login screen consuming [LoginViewModel].
class LoginView extends StatefulWidget {
  const LoginView({
    super.key,
    required this.viewModel,
    required this.themeController,
  });

  final LoginViewModel viewModel;
  final ThemeController themeController;

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  late final TextEditingController _emailController;
  late final TextEditingController _passwordController;

  @override
  void initState() {
    super.initState();
    _emailController = TextEditingController(text: widget.viewModel.email);
    _passwordController = TextEditingController(text: widget.viewModel.password);
    widget.viewModel.addListener(_syncControllersWithViewModel);
  }

  void _syncControllersWithViewModel() {
    if (_emailController.text != widget.viewModel.email) {
      _emailController.value = TextEditingValue(
        text: widget.viewModel.email,
        selection: TextSelection.collapsed(
          offset: widget.viewModel.email.length,
        ),
      );
    }
    if (_passwordController.text != widget.viewModel.password) {
      _passwordController.value = TextEditingValue(
        text: widget.viewModel.password,
        selection: TextSelection.collapsed(
          offset: widget.viewModel.password.length,
        ),
      );
    }
  }

  @override
  void dispose() {
    widget.viewModel.removeListener(_syncControllersWithViewModel);
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 900;
            if (isWide) {
              return Row(
                children: [
                  const Expanded(flex: 5, child: _BrandShowcasePanel()),
                  Expanded(
                    flex: 6,
                    child: _LoginFormPane(
                      viewModel: widget.viewModel,
                      themeController: widget.themeController,
                      emailController: _emailController,
                      passwordController: _passwordController,
                    ),
                  ),
                ],
              );
            }

            return _LoginFormPane(
              viewModel: widget.viewModel,
              themeController: widget.themeController,
              emailController: _emailController,
              passwordController: _passwordController,
              showCompactBrandHeader: true,
            );
          },
        ),
      ),
    );
  }
}

class _BrandShowcasePanel extends StatelessWidget {
  const _BrandShowcasePanel();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? const [Color(0xFF1E1B4B), Color(0xFF0F172A)]
              : const [Color(0xFF4F46E5), Color(0xFF1D4ED8)],
        ),
      ),
      padding: const EdgeInsets.all(AppTokens.space48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                ),
                child: const Icon(
                  Icons.insights_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: AppTokens.space12),
              Text(
                'Pulse Analytics',
                style: theme.textTheme.titleLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.tr('Inteligência operacional para decisões em tempo real.'),
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: Colors.white,
                    height: 1.15,
                  ),
                ),
                const SizedBox(height: AppTokens.space16),
                Text(
                  'Centralize métricas de produto, gerencie múltiplas contas '
                  'e controle permissões de equipe em uma interface modular.',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
                const SizedBox(height: AppTokens.space32),
                Wrap(
                  spacing: AppTokens.space12,
                  runSpacing: AppTokens.space12,
                  children: [
                    _ShowcaseMetricPill(
                      icon: Icons.bolt_rounded,
                      label: AppLocalizations.tr('99.98% uptime de coleta'),
                    ),
                    _ShowcaseMetricPill(
                      icon: Icons.apartment_rounded,
                      label: AppLocalizations.tr('Multi-contas & RBAC'),
                    ),
                    _ShowcaseMetricPill(
                      icon: Icons.architecture_rounded,
                      label: AppLocalizations.tr('Arquitetura MVVM'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Text(
            AppLocalizations.tr('Template Frontend • Flutter + GoRouter + Theme System'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShowcaseMetricPill extends StatelessWidget {
  const _ShowcaseMetricPill({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.space12,
        vertical: AppTokens.space8,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppTokens.radiusPill),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: Colors.white),
          const SizedBox(width: AppTokens.space8),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginFormPane extends StatelessWidget {
  const _LoginFormPane({
    required this.viewModel,
    required this.themeController,
    required this.emailController,
    required this.passwordController,
    this.showCompactBrandHeader = false,
  });

  final LoginViewModel viewModel;
  final ThemeController themeController;
  final TextEditingController emailController;
  final TextEditingController passwordController;
  final bool showCompactBrandHeader;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = context.semanticColors;

    return Stack(
      children: [
        Positioned(
          top: AppTokens.space16,
          right: AppTokens.space16,
          child: ListenableBuilder(
            listenable: themeController,
            builder: (context, _) => IconButton.outlined(
              tooltip: themeController.isDark
                  ? 'Alternar para tema claro'
                  : 'Alternar para tema escuro',
              onPressed: themeController.toggleLightDark,
              icon: Icon(
                themeController.isDark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
              ),
            ),
          ),
        ),
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppTokens.space24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: ListenableBuilder(
                listenable: viewModel,
                builder: (context, _) {
                  return Card(
                    child: Padding(
                      padding: EdgeInsets.all(
                        showCompactBrandHeader
                            ? AppTokens.space20
                            : AppTokens.space32,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showCompactBrandHeader) ...[
                            Row(
                              children: [
                                Icon(
                                  Icons.insights_rounded,
                                  color: theme.colorScheme.primary,
                                  size: 28,
                                ),
                                const SizedBox(width: AppTokens.space8),
                                Expanded(
                                  child: Text(
                                    'Pulse Analytics',
                                    style: theme.textTheme.titleLarge,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppTokens.space24),
                          ],
                          Text(
                            AppLocalizations.tr('Acessar plataforma'),
                            style: theme.textTheme.headlineMedium,
                          ),
                          const SizedBox(height: AppTokens.space8),
                          Text(
                            'Entre com suas credenciais corporativas para '
                            'visualizar os painéis e gerenciar contas.',
                            style: theme.textTheme.bodyMedium,
                          ),
                          const SizedBox(height: AppTokens.space24),
                          if (viewModel.errorMessage != null) ...[
                            Container(
                              padding: const EdgeInsets.all(AppTokens.space12),
                              decoration: BoxDecoration(
                                color: semantic.dangerContainer,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.radiusMd,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.error_outline_rounded,
                                    color: semantic.danger,
                                    size: 20,
                                  ),
                                  const SizedBox(width: AppTokens.space8),
                                  Expanded(
                                    child: Text(
                                      viewModel.errorMessage!,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        color: semantic.danger,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: AppTokens.space16),
                          ],
                          TextField(
                            key: const ValueKey('login_email_field'),
                            controller: emailController,
                            enabled: !viewModel.isLoading,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            onChanged: viewModel.onEmailChanged,
                            decoration: InputDecoration(
                              labelText: AppLocalizations.tr('E-mail corporativo'),
                              hintText: 'nome@empresa.com',
                              prefixIcon: const Icon(Icons.mail_outline_rounded),
                              errorText: viewModel.emailError,
                            ),
                          ),
                          const SizedBox(height: AppTokens.space16),
                          TextField(
                            key: const ValueKey('login_password_field'),
                            controller: passwordController,
                            enabled: !viewModel.isLoading,
                            obscureText: viewModel.obscurePassword,
                            textInputAction: TextInputAction.done,
                            onChanged: viewModel.onPasswordChanged,
                            onSubmitted: (_) => viewModel.submit(),
                            decoration: InputDecoration(
                              labelText: AppLocalizations.tr('Senha'),
                              hintText: AppLocalizations.tr('Mínimo de 6 caracteres'),
                              prefixIcon: const Icon(Icons.lock_outline_rounded),
                              errorText: viewModel.passwordError,
                              suffixIcon: IconButton(
                                tooltip: viewModel.obscurePassword
                                    ? 'Mostrar senha'
                                    : 'Ocultar senha',
                                onPressed: viewModel.togglePasswordVisibility,
                                icon: Icon(
                                  viewModel.obscurePassword
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: AppTokens.space12),
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: AppTokens.space8,
                            runSpacing: AppTokens.space4,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Checkbox(
                                    value: viewModel.rememberMe,
                                    onChanged: viewModel.isLoading
                                        ? null
                                        : viewModel.toggleRememberMe,
                                  ),
                                  Flexible(
                                    child: Text(
                                      AppLocalizations.tr('Manter sessão ativa'),
                                      style: theme.textTheme.bodyMedium,
                                    ),
                                  ),
                                ],
                              ),
                              TextButton(
                                onPressed: viewModel.isLoading
                                    ? null
                                    : viewModel.fillDemoCredentials,
                                child: Text(AppLocalizations.tr('Usar demo')),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppTokens.space20),
                          FilledButton(
                            key: const ValueKey('login_submit_button'),
                            onPressed:
                                viewModel.isLoading ? null : viewModel.submit,
                            child: viewModel.isLoading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Text(AppLocalizations.tr('Entrar')),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
