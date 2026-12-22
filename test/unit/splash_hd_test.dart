import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/constants/constants.dart';
import 'package:zwanane/core/splash/splash_screen.dart';

void main() {
  group('HD Kinetic SplashScreen Verification', () {
    testWidgets('renders every HD animation beat cleanly on Desktop (1366x800)', (tester) async {
      tester.view.physicalSize = const Size(1366, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final progress in [0.08, 0.28, 0.48, 0.72, 1.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: SplashScreen(
              key: ValueKey(progress),
              autoInitialize: false,
              debugProgress: progress,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Zwanane'), findsOneWidget);
        expect(find.text('M.P.A.S'), findsOneWidget);
        expect(find.text(AppConstants.displayVersion), findsOneWidget);
        expect(find.text('Vault'), findsOneWidget);
        expect(find.text('Ready'), findsWidgets);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('renders cleanly with zero overflow on Mobile (390x844) across all beats', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final progress in [0.10, 0.35, 0.55, 0.95]) {
        await tester.pumpWidget(
          MaterialApp(
            home: SplashScreen(
              key: ValueKey(progress),
              autoInitialize: false,
              debugProgress: progress,
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Zwanane'), findsOneWidget);
        expect(find.text('M.P.A.S'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  });
}
