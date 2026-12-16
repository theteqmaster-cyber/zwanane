import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/navigation/app_navigation.dart';
import 'package:zwanane/services/okum/okum_screen.dart';

void main() {
  group('AppNavigation Coordinator Unit Tests', () {
    setUp(() {
      AppNavigation.currentTab.value = 0;
    });

    test('Default currentTab value is 0 (Executive Dashboard)', () {
      expect(AppNavigation.currentTab.value, equals(0));
    });

    test('toNust switches currentTab to 1 (NUST Academics Hub)', () {
      AppNavigation.currentTab.value = 5;
      expect(AppNavigation.currentTab.value, equals(5));

      AppNavigation.toNust(null);
      expect(AppNavigation.currentTab.value, equals(1));
    });

    test('toHome switches currentTab to 0 (Executive Dashboard)', () {
      AppNavigation.currentTab.value = 3;
      expect(AppNavigation.currentTab.value, equals(3));

      AppNavigation.toHome(null);
      expect(AppNavigation.currentTab.value, equals(0));
    });

    test('toTab switches currentTab to any specified valid tab index', () {
      AppNavigation.toTab(null, 2); // Federal Reserve
      expect(AppNavigation.currentTab.value, equals(2));

      AppNavigation.toTab(null, 5); // MShare
      expect(AppNavigation.currentTab.value, equals(5));

      AppNavigation.toTab(null, 6); // Faith Word
      expect(AppNavigation.currentTab.value, equals(6));
    });

    test('OkumScreen constructor accepts isAcademicMode flag and callback', () {
      const generalScreen = OkumScreen();
      expect(generalScreen.isAcademicMode, isFalse);
      expect(generalScreen.onAcademicTabSelected, isNull);

      int tappedTab = -1;
      final academicScreen = OkumScreen(
        isAcademicMode: true,
        onAcademicTabSelected: (tab) => tappedTab = tab,
      );
      expect(academicScreen.isAcademicMode, isTrue);
      academicScreen.onAcademicTabSelected!(3);
      expect(tappedTab, equals(3));
    });
  });
}
