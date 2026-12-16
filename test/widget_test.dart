import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zwanane/core/theme/theme.dart';

void main() {
  testWidgets('AppTheme smoke test', (WidgetTester tester) async {
    final theme = AppTheme.darkTheme;
    expect(theme.brightness, Brightness.dark);
    expect(theme.primaryColor, AppColors.primary);
  });
}
