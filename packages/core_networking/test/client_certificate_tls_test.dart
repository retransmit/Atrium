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

  test('a default HttpClient never presents it', () async {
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
        'none',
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

  test('presentsTo: only hosts of instances that opted in, while loaded', () {
    final Instance opted = instance(useClientCertificate: true).copyWith(
      localUrl: 'https://sonarr.lan:8989',
      externalUrl: 'https://sonarr.example.com',
    );
    final Instance other = instance(useClientCertificate: false).copyWith(
      id: 'radarr',
      localUrl: 'https://radarr.lan',
    );
    ClientCertificateTrust.updateHosts(<Instance>[opted, other]);
    expect(ClientCertificateTrust.presentsTo('https://sonarr.example.com/x'),
        isFalse, reason: 'no certificate loaded',);

    ClientCertificateTrust.set(_cert());
    expect(ClientCertificateTrust.presentsTo('https://sonarr.example.com/x'),
        isTrue,);
    expect(ClientCertificateTrust.presentsTo('https://sonarr.lan:8989/p.jpg'),
        isTrue,);
    expect(ClientCertificateTrust.presentsTo('https://radarr.lan/p.jpg'),
        isFalse,);
    expect(ClientCertificateTrust.presentsTo('https://sonarr.lan:7878/p.jpg'),
        isFalse, reason: 'same host, another port',);
    expect(ClientCertificateTrust.presentsTo('http://sonarr.example.com/x'),
        isFalse, reason: 'same host, plain http',);
    expect(ClientCertificateTrust.presentsTo('https://SONARR.example.com:443/x'),
        isTrue,);
    expect(ClientCertificateTrust.presentsTo('https://image.tmdb.org/p.jpg'),
        isFalse,);
  });

  test('a certificate change means a fresh local/external probe', () async {
    int probes = 0;
    final ConnectionResolver resolver = ConnectionResolver(
      connectivity: Connectivity(),
      probeClientFactory: (bool _, bool __) {
        probes++;
        return Dio()..httpClientAdapter = _Reachable();
      },
    );
    addTearDown(resolver.dispose);
    final Instance auto = instance(useClientCertificate: true).copyWith(
      localUrl: 'https://sonarr.lan',
      externalUrl: 'https://sonarr.example.com',
      urlMode: UrlMode.auto,
    );

    await resolver.resolve(auto);
    await resolver.resolve(auto);
    expect(probes, 1, reason: 'cached while nothing changed');

    ClientCertificateTrust.set(_cert());
    await resolver.resolve(auto);
    expect(probes, 2, reason: 'a new certificate can change reachability');
  });
  test('an opted-in client follows a redirect only within the same host',
      () async {
    ClientCertificateTrust.set(_cert());
    final HttpServer elsewhere = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain('test/fixtures/mtls/server.pem')
        ..usePrivateKey('test/fixtures/mtls/server.key')
        ..setTrustedCertificates('test/fixtures/mtls/ca.pem'),
      requestClientCertificate: true,
    );
    addTearDown(() => elsewhere.close(force: true));
    final List<String> elsewhereSaw = <String>[];
    // A second server that would receive the certificate if followed.
    elsewhere.listen((HttpRequest r) {
      elsewhereSaw.add(r.certificate?.subject ?? 'none');
      r.response.close();
    });
    final HttpServer redirector = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      SecurityContext()
        ..useCertificateChain('test/fixtures/mtls/server.pem')
        ..usePrivateKey('test/fixtures/mtls/server.key')
        ..setTrustedCertificates('test/fixtures/mtls/ca.pem'),
      requestClientCertificate: true,
    );
    addTearDown(() => redirector.close(force: true));
    redirector.listen((HttpRequest r) {
      if (r.uri.path == '/same') {
        r.response
          ..statusCode = 302
          ..headers.set('location', '/final')
          ..close();
      } else if (r.uri.path == '/away') {
        r.response
          ..statusCode = 302
          ..headers.set('location', 'https://127.0.0.1:${elsewhere.port}/x')
          ..close();
      } else {
        r.response
          ..write(r.certificate?.subject ?? 'none')
          ..close();
      }
    });
    final Dio dio = Dio(
      BaseOptions(baseUrl: 'https://127.0.0.1:${redirector.port}/'),
    );
    configureTlsAdapter(
      dio,
      allowSelfSigned: true,
      presentClientCertificate: true,
    );
    addTearDown(() => dio.close(force: true));

    final Response<String> same = await dio.get<String>('same');
    expect(same.data, contains('Atrium Test Client'));

    await expectLater(dio.get<String>('away'), throwsA(isA<DioException>()));
    expect(elsewhereSaw, isEmpty);
  });

  test('a probe whose certificate changed mid-flight is not saved', () async {
    int probes = 0;
    final ClientCertificate a = _cert();
    final ClientCertificate b = ClientCertificate.validate(
      bytes: Uint8List.fromList(
        File('test/fixtures/mtls/other.p12').readAsBytesSync(),
      ),
      password: 'atrium-test',
      fileName: 'other.p12',
    );
    ClientCertificateTrust.set(a);
    final ConnectionResolver resolver = ConnectionResolver(
      connectivity: Connectivity(),
      probeClientFactory: (bool _, bool __) {
        probes++;
        if (probes == 1) ClientCertificateTrust.set(b);
        return Dio()..httpClientAdapter = _Reachable();
      },
    );
    addTearDown(resolver.dispose);
    final Instance auto = instance(useClientCertificate: true).copyWith(
      localUrl: 'https://sonarr.lan',
      externalUrl: 'https://sonarr.example.com',
      urlMode: UrlMode.auto,
    );

    await resolver.resolve(auto);
    ClientCertificateTrust.set(a);
    await resolver.resolve(auto);

    expect(probes, 2, reason: 'the first verdict was made with b, not a');
  });
  test('a certificate imported and removed mid-probe is not saved', () async {
    int probes = 0;
    ClientCertificateTrust.set(null);
    final ConnectionResolver resolver = ConnectionResolver(
      connectivity: Connectivity(),
      probeClientFactory: (bool _, bool __) {
        probes++;
        if (probes == 1) {
          ClientCertificateTrust.set(_cert());
          ClientCertificateTrust.set(null);
        }
        return Dio()..httpClientAdapter = _Reachable();
      },
    );
    addTearDown(resolver.dispose);
    final Instance auto = instance(useClientCertificate: true).copyWith(
      localUrl: 'https://sonarr.lan',
      externalUrl: 'https://sonarr.example.com',
      urlMode: UrlMode.auto,
    );

    await resolver.resolve(auto);
    await resolver.resolve(auto);

    expect(probes, 2, reason: 'the certificate changed during the first probe');
  });

  test('two Location headers fail instead of hanging', () async {
    final Dio dio = Dio(BaseOptions(baseUrl: 'https://example.test/'))
      ..httpClientAdapter = _TwoLocations();
    dio.interceptors.add(SameHostRedirectInterceptor(dio));
    await expectLater(
      dio.get<String>('x').timeout(const Duration(seconds: 5)),
      throwsA(
        isA<DioException>()
            .having((DioException e) => e.type, 'type', DioExceptionType.badResponse)
            .having(
              (DioException e) => e.message,
              'message',
              'Redirect with more than one Location header',
            ),
      ),
    );
  });

  group('same-host redirects', () {
    late HttpServer server;
    late Dio dio;
    setUp(() async {
      ClientCertificateTrust.set(_cert());
      server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        SecurityContext()
          ..useCertificateChain('test/fixtures/mtls/server.pem')
          ..usePrivateKey('test/fixtures/mtls/server.key')
          ..setTrustedCertificates('test/fixtures/mtls/ca.pem'),
        requestClientCertificate: true,
      );
      server.listen((HttpRequest r) async {
        final List<int> body =
            await r.fold<List<int>>(<int>[], (List<int> a, List<int> b) => a..addAll(b));
        switch (r.uri.path) {
          case '/login':
            r.response
              ..statusCode = 303
              ..headers.set('location', '/after');
          case '/upload':
            r.response
              ..statusCode = 307
              ..headers.set('location', '/upload2');
          case '/bad':
            r.response
              ..statusCode = 302
              ..headers.set('location', 'https://[bad');
          case '/folded':
            r.response
              ..statusCode = 302
              ..headers.add('location', '/after')
              ..headers.add('location', '/other');
          case '/away':
            r.response
              ..statusCode = 302
              ..headers.set('location', 'https://example.net/p.jpg');
          case '/delete':
            r.response
              ..statusCode = 302
              ..headers.set('location', '/deleted');
          case '/moved':
            r.response
              ..statusCode = 302
              ..headers.set('location', '/after');
          default:
            r.response.write('${r.method} ${body.length}');
        }
        await r.response.close();
      });
      dio = Dio(BaseOptions(baseUrl: 'https://127.0.0.1:${server.port}/'));
      configureTlsAdapter(
        dio,
        allowSelfSigned: true,
        presentClientCertificate: true,
      );
    });
    tearDown(() async {
      dio.close(force: true);
      await server.close(force: true);
    });

    test('a 303 after a POST becomes a GET without the body', () async {
      final Response<String> r = await dio.post<String>(
        'login',
        data: <String, String>{'Username': 'u', 'Pw': 'secret'},
      );
      expect(r.data, 'GET 0');
    });

    test('a 307 resends a multipart body', () async {
      final Response<String> r = await dio.post<String>(
        'upload',
        data: FormData.fromMap(<String, String>{'field': 'value'}),
      );
      expect(r.data, startsWith('POST '));
      expect(r.data, isNot('POST 0'));
    });

    test('a redirect the caller accepts as a status is still followed',
        () async {
      final Response<String> r = await dio.get<String>(
        'moved',
        options: Options(validateStatus: (_) => true),
      );
      expect(r.statusCode, 200);
      expect(r.data, 'GET 0');
    });

    test('a sign-in 303 the caller accepts becomes a GET without the body',
        () async {
      final Response<String> r = await dio.post<String>(
        'login',
        data: <String, String>{'Username': 'u', 'Pw': 'secret'},
        options: Options(validateStatus: (int? s) => s != null),
      );
      expect(r.data, 'GET 0');
    });

    test('two Location values folded into one fail', () async {
      await expectLater(
        dio.get<String>('folded').timeout(const Duration(seconds: 5)),
        throwsA(isA<DioException>()),
      );
    });

    test('a caller that turns redirects off gets the redirect back', () async {
      final Options own = Options(
        followRedirects: false,
        validateStatus: (int? s) => s != null && s < 400,
      );
      final Response<String> same = await dio.get<String>('moved', options: own);
      expect(same.statusCode, 302);
      final Response<String> away = await dio.get<String>('away', options: own);
      expect(away.statusCode, 302);
      expect(away.headers.value('location'), 'https://example.net/p.jpg');
    });

    test('a 302 keeps a DELETE or PUT as it was', () async {
      final Response<String> del = await dio.delete<String>('delete');
      expect(del.data, startsWith('DELETE'));
      final Response<String> put =
          await dio.put<String>('delete', data: <String, int>{'id': 1});
      expect(put.data, startsWith('PUT'));
      expect(put.data, isNot('PUT 0'));
    });

    test('a broken Location fails instead of hanging', () async {
      await expectLater(
        dio.get<String>('bad').timeout(const Duration(seconds: 5)),
        throwsA(isA<DioException>()),
      );
    });
  });
}

class _TwoLocations implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString(
        '',
        302,
        headers: <String, List<String>>{
          'location': <String>['/a', '/b'],
        },
      );

  @override
  void close({bool force = false}) {}
}

class _Reachable implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async =>
      ResponseBody.fromString('ok', 200);

  @override
  void close({bool force = false}) {}
}
