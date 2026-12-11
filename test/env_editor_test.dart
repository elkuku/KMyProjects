import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/widgets/env_editor_dialog.dart';
import 'package:kmy_projects/widgets/env_text_controller.dart';

const _server = Server(
    name: 'IONOS US',
    remote: 'ionos-us',
    sshHost: '74.208.197.178',
    baseUrl: 'https://74.208.197.178.sslip.io');

void main() {
  late List<List<String>> runs;
  late List<(List<String>, String)> saves;

  Future<void> open(WidgetTester tester, {int showExit = 0}) async {
    runs = [];
    saves = [];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showEnvEditorDialog(
            context,
            server: _server,
            siteName: 'shop',
            run: (_, arguments, onOutput, {workingDirectory}) async {
              runs.add(arguments);
              if (showExit != 0) {
                onOutput('site-env: no site shop');
                return showExit;
              }
              onOutput('APP_ENV=prod');
              onOutput('APP_SECRET=old');
              return 0;
            },
            runInput: (_, arguments, input, onOutput) async {
              saves.add((arguments, input));
              onOutput('== shop: .env.local saved');
              onOutput('   maintenance mode on');
              onOutput('== shop: applied');
              return 0;
            },
          ),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('loads, edits and saves the file through site-env',
      (tester) async {
    await open(tester);

    expect(runs.single, [
      'root@74.208.197.178',
      '/usr/local/sbin/site-env',
      'shop',
      'show',
    ]);
    final field = find.byType(TextField);
    expect(tester.widget<TextField>(field).controller!.text,
        'APP_ENV=prod\nAPP_SECRET=old\n');
    // Nothing changed yet: nothing to save.
    final save = find.widgetWithText(FilledButton, 'Save and apply');
    expect(tester.widget<FilledButton>(save).onPressed, isNull);

    await tester.enterText(field, 'APP_ENV=prod\nAPP_SECRET=new');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();

    // The content goes on stdin (with a final newline), never into the arguments.
    expect(saves.single.$1, [
      'root@74.208.197.178',
      '/usr/local/sbin/site-env',
      'shop',
      'save',
    ]);
    expect(saves.single.$2, 'APP_ENV=prod\nAPP_SECRET=new\n');
    expect(saves.single.$1.join(' '), isNot(contains('APP_SECRET')));
    expect(find.text('Saved and applied.'), findsOneWidget);
    expect(find.textContaining('maintenance mode on'), findsOneWidget);
  });

  testWidgets('a missing site-env says how to install it', (tester) async {
    await open(tester, showExit: 127);

    expect(
        find.text('site-env is not installed on IONOS US: '
            'run bin/install-tools in KMyServer'),
        findsOneWidget);
  });

  testWidgets('a failed read is shown and nothing can be saved',
      (tester) async {
    await open(tester, showExit: 1);

    expect(find.text('Could not read .env.local (exit 1)'), findsOneWidget);
    expect(find.textContaining('no site shop'), findsOneWidget);
    expect(find.text('Save and apply'), findsNothing);
    expect(saves, isEmpty);
  });

  group('highlighting', () {
    const sample =
        '# secrets\nAPP_ENV=prod\nDATABASE_URL="postgresql://u@h/db?v=\${PG}"\n'
        "LITERAL='\${NOT}'\nnot a line\n\nEMPTY=\r\n";

    test('flags the lines site-env refuses', () {
      expect(EnvTextController.invalidLines(sample), [5]);
      expect(EnvTextController.problem(sample), 'Line 5 not KEY=value');
      expect(EnvTextController.problem('A=1\n'), 'APP_ENV is missing');
      expect(EnvTextController.problem('APP_ENV=prod\n# x\n\n'), isNull);
    });

    testWidgets('the spans hold exactly the text, styled per part',
        (tester) async {
      final controller = EnvTextController(text: sample);
      late TextSpan span;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) {
        span = controller.buildTextSpan(context: context, withComposing: false);
        return const SizedBox();
      })));
      expect(span.toPlainText(), sample);

      final colors = ThemeData().colorScheme;
      Color? colorOf(String text) {
        Color? found;
        span.visitChildren((child) {
          if (child is TextSpan && child.text == text) {
            found = child.style?.color;
            return false;
          }
          return true;
        });
        return found;
      }

      expect(colorOf('APP_ENV'), colors.primary);
      expect(colorOf(r'${PG}'), colors.secondary);
      expect(colorOf("'\${NOT}'"), colors.tertiary);
      expect(colorOf('not a line'), colors.error);
      expect(colorOf('# secrets'), colors.onSurfaceVariant);
    });

    testWidgets('a bad line is shown and blocks saving', (tester) async {
      await open(tester);
      await tester.enterText(
          find.byType(TextField), 'APP_ENV=prod\nAPP_SECRET new');
      await tester.pump();

      expect(find.text('Line 2 not KEY=value'), findsOneWidget);
      final save = find.widgetWithText(FilledButton, 'Save and apply');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
    });
  });
}
