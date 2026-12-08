import 'dart:convert';
import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_technitium/service_technitium.dart';

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object? data, [int status = 200]) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>['application/json'],
    },
  );
}

void main() {
  group('TechnitiumApi', () {
    test('getStatus returns TechnitiumStatus', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/status');
          return _json(<String, dynamic>{
            'status': 'ok',
            'response': <String, dynamic>{
              'version': '13.0.0',
              'uptime': 3600,
            },
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      final TechnitiumStatus status = await api.getStatus();
      expect(status.version, '13.0.0');
      expect(status.uptimeSeconds, 3600);
    });

    test('getStats fetches dashboard statistics', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/dashboard/stats/get');
          expect(opt.queryParameters['type'], 'LastDay');
          return _json(<String, dynamic>{
            'status': 'ok',
            'response': <String, dynamic>{
              'stats': <String, dynamic>{
                'totalQueries': 500,
                'blockedQueries': 50,
              },
            },
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      final TechnitiumStats stats = await api.getStats();
      expect(stats.totalQueries, 500);
      expect(stats.blockedQueries, 50);
    });

    test('getSettings fetches configuration', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/settings/get');
          return _json(<String, dynamic>{
            'status': 'ok',
            'response': <String, dynamic>{
              'enableBlocking': true,
              'blockingType': 'NxDomain',
            },
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      final TechnitiumSettings settings = await api.getSettings();
      expect(settings.enableBlocking, isTrue);
      expect(settings.blockingType, 'NxDomain');
    });

    test('mutations call expected endpoints', () async {
      final List<String> calledPaths = <String>[];
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          calledPaths.add(opt.path);
          return _json(<String, dynamic>{'status': 'ok'});
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      await api.setBlocking(enabled: true);
      await api.temporaryDisableBlocking(minutes: 10);
      await api.forceUpdateBlockLists();
      await api.flushDnsCache();
      await api.addBlockedZone('bad.com');
      await api.deleteBlockedZone('bad.com');

      expect(calledPaths, <String>[
        'api/settings/set',
        'api/settings/temporaryDisableBlocking',
        'api/settings/forceUpdateBlockLists',
        'api/cache/flush',
        'api/blocked/add',
        'api/blocked/delete',
      ]);
    });

    test('importBlockedZones posts comma-separated blockedZones', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/blocked/import');
          // Technitium splits this field on commas and ignores any other name,
          // so a newline-separated `domains` field imports nothing.
          expect(opt.data, <String, dynamic>{
            'blockedZones': 'ads.example.com,tracker.example.com',
          });
          return _json(<String, dynamic>{'status': 'ok'});
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      await api.importBlockedZones(<String>[
        'ads.example.com',
        'tracker.example.com',
      ]);
    });

    test('importAllowedZones posts comma-separated allowedZones', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/allowed/import');
          expect(opt.data, <String, dynamic>{
            'allowedZones': 'cdn.example.com,api.example.com',
          });
          return _json(<String, dynamic>{'status': 'ok'});
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      await api.importAllowedZones(<String>[
        'cdn.example.com',
        'api.example.com',
      ]);
    });

    test('deleteLog sends the log name under `log`', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/logs/delete');
          // Technitium's DeleteLog reads `log`; `fileName` only works for
          // downloads, so sending it here deleted nothing.
          expect(opt.queryParameters['log'], '2026-12-08');
          expect(opt.queryParameters.containsKey('fileName'), isFalse);
          return _json(<String, dynamic>{'status': 'ok'});
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      await api.deleteLog('2026-12-08');
    });

    test('downloadLog sends a small MiB limit, not a line count', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/logs/download');
          // Technitium reads `limit` in MiB; 200 would be a 200 MiB download.
          expect(opt.queryParameters['limit'], 1);
          return ResponseBody.fromString(
            'log line',
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['text/plain'],
            },
          );
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      expect(await api.downloadLog('server.log'), 'log line');
    });

    test('listBlockedZones parses api/blocked/export plain text', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          expect(opt.path, 'api/blocked/export');
          return ResponseBody.fromString(
            'ads.example.com\ntelemetry.example.com\n',
            200,
            headers: <String, List<String>>{
              Headers.contentTypeHeader: <String>['text/plain'],
            },
          );
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      final List<TechnitiumBlockedZone> zones = await api.listBlockedZones();
      expect(zones.length, 2);
      expect(zones[0].domain, 'ads.example.com');
      expect(zones[1].domain, 'telemetry.example.com');
    });

    test('listBlockedZones falls back to api/blocked/list object shape',
        () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          if (opt.path == 'api/blocked/export') {
            return ResponseBody.fromString('Not Found', 404);
          }
          expect(opt.path, 'api/blocked/list');
          return _json(<String, dynamic>{
            'status': 'ok',
            'response': <String, dynamic>{
              'domain': '',
              'zones': <String>['ads.example.com', 'tracker.example.com'],
              'records': <dynamic>[],
            },
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      final List<TechnitiumBlockedZone> zones = await api.listBlockedZones();
      expect(zones.length, 2);
      expect(zones[0].domain, 'ads.example.com');
      expect(zones[1].domain, 'tracker.example.com');
    });

    test('getQueryLogs discovers query logger app and passes parameters',
        () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          if (opt.path == 'api/apps/list') {
            return _json(<String, dynamic>{
              'status': 'ok',
              'response': <String, dynamic>{
                'apps': <dynamic>[
                  <String, dynamic>{
                    'name': 'Query Logs (Sqlite)',
                    'dnsApps': <dynamic>[
                      <String, dynamic>{
                        'classPath': 'QueryLogsSqlite.App',
                        'isQueryLogger': true,
                      },
                    ],
                  },
                ],
              },
            });
          }
          expect(opt.path, 'api/logs/query');
          expect(opt.queryParameters['name'], 'Query Logs (Sqlite)');
          expect(opt.queryParameters['classPath'], 'QueryLogsSqlite.App');
          expect(opt.queryParameters['pageNumber'], 2);
          expect(opt.queryParameters['responseType'], 'Blocked');
          expect(opt.queryParameters.containsKey('filter'), isFalse);
          return _json(<String, dynamic>{
            'status': 'ok',
            'response': <String, dynamic>{
              'pageNumber': 2,
              'totalPages': 4,
              'totalEntries': 100,
              'entries': <dynamic>[],
            },
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      final TechnitiumQueryLogPage page = await api.getQueryLogs(
        pageNumber: 2,
        filter: 'Blocked',
      );
      expect(page.pageNumber, 2);
      expect(page.totalPages, 4);
    });

    test('getQueryLogs sends clientIpAddress for IP search and omits qname',
        () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          if (opt.path == 'api/apps/list') {
            return _json(<String, dynamic>{
              'status': 'ok',
              'response': <String, dynamic>{
                'apps': <dynamic>[
                  <String, dynamic>{
                    'name': 'Query Logs (Sqlite)',
                    'dnsApps': <dynamic>[
                      <String, dynamic>{
                        'classPath': 'QueryLogsSqlite.App',
                        'isQueryLogger': true,
                      },
                    ],
                  },
                ],
              },
            });
          }
          expect(opt.path, 'api/logs/query');
          expect(opt.queryParameters['clientIpAddress'], '192.168.1.5');
          expect(opt.queryParameters.containsKey('qname'), isFalse);
          return _json(<String, dynamic>{
            'status': 'ok',
            'response': <String, dynamic>{
              'pageNumber': 1,
              'totalPages': 1,
              'totalEntries': 0,
              'entries': <dynamic>[],
            },
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      await api.getQueryLogs(domain: '192.168.1.5');
    });

    test(
        'throws TechnitiumRequestException on ordinary status: error even when message mentions auth or token',
        () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          return _json(<String, dynamic>{
            'status': 'error',
            'errorMessage': 'Zone auth.example.com already exists',
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      await expectLater(
        api.getStatus,
        throwsA(isA<TechnitiumRequestException>()),
      );
      expect(api.session.refusals, 0);
    });

    test('maps DioException to NetworkException', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          throw DioException(
            requestOptions: opt,
            type: DioExceptionType.connectionTimeout,
          );
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      expect(
        api.getStatus,
        throwsA(isA<NetworkTimeoutException>()),
      );
    });

    test(
        'throws TechnitiumAuthException and records refusal on invalid-token status',
        () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          return _json(<String, dynamic>{
            'status': 'invalid-token',
          });
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      await expectLater(
        api.getSettings,
        throwsA(isA<TechnitiumAuthException>()),
      );
      expect(api.session.refusals, 1);
    });

    test('throws TechnitiumAuthException on 401 HTTP status', () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          return _json(<String, dynamic>{'message': 'Unauthorized'}, 401);
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      expect(
        api.getStatus,
        throwsA(isA<TechnitiumAuthException>()),
      );
    });

    test('zones, allowedZones, cache, resolve, dhcp, and admin endpoints',
        () async {
      final Dio dio = Dio()
        ..httpClientAdapter = _MockAdapter((RequestOptions opt) {
          switch (opt.path) {
            case 'api/zones/list':
              return _json(<String, dynamic>{
                'status': 'ok',
                'response': <String, dynamic>{
                  'pageNumber': 1,
                  'totalPages': 1,
                  'totalZones': 1,
                  'zones': <dynamic>[
                    <String, dynamic>{
                      'name': 'home.arpa',
                      'type': 'Primary',
                      'disabled': false,
                    },
                  ],
                },
              });
            case 'api/allowed/list':
              return _json(<String, dynamic>{
                'status': 'ok',
                'response': <String, dynamic>{
                  'zones': <String>['ok.example.com'],
                },
              });
            case 'api/cache/list':
              return _json(<String, dynamic>{
                'status': 'ok',
                'response': <String, dynamic>{
                  'domain': '',
                  'zones': <String>['com'],
                  'records': <dynamic>[],
                },
              });
            case 'api/dnsClient/resolve':
              return _json(<String, dynamic>{
                'status': 'ok',
                'response': <String, dynamic>{
                  'result': <String, dynamic>{
                    'RCODE': 'NoError',
                    'Answer': <dynamic>[],
                  },
                },
              });
            case 'api/dhcp/scopes/list':
              return _json(<String, dynamic>{
                'status': 'ok',
                'response': <String, dynamic>{
                  'scopes': <dynamic>[
                    <String, dynamic>{
                      'name': 'Default',
                      'enabled': true,
                      'startingAddress': '10.0.0.10',
                      'endingAddress': '10.0.0.50',
                      'subnetMask': '255.255.255.0',
                    },
                  ],
                },
              });
            case 'api/admin/cluster/state':
              return _json(<String, dynamic>{
                'status': 'ok',
                'response': <String, dynamic>{
                  'clusterInitialized': false,
                  'clusterNodes': <dynamic>[],
                },
              });
            default:
              return _json(<String, dynamic>{'status': 'ok'});
          }
        });

      final TechnitiumApi api = TechnitiumApi(dio);
      final zones = await api.listZones();
      expect(zones.zones.single.name, 'home.arpa');

      final allowed = await api.listAllowedZones();
      expect(allowed.single.domain, 'ok.example.com');

      final cache = await api.listCachedZones();
      expect(cache.zones, <String>['com']);

      final resolved = await api.resolveQuery(domain: 'example.com');
      expect(resolved.rcode, 'NoError');

      final scopes = await api.listDhcpScopes();
      expect(scopes.single.name, 'Default');

      final cluster = await api.getClusterState();
      expect(cluster.clusterInitialized, isFalse);
    });
  });
}
