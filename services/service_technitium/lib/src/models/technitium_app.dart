import 'technitium_json.dart';

/// A DNS sub-component inside an installed Technitium app.
class TechnitiumDnsApp {
  const TechnitiumDnsApp({
    required this.classPath,
    this.description = '',
    this.isQueryLogger = false,
    this.isRequestBlockingHandler = false,
  });

  factory TechnitiumDnsApp.fromJson(Map<String, dynamic> json) {
    return TechnitiumDnsApp(
      classPath: readString(json['classPath']),
      description: readString(json['description']),
      isQueryLogger: readBool(json['isQueryLogger']),
      isRequestBlockingHandler: readBool(json['isRequestBlockingHandler']),
    );
  }

  final String classPath;
  final String description;
  final bool isQueryLogger;
  final bool isRequestBlockingHandler;
}

/// An installed Technitium DNS application from `/api/apps/list`.
class TechnitiumApp {
  const TechnitiumApp({
    required this.name,
    required this.version,
    this.dnsApps = const <TechnitiumDnsApp>[],
  });

  factory TechnitiumApp.fromJson(Map<String, dynamic> json) {
    final Object? rawSub = json['dnsApps'];
    final List<TechnitiumDnsApp> sub = <TechnitiumDnsApp>[];
    if (rawSub is List) {
      for (final Object? item in rawSub) {
        if (item is Map) {
          sub.add(TechnitiumDnsApp.fromJson(item.cast<String, dynamic>()));
        }
      }
    }
    return TechnitiumApp(
      name: readString(json['name']),
      version: readString(json['version']),
      dnsApps: sub,
    );
  }

  final String name;
  final String version;
  final List<TechnitiumDnsApp> dnsApps;
}

/// An app entry in the Technitium DNS App Store (`/api/apps/listStoreApps`).
class TechnitiumStoreApp {
  const TechnitiumStoreApp({
    required this.name,
    required this.version,
    required this.description,
    required this.url,
    this.size = '',
    this.installed = false,
    this.installedVersion = '',
    this.updateAvailable = false,
  });

  factory TechnitiumStoreApp.fromJson(Map<String, dynamic> json) {
    return TechnitiumStoreApp(
      name: readString(json['name']),
      version: readString(json['version']),
      description: readString(json['description']),
      url: readString(json['url']),
      size: readString(json['size']),
      installed: readBool(json['installed']),
      installedVersion: readString(json['installedVersion']),
      updateAvailable: readBool(json['updateAvailable']),
    );
  }

  final String name;
  final String version;
  final String description;
  final String url;
  final String size;
  final bool installed;
  final String installedVersion;
  final bool updateAvailable;
}
