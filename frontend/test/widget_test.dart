import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/app/app.dart';
import 'package:frontend/app/app_dependencies.dart';

void main() {
  testWidgets(
    'Redirects unauthenticated user to Login, signs in via MVVM, and navigates Gmail-style shell',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1360, 840);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dependencies = AppDependencies.create(networkDelay: Duration.zero);
      addTearDown(dependencies.dispose);

      await tester.pumpWidget(AnalyticsApp(dependencies: dependencies));
      await tester.pumpAndSettle();

      // Unauthenticated user starts on LoginView
      expect(find.text('Acessar plataforma'), findsOneWidget);

      // Fill demo credentials and submit
      await tester.tap(find.text('Usar demo'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('login_submit_button')));
      await tester.pumpAndSettle();

      // Redirected to DashboardView inside Gmail-style AppShell
      expect(find.text('Visão Geral Analítica'), findsOneWidget);
      expect(find.text('Nova ação'), findsOneWidget);
      expect(find.text('Workspaces'), findsOneWidget);
      expect(find.byKey(const ValueKey('global_search_field')), findsOneWidget);

      // Toggle Gmail-style right companion panel
      await tester.tap(find.byTooltip('Insights rápidos'));
      await tester.pumpAndSettle();
      expect(find.text('Insights Rápidos'), findsOneWidget);

      // Open Compose quick actions dialog
      await tester.tap(find.text('Nova ação'));
      await tester.pumpAndSettle();
      expect(find.text('Ações rápidas'), findsOneWidget);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();

      // Navigate to Users route
      await tester.tap(find.text('Usuários').first);
      await tester.pumpAndSettle();
      expect(find.text('Gestão de Usuários'), findsOneWidget);

      // Navigate to Accounts route
      await tester.tap(find.text('Contas').first);
      await tester.pumpAndSettle();
      expect(find.text('Contas e Workspaces'), findsOneWidget);

      // Navigate to Settings route and switch to dark mode
      await tester.tap(find.text('Configurações').first);
      await tester.pumpAndSettle();
      expect(find.text('Aparência e Tema'), findsOneWidget);

      await tester.tap(find.text('Escuro'));
      await tester.pumpAndSettle();
      expect(dependencies.themeController.isDark, isTrue);
    },
  );

  testWidgets(
    'Renders adaptive mobile Gmail-style layout without overflow errors',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dependencies = AppDependencies.create(networkDelay: Duration.zero);
      addTearDown(dependencies.dispose);

      await tester.pumpWidget(AnalyticsApp(dependencies: dependencies));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Usar demo'));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('login_submit_button')));
      await tester.pumpAndSettle();

      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.text('Visão Geral Analítica'), findsOneWidget);
    },
  );
}
