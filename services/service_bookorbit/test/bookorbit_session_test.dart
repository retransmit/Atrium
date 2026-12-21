import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_bookorbit/service_bookorbit.dart';

import 'support/fake_bookorbit.dart';

void main() {
  late FakeBookOrbit fake;
  late Dio dio;

  setUp(() {
    fake = FakeBookOrbit();
    dio = fakeBookOrbitDio(fake);
    attachBookOrbitSession(dio, bookorbitTestInstance.auth);
  });

  tearDown(() => dio.close(force: true));

  test('the first request signs in and carries the token', () async {
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });

    final Response<dynamic> response = await dio.get<dynamic>('api/v1/auth/me');

    expect(response.statusCode, 200);
    expect(fake.loginCount, 1);
    expect(fake.calls, <String>[
      'POST api/v1/auth/login',
      'GET api/v1/auth/me',
    ]);
  });

  test('a stale token draws one re-login and the request succeeds', () async {
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });

    // Sign in once, then the server rotates its token out from under us.
    await dio.get<dynamic>('api/v1/auth/me');
    expect(fake.loginCount, 1);
    fake.token = 'rotated-token';

    final Response<dynamic> response = await dio.get<dynamic>('api/v1/auth/me');

    expect(response.statusCode, 200);
    // One extra sign-in; the refused request went out twice in this call
    // (the 401 and its retry), on top of the first call's one.
    expect(fake.loginCount, 2);
    expect(
      fake.calls.where((String c) => c == 'GET api/v1/auth/me').length,
      3,
    );
  });

  test('a refused sign-in sticks: no retry storm', () async {
    fake.refuseLogin = true;

    Future<DioException?> call() async {
      try {
        await dio.get<dynamic>('api/v1/auth/me');
        return null;
      } on DioException catch (e) {
        return e;
      }
    }

    final Object? first = await call();
    final Object? second = await call();

    expect(first, isA<DioException>());
    expect(second, isA<DioException>());
    // The refusal is remembered for the life of the client: one login only.
    expect(fake.loginCount, 1);
  });

  test('a wrong password surfaces the server message', () async {
    fake.refuseLogin = true;

    await expectLater(
      dio.get<dynamic>('api/v1/auth/me'),
      throwsA(
        isA<DioException>().having(
          (DioException e) => '${e.response?.data}',
          'message',
          contains('BookOrbit rejected the sign-in'),
        ),
      ),
    );
  });

  test('an API key instance rides the key without signing in', () async {
    final FakeBookOrbit keyFake = FakeBookOrbit(token: 'bok_testkey123');
    final Dio plain = fakeBookOrbitDio(keyFake);
    addTearDown(() => plain.close(force: true));
    keyFake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });
    attachBookOrbitSession(
      plain,
      const InstanceAuthApiKey(apiKey: 'bok_testkey123'),
    );

    final Response<dynamic> response =
        await plain.get<dynamic>('api/v1/auth/me');

    expect(response.statusCode, 200);
    // The key went out as the Bearer header; no login was ever made.
    expect(keyFake.loginCount, 0);
    expect(keyFake.calls, <String>['GET api/v1/auth/me']);
  });

  test('a refused API key is final: no sign-in fallback, one attempt',
      () async {
    final FakeBookOrbit keyFake = FakeBookOrbit(token: 'bok_right');
    final Dio plain = fakeBookOrbitDio(keyFake);
    addTearDown(() => plain.close(force: true));
    attachBookOrbitSession(
      plain,
      const InstanceAuthApiKey(apiKey: 'bok_wrong'),
    );

    await expectLater(
      plain.get<dynamic>('api/v1/auth/me'),
      throwsA(
        isA<DioException>().having(
          (DioException e) => '${e.response?.data}',
          'message',
          contains('API key'),
        ),
      ),
    );
    expect(keyFake.loginCount, 0);
    expect(keyFake.calls, <String>['GET api/v1/auth/me']);
  });

  test('a rate-limited sign-in holds the next attempt for a minute', () async {
    final FakeBookOrbit limited = FakeBookOrbit(loginRateLimited: true);
    final Dio plain = fakeBookOrbitDio(limited);
    addTearDown(() => plain.close(force: true));
    attachBookOrbitSession(plain, bookorbitTestInstance.auth);

    Future<Object?> call() async {
      try {
        await plain.get<dynamic>('api/v1/auth/me');
        return null;
      } on DioException catch (e) {
        return e;
      }
    }

    final Object? first = await call();
    final Object? second = await call();

    expect(first, isA<DioException>());
    // The hold handed the same refusal back without another login attempt.
    expect(second, same(first));
    expect(limited.loginCount, 1);
    expect(
      '${(first! as DioException).response?.data}',
      contains('rate-limiting'),
    );
  });

  test('the error reason prefers what the server said', () {
    DioException errorWith(Object? data, int status) => DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: RequestOptions(path: '/x'),
            statusCode: status,
            data: data,
          ),
        );

    expect(
      bookorbitErrorReason(errorWith(<String, String>{'message': 'Nope'}, 400)),
      'Nope',
    );
    final Map<String, dynamic> multiMessage = <String, dynamic>{
      'message': <String>['a', 'b'],
    };
    expect(
      bookorbitErrorReason(errorWith(multiMessage, 400)),
      'a, b',
    );
    expect(
      bookorbitErrorReason(errorWith(null, 429)),
      contains('rate-limiting'),
    );
    expect(
      bookorbitErrorReason(errorWith(null, 418)),
      'BookOrbit answered 418.',
    );
    expect(bookorbitErrorReason('plain failure'), 'plain failure');
  });

  test('fromAuth maps the stored variants', () {
    expect(
      BookOrbitSignIn.fromAuth(
        const InstanceAuthUserPass(username: 'u', password: 'p'),
      ),
      isA<BookOrbitSignIn>(),
    );
    expect(
      BookOrbitSignIn.fromAuth(
        const InstanceAuthCookie(username: 'u', password: 'p'),
      ),
      isA<BookOrbitSignIn>(),
    );
    final BookOrbitSignIn? keyed =
        BookOrbitSignIn.fromAuth(const InstanceAuthApiKey(apiKey: 'bok_k'));
    expect(keyed, isA<BookOrbitSignIn>());
    expect(keyed?.usesApiKey, isTrue);
    expect(keyed?.apiKey, 'bok_k');
    // An empty key is no key: it must not masquerade as a sign-in.
    expect(
      BookOrbitSignIn.fromAuth(const InstanceAuthApiKey(apiKey: '')),
      isNull,
    );
    expect(
      BookOrbitSignIn.fromAuth(const InstanceAuthPlex(token: 't')),
      isNull,
    );
  });

  test('an API key test client keeps its key off the artwork lookup', () async {
    ArtworkHeaders.reset();
    ArtworkHeaders.update(
      instances: const <Instance>[bookorbitTestInstance],
      global: const <String, String>{},
    );
    addTearDown(ArtworkHeaders.reset);

    final FakeBookOrbit keyFake = FakeBookOrbit(token: 'bok_testkey123');
    final Dio plain = fakeBookOrbitDio(keyFake);
    addTearDown(() => plain.close(force: true));
    keyFake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });
    attachBookOrbitSession(
      plain,
      const InstanceAuthApiKey(apiKey: 'bok_testkey123'),
      publishArtwork: false,
    );

    await plain.get<dynamic>('api/v1/auth/me');

    // The key still rode the API call; the artwork lookup stayed clean, so
    // a rejected candidate cannot steal cover auth from a saved instance.
    expect(keyFake.loginCount, 0);
    expect(keyFake.calls, <String>['GET api/v1/auth/me']);
    expect(
      ArtworkHeaders.forUrl('http://bookorbit.test/cover/x.jpg'),
      isNull,
    );
  });

  test('a password test client keeps its JWT off the artwork lookup', () async {
    ArtworkHeaders.reset();
    ArtworkHeaders.update(
      instances: const <Instance>[bookorbitTestInstance],
      global: const <String, String>{},
    );
    addTearDown(ArtworkHeaders.reset);

    final FakeBookOrbit quiet = FakeBookOrbit();
    final Dio plain = fakeBookOrbitDio(quiet);
    addTearDown(() => plain.close(force: true));
    quiet.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });
    attachBookOrbitSession(
      plain,
      bookorbitTestInstance.auth,
      publishArtwork: false,
    );

    await plain.get<dynamic>('api/v1/auth/me');

    expect(quiet.loginCount, 1);
    expect(
      ArtworkHeaders.forUrl('http://bookorbit.test/cover/x.jpg'),
      isNull,
    );
  });

  test('a published client registers its sign-in for artwork', () async {
    ArtworkHeaders.reset();
    ArtworkHeaders.update(
      instances: const <Instance>[bookorbitTestInstance],
      global: const <String, String>{},
    );
    addTearDown(ArtworkHeaders.reset);

    final FakeBookOrbit published = FakeBookOrbit();
    final Dio plain = fakeBookOrbitDio(published);
    addTearDown(() => plain.close(force: true));
    published.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });
    attachBookOrbitSession(plain, bookorbitTestInstance.auth);

    await plain.get<dynamic>('api/v1/auth/me');

    expect(published.loginCount, 1);
    final Map<String, String>? headers =
        ArtworkHeaders.forUrl('http://bookorbit.test/cover/x.jpg');
    expect(headers, isNotNull);
    expect(headers?['Authorization'], startsWith('Bearer '));
  });

  test('the sign-in rides the native client kind and keeps the credential',
      () async {
    fake.refreshToken = 'fake-refresh';
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });

    await dio.get<dynamic>('api/v1/auth/me');

    final Map<String, dynamic>? body = fake.lastBody['POST api/v1/auth/login'];
    expect(body, isNotNull);
    expect(body!['clientKind'], 'native');
    expect(body['deviceLabel'], 'Atrium');
  });

  test('an expired token refreshes instead of signing in again', () async {
    ArtworkHeaders.reset();
    ArtworkHeaders.update(
      instances: const <Instance>[bookorbitTestInstance],
      global: const <String, String>{},
    );
    addTearDown(ArtworkHeaders.reset);

    fake.refreshToken = 'fake-refresh';
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });

    // Sign in once, then the server rotates the access token out from
    // under the client, as expiry or eviction would.
    await dio.get<dynamic>('api/v1/auth/me');
    expect(fake.loginCount, 1);
    fake.token = 'rotated-token';

    final Response<dynamic> response = await dio.get<dynamic>('api/v1/auth/me');

    expect(response.statusCode, 200);
    // The credential renewed the session: no second login evicted the
    // account's sessions or spent the limiter.
    expect(fake.loginCount, 1);
    expect(fake.refreshCount, 1);
    // The renewed credential renews what artwork fetches carry
    // too: a refresh that leaves the old value behind would break
    // every uncached cover while catalog requests keep working.
    final Map<String, String>? artworkHeaders =
        ArtworkHeaders.forUrl('http://bookorbit.test/cover/x.jpg');
    expect(artworkHeaders, isNotNull);
    expect(artworkHeaders!['Authorization'], 'Bearer ${fake.token}');
  });

  test('a refused refresh falls back to a full sign-in', () async {
    fake.refreshToken = 'fake-refresh';
    fake.refuseRefresh = true;
    fake.on('GET', 'api/v1/auth/me', <String, dynamic>{
      'id': 1,
      'username': 'demo',
    });

    await dio.get<dynamic>('api/v1/auth/me');
    expect(fake.loginCount, 1);
    fake.token = 'rotated-token';

    final Response<dynamic> response = await dio.get<dynamic>('api/v1/auth/me');

    expect(response.statusCode, 200);
    // The refresh was tried and refused; the client fell back to signing
    // in, and the request went out under the new session.
    expect(fake.refreshCount, 1);
    expect(fake.loginCount, 2);
  });
}
