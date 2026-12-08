import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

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
import 'models/technitium_zone.dart';
import 'technitium_api.dart';
import 'technitium_session.dart';

/// Preset timed pauses for protection.
class TechnitiumPause {
  const TechnitiumPause(this.label, this.duration);
  final String label;
  final Duration duration;
}

const List<TechnitiumPause> technitiumPauses = <TechnitiumPause>[
  TechnitiumPause('1 minute', Duration(minutes: 1)),
  TechnitiumPause('5 minutes', Duration(minutes: 5)),
  TechnitiumPause('10 minutes', Duration(minutes: 10)),
  TechnitiumPause('1 hour', Duration(hours: 1)),
];

/// The session manager for a Technitium instance.
final technitiumSessionProvider = Provider.family<TechnitiumSession, Instance>(
  (Ref ref, Instance instance) => TechnitiumSession(),
);

/// The API client for an instance.
final technitiumApiProvider = FutureProvider.family<TechnitiumApi, Instance>((
  Ref ref,
  Instance instance,
) async {
  final Dio dio = await ref.watch(instanceDioProvider(instance).future);
  final TechnitiumSession session =
      ref.watch(technitiumSessionProvider(instance));
  return TechnitiumApi(dio, session);
});

/// Current dashboard time window for statistics (e.g. `LastHour`, `LastDay`, `LastWeek`, `LastMonth`, `LastYear`).
final technitiumStatsPeriodProvider =
    StateProvider.autoDispose.family<String, Instance>(
  (Ref ref, Instance _) => 'LastDay',
);

/// Server status, combining `/api/status` with settings blocking status.
final technitiumStatusProvider =
    FutureProvider.autoDispose.family<TechnitiumStatus, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  final DateTime readAt = DateTime.now();
  final TechnitiumStatus status = await api.getStatus();
  final TechnitiumSettings settings = await api.getSettings();
  return TechnitiumStatus(
    version: status.version.isNotEmpty ? status.version : settings.version,
    dnsServerDomain: settings.dnsServerDomain.isNotEmpty
        ? settings.dnsServerDomain
        : status.dnsServerDomain,
    isBlockingEnabled: settings.enableBlocking,
    pausedUntil: settings.temporaryDisableBlockingTill,
    readAt: readAt,
    uptimeSeconds: status.uptimeSeconds,
    serverIp: status.serverIp,
  );
});

/// Fixed 24-hour statistics for the Atrium dashboard widget.
final technitiumDashboardStatsProvider =
    FutureProvider.autoDispose.family<TechnitiumStats, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.getStats();
});

/// Server statistics for the active period.
final technitiumStatsProvider =
    FutureProvider.autoDispose.family<TechnitiumStats, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  final String period = ref.watch(technitiumStatsPeriodProvider(instance));
  return api.getStats(type: period);
});

/// Server settings (blocking settings, upstream forwarders, cache configs).
final technitiumSettingsProvider =
    FutureProvider.autoDispose.family<TechnitiumSettings, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.getSettings();
});

/// Manually configured blocked zones.
final technitiumBlockedZonesProvider =
    FutureProvider.autoDispose.family<List<TechnitiumBlockedZone>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listBlockedZones();
});

/// Manually configured allowed zones (whitelist).
final technitiumAllowedZonesProvider =
    FutureProvider.autoDispose.family<List<TechnitiumBlockedZone>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listAllowedZones();
});

/// Full top-1000 leaderboard for a specific [statsType].
final technitiumTopStatsProvider = FutureProvider.autoDispose
    .family<List<TechnitiumTopItem>, ({Instance instance, String statsType})>((
  Ref ref,
  ({Instance instance, String statsType}) arg,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(arg.instance).future);
  final String period = ref.watch(technitiumStatsPeriodProvider(arg.instance));
  return api.getTopStatsForType(statsType: arg.statsType, type: period);
});

/// Current page for authoritative zones pagination.
final technitiumZonesPageProvider =
    StateProvider.autoDispose.family<int, Instance>((Ref ref, Instance _) => 1);

/// Authoritative & forwarder DNS zones page.
final technitiumZonesProvider =
    FutureProvider.autoDispose.family<TechnitiumZonePage, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  final int page = ref.watch(technitiumZonesPageProvider(instance));
  return api.listZones(pageNumber: page);
});

/// Records for a specific DNS zone.
final technitiumZoneRecordsProvider = FutureProvider.autoDispose
    .family<TechnitiumZoneRecordsResult, ({Instance instance, String zone})>((
  Ref ref,
  ({Instance instance, String zone}) arg,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(arg.instance).future);
  return api.getRecords(domain: arg.zone, zone: arg.zone);
});

