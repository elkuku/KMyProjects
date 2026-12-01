import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/deployer.dart' show RunFunction;
import 'package:kmy_projects/support/server.dart';
import 'package:kmy_projects/widgets/vm_start_dialog.dart';

const vm = Server(
  name: 'Test VM',
  remote: 'vm',
  sshHost: 'localhost',
  sshPort: 2222,
  baseUrl: 'https://vm.localhost:8443',
  isVm: true,
  vmScript: '/home/elkuku/repos/KMyServer/vm/vm.sh',
);

Future<void> openDialog(
  WidgetTester tester, {
  required RunFunction run,
  VmAction action = VmAction.start,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => FilledButton(
          onPressed: () => action == VmAction.stop
              ? showVmStopDialog(context, server: vm, run: run)
              : showVmStartDialog(context, server: vm, run: run),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  test('server VM flag and script round-trip; default is not a VM', () {
    const plain = Server(name: 'x', remote: 'x');
    expect(plain.isVm, isFalse);
    expect(plain.toJson().containsKey('isVm'), isFalse);
    expect(plain.vmScript, Server.defaultVmScript);

    final json = vm.toJson();
    expect(json['isVm'], isTrue);
    expect(json['vmScript'], vm.vmScript);
    expect(Server.fromJson(json), vm);

    expect(
      Server.fromJson({...json, 'vmScript': ''}).vmScript,
      Server.defaultVmScript,
    );
  });

  testWidgets('cancel runs nothing', (tester) async {
    var calls = 0;
    await openDialog(tester,
        run: (_, __, ___, {String? workingDirectory}) async {
      calls++;
      return 0;
    });

    expect(find.text('Start VM Test VM?'), findsOneWidget);
    expect(find.text('${vm.vmScript} start'), findsOneWidget);
    expect(find.textContaining('Only this fixed argument'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('start runs fixed script with only start and shows output',
      (tester) async {
    final calls = <(String, List<String>)>[];
    await openDialog(tester,
        run: (executable, args, onOutput, {String? workingDirectory}) async {
      calls.add((executable, args));
      onOutput('waiting for ssh');
      onOutput('up: Debian 13');
      return 0;
    });

    await tester.tap(find.text('Start VM'));
    await tester.pumpAndSettle();

    expect(calls, [
      (vm.vmScript, const ['start'])
    ]);
    expect(find.text('waiting for ssh'), findsOneWidget);
    expect(find.text('up: Debian 13'), findsOneWidget);
    expect(find.text('== exit 0'), findsOneWidget);
    expect(find.text('Exit code: 0'), findsOneWidget);
    expect(find.text('Start VM finished'), findsOneWidget);
    expect(find.text('Reload'), findsOneWidget);
  });

  testWidgets('non-zero exit is shown and not reported as success',
      (tester) async {
    await openDialog(tester,
        run: (_, __, onOutput, {String? workingDirectory}) async {
      onOutput('base image missing');
      return 1;
    });

    await tester.tap(find.text('Start VM'));
    await tester.pumpAndSettle();

    expect(find.text('base image missing'), findsOneWidget);
    expect(find.text('== exit 1'), findsOneWidget);
    expect(find.text('Exit code: 1'), findsOneWidget);
    expect(find.text('Start VM failed'), findsOneWidget);
    expect(find.text('Start VM finished'), findsNothing);
  });

  testWidgets('stop runs fixed script with only stop', (tester) async {
    final calls = <(String, List<String>)>[];
    await openDialog(
      tester,
      action: VmAction.stop,
      run: (executable, args, onOutput, {String? workingDirectory}) async {
        calls.add((executable, args));
        onOutput('stopped');
        return 0;
      },
    );

    expect(find.text('Stop VM Test VM?'), findsOneWidget);
    expect(find.text('${vm.vmScript} stop'), findsOneWidget);
    expect(find.textContaining('Only this fixed argument'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Stop VM'));
    await tester.pumpAndSettle();

    expect(calls, [
      (vm.vmScript, const ['stop'])
    ]);
    expect(find.text('stopped'), findsOneWidget);
    expect(find.text('Stop VM finished'), findsOneWidget);
  });
}
