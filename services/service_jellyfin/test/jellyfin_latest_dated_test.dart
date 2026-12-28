import 'dart:convert';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_jellyfin/service_jellyfin.dart';

const String _base = 'http://silo-compat.example.test:8096/';
const String _apiKey = 'silo-key-1';

/// An emulation that behaves like Silo's: the Latest list carries no
/// DateCreated, the details endpoint does. The item whose details answer
/// 404 keeps its slot undated.
class _FakeCompat implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Object body;
    final int status;
    switch (options.path) {
      case 'Users/Me':
        body = <String, Object>{
          'Id': 'user-1',
          'Name': 'p',
          'ServerId': 'srv',
        };
        status = 200;
      case 'Users/user-1/Items/Latest':
        // The Latest endpoint answers a bare array, not the Items-query
        // envelope: the server's own recency order is the array order.
        body = <Object>[
          <String, Object>{'Id': 'j1', 'Name': 'Dune', 'Type': 'Movie'},
          <String, Object>{'Id': 'j2', 'Name': 'Broken', 'Type': 'Movie'},
        ];
        status = 200;
      case 'Users/user-1/Items/j1':
        body = <String, Object>{
          'Id': 'j1',
          'Name': 'Dune',
          'Type': 'Movie',
          'DateCreated': '2026-12-27T23:21:23Z',
        };
        status = 200;
      case 'Users/user-1/Items/j2':
        body = <String, Object>{'status': 404};
        status = 404;
      default:
        body = <String, Object>{};
        status = 200;
    }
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

void main() {
  test('jellyfinLatestDatedItemsProvider backfills dates from details',
      () async {
    const Instance instance = Instance(
      id: 'jf-1',
      name: 'Compat',
      kind: ServiceKind.jellyfin,
      localUrl: _base,
      externalUrl: '',
      urlMode: UrlMode.auto,
      auth: InstanceAuth.apiKey(apiKey: _apiKey),
    );
    final JellyfinClient client = JellyfinClient(
      dio: Dio(BaseOptions(baseUrl: _base))..httpClientAdapter = _FakeCompat(),
      baseUrl: Uri.parse(_base),
      username: '',
      password: '',
      deviceId: 'device-1',
      apiKey: _apiKey,
    );
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        jellyfinClientProvider(instance)
            .overrideWith((Ref ref) async => client),
      ],
    );
    addTearDown(container.dispose);

    final List<JellyfinItem> items =
        await container.read(jellyfinLatestDatedItemsProvider(instance).future);

    expect(items, hasLength(2));
    expect(items[0].dateCreated, DateTime.utc(2026, 12, 27, 23, 21, 23));
    // The item whose details refused stays undated instead of guessing.
    expect(items[1].dateCreated, isNull);
  });
}
