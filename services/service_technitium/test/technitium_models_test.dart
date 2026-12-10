import 'package:flutter_test/flutter_test.dart';
import 'package:service_technitium/service_technitium.dart';

void main() {
  group('TechnitiumStatus', () {
    test('parses active protected status', () {
      final DateTime now = DateTime(2026, 11, 22, 12);
      final TechnitiumStatus status = TechnitiumStatus.fromJson(
        <String, dynamic>{
          'status': 'ok',
          'response': <String, dynamic>{
            'version': '13.0.0',
            'dnsServerDomain': 'dns.local',
            'enableBlocking': true,
            'temporaryDisableBlockingTill': null,
            'uptime': 3600,
          },
        },
        readAt: now,
      );

      expect(status.version, '13.0.0');
      expect(status.dnsServerDomain, 'dns.local');
      expect(status.isBlockingEnabled, isTrue);
      expect(status.protection, TechnitiumProtection.on);
      expect(status.pauseLeft, Duration.zero);
    });

    test('parses paused status with countdown', () {
      final DateTime now = DateTime(2026, 11, 22, 12);
      final DateTime future = now.add(const Duration(minutes: 5));
      final TechnitiumStatus status = TechnitiumStatus.fromJson(
        <String, dynamic>{
          'status': 'ok',
          'response': <String, dynamic>{
            'version': '13.0.0',
            'enableBlocking': true,
            'temporaryDisableBlockingTill': future.toIso8601String(),
          },
        },
        readAt: now,
      );

      expect(status.protection, TechnitiumProtection.paused);
      expect(status.pauseLeft, const Duration(minutes: 5));
    });

    test('parses disabled status', () {
      final DateTime now = DateTime(2026, 11, 22, 12);
      final TechnitiumStatus status = TechnitiumStatus.fromJson(
        <String, dynamic>{
          'status': 'ok',
          'response': <String, dynamic>{
            'enableBlocking': false,
          },
        },
        readAt: now,
      );

      expect(status.protection, TechnitiumProtection.off);
    });

    test('parses paused status even when enableBlocking is false', () {
      final DateTime now = DateTime.utc(2026, 11, 22, 12);
      final TechnitiumStatus status = TechnitiumStatus.fromJson(
        <String, dynamic>{
          'status': 'ok',
          'response': <String, dynamic>{
            'enableBlocking': false,
            'temporaryDisableBlockingTill': '2026-11-22T12:10:00Z',
          },
        },
        readAt: now,
      );

      expect(status.protection, TechnitiumProtection.paused);
      expect(status.pauseLeft, const Duration(minutes: 10));
    });
  });

  group('TechnitiumStats', () {
    test('parses totals, charts, and top lists', () {
      final TechnitiumStats stats = TechnitiumStats.fromJson(<String, dynamic>{
        'status': 'ok',
        'response': <String, dynamic>{
          'stats': <String, dynamic>{
            'totalQueries': 1000,
            'blockedQueries': 200,
            'cachedQueries': 300,
            'totalClients': 5,
          },
          'mainChartData': <String, dynamic>{
            'totalQueries': <int>[100, 200, 700],
            'blockedQueries': <int>[20, 40, 140],
            'labels': <String>['10:00', '11:00', '12:00'],
          },
          'topClients': <dynamic>[
            <String, dynamic>{'name': '192.168.1.10', 'hits': 500},
          ],
          'topDomains': <dynamic>[
            <String, dynamic>{'name': 'google.com', 'hits': 300},
          ],
          'topBlockedDomains': <dynamic>[
            <String, dynamic>{'name': 'ads.example.com', 'hits': 100},
          ],
        },
      });

      expect(stats.totalQueries, 1000);
      expect(stats.blockedQueries, 200);
      expect(stats.cachedQueries, 300);
      expect(stats.clientsCount, 5);
      expect(stats.blockedPercent, 20.0);
      expect(stats.cachedPercent, 30.0);
      expect(stats.queriesSeries, <int>[100, 200, 700]);
      expect(stats.blockedSeries, <int>[20, 40, 140]);
      expect(stats.topClients.first.name, '192.168.1.10');
      expect(stats.topClients.first.hits, 500);
      expect(stats.topDomains.first.name, 'google.com');
      expect(stats.topBlockedDomains.first.name, 'ads.example.com');
    });

    test(
        'parses totalAuthoritative, totalRecursive, and mainChartData.datasets',
        () {
      final TechnitiumStats stats = TechnitiumStats.fromJson(<String, dynamic>{
        'status': 'ok',
        'response': <String, dynamic>{
          'stats': <String, dynamic>{
            'totalQueries': 925,
            'totalBlocked': 49,
            'totalCached': 481,
            'totalAuthoritative': 47,
            'totalRecursive': 348,
            'totalClients': 6,
          },
          'mainChartData': <String, dynamic>{
            'labels': <String>['10:00', '10:01'],
            'datasets': <dynamic>[
              <String, dynamic>{
                'label': 'Total',
                'data': <int>[400, 525],
              },
              <String, dynamic>{
                'label': 'Blocked',
                'data': <int>[20, 29],
              },
              <String, dynamic>{
                'label': 'Cached',
                'data': <int>[200, 281],
              },
            ],
          },
        },
      });

      expect(stats.authoritativeQueries, 47);
      expect(stats.recursiveQueries, 348);
      expect(stats.queriesSeries, <int>[400, 525]);
      expect(stats.blockedSeries, <int>[20, 29]);
      expect(stats.cachedSeries, <int>[200, 281]);
    });
  });

  group('TechnitiumQueryLog', () {
    test('parses log page and entries', () {
      final TechnitiumQueryLogPage page =
          TechnitiumQueryLogPage.fromJson(<String, dynamic>{
        'status': 'ok',
        'response': <String, dynamic>{
          'pageNumber': 1,
          'totalPages': 3,
          'totalEntries': 150,
          'entries': <dynamic>[
            <String, dynamic>{
              'qname': 'tracker.com',
              'qtype': 'A',
              'clientIpAddress': '192.168.1.5',
              'responseType': 'Blocked',
              'rcode': 'NxDomain',
              'protocol': 'UDP',
              'responseRtt': 1.2,
              'answer': '0.0.0.0',
            },
          ],
        },
      });

      expect(page.pageNumber, 1);
      expect(page.totalPages, 3);
      expect(page.totalEntries, 150);
      expect(page.entries.length, 1);
      expect(page.entries.first.qname, 'tracker.com');
      expect(page.entries.first.isBlocked, isTrue);
    });

    // An entry exactly as Query Logs (Sqlite) 9.1.3 returns it.
    test('reads every field of a real Query Logs (Sqlite) entry', () {
      final TechnitiumQueryEntry e =
          TechnitiumQueryEntry.fromJson(<String, dynamic>{
        'rowNumber': 8212,
        'timestamp': '2026-12-09T04:00:04.8291308Z',
        'clientIpAddress': '100.80.0.3',
        'protocol': 'Udp',
        'responseType': 'Recursive',
        'responseRtt': 5.4061,
        'rcode': 'NoError',
        'qname': 'example.com',
        'qtype': 'AAAA',
        'qclass': 'IN',
        'answer': 'AAAA 2001:db8::1',
      });
      expect(e.roundTripTimeMs, 5.4061);
      expect(e.qname, 'example.com');
      expect(e.qtype, 'AAAA');
      expect(e.clientIp, '100.80.0.3');
      expect(e.responseType, 'Recursive');
      expect(e.rcode, 'NoError');
      expect(e.protocol, 'Udp');
      expect(e.answer, 'AAAA 2001:db8::1');
      expect(e.timestamp, DateTime.utc(2026, 12, 9, 4, 0, 4, 829, 130));
    });

    test('a cached or blocked entry has no round trip time', () {
      final TechnitiumQueryEntry e = TechnitiumQueryEntry.fromJson(
        <String, dynamic>{'qname': 'example.com', 'responseType': 'Cached'},
      );
      expect(e.roundTripTimeMs, 0);
    });
  });

  group('TechnitiumSettings & BlockedZones', () {
    test('parses server settings', () {
      final TechnitiumSettings settings =
          TechnitiumSettings.fromJson(<String, dynamic>{
        'status': 'ok',
        'response': <String, dynamic>{
          'enableBlocking': true,
          'blockingType': 'NxDomain',
          'blockListUpdateIntervalHours': 12,
          'blockLists': <dynamic>[
            'https://example.com/blocklist.txt',
          ],
        },
      });

      expect(settings.enableBlocking, isTrue);
      expect(settings.blockingType, 'NxDomain');
      expect(settings.blockListUpdateIntervalHours, 12);
      expect(
        settings.blockLists,
        <String>['https://example.com/blocklist.txt'],
      );
    });

    test('parses blocked zones', () {
      final TechnitiumBlockedZone zone =
          TechnitiumBlockedZone.fromJson(<String, dynamic>{
        'domain': 'ads.example.com',
        'disabled': false,
      });

      expect(zone.domain, 'ads.example.com');
      expect(zone.disabled, isFalse);
    });
  });

  group('Extended Technitium Models', () {
    test('parses TechnitiumZonePage and TechnitiumZoneRecordsResult', () {
      final TechnitiumZonePage page =
          TechnitiumZonePage.fromJson(<String, dynamic>{
        'status': 'ok',
        'response': <String, dynamic>{
          'pageNumber': 1,
          'totalPages': 2,
          'totalZones': 1,
          'zones': <dynamic>[
            <String, dynamic>{
              'name': 'home.arpa',
              'type': 'Primary',
              'disabled': false,
              'dnssecStatus': 'Signed',
            },
          ],
        },
      });
      expect(page.totalPages, 2);
      expect(page.zones.single.name, 'home.arpa');
      expect(page.zones.single.dnssecStatus, 'Signed');

      final TechnitiumZoneRecordsResult recs =
          TechnitiumZoneRecordsResult.fromJson(<String, dynamic>{
        'status': 'ok',
        'response': <String, dynamic>{
          'records': <dynamic>[
            <String, dynamic>{
              'name': 'router.home.arpa',
              'type': 'A',
              'ttl': 300,
              'disabled': false,
              'rData': <String, dynamic>{'ipAddress': '192.168.1.1'},
            },
          ],
        },
      });
      expect(recs.records.single.type, 'A');
      expect(recs.records.single.summaryValue, '192.168.1.1');
    });

    test(
        'parses TechnitiumCacheBrowse, DhcpScope, DhcpLease, App, ResolveResult, Admin',
        () {
      final TechnitiumCacheBrowse cache =
          TechnitiumCacheBrowse.fromJson(<String, dynamic>{
        'response': <String, dynamic>{
          'domain': 'example.com',
          'zones': <String>['sub.example.com'],
          'records': <dynamic>[
            <String, dynamic>{
              'name': 'example.com',
              'type': 'A',
              'ttl': '120',
              'rData': <String, dynamic>{'ipAddress': '93.184.216.34'},
            },
          ],
        },
      });
      expect(cache.zones, <String>['sub.example.com']);
      expect(cache.records.single.value, '93.184.216.34');

      final TechnitiumDhcpScope scope =
          TechnitiumDhcpScope.fromJson(<String, dynamic>{
        'name': 'LAN',
        'enabled': true,
        'startingAddress': '192.168.1.100',
        'endingAddress': '192.168.1.200',
        'subnetMask': '255.255.255.0',
      });
      expect(scope.enabled, isTrue);

      final TechnitiumDhcpLease lease =
          TechnitiumDhcpLease.fromJson(<String, dynamic>{
        'scope': 'LAN',
        'type': 'Reserved',
        'hardwareAddress': 'AA-BB-CC-DD-EE-FF',
        'address': '192.168.1.10',
        'hostName': 'nas',
      });
      expect(lease.isReserved, isTrue);

      final TechnitiumResolveResult resolve =
          TechnitiumResolveResult.fromJson(<String, dynamic>{
        'response': <String, dynamic>{
          'result': <String, dynamic>{
            'RCODE': 'NoError',
            'Metadata': <String, dynamic>{
              'NameServer': '1.1.1.1',
              'Protocol': 'Udp',
              'RoundTripTime': '12.5 ms',
            },
            'Answer': <dynamic>[
              <String, dynamic>{
                'Name': 'example.com',
                'Type': 'A',
                'TTL': '3600',
                'RDATA': <String, dynamic>{'IPAddress': '93.184.216.34'},
              },
            ],
          },
        },
      });
      expect(resolve.rcode, 'NoError');
      expect(resolve.answers.single.rData, contains('93.184.216.34'));

      final TechnitiumClusterState cluster =
          TechnitiumClusterState.fromJson(<String, dynamic>{
        'response': <String, dynamic>{
          'clusterInitialized': true,
          'clusterDomain': 'cluster.local',
          'clusterNodes': <dynamic>[
            <String, dynamic>{
              'id': 1,
              'name': 'node1',
              'type': 'Primary',
              'state': 'Connected',
            },
          ],
        },
      });
      expect(cluster.clusterInitialized, isTrue);
      expect(cluster.nodes.single.name, 'node1');
    });
  });
}
