import 'package:atrium/src/screens/instance_form_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A Glances instance takes a username and password for a server started
/// with `--password`, and can still be saved without them.
void main() {
  testWidgets('Glances offers optional credentials', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: InstanceFormScreen(initialKind: ServiceKind.glances),
        ),
      ),
    );
    await tester.pumpAndSettle();

    FormField<String> field(String label) => tester.widget<TextFormField>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(TextFormField),
          ),
        );

    expect(field('Username (Optional)').validator!(''), isNull);
    expect(field('Password (Optional)').validator!(''), isNull);
    // Glances' default username, and when the fields are needed at all.
    expect(find.text('glances'), findsOneWidget);
    expect(find.text('Only if Glances has a password set'), findsOneWidget);
  });
}
