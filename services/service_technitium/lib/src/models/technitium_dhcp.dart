import 'technitium_json.dart';

/// A DHCP lease returned by `/api/dhcp/leases/list`.
class TechnitiumDhcpLease {
  const TechnitiumDhcpLease({
    required this.scope,
    required this.type,
    required this.hardwareAddress,
    required this.address,
    this.clientIdentifier = '',
    this.hostName = '',
    this.leaseObtained = '',
    this.leaseExpires = '',
  });

  factory TechnitiumDhcpLease.fromJson(Map<String, dynamic> json) {
    return TechnitiumDhcpLease(
      scope: readString(json['scope']),
      type: readString(json['type'], fallback: 'Dynamic'),
      hardwareAddress: readString(json['hardwareAddress']),
      clientIdentifier: readString(json['clientIdentifier']),
      address: readString(json['address']),
      hostName: readString(json['hostName']),
      leaseObtained: readString(json['leaseObtained']),
      leaseExpires: readString(json['leaseExpires']),
    );
  }

  final String scope;
  final String type;
  final String hardwareAddress;
  final String clientIdentifier;
  final String address;
  final String hostName;
  final String leaseObtained;
  final String leaseExpires;

  bool get isReserved => type.toLowerCase() == 'reserved';
}

/// Summary of a DHCP scope from `/api/dhcp/scopes/list`.
class TechnitiumDhcpScope {
  const TechnitiumDhcpScope({
    required this.name,
    required this.enabled,
    required this.startingAddress,
    required this.endingAddress,
    required this.subnetMask,
    this.networkAddress = '',
    this.broadcastAddress = '',
    this.leaseTimeDays = 1,
    this.leaseTimeHours = 0,
    this.leaseTimeMinutes = 0,
    this.routerAddress = '',
    this.domainName = '',
    this.dnsServers = const <String>[],
  });

  factory TechnitiumDhcpScope.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> map = json['response'] is Map<String, dynamic>
        ? json['response'] as Map<String, dynamic>
        : json;
    return TechnitiumDhcpScope(
      name: readString(map['name']),
      enabled: readBool(map['enabled']),
      startingAddress: readString(map['startingAddress']),
      endingAddress: readString(map['endingAddress']),
      subnetMask: readString(map['subnetMask']),
      networkAddress: readString(map['networkAddress']),
      broadcastAddress: readString(map['broadcastAddress']),
      leaseTimeDays: readInt(map['leaseTimeDays'], fallback: 1),
      leaseTimeHours: readInt(map['leaseTimeHours']),
      leaseTimeMinutes: readInt(map['leaseTimeMinutes']),
      routerAddress: readString(map['routerAddress']),
      domainName: readString(map['domainName']),
      dnsServers: readStrings(map['dnsServers']),
    );
  }

  final String name;
  final bool enabled;
  final String startingAddress;
  final String endingAddress;
  final String subnetMask;
  final String networkAddress;
  final String broadcastAddress;
  final int leaseTimeDays;
  final int leaseTimeHours;
  final int leaseTimeMinutes;
  final String routerAddress;
  final String domainName;
  final List<String> dnsServers;
}
