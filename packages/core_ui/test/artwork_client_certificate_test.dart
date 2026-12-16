import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Artwork keeps one HTTP connection for the whole session. Importing or
/// removing a client certificate has to swap it, or posters behind mutual
/// TLS stay broken (or keep presenting a removed certificate) until a
/// restart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => ClientCertificateTrust.set(null));

  test('the certificate connection is rebuilt when the certificate changes',
      () {
    _optIn();
    ClientCertificateTrust.set(_cert());
    final CertificateAwareFileService service = CertificateAwareFileService();
    const String url = 'https://sonarr.example.com/poster.jpg';
    final Object first = service.debugClientFor(url);
    expect(identical(service.debugClientFor(url), first), isTrue);

    ClientCertificateTrust.set(_cert());

    expect(identical(service.debugClientFor(url), first), isFalse);
  });

  test('images use that service', () {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall _) async => Directory.systemTemp.path,
    );
    expect(
      atriumImageCacheManager.config.fileService,
      isA<CertificateAwareFileService>(),
    );
  });

  test('artwork presents the certificate only to opted-in hosts', () {
    _optIn();
    ClientCertificateTrust.set(_cert());
    final CertificateAwareFileService service = CertificateAwareFileService();
    expect(
      service.debugUsesCertificate('https://sonarr.example.com/poster.jpg'),
      isTrue,
    );
    expect(
      service.debugUsesCertificate('https://image.tmdb.org/poster.jpg'),
      isFalse,
    );
  });
}

void _optIn() => ClientCertificateTrust.updateHosts(const <Instance>[
      Instance(
        id: 'sonarr',
        name: 'Sonarr',
        kind: ServiceKind.sonarr,
        localUrl: 'https://sonarr.example.com',
        externalUrl: '',
        urlMode: UrlMode.auto,
        auth: InstanceAuth.apiKey(apiKey: 'k'),
        useClientCertificate: true,
      ),
    ]);

ClientCertificate _cert() => ClientCertificate.validate(
      bytes: Uint8List.fromList(
        File('../core_networking/test/fixtures/mtls/client.p12')
            .readAsBytesSync(),
      ),
      password: 'atrium-test',
      fileName: 'client.p12',
    );