/// Hierarchical DNS cache browser.
final technitiumCachedZonesProvider = FutureProvider.autoDispose
    .family<TechnitiumCacheBrowse, ({Instance instance, String domain})>((
  Ref ref,
  ({Instance instance, String domain}) arg,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(arg.instance).future);
  return api.listCachedZones(domain: arg.domain);
});

/// Installed DNS applications.
final technitiumAppsProvider =
    FutureProvider.autoDispose.family<List<TechnitiumApp>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listApps();
});

/// Available DNS App Store entries.
final technitiumStoreAppsProvider =
    FutureProvider.autoDispose.family<List<TechnitiumStoreApp>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listStoreApps();
});

/// Configured DHCP scopes.
final technitiumDhcpScopesProvider =
    FutureProvider.autoDispose.family<List<TechnitiumDhcpScope>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listDhcpScopes();
});

/// Active and reserved DHCP leases.
final technitiumDhcpLeasesProvider =
    FutureProvider.autoDispose.family<List<TechnitiumDhcpLease>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listDhcpLeases();
});

/// Server log files list.
final technitiumLogFilesProvider =
    FutureProvider.autoDispose.family<List<TechnitiumLogFile>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listLogFiles();
});

/// Cluster state & nodes.
final technitiumClusterStateProvider =
    FutureProvider.autoDispose.family<TechnitiumClusterState, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.getClusterState();
});

/// Active sessions and API tokens.
final technitiumSessionsProvider =
    FutureProvider.autoDispose.family<List<TechnitiumSessionInfo>, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.listSessions();
});

/// Server update availability.
final technitiumUpdateCheckProvider =
    FutureProvider.autoDispose.family<TechnitiumUpdateInfo, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  return api.checkForUpdate();
});

/// Current response-type filter for the query log.
final technitiumQueryLogFilterProvider =
    StateProvider.autoDispose.family<String, Instance>(
  (Ref ref, Instance _) => 'All',
);

/// Current search term for the query log.
final technitiumQueryLogSearchProvider =
    StateProvider.autoDispose.family<String, Instance>(
  (Ref ref, Instance _) => '',
);

/// Current page number for query log pagination.
final technitiumQueryLogPageProvider =
    StateProvider.autoDispose.family<int, Instance>((Ref ref, Instance _) => 1);

/// Query log page stream.
final technitiumQueryLogProvider =
    FutureProvider.autoDispose.family<TechnitiumQueryLogPage, Instance>((
  Ref ref,
  Instance instance,
) async {
  final TechnitiumApi api =
      await ref.watch(technitiumApiProvider(instance).future);
  final String filter = ref.watch(technitiumQueryLogFilterProvider(instance));
  final String search = ref.watch(technitiumQueryLogSearchProvider(instance));
  final int page = ref.watch(technitiumQueryLogPageProvider(instance));

  return api.getQueryLogs(
    pageNumber: page,
    filter: filter,
    domain: search.isNotEmpty ? search : null,
  );
});

/// Actions coordinator for mutations (pause, resume, flush, block domain).
class TechnitiumActions {
  const TechnitiumActions(this._ref, this._instance);

  final Ref _ref;
  final Instance _instance;

  Future<TechnitiumApi> _api() =>
      _ref.read(technitiumApiProvider(_instance).future);

  /// Pauses, disables, or resumes DNS ad blocking.
  Future<void> setProtection({required bool enabled, Duration? pause}) async {
    final TechnitiumApi api = await _api();
    try {
      if (pause != null && pause > Duration.zero) {
        final int minutes = (pause.inSeconds / 60).ceil().clamp(1, 1440);
        await api.temporaryDisableBlocking(minutes: minutes);
      } else if (enabled) {
        // Enabling blocking disposes any pending temporary-disable timer.
        await api.setBlocking(enabled: true);
      } else {
        await _disableIndefinitely(api);
      }
    } finally {
      _ref.invalidate(technitiumStatusProvider(_instance));
      _ref.invalidate(technitiumSettingsProvider(_instance));
      _ref.invalidate(technitiumStatsProvider(_instance));
      _ref.invalidate(technitiumDashboardStatsProvider(_instance));
    }
  }

