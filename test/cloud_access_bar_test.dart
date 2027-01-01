import 'package:aidbridge/services/responder_auth.dart';
import 'package:aidbridge/ui/ngo_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpBar(WidgetTester tester, {String? email, Object? feedError}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      responderProvider.overrideWith((ref) => Stream.value(email)),
      cloudIncidentsProvider.overrideWith((ref) => feedError == null
          ? Stream.value(const <IncidentRow>[])
          : Stream<List<IncidentRow>>.error(feedError)),
    ],
    child: const MaterialApp(home: Scaffold(body: CloudAccessBar())),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('signed out: offers sign-in and opens the form', (tester) async {
    await pumpBar(tester);
    await tester.tap(find.text('SIGN IN'));
    await tester.pumpAndSettle();
    expect(find.text('Relief team sign-in'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('signed in and listed: shows the account', (tester) async {
    await pumpBar(tester, email: 'team@example.org');
    expect(find.text('Signed in as team@example.org'), findsOneWidget);
    expect(find.text('RETRY'), findsNothing);
  });

  testWidgets('signed in but refused by the rules: says so without crashing', (tester) async {
    await pumpBar(tester, email: 'team@example.org', feedError: 'permission-denied');
    expect(find.textContaining('cannot open cloud reports'), findsOneWidget);
    expect(find.text('RETRY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
