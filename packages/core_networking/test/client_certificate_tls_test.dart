import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

/// A local HTTPS server that asks for a client certificate and answers with
/// the subject of the one it got, or `none`.
Future<HttpServer> _mtlsServer() async {
  const String dir = 'test/fixtures/mtls';
  final SecurityContext ctx = SecurityContext()
    ..useCertificateChain('$dir/server.pem')
    ..usePrivateKey('$dir/server.key')
    ..setTrustedCertificates('$dir/ca.pem');
  final HttpServer server = await HttpServer.bindSecure(
    InternetAddress.loopbackIPv4,
    0,
    ctx,
    requestClientCertificate: true,
  );
  server.listen((HttpRequest request) {
    request.response
      ..write(request.certificate?.subject ?? 'none')
      ..close();
  });
  return server;
}

ClientCertificate _cert() => ClientCertificate.validate(
      bytes: Uint8List.fromList(
        File('test/fixtures/mtls/client.p12').readAsBytesSync(),
      ),
      password: 'atrium-test',
      fileName: 'client.p12',
    );

void main() {
  late HttpServer server;
  late String url;

  setUp(() async {
    server = await _mtlsServer();
    url = 'https://127.0.0.1:${server.port}';
  });

  tearDown(() async {
    ClientCertificateTrust.set(null);
    SelfSignedCertTrust.reset();
    await server.close(force: true);
  });

  Instance instance({required bool useClientCertificate}) => Instance(
        id: 'sonarr',
        name: 'Sonarr',
        kind: ServiceKind.sonarr,
        localUrl: url,
        externalUrl: '',
        urlMode: UrlMode.forceLocal,
        auth: const InstanceAuth.apiKey(apiKey: 'k'),
        allowSelfSignedCerts: true,
        useClientCertificate: useClientCertificate,
      );

  DioFactory factory() => DioFactory(
        resolver: ConnectionResolver(connectivity: Connectivity()),
      );

  Future<String> body(Instance i) async {
    final Dio dio = await factory().create(i);
    final Response<String> r = await dio.get<String>('');
    dio.close(force: true);
    return r.data!;
  }

  test('opted-in instance presents the certificate', () async {
    ClientCertificateTrust.set(_cert());
    expect(
      await body(instance(useClientCertificate: true)),
      contains('Atrium Test Client'),
    );
  });

  test('opted-out instance does not present it while one is loaded',
      () async {
    ClientCertificateTrust.set(_cert());
    await HttpOverrides.runWithHttpOverrides(
      () async => expect(
        await body(instance(useClientCertificate: false)),
        'none',
      ),
      AtriumHttpOverrides(),
    );
  });

  test('default HttpClient under AtriumHttpOverrides presents it', () async {
    ClientCertificateTrust.set(_cert());
    SelfSignedCertTrust.update(<Instance>[
      instance(useClientCertificate: false),
    ]);
    await HttpOverrides.runWithHttpOverrides(() async {
      final HttpClient client = HttpClient();
      final HttpClientResponse r =
          await (await client.getUrl(Uri.parse(url))).close();
      expect(
        await r.transform(utf8.decoder).join(),
        contains('Atrium Test Client'),
      );
      client.close(force: true);
    }, AtriumHttpOverrides(),);
  });

  test('removing the certificate stops presenting it', () async {
    ClientCertificateTrust.set(_cert());
    ClientCertificateTrust.set(null);
    expect(await body(instance(useClientCertificate: true)), 'none');
  });

  test('no certificate and no self-signed leaves the Dio adapter untouched',
      () async {
    final Dio dio = await factory().create(
      instance(useClientCertificate: true).copyWith(
        allowSelfSignedCerts: false,
      ),
    );
    expect(
      (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient,
      isNull,
    );
  });

  Future<String> viaHelper({required bool present}) async {
    final Dio dio = Dio(BaseOptions(baseUrl: url));
    configureTlsAdapter(
      dio,
      allowSelfSigned: true,
      presentClientCertificate: present,
    );
    final Response<String> r = await dio.get<String>('');
    dio.close(force: true);
    return r.data!;
  }

  test('self-built clients: the helper presents it only when opted in',
      () async {
    ClientCertificateTrust.set(_cert());
    await HttpOverrides.runWithHttpOverrides(() async {
      expect(await viaHelper(present: true), contains('Atrium Test Client'));
      expect(await viaHelper(present: false), 'none');
    }, AtriumHttpOverrides(),);
  });

  test('set() bumps the revision', () {
    final int before = ClientCertificateTrust.revision;
    ClientCertificateTrust.set(_cert());
    ClientCertificateTrust.set(null);
    expect(ClientCertificateTrust.revision, before + 2);
  });

  test('the Dio factory rebuilds when the certificate revision changes', () {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        connectionResolverProvider.overrideWithValue(
          ConnectionResolver(connectivity: Connectivity()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final DioFactory first = container.read(dioFactoryProvider);
    container.read(clientCertificateRevisionProvider.notifier).state++;
    expect(identical(container.read(dioFactoryProvider), first), isFalse);
  });
}
