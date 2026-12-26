// Helpers for the saved base addresses offered when adding a service.
//
// A *base address* is an origin — `scheme://host`, with no port, path or
// credentials — such as `http://192.168.1.10` or
// `https://sonarr.example.com`. Only the origin is saved: when it is
// suggested for a new service, that service's own default port is filled
// in, so adding Radarr after Sonarr suggests `http://192.168.1.10:7878`,
// not Sonarr's `8989` again.

/// The origin of [url] (`scheme://host`), or null when [url] has no scheme
/// or host. IPv6 hosts keep their brackets.
String? baseAddressOf(String? url) {
  if (url == null) {
    return null;
  }
  final String trimmed = url.trim();
  // Uri.tryParse percent-encodes stray spaces instead of rejecting them;
  // a host can never contain whitespace, so treat any as junk input.
  if (RegExp(r'\s').hasMatch(trimmed)) {
    return null;
  }
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    return null;
  }
  return '${uri.scheme.toLowerCase()}://${_authorityHost(uri.host)}';
}

/// Normalizes a user-typed address to a base address (see [baseAddressOf]).
///
/// A bare host or IP (`192.168.1.10`, `nas.local:8989`) gets [defaultScheme];
/// anything typed with a scheme keeps it. Ports, paths and queries are
/// dropped. Returns null for anything that is not a plain http/https host.
String? normalizeBaseAddress(String input, {required String defaultScheme}) {
  String text = input.trim();
  if (text.isEmpty) {
    return null;
  }
  if (!text.contains('://')) {
    text = '$defaultScheme://$text';
  }
  final String? base = baseAddressOf(text);
  if (base == null) {
    return null;
  }
  final String scheme = Uri.parse(base).scheme;
  if (scheme != 'http' && scheme != 'https') {
    return null;
  }
  return base;
}

/// The URL to pre-fill for [baseAddress] when adding a service whose default
/// port is [defaultPort].
///
/// The scheme decides: an `http` address is reached directly (a LAN IP, a
/// Tailscale or VPN address, a DDNS name with port-forwards), so it takes the
/// service's port; an `https` address sits behind a reverse proxy on 443,
/// where `https://host:8989` would be wrong, so it takes none. A port that
/// is the scheme's default (80 for http) is never written out.
String? urlForSavedAddress(
  String? baseAddress, {
  required int? defaultPort,
}) {
  if (baseAddress == null) {
    return null;
  }
  final Uri? uri = Uri.tryParse(baseAddress);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    return null;
  }
  final String origin = '${uri.scheme}://${_authorityHost(uri.host)}';
  if (defaultPort == null) {
    return origin;
  }
  if (uri.scheme != 'http' || defaultPort == 80) {
    return origin;
  }
  return '$origin:$defaultPort';
}

/// Whether [host] is an IPv4 or IPv6 literal (as opposed to a hostname).
bool isIpLiteralHost(String host) {
  if (host.contains(':')) {
    return true; // IPv6 literal.
  }
  final List<String> parts = host.split('.');
  if (parts.length != 4) {
    return false;
  }
  return parts.every((String part) {
    if (part.isEmpty || part.length > 3) {
      return false;
    }
    final int? value = int.tryParse(part);
    return value != null && value <= 255;
  });
}

/// The base addresses of [urls], most-used first (ties keep first-seen
/// order). Used to suggest the host the user's existing services already
/// live on, before anything has been saved explicitly.
List<String> rankedBaseAddresses(Iterable<String?> urls) {
  final Map<String, int> counts = <String, int>{};
  final Map<String, int> firstSeen = <String, int>{};
  int index = 0;
  for (final String? url in urls) {
    final String? base = baseAddressOf(url);
    if (base != null) {
      counts[base] = (counts[base] ?? 0) + 1;
      firstSeen.putIfAbsent(base, () => index);
    }
    index++;
  }
  final List<String> bases = counts.keys.toList()
    ..sort((String a, String b) {
      final int byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0
          ? byCount
          : firstSeen[a]!.compareTo(firstSeen[b]!);
    });
  return bases;
}

String _authorityHost(String host) =>
    host.contains(':') ? '[$host]' : host;
