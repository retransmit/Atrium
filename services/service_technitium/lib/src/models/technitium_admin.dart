import 'technitium_json.dart';

/// A server log file entry from `/api/logs/list`.
class TechnitiumLogFile {
  const TechnitiumLogFile({
    required this.fileName,
    required this.size,
  });

  factory TechnitiumLogFile.fromJson(Map<String, dynamic> json) {
    return TechnitiumLogFile(
      fileName: readString(json['fileName']),
      size: readString(json['size']),
    );
  }

  final String fileName;
  final String size;
}

/// Update availability info from `/api/user/checkForUpdate`.
class TechnitiumUpdateInfo {
  const TechnitiumUpdateInfo({
    required this.updateAvailable,
    required this.currentVersion,
    this.updateVersion = '',
    this.updateTitle = '',
    this.updateMessage = '',
    this.changeLogLink = '',
  });

  factory TechnitiumUpdateInfo.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> response =
        json['response'] is Map<String, dynamic>
            ? json['response'] as Map<String, dynamic>
            : json;
    return TechnitiumUpdateInfo(
      updateAvailable: readBool(response['updateAvailable']),
      currentVersion: readString(response['currentVersion']),
      updateVersion: readString(response['updateVersion']),
      updateTitle: readString(response['updateTitle']),
      updateMessage: readString(response['updateMessage']),
      changeLogLink: readString(response['changeLogLink']),
    );
  }

  final bool updateAvailable;
  final String currentVersion;
  final String updateVersion;
  final String updateTitle;
  final String updateMessage;
  final String changeLogLink;
}

/// A cluster node entry from `/api/admin/cluster/state`.
class TechnitiumClusterNode {
  const TechnitiumClusterNode({
    required this.id,
    required this.name,
    required this.type,
    required this.state,
    this.url = '',
    this.version = '',
    this.ipAddresses = const <String>[],
  });

  factory TechnitiumClusterNode.fromJson(Map<String, dynamic> json) {
    return TechnitiumClusterNode(
      id: readInt(json['id']),
      name: readString(json['name']),
      type: readString(json['type']),
      state: readString(json['state']),
      url: readString(json['url']),
      version: readString(json['version']),
      ipAddresses: json['ipAddresses'] is List
          ? readStrings(json['ipAddresses'])
          : (json['ipAddress'] != null
              ? <String>[readString(json['ipAddress'])]
              : const <String>[]),
    );
  }

  final int id;
  final String name;
  final String type;
  final String state;
  final String url;
  final String version;
  final List<String> ipAddresses;
}

/// Cluster state from `/api/admin/cluster/state`.
class TechnitiumClusterState {
  const TechnitiumClusterState({
    required this.clusterInitialized,
    this.clusterDomain = '',
    this.dnsServerDomain = '',
    this.version = '',
    this.nodes = const <TechnitiumClusterNode>[],
  });

  factory TechnitiumClusterState.fromJson(Map<String, dynamic> json) {
    final Map<String, dynamic> response =
        json['response'] is Map<String, dynamic>
            ? json['response'] as Map<String, dynamic>
            : json;
    final Object? rawNodes = response['clusterNodes'];
    final List<TechnitiumClusterNode> nodes = <TechnitiumClusterNode>[];
    if (rawNodes is List) {
      for (final Object? item in rawNodes) {
        if (item is Map) {
          nodes.add(
            TechnitiumClusterNode.fromJson(item.cast<String, dynamic>()),
          );
        }
      }
    }
    return TechnitiumClusterState(
      clusterInitialized: readBool(response['clusterInitialized']),
      clusterDomain: readString(response['clusterDomain']),
      dnsServerDomain: readString(response['dnsServerDomain']),
      version: readString(response['version']),
      nodes: nodes,
    );
  }

  final bool clusterInitialized;
  final String clusterDomain;
  final String dnsServerDomain;
  final String version;
  final List<TechnitiumClusterNode> nodes;
}

/// Active session or API token entry from `/api/admin/sessions/list`.
class TechnitiumSessionInfo {
  const TechnitiumSessionInfo({
    required this.username,
    required this.partialToken,
    required this.type,
    this.isCurrentSession = false,
    this.tokenName = '',
    this.lastSeenRemoteAddress = '',
    this.lastSeen,
  });

  factory TechnitiumSessionInfo.fromJson(Map<String, dynamic> json) {
    return TechnitiumSessionInfo(
      username: readString(json['username']),
      partialToken: readString(json['partialToken']),
      type: readString(json['type'], fallback: 'Standard'),
      isCurrentSession: readBool(json['isCurrentSession']),
      tokenName: readString(json['tokenName']),
      lastSeenRemoteAddress: readString(json['lastSeenRemoteAddress']),
      lastSeen: parseTechnitiumDate(json['lastSeen']),
    );
  }

  final String username;
  final String partialToken;
  final String type;
  final bool isCurrentSession;
  final String tokenName;
  final String lastSeenRemoteAddress;
  final DateTime? lastSeen;
}
