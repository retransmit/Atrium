import 'dart:convert';

import 'package:dio/dio.dart';

import 'models/technitium_admin.dart';
import 'models/technitium_app.dart';
import 'models/technitium_blocked_zone.dart';
import 'models/technitium_cache.dart';
import 'models/technitium_dhcp.dart';
import 'models/technitium_dns_client.dart';
import 'models/technitium_query_log.dart';
import 'models/technitium_settings.dart';
import 'models/technitium_stats.dart';
import 'models/technitium_status.dart';
import 'models/technitium_top_stats.dart';
import 'models/technitium_zone.dart';
import 'technitium_errors.dart';
import 'technitium_session.dart';

/// HTTP API client for Technitium DNS Server.
class TechnitiumApi {
  TechnitiumApi(this._dio, [TechnitiumSession? session])
      : _session = session ?? TechnitiumSession();

  final Dio _dio;
  final TechnitiumSession _session;
  String? _queryLoggerName;
  String? _queryLoggerClassPath;

  TechnitiumSession get session => _session;

  /// Validates and extracts JSON map from a response.
  Map<String, dynamic> _unwrapResponse(Response<dynamic> response) {
    Object? data = response.data;
    if (data is String) {
      try {
        data = jsonDecode(data);
      } on FormatException {
        throw const TechnitiumUnexpectedAnswer('Response is not valid JSON');
      }
    }
    if (data is! Map) {
      throw const TechnitiumUnexpectedAnswer(
        'Response body is not a JSON object',
      );
    }
    final Map<String, dynamic> map =
        data is Map<String, dynamic> ? data : data.cast<String, dynamic>();

    final Object? status = map['status'];
    if (status == 'invalid-token' || status == '2fa-required') {
      _session.recordAuthRefusal();
      final String msg = (map['errorMessage'] ??
              (status == '2fa-required'
                  ? 'Two-factor authentication required'
                  : 'Invalid or expired API token'))
          .toString();
      throw TechnitiumAuthException(msg);
    }
    if (status == 'error') {
      final String msg =
          (map['errorMessage'] ?? map['message'] ?? 'Technitium API error')
              .toString();
      final String lower = msg.toLowerCase();
      if (lower.contains('token') ||
          lower.contains('auth') ||
          lower.contains('unauthorized') ||
          lower.contains('forbidden') ||
          lower.contains('invalid session')) {
        _session.recordAuthRefusal();
        throw TechnitiumAuthException(msg);
      }
      throw TechnitiumRequestException(msg);
    }
    if (status != 'ok' && status != 'success') {
      throw const TechnitiumUnexpectedAnswer('Response status was not ok');
    }
    _session.resetAuthRefusal();
    return map;
  }

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    try {
      final Response<dynamic> resp = await _dio.get<dynamic>(
        path,
        queryParameters: query,
        options: Options(validateStatus: (int? s) => s != null && s < 500),
      );
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      if (resp.statusCode == 404) {
        throw const TechnitiumUnexpectedAnswer('Endpoint not found (404)');
      }
      if (resp.statusCode != null && resp.statusCode! >= 400) {
        throw TechnitiumRequestException('HTTP ${resp.statusCode}');
      }
      return _unwrapResponse(resp);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _postForm(
    String path,
    Map<String, dynamic> formData,
  ) async {
    try {
      final Response<dynamic> resp = await _dio.post<dynamic>(
        path,
        data: formData,
        options: Options(
          contentType: Headers.formUrlEncodedContentType,
          validateStatus: (int? s) => s != null && s < 500,
        ),
      );
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      if (resp.statusCode == 404) {
        throw const TechnitiumUnexpectedAnswer('Endpoint not found (404)');
      }
      if (resp.statusCode != null && resp.statusCode! >= 400) {
        throw TechnitiumRequestException('HTTP ${resp.statusCode}');
      }
      return _unwrapResponse(resp);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      rethrow;
    }
  }

  /// Checks server status and health via `/api/status`.
  Future<TechnitiumStatus> getStatus() async {
    final DateTime readAt = DateTime.now();
    final Map<String, dynamic> json = await _get('api/status');
    // Also try to inspect settings if available, else return status from response
    return TechnitiumStatus.fromJson(json, readAt: readAt);
  }

  /// Retrieves dashboard stats for the given range ([type]: `LastHour`, `LastDay`, `LastWeek`, `LastMonth`).
  Future<TechnitiumStats> getStats({String type = 'LastDay'}) async {
    Map<String, dynamic> json;
    try {
      json = await _get(
        'api/dashboard/stats/get',
        query: <String, dynamic>{'type': type, 'utc': true},
      );
    } on TechnitiumUnexpectedAnswer {
      json = await _get(
        'api/dashboard/stats',
        query: <String, dynamic>{'type': type, 'utc': true},
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        json = await _get(
          'api/dashboard/stats',
          query: <String, dynamic>{'type': type, 'utc': true},
        );
      } else {
        rethrow;
      }
    }
    return TechnitiumStats.fromJson(json);
  }

  /// Retrieves top statistics (top clients, top domains, and top blocked domains).
  Future<TechnitiumTopStats> getTopStats({String type = 'LastDay'}) async {
    Map<String, dynamic> json;
    try {
      json = await _get(
        'api/dashboard/stats/get',
        query: <String, dynamic>{'type': type, 'utc': true},
      );
    } on TechnitiumUnexpectedAnswer {
      json = await _get(
        'api/dashboard/stats',
        query: <String, dynamic>{'type': type, 'utc': true},
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        json = await _get(
          'api/dashboard/stats',
          query: <String, dynamic>{'type': type, 'utc': true},
        );
      } else {
        rethrow;
      }
    }
    return TechnitiumTopStats.fromJson(json);
  }

  /// Retrieves server configuration and blocking settings via `/api/settings/get`.
  Future<TechnitiumSettings> getSettings() async {
    final Map<String, dynamic> json = await _get('api/settings/get');
    return TechnitiumSettings.fromJson(json);
  }

  /// Toggles ad-blocking on or off via `/api/settings/set`.
  Future<void> setBlocking({required bool enabled}) async {
    await _get(
      'api/settings/set',
      query: <String, dynamic>{'enableBlocking': enabled},
    );
  }

  /// Temporarily pauses blocking for integer [minutes].
  ///
  /// Passing `minutes: 0` re-enables blocking immediately.
  Future<void> temporaryDisableBlocking({required num minutes}) async {
    await _get(
      'api/settings/temporaryDisableBlocking',
      query: <String, dynamic>{'minutes': minutes.toInt()},
    );
  }

  /// Forces an immediate update and download of all configured block lists.
  Future<void> forceUpdateBlockLists() async {
    try {
      await _get('api/settings/forceUpdateBlockLists');
    } on TechnitiumUnexpectedAnswer {
      await _get('api/blockLists/forceUpdate');
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await _get('api/blockLists/forceUpdate');
      } else {
        rethrow;
      }
    }
  }

