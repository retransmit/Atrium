import 'dart:io';
import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List fixture(String name) =>
    File('test/fixtures/mtls/$name').readAsBytesSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('validate', () {
    test('accepts the fixture p12', () {
      final ClientCertificate cert = ClientCertificate.validate(
        bytes: fixture('client.p12'),
        password: 'atrium-test',
        fileName: 'client.p12',
        now: DateTime.utc(2026, 12, 16),
      );
      expect(cert.fileName, 'client.p12');
      expect(cert.importedAt, DateTime.utc(2026, 12, 16));
      expect(cert.context(), isA<SecurityContext>());
    });

    test('rejects a wrong password', () {
      expect(
        () => ClientCertificate.validate(
          bytes: fixture('client.p12'),
          password: 'nope',
          fileName: 'client.p12',
        ),
        throwsA(isA<ClientCertificateException>().having(
          (ClientCertificateException e) => e.error,
          'error',
          ClientCertificateError.wrongPasswordOrFormat,
        ),),
      );
    });

    test('rejects a file that is not a p12', () {
      expect(
        () => ClientCertificate.validate(
          bytes: fixture('not_p12.bin'),
          password: 'atrium-test',
          fileName: 'not_p12.bin',
        ),
        throwsA(isA<ClientCertificateException>()),
      );
    });

    test('a password the TLS library refuses is a validation error', () {
      expect(
        () => ClientCertificate.validate(
          bytes: fixture('client.p12'),
          password: 'x' * 1024,
          fileName: 'client.p12',
        ),
        throwsA(isA<ClientCertificateException>()),
      );
    });

    test('rejects empty bytes', () {
      expect(
        () => ClientCertificate.validate(
          bytes: Uint8List(0),
          password: 'atrium-test',
          fileName: 'empty.p12',
        ),
        throwsA(isA<ClientCertificateException>().having(
          (ClientCertificateException e) => e.error,
          'error',
          ClientCertificateError.empty,
        ),),
      );
    });

    test('toString never contains the password', () {
      final ClientCertificate cert = ClientCertificate.validate(
        bytes: fixture('client.p12'),
        password: 'atrium-test',
        fileName: 'client.p12',
      );
      expect(cert.toString(), isNot(contains('atrium-test')));
    });
  });

  group('store', () {
    late ClientCertificateStore store;
    setUp(() {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      store = ClientCertificateStore(AtriumSecureStorage());
    });

    test('round-trips', () async {
      final ClientCertificate cert = ClientCertificate.validate(
        bytes: fixture('client.p12'),
        password: 'atrium-test',
        fileName: 'client.p12',
        now: DateTime.utc(2026, 12, 16, 10),
      );
      await store.save(cert);
      final ClientCertificate? back = await store.load();
      expect(back, isNotNull);
      expect(back!.fileName, 'client.p12');
      expect(back.password, 'atrium-test');
      expect(back.importedAt, DateTime.utc(2026, 12, 16, 10));
      expect(back.bytes, cert.bytes);
    });

    test('load returns null when a key is missing', () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'clientCert': '{"fileName":"client.p12"}',
      });
      expect(await ClientCertificateStore(AtriumSecureStorage()).load(),
          isNull,);
    });

    test('load returns null when the stored file no longer opens', () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{
        'clientCert': '{"bytes":"bm90IGEgY2VydA==","password":"atrium-test",'
            '"fileName":"client.p12","importedAt":"2026-12-16T10:00:00.000Z"}',
      });
      expect(await ClientCertificateStore(AtriumSecureStorage()).load(),
          isNull,);
    });

    test('save writes a single key, so a half-done write cannot mix files',
        () async {
      await store.save(
        ClientCertificate.validate(
          bytes: fixture('client.p12'),
          password: 'atrium-test',
          fileName: 'client.p12',
        ),
      );
      expect(
        (await AtriumSecureStorage().keys())
            .where((String k) => k.startsWith('clientCert')),
        <String>['clientCert'],
      );
    });

    test('remove deletes it', () async {
      await store.save(ClientCertificate.validate(
        bytes: fixture('client.p12'),
        password: 'atrium-test',
        fileName: 'client.p12',
      ),);
      await store.remove();
      final AtriumSecureStorage raw = AtriumSecureStorage();
      expect(
        (await raw.keys()).where((String k) => k.startsWith('clientCert')),
        isEmpty,
      );
    });
  });
}
