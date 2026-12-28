import 'dart:convert';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_jellyfin/service_jellyfin.dart';

const String _base = 'http://silo-compat.example.test:8096/';
const String _apiKey = 'silo-key-1';

/// Records every request the client sends, and answers the token-mode flow:
/// `/Users/Me` for the identity, then the views under it. A key the server
/// refuses answers 401 at `/Users/Me`.
class _FakeCompat implements HttpClientAdapter {
  _FakeCompat({this.refuseKey = false});

  final bool refuseKey;
  final List<String> paths = <String>[];
  final Map<String, String> lastHeaders = <String, String>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    paths.add(options.path);
    for (final MapEntry<String, dynamic> entry in options.headers.entries) {
      lastHeaders[entry.key] = '${entry.value}';
    }
    final Object body = switch (options.path) {
      'Users/Me' => <String, Object>{
          'Id': 'user-1',
          'Name': 'silo-profile',
          'ServerId': 'srv-1',
        },
      'Users/user-1/Views' => <String, Object>{
          'Items': <Object>[
            <String, Object>{
              'Id': 'lib-1',
              'Name': 'Movies',
              'CollectionType': 'movies',
            },
          ],
        },
      _ => <String, Object>{},
    };
    final int status = refuseKey && options.path == 'Users/Me' ? 401 : 200;
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

JellyfinClient _clientWith(_FakeCompat fake) {
  final Dio dio = Dio(BaseOptions(baseUrl: _base))
    ..httpClientAdapter = fake;
  return JellyfinClient(
    dio: dio,
    baseUrl: Uri.parse(_base),
    username: '',
    password: '',
    deviceId: 'device-1',
    apiKey: _apiKey,
  );
}

void main() {
  setUp(() {
    ArtworkHeaders.update(
      instances: const <Instance>[
        Instance(
          id: 'silo-compat',
          name: 'Silo',
          kind: ServiceKind.silo,
          localUrl: _base,
          externalUrl: '',
          urlMode: UrlMode.auto,
          auth: InstanceAuth.apiKey(apiKey: _apiKey),
        ),
      ],
      global: const <String, String>{},
    );
  });
  tearDown(ArtworkHeaders.reset);

  test('the key signs in through the token path, never the login form',
      () async {
    final _FakeCompat fake = _FakeCompat();
    final JellyfinClient client = _clientWith(fake);

    await client.login();

    // No AuthenticateByName: the key IS the session, and the u/p flow's
    // empty-credential login is what drew the compat surface's 400.
    expect(fake.paths, isNot(contains('Users/AuthenticateByName')));
    expect(fake.paths.first, 'Users/Me');
    // The key rides the token header, on the identity call and after.
    expect(fake.lastHeaders['X-Emby-Token'], _apiKey);

    // The user id from /Users/Me drives the library paths.
    final List<JellyfinView> views = await client.getViews();
    expect(views, hasLength(1));
    expect(views.single.name, 'Movies');
    expect(fake.paths, contains('Users/user-1/Views'));
    expect(fake.lastHeaders['X-Emby-Token'], _apiKey);
    expect(fake.paths, isNot(contains('Users/AuthenticateByName')));
  });

  test('artwork carries the key on the token header, never in the URL',
      () async {
    final _FakeCompat fake = _FakeCompat();
    final JellyfinClient client = _clientWith(fake);
    await client.login();

    final String? url = client.imageUrl(
      const JellyfinItem(
        id: 'movie-1',
        type: 'Movie',
        imageTags: <String, String>{'Primary': 'p1'},
      ),
    );
    expect(url, isNotNull);
    // The key never rides a URL a reverse proxy would log in full.
    expect(url, isNot(contains(_apiKey)));
    expect(url, isNot(contains('api_key')));
    expect(ArtworkHeaders.forUrl(url!)?['X-Emby-Token'], _apiKey);
  });

  test('a refused key surfaces as an auth failure', () async {
    final _FakeCompat fake = _FakeCompat(refuseKey: true);
    final JellyfinClient client = _clientWith(fake);

    await expectLater(client.login(), throwsA(isA<NetworkException>()));
  });
}