  /// Flushes the DNS resolver cache via `/api/cache/flush`.
  Future<void> flushDnsCache() async {
    await _get('api/cache/flush');
  }

  /// Lists manually configured blocked zones / domains.
  ///
  /// Uses `/api/blocked/export` for a flat domain list on Technitium v13+,
  /// falling back to `/api/blocked/list` (supporting both object-with-`zones`
  /// and flat-array shapes).
  Future<List<TechnitiumBlockedZone>> listBlockedZones() async {
    try {
      final Response<dynamic> exportResp = await _dio.get<dynamic>(
        'api/blocked/export',
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (int? s) => s != null && s < 500,
        ),
      );
      if (exportResp.statusCode == 401 || exportResp.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      if (exportResp.statusCode == 200 && exportResp.data is String) {
        final String text = (exportResp.data as String).trim();
        if (text.isEmpty) return const <TechnitiumBlockedZone>[];
        if (text.startsWith('{')) {
          final Object? decoded = jsonDecode(text);
          if (decoded is Map<String, dynamic> &&
              decoded['status'] != null &&
              decoded['status'] != 'ok') {
            _unwrapResponse(exportResp);
          }
        } else {
          _session.resetAuthRefusal();
          return <TechnitiumBlockedZone>[
            for (final String line in text.split(RegExp(r'\r?\n')))
              if (line.trim().isNotEmpty && !line.trim().startsWith('#'))
                TechnitiumBlockedZone(domain: line.trim()),
          ];
        }
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      if (e.response?.statusCode != 404) rethrow;
    }

    Map<String, dynamic> json;
    try {
      json = await _get('api/blocked/list');
    } on TechnitiumUnexpectedAnswer {
      json = await _get('api/blockedZones/list');
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        json = await _get('api/blockedZones/list');
      } else {
        rethrow;
      }
    }

    final Object? raw =
        json['response'] ?? json['blockedZones'] ?? json['zones'];
    final List<TechnitiumBlockedZone> result = <TechnitiumBlockedZone>[];
    if (raw is List) {
      for (final Object? item in raw) {
        if (item is String) {
          result.add(TechnitiumBlockedZone(domain: item));
        } else if (item is Map<String, dynamic>) {
          result.add(TechnitiumBlockedZone.fromJson(item));
        } else if (item is Map) {
          result.add(
            TechnitiumBlockedZone.fromJson(item.cast<String, dynamic>()),
          );
        }
      }
    } else if (raw is Map) {
      final Object? zones = raw['zones'] ?? raw['records'];
      if (zones is List) {
        for (final Object? item in zones) {
          if (item is String && item.isNotEmpty) {
            result.add(TechnitiumBlockedZone(domain: item));
          } else if (item is Map) {
            result.add(
              TechnitiumBlockedZone.fromJson(item.cast<String, dynamic>()),
            );
          }
        }
      }
    }
    return result;
  }