  /// Disables blocking and makes sure no pause timer survives the call.
  ///
  /// Technitium only disposes `_temporaryDisableBlockingTimer` on
  /// `enableBlocking=true`; `false` leaves it armed. So the cancel has to
  /// happen while blocking is enabled, which is why this enables and then
  /// disables.
  ///
  /// A pause started by another client *between* those two calls leaves a live
  /// timer that re-enables blocking later. Detecting it is not as simple as
  /// checking whether `temporaryDisableBlockingTill` is still set: enabling
  /// blocking disposes the timer but never clears that field, so a cancelled
  /// pause keeps reporting its old deadline forever. What distinguishes a
  /// retained deadline from a newly armed one is that a new pause computes its
  /// deadline from a later `UtcNow`, so it is always strictly later. An equal
  /// deadline therefore means "already cancelled".
  Future<void> _disableIndefinitely(TechnitiumApi api) async {
    const int maxAttempts = 3;
    for (int attempt = 0; attempt < maxAttempts; attempt++) {
      final DateTime? before = (await api.getSettings())
          .temporaryDisableBlockingTill;
      await api.setBlocking(enabled: true);
      await api.setBlocking(enabled: false);
      final DateTime? after = (await api.getSettings())
          .temporaryDisableBlockingTill;
      // Unchanged (including both-null) means no new pause was armed.
      if (after == null || after == before) return;
    }
    // A pause kept landing mid-cancel: leave the state as the server reports
    // it rather than looping forever. The caller's reloads surface this.
  }

  /// Flushes DNS server cache.
  Future<void> flushDnsCache() async {
    final TechnitiumApi api = await _api();
    await api.flushDnsCache();
    _ref.invalidate(technitiumStatsProvider(_instance));
    _ref.invalidate(technitiumStatusProvider(_instance));
  }

  /// Forces an update of block lists.
  Future<void> forceUpdateBlockLists() async {
    final TechnitiumApi api = await _api();
    await api.forceUpdateBlockLists();
    _ref.invalidate(technitiumSettingsProvider(_instance));
  }

  /// Adds a domain to blocked zones.
  Future<void> addBlockedZone(String domain) async {
    final TechnitiumApi api = await _api();
    await api.addBlockedZone(domain);
    _ref.invalidate(technitiumBlockedZonesProvider(_instance));
    _ref.invalidate(technitiumSettingsProvider(_instance));
  }

  /// Removes a domain from blocked zones.
  Future<void> deleteBlockedZone(String domain) async {
    final TechnitiumApi api = await _api();
    await api.deleteBlockedZone(domain);
    _ref.invalidate(technitiumBlockedZonesProvider(_instance));
    _ref.invalidate(technitiumSettingsProvider(_instance));
  }

  /// Flushes all blocked zones.
  Future<void> flushBlockedZones() async {
    final TechnitiumApi api = await _api();
    await api.flushBlockedZones();
    _ref.invalidate(technitiumBlockedZonesProvider(_instance));
  }

  /// Imports domains into blocked zones.
  Future<void> importBlockedZones(List<String> domains) async {
    final TechnitiumApi api = await _api();
    await api.importBlockedZones(domains);
    _ref.invalidate(technitiumBlockedZonesProvider(_instance));
  }

  /// Adds a domain to allowed zones.
  Future<void> addAllowedZone(String domain) async {
    final TechnitiumApi api = await _api();
    await api.addAllowedZone(domain);
    _ref.invalidate(technitiumAllowedZonesProvider(_instance));
  }

  /// Removes a domain from allowed zones.
  Future<void> deleteAllowedZone(String domain) async {
    final TechnitiumApi api = await _api();
    await api.deleteAllowedZone(domain);
    _ref.invalidate(technitiumAllowedZonesProvider(_instance));
  }

  /// Flushes all allowed zones.
  Future<void> flushAllowedZones() async {
    final TechnitiumApi api = await _api();
    await api.flushAllowedZones();
    _ref.invalidate(technitiumAllowedZonesProvider(_instance));
  }

  /// Imports domains into allowed zones.
  Future<void> importAllowedZones(List<String> domains) async {
    final TechnitiumApi api = await _api();
    await api.importAllowedZones(domains);
    _ref.invalidate(technitiumAllowedZonesProvider(_instance));
  }

  /// Updates DNS server settings and refreshes settings/status providers.
  Future<void> updateSettings(Map<String, dynamic> params) async {
    final TechnitiumApi api = await _api();
    try {
      await api.setSettings(params);
    } finally {
      _ref.invalidate(technitiumSettingsProvider(_instance));
      _ref.invalidate(technitiumStatusProvider(_instance));
    }
  }

  /// Deletes a cached zone from DNS cache.
  Future<void> deleteCachedZone(String domain) async {
    final TechnitiumApi api = await _api();
    await api.deleteCachedZone(domain);
    _ref.invalidate(technitiumCachedZonesProvider);
  }

