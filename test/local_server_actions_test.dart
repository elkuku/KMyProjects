import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kmy_projects/support/local_server.dart';
import 'package:kmy_projects/support/site_info.dart';
import 'package:kmy_projects/widgets/site_card.dart';
import 'package:kmy_projects/widgets/site_row_action.dart';

void main() {
  testWidgets('local server buttons are in the action bar, status in Project',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var running = true;
    final ran = <LocalServerAction>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SiteCard(
            site: SiteInfo(url: 'https://shop.example.com', name: 'Shop'),
            actions: [
              SiteRowAction(Icons.delete_outline, 'Remove', () {},
                  place: SiteActionPlace.details, danger: true),
            ],
            localServerStatus: () async => LocalServerStatus(
              running: running,
              url: running ? 'https://127.0.0.1:8000' : null,
              canStart: true,
              canStop: true,
            ),
            onLocalServerAction: (action) async {
              ran.add(action);
              running = action == LocalServerAction.start;
            },
          ),
        ),
      ),
    ));
    await tester.tap(find.byTooltip('Show details'));
    await tester.pumpAndSettle();

    expect(
        find.text('Running locally · https://127.0.0.1:8000'), findsOneWidget);
    // The buttons come before the Project group, on the action bar.
    final bar = find.byType(SiteActionBar);
    expect(find.descendant(of: bar, matching: find.text('Stop local server')),
        findsOneWidget);
    expect(find.descendant(of: bar, matching: find.text('Open local site')),
        findsOneWidget);
    expect(find.text('Start local server'), findsNothing);
    expect(tester.getTopLeft(find.text('Stop local server')).dy,
        lessThan(tester.getTopLeft(find.text('PROJECT')).dy));

    await tester.tap(find.text('Stop local server'));
    await tester.pumpAndSettle();
    expect(ran, [LocalServerAction.stop]);
    expect(find.textContaining('Running locally'), findsNothing);
    expect(find.text('Not running locally'), findsNothing);
    expect(find.text('Start local server'), findsOneWidget);
    expect(find.text('Open local site'), findsNothing);
  });
}