  /// Adds a domain or zone to the block list.
  Future<void> addBlockedZone(String domain) async {
    try {
      await _get('api/blocked/add', query: <String, dynamic>{'domain': domain});
    } on TechnitiumUnexpectedAnswer {
      await _get(
        'api/blockedZones/add',
        query: <String, dynamic>{'domain': domain},
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await _get(
          'api/blockedZones/add',
          query: <String, dynamic>{'domain': domain},
        );
      } else {
        rethrow;
      }
    }
  }

  /// Deletes a domain or zone from the block list.
  Future<void> deleteBlockedZone(String domain) async {
    try {
      await _get(
        'api/blocked/delete',
        query: <String, dynamic>{'domain': domain},
      );
    } on TechnitiumUnexpectedAnswer {
      await _get(
        'api/blockedZones/delete',
        query: <String, dynamic>{'domain': domain},
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        await _get(
          'api/blockedZones/delete',
          query: <String, dynamic>{'domain': domain},
        );
      } else {
        rethrow;
      }
    }
  }

  Future<void> _ensureQueryLoggerApp() async {
    if (_queryLoggerName != null && _queryLoggerClassPath != null) return;
    final Map<String, dynamic> json = await _get('api/apps/list');
    final Object? response = json['response'];
    final Object? apps = response is Map ? response['apps'] : json['apps'];
    if (apps is List) {
      for (final Object? app in apps) {
        if (app is! Map) continue;
        final String appName = (app['name'] ?? '').toString();
        final Object? dnsApps = app['dnsApps'];
        if (dnsApps is List) {
          for (final Object? dnsApp in dnsApps) {
            if (dnsApp is Map && dnsApp['isQueryLogger'] == true) {
              _queryLoggerName = appName;
              _queryLoggerClassPath = (dnsApp['classPath'] ?? '').toString();
              return;
            }
          }
        }
      }
    }
    throw const TechnitiumRequestException(
      'No DNS Query Logger app is installed on this Technitium server',
    );
  }

