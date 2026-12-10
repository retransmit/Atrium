import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('Technitium requires API key and warns on http external URL',
      (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: InstanceFormScreen(initialKind: ServiceKind.technitium),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Create an API token in Administration > API Tokens in the Technitium console.',
      ),
      findsOneWidget,
    );

    final TextFormField apiKeyField = tester.widget<TextFormField>(
      find.ancestor(
        of: find.text('API key'),
        matching: find.byType(TextFormField),
      ),
    );
    expect(apiKeyField.validator!(''), 'Required');
    expect(apiKeyField.validator!('my-token'), isNull);

    final Finder externalField = find.ancestor(
      of: find.text('External URL'),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(externalField, 'http://dns.example.com:5380');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('does not protect the bearer token with TLS'),
      findsOneWidget,
    );

    await tester.enterText(externalField, 'https://dns.example.com');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('does not protect the bearer token with TLS'),
      findsNothing,
    );
  });
}
