import 'technitium_json.dart';

/// Summary of an authoritative or forwarder DNS zone.
class TechnitiumZone {
  const TechnitiumZone({
    required this.name,
    required this.type,
    this.internal = false,
    this.dnssecStatus = 'Unsigned',
    this.soaSerial = 0,
    this.disabled = false,
    this.syncFailed = false,
    this.isExpired = false,
    this.lastModified,
  });

  factory TechnitiumZone.fromJson(Map<String, dynamic> json) {
    return TechnitiumZone(
      name: readString(json['name']),
      type: readString(json['type'], fallback: 'Primary'),
      internal: readBool(json['internal']),
      dnssecStatus: readString(json['dnssecStatus'], fallback: 'Unsigned'),
      soaSerial: readInt(json['soaSerial']),
      disabled: readBool(json['disabled']),
      syncFailed: readBool(json['syncFailed']),
      isExpired: readBool(json['isExpired']),
      lastModified: parseTechnitiumDate(json['lastModified']),
    );
  }

  final String name;
  final String type;
  final bool internal;
  final String dnssecStatus;
  final int soaSerial;
  final bool disabled;
  final bool syncFailed;
  final bool isExpired;
  final DateTime? lastModified;

  String get displayName => name.isEmpty ? '(root)' : name;
}

/// Paginated response from `/api/zones/list`.
class TechnitiumZonePage {
  const TechnitiumZonePage({
    required this.zones,
    this.pageNumber = 1,
    this.totalPages = 1,
    this.totalZones = 0,
  });

  factory TechnitiumZonePage.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> response =
        json['response'] is Map<String, dynamic>
            ? json['response'] as Map<String, dynamic>
            : json;
    final Object? rawZones = response['zones'];
    final List<TechnitiumZone> list = <TechnitiumZone>[];
    if (rawZones is List) {
      for (final Object? item in rawZones) {
        if (item is Map) {
          list.add(TechnitiumZone.fromJson(item.cast<String, dynamic>()));
        }
      }
    }
    return TechnitiumZonePage(
      zones: list,
      pageNumber: readInt(response['pageNumber'], fallback: 1),
      totalPages: readInt(response['totalPages'], fallback: 1),
      totalZones: readInt(response['totalZones'], fallback: list.length),
    );
  }

  final List<TechnitiumZone> zones;
  final int pageNumber;
  final int totalPages;
  final int totalZones;
}

/// A DNS resource record inside a zone (`/api/zones/records/get`).
class TechnitiumDnsRecord {
  const TechnitiumDnsRecord({
    required this.name,
    required this.type,
    required this.ttl,
    required this.rData,
    this.disabled = false,
    this.dnssecStatus = 'Unknown',
    this.comments = '',
  });

  factory TechnitiumDnsRecord.fromJson(Map<String, dynamic> json) {
    final Object? rawRData = json['rData'];
    final Map<String, dynamic> rData = rawRData is Map
        ? rawRData.cast<String, dynamic>()
        : <String, dynamic>{};
    return TechnitiumDnsRecord(
      name: readString(json['name']),
      type: readString(json['type']),
      ttl: readInt(json['ttl'], fallback: 3600),
      rData: rData,
      disabled: readBool(json['disabled']),
      dnssecStatus: readString(json['dnssecStatus'], fallback: 'Unknown'),
      comments: readString(json['comments']),
    );
  }

  final String name;
  final String type;
  final int ttl;
  final Map<String, dynamic> rData;
  final bool disabled;
  final String dnssecStatus;
  final String comments;

  /// Human-readable primary value extracted from [rData].
  String get summaryValue {
    final Object? primary = rData['ipAddress'] ??
        rData['cname'] ??
        rData['nameServer'] ??
        rData['text'] ??
        rData['exchange'] ??
        rData['ptrName'] ??
        rData['forwarder'] ??
        rData['target'] ??
        rData['value'];
    if (primary != null && primary.toString().isNotEmpty) {
      return primary.toString();
    }
    if (rData.isEmpty) return '';
    return rData.entries
        .map((MapEntry<String, dynamic> e) => '${e.key}: ${e.value}')
        .join(', ');
  }
}

/// Zone detail payload from `/api/zones/records/get`.
class TechnitiumZoneRecordsResult {
  const TechnitiumZoneRecordsResult({
    required this.zone,
    required this.records,
  });

  factory TechnitiumZoneRecordsResult.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> response =
        json['response'] is Map<String, dynamic>
            ? json['response'] as Map<String, dynamic>
            : json;
    final Object? rawZone = response['zone'];
    final TechnitiumZone zone = rawZone is Map
        ? TechnitiumZone.fromJson(rawZone.cast<String, dynamic>())
        : const TechnitiumZone(name: '', type: 'Primary');
    final Object? rawRecords = response['records'];
    final List<TechnitiumDnsRecord> list = <TechnitiumDnsRecord>[];
    if (rawRecords is List) {
      for (final Object? item in rawRecords) {
        if (item is Map) {
          list.add(TechnitiumDnsRecord.fromJson(item.cast<String, dynamic>()));
        }
      }
    }
    return TechnitiumZoneRecordsResult(zone: zone, records: list);
  }

  final TechnitiumZone zone;
  final List<TechnitiumDnsRecord> records;
}