  /// Queries DNS logs with optional pagination and filters.
  Future<TechnitiumQueryLogPage> getQueryLogs({
    int pageNumber = 1,
    int entriesPerPage = 50,
    String? filter,
    String? domain,
  }) async {
    await _ensureQueryLoggerApp();
    final Map<String, dynamic> query = <String, dynamic>{
      'name': _queryLoggerName,
      'classPath': _queryLoggerClassPath,
      'pageNumber': pageNumber,
      'entriesPerPage': entriesPerPage,
      'descendingOrder': true,
    };
    if (filter != null && filter.isNotEmpty && filter.toLowerCase() != 'all') {
      query['filter'] = filter;
      query['responseType'] = filter;
    }
    if (domain != null && domain.trim().isNotEmpty) {
      final String trimmed = domain.trim();
      if (_isIpAddress(trimmed)) {
        query['clientIpAddress'] = trimmed;
      } else {
        query['qname'] = trimmed;
      }
    }

    final Map<String, dynamic> json =
        await _get('api/logs/query', query: query);
    return TechnitiumQueryLogPage.fromJson(json);
  }

  // ---------------------------------------------------------------------------
  // Dashboard Extras
  // ---------------------------------------------------------------------------

  /// Retrieves top stats for a specific [statsType] (`TopClients`,
  /// `TopDomains`, `TopBlockedDomains`) up to [limit] entries.
  Future<List<TechnitiumTopItem>> getTopStatsForType({
    required String statsType,
    String type = 'LastDay',
    int limit = 1000,
  }) async {
    final Map<String, dynamic> json = await _get(
      'api/dashboard/stats/getTop',
      query: <String, dynamic>{
        'type': type,
        'statsType': statsType,
        'limit': limit,
      },
    );
    final Object? response = json['response'];
    final Map<String, dynamic> map = response is Map<String, dynamic>
        ? response
        : (response is Map ? response.cast<String, dynamic>() : json);
    final Object? rawList = switch (statsType) {
      'TopClients' => map['topClients'],
      'TopBlockedDomains' => map['topBlockedDomains'] ?? map['topBlocked'],
      _ => map['topDomains'],
    };
    return TechnitiumStats.parseTopList(rawList);
  }

  /// Deletes all recorded dashboard statistics.
  Future<void> deleteAllStats() async {
    await _get('api/dashboard/stats/deleteAll');
  }

  // ---------------------------------------------------------------------------
  // Settings (Full Update)
  // ---------------------------------------------------------------------------

  /// Updates DNS server settings via `/api/settings/set`.
  Future<TechnitiumSettings> setSettings(Map<String, dynamic> params) async {
    final Map<String, dynamic> json =
        await _postForm('api/settings/set', params);
    return TechnitiumSettings.fromJson(json);
  }

  // ---------------------------------------------------------------------------
  // Blocked & Allowed Zones Extras
  // ---------------------------------------------------------------------------

  /// Flushes all entries from Blocked Zones.
  Future<void> flushBlockedZones() async {
    await _get('api/blocked/flush');
  }

  /// Imports a list of domains into Blocked Zones.
  Future<void> importBlockedZones(List<String> domains) async {
    await _postForm(
      'api/blocked/import',
      <String, dynamic>{'allowedZones': '', 'domains': domains.join('\n')},
    );
  }

  /// Lists all domains in Allowed Zones.
  Future<List<TechnitiumBlockedZone>> listAllowedZones() async {
    try {
      final Response<dynamic> exportResp = await _dio.get<dynamic>(
        'api/allowed/export',
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (int? s) => s != null && s < 500,
        ),
      );
      if (exportResp.statusCode == 401 || exportResp.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      if (exportResp.statusCode == 200 && exportResp.data is String) {
        final String text = (exportResp.data as String).trim();
        if (text.isEmpty) return const <TechnitiumBlockedZone>[];
        if (!text.startsWith('{')) {
          _session.resetAuthRefusal();
          return <TechnitiumBlockedZone>[
            for (final String line in text.split(RegExp(r'\r?\n')))
              if (line.trim().isNotEmpty && !line.trim().startsWith('#'))
                TechnitiumBlockedZone(domain: line.trim()),
          ];
        }
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401 || e.response?.statusCode == 403) {
        _session.recordAuthRefusal();
        throw const TechnitiumAuthException();
      }
      if (e.response?.statusCode != 404) rethrow;
    }

    final Map<String, dynamic> json = await _get('api/allowed/list');
    final Object? raw = json['response'];
    final List<TechnitiumBlockedZone> result = <TechnitiumBlockedZone>[];
    if (raw is Map) {
      final Object? zones = raw['zones'] ?? raw['records'];
      if (zones is List) {
        for (final Object? item in zones) {
          if (item is String && item.isNotEmpty) {
            result.add(TechnitiumBlockedZone(domain: item));
          } else if (item is Map) {
            result.add(
              TechnitiumBlockedZone.fromJson(item.cast<String, dynamic>()),
            );
          }
        }
      }
    }
    return result;
  }

