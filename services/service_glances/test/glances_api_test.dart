import 'dart:convert';
import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_glances/src/glances_api.dart';
import 'package:service_glances/src/models/glances_stats.dart';

/// Serves a fixed JSON body (or a status) per path and records every path
/// asked for.
class _Routes implements HttpClientAdapter {
  _Routes(this.routes);

  final Map<String, (int, Object?)> routes;
  final List<String> asked = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final String path = options.uri.path.replaceFirst('/', '');
    asked.add(path);
    final (int, Object?) hit = routes[path] ?? (404, <String, String>{});
    return ResponseBody.fromString(
      jsonEncode(hit.$2),
      hit.$1,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

GlancesApi _api(_Routes routes) {
  final Dio dio = Dio(BaseOptions(baseUrl: 'http://glances.test/'))
    ..httpClientAdapter = routes;
  return GlancesApi(dio);
}

// Shapes copied from Glances 4.3.3 on 2026-12-10.
Map<String, (int, Object?)> _v4() => <String, (int, Object?)>{
      'api/4/cpu': (200, <String, Object?>{'total': 12.5}),
      'api/4/percpu': (
        200,
        <Object?>[
          <String, Object?>{'cpu_number': 0, 'total': 10.0},
          <String, Object?>{'cpu_number': 1, 'total': 15.0},
        ]
      ),
      'api/4/core': (200, <String, Object?>{'phys': 4, 'log': 8}),
      'api/4/sensors': (
        200,
        <Object?>[
          <String, Object?>{'label': 'Package id 0', 'value': 57},
          <String, Object?>{'label': 'Core 0', 'value': 50},
        ]
      ),
      'api/4/mem': (
        200,
        <String, Object?>{'percent': 40.0, 'used': 400, 'total': 1000},
      ),
      'api/4/memswap': (
        200,
        <String, Object?>{'percent': 10.0, 'used': 10, 'total': 100},
      ),
      'api/4/network': (
        200,
        <Object?>[
          <String, Object?>{
            'interface_name': 'eth0',
            'bytes_recv_rate_per_sec': 10430,
            'bytes_sent_rate_per_sec': 36811,
          },
        ]
      ),
      'api/4/fs': (
        200,
        <Object?>[
          <String, Object?>{
            'mnt_point': '/',
            'percent': 91.3,
            'used': 844,
            'size': 974,
            'device_name': '/dev/nvme0n1p2',
            'fs_type': 'ext4',
          },
        ]
      ),
      'api/4/uptime': (200, '59 days, 3:06:59'),
      'api/4/gpu': (200, <Object?>[]),
    };

Map<String, Object?> _wrap(String key, List<Object?> data) => <String, Object?>{
      '_key': key,
      '_levels': <String, Object?>{},
      'data': data,
      'time_since_update': 2.0,
    };

// Shapes copied from Glances 5.0.0 on 2026-12-10.
Map<String, (int, Object?)> _v5({
  List<Object?>? sensors,
  List<Object?>? network,
  List<Object?>? gpu,
}) =>
    <String, (int, Object?)>{
      'api/5/cpu': (
        200,
        <String, Object?>{'total': 12.5, '_levels': <String, Object?>{}},
      ),
      'api/5/percpu': (
        200,
        _wrap('cpu_number', <Object?>[
          <String, Object?>{'cpu_number': 0, 'total': 10.0},
          <String, Object?>{'cpu_number': 1, 'total': 15.0},
        ]),
      ),
      'api/5/core': (
        200,
        <String, Object?>{'phys': 4, 'log': 8, '_levels': <String, Object?>{}},
      ),
      'api/5/sensors': (
        200,
        _wrap(
          'label',
          sensors ??
              <Object?>[
                <String, Object?>{
                  'label': 'Battery',
                  'value': 100,
                  'unit': '%',
                  'type': 'battery',
                },
                <String, Object?>{
                  'label': 'Package id 0',
                  'value': 57,
                  'type': 'temperature_core',
                },
              ],
        ),
      ),
      'api/5/mem': (
        200,
        <String, Object?>{'percent': 40.0, 'used': 400, 'total': 1000},
      ),
      'api/5/memswap': (
        200,
        <String, Object?>{'percent': 10.0, 'used': 10, 'total': 100},
      ),
      'api/5/network': (
        200,
        _wrap(
          'interface_name',
          network ??
              <Object?>[
                <String, Object?>{
                  'interface_name': 'eth0',
                  'bytes_recv': 10430.9,
                  'bytes_sent': 36811.9,
                  'bytes_recv_cumul': 574671931776,
                },
              ],
        ),
      ),
      'api/5/fs': (
        200,
        _wrap('mnt_point', <Object?>[
          <String, Object?>{
            'mnt_point': '/',
            'percent': 91.3,
            'used': 844,
            'size': 974,
            'device_name': '/dev/nvme0n1p2',
            'fs_type': 'ext4',
          },
        ]),
      ),
      'api/5/uptime': (
        200,
        <String, Object?>{'seconds': 5108837, '_levels': <String, Object?>{}},
      ),
      'api/5/gpu': (
        200,
        _wrap(
          'gpu_id',
          gpu ??
              <Object?>[
                <String, Object?>{
                  'gpu_id': 'intel0',
                  'name': 'Intel GPU',
                  'mem': 0,
                  'proc': 0,
                  'temperature': null,
                },
              ],
        ),
      ),
    };

void main() {
  test('reads Glances 5 from api/5', () async {
    final _Routes routes = _Routes(_v5());
    final GlancesApi api = _api(routes);

    final GlancesStats s = await api.getStats();

    expect(api.apiPrefix, 'api/5');
    expect(routes.asked.where((String p) => p.startsWith('api/4')), isEmpty);
    expect(s.cpu.totalUsage, 12.5);
    expect(s.cpu.logicalCores, 8);
    expect(s.cpu.cores.map((GlancesCpuCore c) => c.usage), <double>[10, 15]);
    expect(s.cpu.packageTemp, 57.0);
    expect(s.memory.used, 400);
    expect(s.network.single.interface, 'eth0');
    expect(s.network.single.rxSpeed, 10430);
    expect(s.network.single.txSpeed, 36811);
    expect(s.disks.single.path, '/');
    expect(s.disks.single.total, 974);
    expect(s.uptime.totalSeconds, 5108837);
    expect(s.uptime.days, 59);
    expect(s.uptime.hours, 3);
    expect(s.uptime.minutes, 7);
    expect(s.uptime.seconds, 17);
    expect(s.gpus.single.name, 'Intel GPU');
    expect(s.gpus.single.temp, 0.0);
  });

  test('falls back to api/4 when api/5 is not there', () async {
    final _Routes routes = _Routes(_v4());
    final GlancesApi api = _api(routes);

    final GlancesStats s = await api.getStats();

    expect(api.apiPrefix, 'api/4');
    expect(s.cpu.packageTemp, 57.0);
    expect(s.cpu.cores.length, 2);
    expect(s.network.single.rxSpeed, 10430);
    expect(s.network.single.txSpeed, 36811);
    expect(s.disks.single.path, '/');
    expect(s.uptime.totalSeconds, 59 * 86400 + 3 * 3600 + 6 * 60 + 59);
  });

  test('detects the version once', () async {
    final _Routes routes = _Routes(_v4());
    final GlancesApi api = _api(routes);

    await api.getStats();
    await api.getStats();

    expect(routes.asked.where((String p) => p.startsWith('api/5')).length, 1);
  });

  test('Glances 5 with no sensors, network or GPU still loads', () async {
    final _Routes routes = _Routes(
      _v5(sensors: <Object?>[], network: <Object?>[], gpu: <Object?>[]),
    );

    final GlancesStats s = await _api(routes).getStats();

    expect(s.cpu.packageTemp, 0.0);
    expect(s.network, isEmpty);
    expect(s.gpus, isEmpty);
  });

  test('a failed first check is not remembered', () async {
    final Map<String, (int, Object?)> v5 = _v5();
    final _Routes routes = _Routes(<String, (int, Object?)>{
      ...v5,
      'api/5/core': (401, <String, Object?>{}),
    });
    final GlancesApi api = _api(routes);

    await expectLater(api.getStats(), throwsA(isA<NetworkException>()));
    expect(api.apiPrefix, isNull);

    routes.routes['api/5/core'] = v5['api/5/core']!;
    await api.getStats();
    expect(api.apiPrefix, 'api/5');
  });

  test('Glances 4 without rates yet shows 0, not its byte counters', () async {
    // Glances 4 leaves the rate fields out on its first cycle after a start,
    // and its bytes_recv/bytes_sent are counters, not rates.
    final Map<String, (int, Object?)> v4 = _v4();
    v4['api/4/network'] = (
      200,
      <Object?>[
        <String, Object?>{
          'interface_name': 'eth0',
          'bytes_recv': 574671931776,
          'bytes_sent': 33823588870,
        },
      ]
    );

    final GlancesStats s = await _api(_Routes(v4)).getStats();

    expect(s.network.single.rxSpeed, 0);
    expect(s.network.single.txSpeed, 0);
  });

  test('a server upgraded from Glances 4 to 5 is picked up', () async {
    final _Routes routes = _Routes(_v4());
    final GlancesApi api = _api(routes);
    await api.getStats();
    expect(api.apiPrefix, 'api/4');

    routes.routes
      ..clear()
      ..addAll(_v5());
    await expectLater(api.getStats(), throwsA(isA<NetworkException>()));
    final GlancesStats s = await api.getStats();

    expect(api.apiPrefix, 'api/5');
    expect(s.uptime.totalSeconds, 5108837);
  });

  test('a web page on api/5/core is not taken for Glances 5', () async {
    final _Routes routes = _Routes(<String, (int, Object?)>{
      ..._v4(),
      'api/5/core': (200, '<html>sign in</html>'),
    });
    final GlancesApi api = _api(routes);

    final GlancesStats s = await api.getStats();

    expect(api.apiPrefix, 'api/4');
    expect(s.cpu.logicalCores, 8);
  });
}
