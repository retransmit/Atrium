import 'dart:io';
import 'dart:typed_data';

import 'package:atrium/src/home_widget/home_widget_background.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// The widget's background job runs without the app, so it has to load the
/// client certificate itself, or it can't refresh an instance behind mutual
/// TLS.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => ClientCertificateTrust.set(null));

  const Instance opted = Instance(
    id: 'sonarr',
    name: 'Sonarr',
    kind: ServiceKind.sonarr,
    localUrl: 'https://sonarr.example.com',
    externalUrl: '',
    urlMode: UrlMode.auto,
    auth: InstanceAuth.apiKey(apiKey: 'k'),
    useClientCertificate: true,
  );

  test('the background job loads the saved certificate and its hosts',
      () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final ClientCertificateStore store =
        ClientCertificateStore(AtriumSecureStorage());
    await store.save(
      ClientCertificate.validate(
        bytes: Uint8List.fromList(
          File('../packages/core_networking/test/fixtures/mtls/client.p12')
              .readAsBytesSync(),
        ),
        password: 'atrium-test',
        fileName: 'client.p12',
      ),
    );

    await prepareBackgroundTls(
      const <Instance>[opted],
      store,
      proxyStore: ProxyStore(AtriumSecureStorage()),
    );

    expect(ClientCertificateTrust.current?.fileName, 'client.p12');
    expect(
      ClientCertificateTrust.presentsTo('https://sonarr.example.com/x.jpg'),
      isTrue,
    );
  });

  test('a storage failure leaves no certificate rather than failing',
      () async {
    await prepareBackgroundTls(
      const <Instance>[opted],
      _ThrowingStore(),
      proxyStore: ProxyStore(AtriumSecureStorage()),
    );
    expect(ClientCertificateTrust.current, isNull);
  });
}

class _ThrowingStore implements ClientCertificateStore {
  @override
  Future<ClientCertificate?> load() => throw StateError('keystore gone');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