  /// Adds a domain to Allowed Zones.
  Future<void> addAllowedZone(String domain) async {
    await _get('api/allowed/add', query: <String, dynamic>{'domain': domain});
  }

  /// Removes a domain from Allowed Zones.
  Future<void> deleteAllowedZone(String domain) async {
    await _get(
      'api/allowed/delete',
      query: <String, dynamic>{'domain': domain},
    );
  }

  /// Flushes all entries from Allowed Zones.
  Future<void> flushAllowedZones() async {
    await _get('api/allowed/flush');
  }

  /// Imports a list of domains into Allowed Zones.
  Future<void> importAllowedZones(List<String> domains) async {
    await _postForm(
      'api/allowed/import',
      <String, dynamic>{'domains': domains.join('\n')},
    );
  }

  // ---------------------------------------------------------------------------
  // DNS Cache Browser
  // ---------------------------------------------------------------------------

  /// Lists cached DNS zones/records under [domain].
  Future<TechnitiumCacheBrowse> listCachedZones({
    String domain = '',
    String direction = 'down',
  }) async {
    final Map<String, dynamic> json = await _get(
      'api/cache/list',
      query: <String, dynamic>{
        if (domain.isNotEmpty) 'domain': domain,
        'direction': direction,
      },
    );
    return TechnitiumCacheBrowse.fromJson(json);
  }

  /// Deletes a cached zone from DNS cache.
  Future<void> deleteCachedZone(String domain) async {
    await _get('api/cache/delete', query: <String, dynamic>{'domain': domain});
  }

  // ---------------------------------------------------------------------------
  // Authoritative Zones & Records
  // ---------------------------------------------------------------------------

  /// Lists authoritative and forwarder zones.
  Future<TechnitiumZonePage> listZones({
    int pageNumber = 1,
    int zonesPerPage = 50,
  }) async {
    final Map<String, dynamic> json = await _get(
      'api/zones/list',
      query: <String, dynamic>{
        'pageNumber': pageNumber,
        'zonesPerPage': zonesPerPage,
      },
    );
    return TechnitiumZonePage.fromJson(json);
  }

  /// Creates a new DNS zone.
  Future<void> createZone({
    required String zone,
    required String type,
    String? primaryNameServerAddresses,
    String? forwarder,
    String? protocol,
    bool? dnssecValidation,
  }) async {
    await _get(
      'api/zones/create',
      query: <String, dynamic>{
        'zone': zone,
        'type': type,
        if (primaryNameServerAddresses != null &&
            primaryNameServerAddresses.isNotEmpty)
          'primaryNameServerAddresses': primaryNameServerAddresses,
        if (forwarder != null && forwarder.isNotEmpty) 'forwarder': forwarder,
        if (protocol != null && protocol.isNotEmpty) 'protocol': protocol,
        if (dnssecValidation != null) 'dnssecValidation': dnssecValidation,
      },
    );
  }

  /// Deletes an authoritative zone.
  Future<void> deleteZone(String zone) async {
    await _get('api/zones/delete', query: <String, dynamic>{'zone': zone});
  }

  /// Enables a zone.
  Future<void> enableZone(String zone) async {
    await _get('api/zones/enable', query: <String, dynamic>{'zone': zone});
  }

  /// Disables a zone.
  Future<void> disableZone(String zone) async {
    await _get('api/zones/disable', query: <String, dynamic>{'zone': zone});
  }

  /// Triggers resync on a secondary/stub zone.
  Future<void> resyncZone(String zone) async {
    await _get('api/zones/resync', query: <String, dynamic>{'zone': zone});
  }

