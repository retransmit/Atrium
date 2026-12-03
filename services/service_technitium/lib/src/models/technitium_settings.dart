import 'technitium_json.dart';

/// Server settings from `/api/settings/get`.
class TechnitiumSettings {
  const TechnitiumSettings({
    this.enableBlocking = true,
    this.blockingType = 'NxDomain',
    this.blockingAnswerTtl = 30,
    this.customBlockingAddresses = const <String>[],
    this.blockingBypassList = const <String>[],
    this.blockListUpdateIntervalHours = 24,
    this.blockLists = const <String>[],
    this.dnsServerDomain = '',
    this.temporaryDisableBlockingTill,
    this.allowTxtBlockingReport = false,
    this.forwarders = const <String>[],
    this.forwarderProtocol = 'Udp',
    this.concurrentForwarding = false,
    this.forwarderRetries = 3,
    this.forwarderTimeout = 2000,
    this.forwarderConcurrency = 2,
    this.preferIPv6 = false,
    this.recursion = 'AllowOnlyForPrivateNetworks',
    this.qnameMinimization = true,
    this.dnssecValidation = true,
    this.saveCache = true,
    this.serveStale = false,
    this.cacheMaximumEntries = 10000,
    this.cacheMinimumRecordTtl = 10,
    this.cacheMaximumRecordTtl = 604800,
    this.cacheNegativeRecordTtl = 300,
    this.cachePrefetchEligibility = 2,
    this.cachePrefetchTrigger = 9,
    this.loggingType = 'File',
    this.logQueries = false,
    this.ignoreResolverLogs = false,
    this.useLocalTime = false,
    this.version = '',
  });

  factory TechnitiumSettings.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> response =
        json['response'] is Map<String, dynamic>
            ? json['response'] as Map<String, dynamic>
            : json;

    final Object? rawBlockLists =
        response['blockLists'] ?? response['blockListUrls'];
    final List<String> urls = <String>[];
    if (rawBlockLists is List) {
      for (final Object? item in rawBlockLists) {
        if (item is String) {
          urls.add(item);
        } else if (item is Map && item['url'] is String) {
          urls.add(item['url'] as String);
        }
      }
    }

    return TechnitiumSettings(
      version: readString(response['version']),
      enableBlocking: response.containsKey('enableBlocking')
          ? readBool(response['enableBlocking'])
          : true,
      blockingType: readString(response['blockingType'], fallback: 'NxDomain'),
      blockingAnswerTtl: readInt(response['blockingAnswerTtl'], fallback: 30),
      customBlockingAddresses: readStrings(response['customBlockingAddresses']),
      blockingBypassList: readStrings(response['blockingBypassList']),
      blockListUpdateIntervalHours:
          readInt(response['blockListUpdateIntervalHours'], fallback: 24),
      blockLists: urls,
      dnsServerDomain: readString(
        response['dnsServerDomain'] ?? response['serverDomain'],
      ),
      temporaryDisableBlockingTill: parseTechnitiumDate(
        response['temporaryDisableBlockingTill'],
      ),
      allowTxtBlockingReport: readBool(response['allowTxtBlockingReport']),
      forwarders: readStrings(response['forwarders']),
      forwarderProtocol:
          readString(response['forwarderProtocol'], fallback: 'Udp'),
      concurrentForwarding: readBool(response['concurrentForwarding']),
      forwarderRetries: readInt(response['forwarderRetries'], fallback: 3),
      forwarderTimeout: readInt(response['forwarderTimeout'], fallback: 2000),
      forwarderConcurrency:
          readInt(response['forwarderConcurrency'], fallback: 2),
      preferIPv6: readBool(response['preferIPv6']),
      recursion: readString(
        response['recursion'],
        fallback: 'AllowOnlyForPrivateNetworks',
      ),
      qnameMinimization: response.containsKey('qnameMinimization')
          ? readBool(response['qnameMinimization'])
          : true,
      dnssecValidation: response.containsKey('dnssecValidation')
          ? readBool(response['dnssecValidation'])
          : true,
      saveCache: response.containsKey('saveCache')
          ? readBool(response['saveCache'])
          : true,
      serveStale: readBool(response['serveStale']),
      cacheMaximumEntries:
          readInt(response['cacheMaximumEntries'], fallback: 10000),
      cacheMinimumRecordTtl:
          readInt(response['cacheMinimumRecordTtl'], fallback: 10),
      cacheMaximumRecordTtl:
          readInt(response['cacheMaximumRecordTtl'], fallback: 604800),
      cacheNegativeRecordTtl:
          readInt(response['cacheNegativeRecordTtl'], fallback: 300),
      cachePrefetchEligibility:
          readInt(response['cachePrefetchEligibility'], fallback: 2),
      cachePrefetchTrigger:
          readInt(response['cachePrefetchTrigger'], fallback: 9),
      loggingType: readString(response['loggingType'], fallback: 'File'),
      logQueries: readBool(response['logQueries']),
      ignoreResolverLogs: readBool(response['ignoreResolverLogs']),
      useLocalTime: readBool(response['useLocalTime']),
    );
  }

  final String version;
  final bool enableBlocking;
  final String blockingType;
  final int blockingAnswerTtl;
  final List<String> customBlockingAddresses;
  final List<String> blockingBypassList;
  final int blockListUpdateIntervalHours;
  final List<String> blockLists;
  final String dnsServerDomain;
  final DateTime? temporaryDisableBlockingTill;
  final bool allowTxtBlockingReport;

  // Forwarders & DNS
  final List<String> forwarders;
  final String forwarderProtocol;
  final bool concurrentForwarding;
  final int forwarderRetries;
  final int forwarderTimeout;
  final int forwarderConcurrency;
  final bool preferIPv6;
  final String recursion;
  final bool qnameMinimization;
  final bool dnssecValidation;

  // Cache
  final bool saveCache;
  final bool serveStale;
  final int cacheMaximumEntries;
  final int cacheMinimumRecordTtl;
  final int cacheMaximumRecordTtl;
  final int cacheNegativeRecordTtl;
  final int cachePrefetchEligibility;
  final int cachePrefetchTrigger;

  // Logging
  final String loggingType;
  final bool logQueries;
  final bool ignoreResolverLogs;
  final bool useLocalTime;
}
