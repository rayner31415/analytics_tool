import '../data/repositories/accounts_repository.dart';
import '../data/repositories/auth_repository.dart';
import '../data/repositories/dashboard_repository.dart';
import '../data/repositories/users_repository.dart';
import '../data/services/accounts_service.dart';
import '../data/services/auth_service.dart';
import '../data/services/core_django_client.dart';
import '../data/services/dashboard_service.dart';
import '../data/services/users_service.dart';
import '../domain/models/auth_session.dart';
import '../ui/core/l10n/locale_controller.dart';
import '../ui/core/theme/theme_controller.dart';
import '../ui/features/accounts/view_models/accounts_view_model.dart';
import '../ui/features/auth/view_models/login_view_model.dart';
import '../ui/features/dashboard/view_models/dashboard_view_model.dart';
import '../ui/features/settings/view_models/settings_view_model.dart';
import '../ui/features/users/view_models/users_view_model.dart';

/// Explicit dependency container wiring Services, Repositories, and ViewModels.
class AppDependencies {
  AppDependencies({
    required this.themeController,
    required this.localeController,
    required this.coreDjangoClient,
    required this.authRepository,
    required this.accountsRepository,
    required this.usersRepository,
    required this.dashboardRepository,
    required this.loginViewModel,
    required this.dashboardViewModel,
    required this.usersViewModel,
    required this.accountsViewModel,
    required this.settingsViewModel,
  });

  factory AppDependencies.create({
    Duration networkDelay = const Duration(milliseconds: 240),
    AuthSession initialSession = const AuthSession.unauthenticated(),
  }) {
    final themeController = ThemeController();
    final localeController = LocaleController();
    final coreDjangoClient = CoreDjangoClient();

    final authService = DjangoAuthService(client: coreDjangoClient);
    final accountsService = DjangoAccountsService(client: coreDjangoClient);
    final usersService = DjangoUsersService(client: coreDjangoClient);
    final dashboardService = FakeDashboardService(networkDelay: networkDelay);

    final authRepository = AuthRepository(
      authService: authService,
      initialSession: initialSession,
    );
    final accountsRepository = AccountsRepository(accountsService: accountsService);
    final usersRepository = UsersRepository(usersService: usersService);
    final dashboardRepository =
        DashboardRepository(dashboardService: dashboardService);

    final loginViewModel = LoginViewModel(authRepository: authRepository);
    final dashboardViewModel = DashboardViewModel(
      dashboardRepository: dashboardRepository,
      accountsRepository: accountsRepository,
    );
    final usersViewModel = UsersViewModel(
      usersRepository: usersRepository,
      accountsRepository: accountsRepository,
    );
    final accountsViewModel =
        AccountsViewModel(accountsRepository: accountsRepository);
    final settingsViewModel = SettingsViewModel(
      themeController: themeController,
      localeController: localeController,
      authRepository: authRepository,
      accountsRepository: accountsRepository,
    );

    return AppDependencies(
      themeController: themeController,
      localeController: localeController,
      coreDjangoClient: coreDjangoClient,
      authRepository: authRepository,
      accountsRepository: accountsRepository,
      usersRepository: usersRepository,
      dashboardRepository: dashboardRepository,
      loginViewModel: loginViewModel,
      dashboardViewModel: dashboardViewModel,
      usersViewModel: usersViewModel,
      accountsViewModel: accountsViewModel,
      settingsViewModel: settingsViewModel,
    );
  }

  final ThemeController themeController;
  final LocaleController localeController;
  final CoreDjangoClient coreDjangoClient;
  final AuthRepository authRepository;
  final AccountsRepository accountsRepository;
  final UsersRepository usersRepository;
  final DashboardRepository dashboardRepository;

  final LoginViewModel loginViewModel;
  final DashboardViewModel dashboardViewModel;
  final UsersViewModel usersViewModel;
  final AccountsViewModel accountsViewModel;
  final SettingsViewModel settingsViewModel;

  void dispose() {
    loginViewModel.dispose();
    dashboardViewModel.dispose();
    usersViewModel.dispose();
    accountsViewModel.dispose();
    settingsViewModel.dispose();
    accountsRepository.dispose();
    authRepository.dispose();
    localeController.dispose();
    themeController.dispose();
  }
}