  /// Signs a primary zone with DNSSEC.
  Future<void> signZone(String zone) async {
    await _get(
      'api/zones/dnssec/sign',
      query: <String, dynamic>{
        'zone': zone,
        'algorithm': 'ECDSA',
        'curve': 'P256',
      },
    );
  }

  /// Unsigns a DNSSEC-signed primary zone.
  Future<void> unsignZone(String zone) async {
    await _get(
      'api/zones/dnssec/unsign',
      query: <String, dynamic>{'zone': zone},
    );
  }

  /// Gets records for [domain] in [zone].
  Future<TechnitiumZoneRecordsResult> getRecords({
    required String domain,
    required String zone,
    bool listZone = true,
  }) async {
    final Map<String, dynamic> json = await _get(
      'api/zones/records/get',
      query: <String, dynamic>{
        'domain': domain,
        'zone': zone,
        'listZone': listZone,
      },
    );
    return TechnitiumZoneRecordsResult.fromJson(json);
  }

  /// Adds a DNS record to a zone.
  Future<void> addRecord({
    required String domain,
    required String zone,
    required String type,
    int ttl = 3600,
    required Map<String, dynamic> fields,
  }) async {
    await _get(
      'api/zones/records/add',
      query: <String, dynamic>{
        'domain': domain,
        'zone': zone,
        'type': type,
        'ttl': ttl,
        ...fields,
      },
    );
  }

  /// Updates an existing DNS record in a zone.
  Future<void> updateRecord({
    required String domain,
    required String zone,
    required String type,
    int? ttl,
    required Map<String, dynamic> fields,
  }) async {
    await _get(
      'api/zones/records/update',
      query: <String, dynamic>{
        'domain': domain,
        'zone': zone,
        'type': type,
        if (ttl != null) 'ttl': ttl,
        ...fields,
      },
    );
  }

  /// Deletes a DNS record from a zone.
  Future<void> deleteRecord({
    required String domain,
    required String zone,
    required String type,
    required Map<String, dynamic> fields,
  }) async {
    await _get(
      'api/zones/records/delete',
      query: <String, dynamic>{
        'domain': domain,
        'zone': zone,
        'type': type,
        ...fields,
      },
    );
  }

  // ---------------------------------------------------------------------------
  // DNS Client Tool
  // ---------------------------------------------------------------------------

  /// Resolves a DNS query using the server's built-in DNS client.
  Future<TechnitiumResolveResult> resolveQuery({
    String server = 'this-server',
    required String domain,
    String type = 'A',
    String protocol = 'UDP',
    bool dnssec = false,
  }) async {
    final Map<String, dynamic> json = await _get(
      'api/dnsClient/resolve',
      query: <String, dynamic>{
        'server': server,
        'domain': domain,
        'type': type,
        'protocol': protocol,
        'dnssec': dnssec,
      },
    );
    return TechnitiumResolveResult.fromJson(json);
  }

  // ---------------------------------------------------------------------------
  // DNS Apps
  // ---------------------------------------------------------------------------

  /// Lists installed DNS apps.
  Future<List<TechnitiumApp>> listApps() async {
    final Map<String, dynamic> json = await _get('api/apps/list');
    final Object? response = json['response'];
    final Object? apps = response is Map ? response['apps'] : json['apps'];
    if (apps is! List) return const <TechnitiumApp>[];
    return <TechnitiumApp>[
      for (final Object? item in apps)
        if (item is Map) TechnitiumApp.fromJson(item.cast<String, dynamic>()),
    ];
  }

  /// Lists available apps in the Technitium DNS App Store.
  Future<List<TechnitiumStoreApp>> listStoreApps() async {
    final Map<String, dynamic> json = await _get('api/apps/listStoreApps');
    final Object? response = json['response'];
    final Object? apps =
        response is Map ? response['storeApps'] : json['storeApps'];
    if (apps is! List) return const <TechnitiumStoreApp>[];
    return <TechnitiumStoreApp>[
      for (final Object? item in apps)
        if (item is Map)
          TechnitiumStoreApp.fromJson(item.cast<String, dynamic>()),
    ];
  }

