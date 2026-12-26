import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Closable extends http.BaseClient {
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw UnimplementedError();

  @override
  void close() => closed = true;
}

const ProxySettings _proxy = ProxySettings(
  type: ProxyType.socks5,
  host: '127.0.0.1',
  port: 48115,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    ProxyRouting.reset();
    ClientCertificateTrust.set(null);
  });

  test('a proxy change replaces and closes the plain client', () {
    final List<_Closable> made = <_Closable>[];
    final CertificateAwareFileService service = CertificateAwareFileService(
      plainClient: () => made.last..closed = false,
    );
    // The service builds its first plain client on demand.
    made.add(_Closable());
    const String url = 'https://image.tmdb.org/t/p/w500/x.jpg';
    final Object first = service.debugClientFor(url);

    made.add(_Closable());
    ProxyRouting.set(_proxy);
    final Object second = service.debugClientFor(url);

    expect(identical(first, second), isFalse);
    expect(made.first.closed, isTrue);
  });

  test('a proxy change replaces and closes the certificate client', () async {
    final ByteData p12 = ByteData.sublistView(
      File('../core_networking/test/fixtures/mtls/client.p12')
          .readAsBytesSync(),
    );
    ClientCertificateTrust.set(
      ClientCertificate.validate(
        bytes: p12.buffer.asUint8List(),
        password: 'atrium-test',
        fileName: 'client.p12',
      ),
    );
    ClientCertificateTrust.updateHosts(const <Instance>[
      Instance(
        id: 's',
        name: 'Sonarr',
        kind: ServiceKind.sonarr,
        localUrl: '',
        externalUrl: 'https://sonarr.example.com',
        urlMode: UrlMode.auto,
        auth: InstanceAuth.apiKey(apiKey: 'k'),
        useClientCertificate: true,
      ),
    ]);
    final List<_Closable> made = <_Closable>[];
    final CertificateAwareFileService service = CertificateAwareFileService(
      certificateClient: (ClientCertificate _) {
        made.add(_Closable());
        return made.last;
      },
    );
    const String url = 'https://sonarr.example.com/poster.jpg';
    service.debugClientFor(url);
    ProxyRouting.set(_proxy);
    service.debugClientFor(url);

    expect(made, hasLength(2));
    expect(made.first.closed, isTrue);
  });
}