  /// Deletes all recorded dashboard statistics.
  Future<void> deleteAllStats() async {
    final TechnitiumApi api = await _api();
    await api.deleteAllStats();
    _ref.invalidate(technitiumStatsProvider(_instance));
    _ref.invalidate(technitiumDashboardStatsProvider(_instance));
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
    final TechnitiumApi api = await _api();
    await api.createZone(
      zone: zone,
      type: type,
      primaryNameServerAddresses: primaryNameServerAddresses,
      forwarder: forwarder,
      protocol: protocol,
      dnssecValidation: dnssecValidation,
    );
    _ref.invalidate(technitiumZonesProvider(_instance));
  }

  /// Deletes an authoritative zone.
  Future<void> deleteZone(String zone) async {
    final TechnitiumApi api = await _api();
    await api.deleteZone(zone);
    _ref.invalidate(technitiumZonesProvider(_instance));
  }

  /// Enables or disables a DNS zone.
  Future<void> setZoneEnabled(String zone, {required bool enabled}) async {
    final TechnitiumApi api = await _api();
    if (enabled) {
      await api.enableZone(zone);
    } else {
      await api.disableZone(zone);
    }
    _ref.invalidate(technitiumZonesProvider(_instance));
    _ref.invalidate(
      technitiumZoneRecordsProvider((instance: _instance, zone: zone)),
    );
  }

  /// Triggers resync on a secondary/stub zone.
  Future<void> resyncZone(String zone) async {
    final TechnitiumApi api = await _api();
    await api.resyncZone(zone);
    _ref.invalidate(technitiumZonesProvider(_instance));
  }

  /// Signs or unsigns a primary zone with DNSSEC.
  Future<void> setZoneDnssec(String zone, {required bool sign}) async {
    final TechnitiumApi api = await _api();
    if (sign) {
      await api.signZone(zone);
    } else {
      await api.unsignZone(zone);
    }
    _ref.invalidate(technitiumZonesProvider(_instance));
    _ref.invalidate(
      technitiumZoneRecordsProvider((instance: _instance, zone: zone)),
    );
  }

  /// Adds a DNS record to [zone].
  Future<void> addRecord({
    required String domain,
    required String zone,
    required String type,
    int ttl = 3600,
    required Map<String, dynamic> fields,
  }) async {
    final TechnitiumApi api = await _api();
    await api.addRecord(
      domain: domain,
      zone: zone,
      type: type,
      ttl: ttl,
      fields: fields,
    );
    _ref.invalidate(
      technitiumZoneRecordsProvider((instance: _instance, zone: zone)),
    );
  }

  /// Deletes a DNS record from [zone].
  Future<void> deleteRecord({
    required String domain,
    required String zone,
    required String type,
    required Map<String, dynamic> fields,
  }) async {
    final TechnitiumApi api = await _api();
    await api.deleteRecord(
      domain: domain,
      zone: zone,
      type: type,
      fields: fields,
    );
    _ref.invalidate(
      technitiumZoneRecordsProvider((instance: _instance, zone: zone)),
    );
  }

  /// Resolves a DNS query via the server's DNS client.
  Future<TechnitiumResolveResult> resolveQuery({
    String server = 'this-server',
    required String domain,
    String type = 'A',
    String protocol = 'UDP',
    bool dnssec = false,
  }) async {
    final TechnitiumApi api = await _api();
    return api.resolveQuery(
      server: server,
      domain: domain,
      type: type,
      protocol: protocol,
      dnssec: dnssec,
    );
  }

  /// Installs or updates a DNS app from the store.
  Future<void> installOrUpdateApp({
    required String name,
    required String url,
    required bool update,
  }) async {
    final TechnitiumApi api = await _api();
    if (update) {
      await api.downloadAndUpdateApp(name: name, url: url);
    } else {
      await api.downloadAndInstallApp(name: name, url: url);
    }
    _ref.invalidate(technitiumAppsProvider(_instance));
    _ref.invalidate(technitiumStoreAppsProvider(_instance));
  }

  /// Uninstalls an installed DNS app.
  Future<void> uninstallApp(String name) async {
    final TechnitiumApi api = await _api();
    await api.uninstallApp(name);
    _ref.invalidate(technitiumAppsProvider(_instance));
    _ref.invalidate(technitiumStoreAppsProvider(_instance));
  }

  /// Updates an app's config.
  Future<void> setAppConfig({
    required String name,
    required String config,
  }) async {
    final TechnitiumApi api = await _api();
    await api.setAppConfig(name: name, config: config);
  }

