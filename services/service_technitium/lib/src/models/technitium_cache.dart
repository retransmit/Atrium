import 'technitium_json.dart';

/// A cached DNS record entry returned by `/api/cache/list`.
class TechnitiumCacheRecord {
  const TechnitiumCacheRecord({
    required this.name,
    required this.type,
    required this.ttl,
    required this.value,
  });

  factory TechnitiumCacheRecord.fromJson(Map<String, dynamic> json) {
    final Object? rawRData = json['rData'];
    String val = '';
    if (rawRData is Map) {
      val = readString(
        rawRData['value'] ??
            rawRData['ipAddress'] ??
            rawRData['cname'] ??
            rawRData['nameServer'] ??
            rawRData.values.firstOrNull,
      );
    }
    return TechnitiumCacheRecord(
      name: readString(json['name']),
      type: readString(json['type']),
      ttl: readString(json['ttl']),
      value: val,
    );
  }

  final String name;
  final String type;
  final String ttl;
  final String value;
}

/// Hierarchical cache browse result from `/api/cache/list`.
class TechnitiumCacheBrowse {
  const TechnitiumCacheBrowse({
    required this.domain,
    required this.zones,
    required this.records,
  });

  factory TechnitiumCacheBrowse.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> response =
        json['response'] is Map<String, dynamic>
            ? json['response'] as Map<String, dynamic>
            : json;
    final List<String> zones = readStrings(response['zones']);
    final Object? rawRecords = response['records'];
    final List<TechnitiumCacheRecord> records = <TechnitiumCacheRecord>[];
    if (rawRecords is List) {
      for (final Object? item in rawRecords) {
        if (item is Map) {
          records.add(
            TechnitiumCacheRecord.fromJson(item.cast<String, dynamic>()),
          );
        }
      }
    }
    return TechnitiumCacheBrowse(
      domain: readString(response['domain']),
      zones: zones,
      records: records,
    );
  }

  final String domain;
  final List<String> zones;
  final List<TechnitiumCacheRecord> records;
}