  /// Downloads and installs a DNS app from the store.
  Future<void> downloadAndInstallApp({
    required String name,
    required String url,
  }) async {
    await _get(
      'api/apps/downloadAndInstall',
      query: <String, dynamic>{'name': name, 'url': url},
    );
  }

  /// Downloads and updates an installed DNS app from the store.
  Future<void> downloadAndUpdateApp({
    required String name,
    required String url,
  }) async {
    await _get(
      'api/apps/downloadAndUpdate',
      query: <String, dynamic>{'name': name, 'url': url},
    );
  }

  /// Uninstalls a DNS app.
  Future<void> uninstallApp(String name) async {
    await _get('api/apps/uninstall', query: <String, dynamic>{'name': name});
  }

  /// Gets JSON/text config for an installed DNS app.
  Future<String> getAppConfig(String name) async {
    final Map<String, dynamic> json = await _get(
      'api/apps/config/get',
      query: <String, dynamic>{'name': name},
    );
    final Object? response = json['response'];
    if (response is Map) {
      return (response['config'] ?? '').toString();
    }
    return '';
  }

  /// Updates config for an installed DNS app.
  Future<void> setAppConfig({
    required String name,
    required String config,
  }) async {
    await _postForm(
      'api/apps/config/set',
      <String, dynamic>{'name': name, 'config': config},
    );
  }

  // ---------------------------------------------------------------------------
  // DHCP Server
  // ---------------------------------------------------------------------------

  /// Lists all DHCP leases.
  Future<List<TechnitiumDhcpLease>> listDhcpLeases() async {
    final Map<String, dynamic> json = await _get('api/dhcp/leases/list');
    final Object? response = json['response'];
    final Object? leases =
        response is Map ? response['leases'] : json['leases'];
    if (leases is! List) return const <TechnitiumDhcpLease>[];
    return <TechnitiumDhcpLease>[
      for (final Object? item in leases)
        if (item is Map)
          TechnitiumDhcpLease.fromJson(item.cast<String, dynamic>()),
    ];
  }

  /// Removes a DHCP lease.
  Future<void> removeDhcpLease({
    required String name,
    required String hardwareAddress,
  }) async {
    await _get(
      'api/dhcp/leases/remove',
      query: <String, dynamic>{
        'name': name,
        'hardwareAddress': hardwareAddress,
      },
    );
  }

  /// Converts a dynamic DHCP lease to a reserved lease.
  Future<void> convertToReservedLease({
    required String name,
    required String hardwareAddress,
  }) async {
    await _get(
      'api/dhcp/leases/convertToReserved',
      query: <String, dynamic>{
        'name': name,
        'hardwareAddress': hardwareAddress,
      },
    );
  }

  /// Converts a reserved DHCP lease back to a dynamic lease.
  Future<void> convertToDynamicLease({
    required String name,
    required String hardwareAddress,
  }) async {
    await _get(
      'api/dhcp/leases/convertToDynamic',
      query: <String, dynamic>{
        'name': name,
        'hardwareAddress': hardwareAddress,
      },
    );
  }

  /// Lists all DHCP scopes.
  Future<List<TechnitiumDhcpScope>> listDhcpScopes() async {
    final Map<String, dynamic> json = await _get('api/dhcp/scopes/list');
    final Object? response = json['response'];
    final Object? scopes =
        response is Map ? response['scopes'] : json['scopes'];
    if (scopes is! List) return const <TechnitiumDhcpScope>[];
    return <TechnitiumDhcpScope>[
      for (final Object? item in scopes)
        if (item is Map)
          TechnitiumDhcpScope.fromJson(item.cast<String, dynamic>()),
    ];
  }

  /// Gets full details for a DHCP scope.
  Future<TechnitiumDhcpScope> getDhcpScope(String name) async {
    final Map<String, dynamic> json = await _get(
      'api/dhcp/scopes/get',
      query: <String, dynamic>{'name': name},
    );
    return TechnitiumDhcpScope.fromJson(json);
  }

  /// Enables a DHCP scope.
  Future<void> enableDhcpScope(String name) async {
    await _get(
      'api/dhcp/scopes/enable',
      query: <String, dynamic>{'name': name},
    );
  }

