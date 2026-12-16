import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/data/repositories/auth_repository.dart';
import 'package:frontend/data/services/auth_service.dart';
import 'package:frontend/ui/features/auth/view_models/login_view_model.dart';

void main() {
  group('LoginViewModel', () {
    late AuthRepository authRepository;
    late LoginViewModel viewModel;

    setUp(() {
      authRepository = AuthRepository(
        authService: FakeAuthService(networkDelay: Duration.zero),
      );
      viewModel = LoginViewModel(authRepository: authRepository);
    });

    tearDown(() {
      viewModel.dispose();
      authRepository.dispose();
    });

    test('validates empty email and password before calling service', () async {
      final ok = await viewModel.submit();

      expect(ok, isFalse);
      expect(viewModel.emailError, isNotNull);
      expect(viewModel.passwordError, isNotNull);
      expect(authRepository.isAuthenticated, isFalse);
    });

    test('sets errorMessage when service rejects blocked account', () async {
      viewModel.onEmailChanged('blocked@pulseanalytics.io');
      viewModel.onPasswordChanged('Password123!');

      final ok = await viewModel.submit();

      expect(ok, isFalse);
      expect(viewModel.errorMessage, contains('suspensa'));
      expect(authRepository.isAuthenticated, isFalse);
    });

    test('fillDemoCredentials and submit authenticates user', () async {
      viewModel.fillDemoCredentials();

      final ok = await viewModel.submit();

      expect(ok, isTrue);
      expect(viewModel.errorMessage, isNull);
      expect(authRepository.isAuthenticated, isTrue);
      expect(authRepository.currentUser?.email, FakeAuthService.demoEmail);
    });
  });
}

