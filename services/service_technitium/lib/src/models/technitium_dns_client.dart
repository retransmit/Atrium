import 'technitium_json.dart';

/// A single DNS answer record returned by `/api/dnsClient/resolve`.
class TechnitiumResolveRecord {
  const TechnitiumResolveRecord({
    required this.name,
    required this.type,
    required this.ttl,
    required this.rData,
  });

  factory TechnitiumResolveRecord.fromJson(Map<String, dynamic> json) {
    final Object? rawRData = json['RDATA'] ?? json['rData'];
    final String formatted = rawRData is Map
        ? rawRData.entries
            .map((MapEntry<dynamic, dynamic> e) => '${e.key}: ${e.value}')
            .join(', ')
        : readString(rawRData);
    return TechnitiumResolveRecord(
      name: readString(json['Name'] ?? json['name']),
      type: readString(json['Type'] ?? json['type']),
      ttl: readString(json['TTL'] ?? json['ttl']),
      rData: formatted,
    );
  }

  final String name;
  final String type;
  final String ttl;
  final String rData;
}

/// DNS lookup response from `/api/dnsClient/resolve`.
class TechnitiumResolveResult {
  const TechnitiumResolveResult({
    required this.rcode,
    required this.nameServer,
    required this.protocol,
    required this.roundTripTime,
    this.answers = const <TechnitiumResolveRecord>[],
    this.authority = const <TechnitiumResolveRecord>[],
    this.additional = const <TechnitiumResolveRecord>[],
    this.authoritativeAnswer = false,
    this.recursionAvailable = false,
  });

  factory TechnitiumResolveResult.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> response =
        json['response'] is Map<String, dynamic>
            ? json['response'] as Map<String, dynamic>
            : json;
    final Map<String, dynamic> result =
        response['result'] is Map<String, dynamic>
            ? response['result'] as Map<String, dynamic>
            : response;
    final Map<String, dynamic> meta = result['Metadata'] is Map<String, dynamic>
        ? result['Metadata'] as Map<String, dynamic>
        : <String, dynamic>{};

    List<TechnitiumResolveRecord> parseSection(Object? raw) {
      if (raw is! List) return const <TechnitiumResolveRecord>[];
      return <TechnitiumResolveRecord>[
        for (final Object? item in raw)
          if (item is Map)
            TechnitiumResolveRecord.fromJson(item.cast<String, dynamic>()),
      ];
    }

    return TechnitiumResolveResult(
      rcode: readString(result['RCODE'], fallback: 'Unknown'),
      nameServer: readString(meta['NameServer']),
      protocol: readString(meta['Protocol']),
      roundTripTime: readString(meta['RoundTripTime']),
      answers: parseSection(result['Answer']),
      authority: parseSection(result['Authority']),
      additional: parseSection(result['Additional']),
      authoritativeAnswer: readBool(result['AuthoritativeAnswer']),
      recursionAvailable: readBool(result['RecursionAvailable']),
    );
  }

  final String rcode;
  final String nameServer;
  final String protocol;
  final String roundTripTime;
  final List<TechnitiumResolveRecord> answers;
  final List<TechnitiumResolveRecord> authority;
  final List<TechnitiumResolveRecord> additional;
  final bool authoritativeAnswer;
  final bool recursionAvailable;
}