  /// Disables a DHCP scope.
  Future<void> disableDhcpScope(String name) async {
    await _get(
      'api/dhcp/scopes/disable',
      query: <String, dynamic>{'name': name},
    );
  }

  /// Deletes a DHCP scope.
  Future<void> deleteDhcpScope(String name) async {
    await _get(
      'api/dhcp/scopes/delete',
      query: <String, dynamic>{'name': name},
    );
  }

  /// Creates or updates a DHCP scope.
  Future<void> setDhcpScope(Map<String, dynamic> params) async {
    await _postForm('api/dhcp/scopes/set', params);
  }

  // ---------------------------------------------------------------------------
  // Server Logs & Administration
  // ---------------------------------------------------------------------------

  /// Lists server log files.
  Future<List<TechnitiumLogFile>> listLogFiles() async {
    final Map<String, dynamic> json = await _get('api/logs/list');
    final Object? response = json['response'];
    final Object? files =
        response is Map ? response['logFiles'] : json['logFiles'];
    if (files is! List) return const <TechnitiumLogFile>[];
    return <TechnitiumLogFile>[
      for (final Object? item in files)
        if (item is Map)
          TechnitiumLogFile.fromJson(item.cast<String, dynamic>()),
    ];
  }

  /// Downloads the tail/contents of a server log file.
  Future<String> downloadLog(String fileName, {int limit = 200}) async {
    final Response<dynamic> resp = await _dio.get<dynamic>(
      'api/logs/download',
      queryParameters: <String, dynamic>{
        'fileName': fileName,
        'limit': limit,
      },
      options: Options(
        responseType: ResponseType.plain,
        validateStatus: (int? s) => s != null && s < 500,
      ),
    );
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      _session.recordAuthRefusal();
      throw const TechnitiumAuthException();
    }
    return (resp.data ?? '').toString();
  }

  /// Deletes a single server log file.
  Future<void> deleteLog(String fileName) async {
    await _get(
      'api/logs/delete',
      query: <String, dynamic>{'fileName': fileName},
    );
  }

  /// Deletes all server log files.
  Future<void> deleteAllLogs() async {
    await _get('api/logs/deleteAll');
  }

  /// Checks if a newer Technitium DNS Server release is available.
  Future<TechnitiumUpdateInfo> checkForUpdate() async {
    final Map<String, dynamic> json = await _get('api/user/checkForUpdate');
    return TechnitiumUpdateInfo.fromJson(json);
  }

  /// Retrieves cluster initialization and node status.
  Future<TechnitiumClusterState> getClusterState() async {
    final Map<String, dynamic> json = await _get(
      'api/admin/cluster/state',
      query: <String, dynamic>{'includeServerIpAddresses': true},
    );
    return TechnitiumClusterState.fromJson(json);
  }

  /// Triggers cluster config resync on a secondary node.
  Future<void> resyncCluster() async {
    await _get('api/admin/cluster/secondary/resync');
  }

  /// Lists active user sessions and API tokens.
  Future<List<TechnitiumSessionInfo>> listSessions() async {
    final Map<String, dynamic> json = await _get('api/admin/sessions/list');
    final Object? response = json['response'];
    final Object? sessions =
        response is Map ? response['sessions'] : json['sessions'];
    if (sessions is! List) return const <TechnitiumSessionInfo>[];
    return <TechnitiumSessionInfo>[
      for (final Object? item in sessions)
        if (item is Map)
          TechnitiumSessionInfo.fromJson(item.cast<String, dynamic>()),
    ];
  }

  /// Revokes an active session or API token by its [partialToken].
  Future<void> deleteSession(String partialToken) async {
    await _get(
      'api/admin/sessions/delete',
      query: <String, dynamic>{'partialToken': partialToken},
    );
  }

  static bool _isIpAddress(String input) {
    try {
      Uri.parseIPv4Address(input);
      return true;
    } on FormatException {
      try {
        Uri.parseIPv6Address(input);
        return true;
      } on FormatException {
        return false;
      }
    }
  }
}
