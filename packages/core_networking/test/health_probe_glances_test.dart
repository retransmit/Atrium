import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Glances 5 serves only `/api/5` and Glances 4 only `/api/4`, so the probe
/// has to accept either one.
void main() {
  const Instance glances = Instance(
    id: 'glances',
    name: 'Glances',
    kind: ServiceKind.glances,
    localUrl: 'http://glances.example.test',
    externalUrl: '',
    urlMode: UrlMode.forceLocal,
    auth: InstanceAuth.userPass(username: 'glances', password: 'pw'),
  );

  Future<(Health, List<String>)> probe(Map<String, int> statuses) async {
    final _Factory factory = _Factory(statuses);
    final Health health =
        await HealthProbe(dioFactory: factory).check(glances);
    return (health, factory.asked);
  }

  test('Glances 5 answers on api/5/core', () async {
    final (Health health, List<String> asked) =
        await probe(<String, int>{'/api/5/core': 200});

    expect(health, Health.ok);
    expect(asked, <String>['/api/5/core']);
  });

  test('Glances 4: a 404 on api/5/core falls back to api/4/core', () async {
    final (Health health, List<String> asked) =
        await probe(<String, int>{'/api/4/core': 200});

    expect(health, Health.ok);
    expect(asked, <String>['/api/5/core', '/api/4/core']);
  });

  test('a 404 on both reads like any other 404', () async {
    final (Health health, List<String> _) = await probe(<String, int>{});

    expect(
      health,
      interpretServiceHealthResponse(ServiceKind.glances, 404, null),
    );
  });

  test('a wrong password on api/5/core does not try api/4', () async {
    final (Health health, List<String> asked) =
        await probe(<String, int>{'/api/5/core': 401});

    expect(health, Health.warning);
    expect(asked, <String>['/api/5/core']);
  });
}

/// The real factory, with each client's socket replaced by one that answers
/// a status per path (404 for anything else) and notes the path.
class _Factory extends DioFactory {
  _Factory(this.statuses)
      : super(resolver: ConnectionResolver(connectivity: Connectivity()));

  final Map<String, int> statuses;
  final List<String> asked = <String>[];

  @override
  Future<Dio> create(Instance instance) async =>
      (await super.create(instance))..httpClientAdapter = _Routes(this);
}

class _Routes implements HttpClientAdapter {
  _Routes(this._factory);

  final _Factory _factory;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    _factory.asked.add(options.uri.path);
    final int status = _factory.statuses[options.uri.path] ?? 404;
    return ResponseBody.fromString(
      status == 200 ? '{"phys": 4, "log": 8}' : '{}',
      status,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
