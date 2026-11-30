import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kuku_project_checker/main.dart';
import 'package:kuku_project_checker/support/app_version.dart';
import 'package:kuku_project_checker/widgets/app_version_label.dart';

void main() {
  test('formats build times with a date and minute-precision time', () {
    expect(formatBuildTime(DateTime(2026, 11, 30, 9, 5)),
        '2026-11-30 09:05');
  });

  test('version label uses the injected build stamp', () {
    expect(appVersionLabel('2026-11-30 12:34'),
        'v$appVersion · built 2026-11-30 12:34');
  });

  testWidgets('header shows the app name, version and build time', (tester) async {
    await tester.pumpWidget(const MyApp(buildStamp: '2026-11-30 12:34'));

    expect(find.text('KuKu Project Checker'), findsOneWidget);
    expect(find.text('v$appVersion · built 2026-11-30 12:34'), findsOneWidget);
    expect(find.byType(AppVersionTitle), findsOneWidget);
  });

  testWidgets('version title follows the theme colours', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        appBar: AppBar(
          title: AppVersionTitle(
            title: 'KuKu Project Checker',
            buildStamp: '2026-11-30 12:34',
          ),
        ),
      ),
    ));

    final title = tester.widget<Text>(find.text('KuKu Project Checker'));
    final version =
        tester.widget<Text>(find.text('v$appVersion · built 2026-11-30 12:34'));
    expect(title.style?.fontWeight, FontWeight.w600);
    expect(version.style?.color, isNotNull);
  });
}
