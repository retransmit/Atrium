/// The scheme, host and port of [url], as `scheme://host:port` with the
/// scheme and host lowercased and the default port filled in. Null when
/// [url] has no host.
///
/// Another port or plain http on the same host can be a different service,
/// so anything keyed on an address compares all three.
String? urlOrigin(String url) {
  final Uri? uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return null;
  return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}:${uri.port}';
}