  /// Removes a DHCP lease.
  Future<void> removeDhcpLease({
    required String scopeName,
    required String hardwareAddress,
  }) async {
    final TechnitiumApi api = await _api();
    await api.removeDhcpLease(
      name: scopeName,
      hardwareAddress: hardwareAddress,
    );
    _ref.invalidate(technitiumDhcpLeasesProvider(_instance));
  }

  /// Toggles a DHCP lease between Reserved and Dynamic.
  Future<void> setDhcpLeaseReserved({
    required String scopeName,
    required String hardwareAddress,
    required bool reserved,
  }) async {
    final TechnitiumApi api = await _api();
    if (reserved) {
      await api.convertToReservedLease(
        name: scopeName,
        hardwareAddress: hardwareAddress,
      );
    } else {
      await api.convertToDynamicLease(
        name: scopeName,
        hardwareAddress: hardwareAddress,
      );
    }
    _ref.invalidate(technitiumDhcpLeasesProvider(_instance));
  }

  /// Enables or disables a DHCP scope.
  Future<void> setDhcpScopeEnabled(
    String name, {
    required bool enabled,
  }) async {
    final TechnitiumApi api = await _api();
    if (enabled) {
      await api.enableDhcpScope(name);
    } else {
      await api.disableDhcpScope(name);
    }
    _ref.invalidate(technitiumDhcpScopesProvider(_instance));
  }

  /// Deletes a DHCP scope.
  Future<void> deleteDhcpScope(String name) async {
    final TechnitiumApi api = await _api();
    await api.deleteDhcpScope(name);
    _ref.invalidate(technitiumDhcpScopesProvider(_instance));
  }

  /// Deletes a single log file.
  Future<void> deleteLogFile(String fileName) async {
    final TechnitiumApi api = await _api();
    await api.deleteLog(fileName);
    _ref.invalidate(technitiumLogFilesProvider(_instance));
  }

  /// Deletes all log files.
  Future<void> deleteAllLogFiles() async {
    final TechnitiumApi api = await _api();
    await api.deleteAllLogs();
    _ref.invalidate(technitiumLogFilesProvider(_instance));
  }

  /// Resyncs cluster configuration.
  Future<void> resyncCluster() async {
    final TechnitiumApi api = await _api();
    await api.resyncCluster();
    _ref.invalidate(technitiumClusterStateProvider(_instance));
  }

  /// Revokes a session or API token.
  Future<void> deleteSession(String partialToken) async {
    final TechnitiumApi api = await _api();
    await api.deleteSession(partialToken);
    _ref.invalidate(technitiumSessionsProvider(_instance));
  }

  /// Invalidates [provider] and waits for it to settle.
  ///
  /// Errors stay on the provider's [AsyncValue]; the refresh gesture still
  /// completes so the indicator can dismiss.
  Future<void> _reload<T>(FutureProvider<T> provider) async {
    _ref.invalidate(provider);
    try {
      await _ref.read(provider.future);
    } on Object {
      // Surfaced through the provider's error state.
    }
  }

  /// Refreshes all active instance providers.
  Future<void> refresh() async {
    await Future.wait(<Future<void>>[
      _reload(technitiumStatusProvider(_instance)),
      _reload(technitiumStatsProvider(_instance)),
      _reload(technitiumDashboardStatsProvider(_instance)),
      _reload(technitiumSettingsProvider(_instance)),
      _reload(technitiumBlockedZonesProvider(_instance)),
      _reload(technitiumQueryLogProvider(_instance)),
    ]);
  }

  /// Refreshes the providers used by the overview tab.
  Future<void> refreshOverview() async {
    await Future.wait(<Future<void>>[
      _reload(technitiumStatusProvider(_instance)),
      _reload(technitiumStatsProvider(_instance)),
    ]);
  }

  /// Refreshes the providers used by the settings tab.
  Future<void> refreshSettings() async {
    await Future.wait(<Future<void>>[
      _reload(technitiumStatusProvider(_instance)),
      _reload(technitiumSettingsProvider(_instance)),
    ]);
  }

  /// Refreshes the blocked-zones tab.
  Future<void> refreshBlockedZones() =>
      _reload(technitiumBlockedZonesProvider(_instance));

  /// Refreshes the query-log tab.
  Future<void> refreshQueryLog() =>
      _reload(technitiumQueryLogProvider(_instance));
}

final technitiumActionsProvider = Provider.family<TechnitiumActions, Instance>(
  TechnitiumActions.new,
);
