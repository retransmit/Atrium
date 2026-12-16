import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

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

  test('a redirect off an opted-in host continues without the certificate',
      () async {
    _optIn();
    ClientCertificateTrust.set(_cert());
    final List<String> plainSaw = <String>[];
    final List<String> certSaw = <String>[];
    final CertificateAwareFileService service = CertificateAwareFileService(
      plainClient: () => MockClient((http.Request r) async {
        plainSaw.add(r.url.toString());
        return http.Response('image', 200);
      }),
      certificateClient: (ClientCertificate _) =>
          MockClient((http.Request r) async {
        certSaw.add(r.url.toString());
        return http.Response('', 302, headers: <String, String>{
          'location': 'https://cdn.example.net/poster.jpg',
        },);
      }),
    );

    final FileServiceResponse response =
        await service.get('https://sonarr.example.com/poster.jpg');

    expect(response.statusCode, 200);
    expect(certSaw, <String>['https://sonarr.example.com/poster.jpg']);
    expect(plainSaw, <String>['https://cdn.example.net/poster.jpg']);
  });

  test('a redirect to another opted-in host does not carry the certificate',
      () async {
    ClientCertificateTrust.updateHosts(const <Instance>[
      Instance(
        id: 'a',
        name: 'A',
        kind: ServiceKind.sonarr,
        localUrl: 'https://a.example.com',
        externalUrl: '',
        urlMode: UrlMode.auto,
        auth: InstanceAuth.apiKey(apiKey: 'k'),
        useClientCertificate: true,
      ),
      Instance(
        id: 'b',
        name: 'B',
        kind: ServiceKind.radarr,
        localUrl: 'https://b.example.com',
        externalUrl: '',
        urlMode: UrlMode.auto,
        auth: InstanceAuth.apiKey(apiKey: 'k'),
        useClientCertificate: true,
      ),
    ]);
    ClientCertificateTrust.set(_cert());
    final List<String> plainSaw = <String>[];
    final List<String> certSaw = <String>[];
    final CertificateAwareFileService service = CertificateAwareFileService(
      plainClient: () => MockClient((http.Request r) async {
        plainSaw.add(r.url.toString());
        return http.Response('image', 200);
      }),
      certificateClient: (ClientCertificate _) =>
          MockClient((http.Request r) async {
        certSaw.add(r.url.toString());
        if (r.url.host == 'a.example.com') {
          return http.Response(
            '',
            302,
            headers: <String, String>{'location': 'https://b.example.com/p.jpg'},
          );
        }
        return http.Response('image', 200);
      }),
    );

    await service.get('https://a.example.com/p.jpg');

    expect(certSaw, <String>['https://a.example.com/p.jpg']);
    expect(plainSaw, <String>['https://b.example.com/p.jpg']);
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
