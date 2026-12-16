import 'package:file_picker/file_picker.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:atrium/src/client_certificate.dart';
import 'package:atrium/src/screens/client_certificate_screen.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

const String _fixtures = '../packages/core_networking/test/fixtures/mtls';

PickedCertificate _file(String name) => PickedCertificate(
      bytes: Uint8List.fromList(File('$_fixtures/$name').readAsBytesSync()),
      name: name,
    );

void main() {
  late PickedCertificate? nextPick;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    ClientCertificateTrust.set(null);
  });
  tearDown(() => ClientCertificateTrust.set(null));

  Future<void> open(WidgetTester tester, {ClientCertificateStore? store}) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          clientCertificateStoreProvider.overrideWithValue(
            store ?? ClientCertificateStore(AtriumSecureStorage()),
          ),
        ],
        child: MaterialApp(
          home: ClientCertificateScreen(pick: () async => nextPick),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> importWith(
    WidgetTester tester,
    String button,
    String password,
  ) async {
    await tester.tap(find.text(button));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), password);
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
  }

  testWidgets('importing with the right password shows the file',
      (WidgetTester tester) async {
    await open(tester);
    expect(find.text('Import certificate'), findsOneWidget);

    nextPick = _file('client.p12');
    await importWith(tester, 'Import certificate', 'atrium-test');

    expect(find.text('client.p12'), findsOneWidget);
    expect(find.textContaining('Imported'), findsOneWidget);
    expect(ClientCertificateTrust.current?.fileName, 'client.p12');
    expect(
      await ClientCertificateStore(AtriumSecureStorage()).load(),
      isNotNull,
    );
  });

  testWidgets('a wrong password shows the error and keeps the old one',
      (WidgetTester tester) async {
    await open(tester);
    nextPick = _file('client.p12');
    await importWith(tester, 'Import certificate', 'atrium-test');

    nextPick = _file('other.p12');
    await importWith(tester, 'Replace', 'wrong');

    expect(
      find.text('Wrong password, or not a .p12/.pfx file'),
      findsOneWidget,
    );
    expect(find.text('client.p12'), findsOneWidget);
    expect(ClientCertificateTrust.current?.fileName, 'client.p12');
  });

  testWidgets('Remove clears it', (WidgetTester tester) async {
    await open(tester);
    nextPick = _file('client.p12');
    await importWith(tester, 'Import certificate', 'atrium-test');

    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();

    expect(find.text('Import certificate'), findsOneWidget);
    expect(ClientCertificateTrust.current, isNull);
    expect(await ClientCertificateStore(AtriumSecureStorage()).load(), isNull);
  });

  testWidgets('a storage failure says so and imports nothing',
      (WidgetTester tester) async {
    await open(tester, store: _FailingSaveStore());
    nextPick = _file('client.p12');
    await importWith(tester, 'Import certificate', 'atrium-test');

    expect(
      find.text('Could not save the certificate. Try again.'),
      findsOneWidget,
    );
    expect(ClientCertificateTrust.current, isNull);
  });

  test('startup load returns null instead of throwing', () async {
    expect(await loadClientCertificate(_ThrowingStore()), isNull);
  });

  test('the picker copy is cleared after reading, even when reading fails',
      () async {
    int cleared = 0;
    final PickedCertificate? ok = await pickCertificateFile(
      pick: () async => PlatformFile(
        name: 'c.p12',
        size: 3,
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      ),
      clearPickerCopies: () async => cleared++,
    );
    expect(ok?.bytes, <int>[1, 2, 3]);
    expect(cleared, 1);

    await expectLater(
      pickCertificateFile(
        pick: () async => PlatformFile(name: 'gone.p12', size: 3),
        clearPickerCopies: () async => cleared++,
      ),
      throwsA(anything),
    );
    expect(cleared, 2);

    expect(
      await pickCertificateFile(
        pick: () async => null,
        clearPickerCopies: () async => cleared++,
      ),
      isNull,
    );
    expect(cleared, 2);
  });
}

class _ThrowingStore implements ClientCertificateStore {
  @override
  Future<ClientCertificate?> load() => throw StateError('keystore gone');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FailingSaveStore extends ClientCertificateStore {
  _FailingSaveStore() : super(AtriumSecureStorage());

  @override
  Future<void> save(ClientCertificate certificate) =>
      throw StateError('keystore write failed');
}
