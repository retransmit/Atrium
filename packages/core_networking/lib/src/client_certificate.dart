import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_models/core_models.dart';
import 'package:core_storage/core_storage.dart';
import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// Why an imported client certificate could not be used.
enum ClientCertificateError {
  /// The file was empty.
  empty,

  /// The password is wrong, or the file is not PKCS#12. The TLS library does
  /// not tell these apart reliably, so they share one message.
  wrongPasswordOrFormat,
}

/// Thrown by [ClientCertificate.validate].
class ClientCertificateException implements Exception {
  const ClientCertificateException(this.error);

  final ClientCertificateError error;

  @override
  String toString() => 'ClientCertificateException($error)';
}

/// A PKCS#12 client certificate for servers that require mutual TLS (for
/// example Cloudflare's mTLS rules).
///
/// Holds the file and its password so a [SecurityContext] can be rebuilt on
/// demand. Never put this in profile JSON, logs or error text.
@immutable
class ClientCertificate {
  const ClientCertificate._({
    required this.bytes,
    required this.password,
    required this.fileName,
    required this.importedAt,
  });

  /// Opens [bytes] with [password] to prove they work, then returns the
  /// certificate. Throws [ClientCertificateException] when they don't.
  static ClientCertificate validate({
    required Uint8List bytes,
    required String password,
    required String fileName,
    DateTime? now,
  }) {
    if (bytes.isEmpty) {
      throw const ClientCertificateException(ClientCertificateError.empty);
    }
    final ClientCertificate cert = ClientCertificate._(
      bytes: bytes,
      password: password,
      fileName: fileName,
      importedAt: now ?? DateTime.now(),
    );
    try {
      cert.context();
    } on Object catch (e) {
      // TlsException for a wrong password or a non-PKCS#12 file; Dart throws
      // ArgumentError for a password it can't pass to the TLS library at all
      // (over 1023 bytes).
      if (e is! TlsException && e is! ArgumentError) rethrow;
      throw const ClientCertificateException(
        ClientCertificateError.wrongPasswordOrFormat,
      );
    }
    return cert;
  }

  final Uint8List bytes;
  final String password;
  final String fileName;
  final DateTime importedAt;

  /// A context that presents this certificate. Uses the platform's trusted
  /// roots unless [withTrustedRoots] is false.
  SecurityContext context({bool withTrustedRoots = true}) =>
      SecurityContext(withTrustedRoots: withTrustedRoots)
        ..useCertificateChainBytes(bytes, password: password)
        ..usePrivateKeyBytes(bytes, password: password);

  @override
  String toString() =>
      'ClientCertificate(fileName: $fileName, importedAt: $importedAt)';
}

/// The certificate the app currently presents, if any.
///
/// A static registry like [SelfSignedCertTrust]: the HTTP override, the Dio
/// factory and the connection resolver read it without a Riverpod scope,
/// which the home-screen widget's background job does not have.
abstract final class ClientCertificateTrust {
  static ClientCertificate? _current;
  static int _revision = 0;

  /// The loaded certificate, or null.
  static ClientCertificate? get current => _current;

  /// Goes up on every [set], so long-lived clients (artwork, the self-built
  /// service clients) can tell their cached connection is out of date.
  static int get revision => _revision;

  /// Replaces the loaded certificate. Pass null to stop presenting one.
  static void set(ClientCertificate? certificate) {
    _current = certificate;
    _revision++;
  }

  static Set<String> _hosts = const <String>{};

  /// Records the addresses (scheme, host and port) of instances that opted
  /// in, so clients that serve several hosts (artwork) present the
  /// certificate only to those.
  static void updateHosts(Iterable<Instance> instances) {
    final Set<String> hosts = <String>{};
    for (final Instance instance in instances) {
      if (!instance.useClientCertificate) continue;
      for (final String raw in <String>[
        instance.localUrl,
        instance.externalUrl,
      ]) {
        final String? origin = _origin(raw.trim());
        if (origin != null) hosts.add(origin);
      }
    }
    _hosts = hosts;
  }

  /// Whether a request to [url] should present the loaded certificate.
  static bool presentsTo(String url) {
    if (_current == null) return false;
    final String? origin = _origin(url);
    return origin != null && _hosts.contains(origin);
  }

  // Scheme, host and port: another port or plain http on the same host can
  // be a different service, so it does not get the certificate.
  static String? _origin(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) return null;
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}:${uri.port}';
  }

  /// A short, stable id for the loaded certificate ('none' without one), so
  /// state learned under one certificate is not reused under another.
  static String get fingerprint {
    final ClientCertificate? cert = _current;
    if (cert == null) return 'none';
    return sha256.convert(cert.bytes).toString().substring(0, 16);
  }
}

/// Keeps the client certificate in secure storage.
class ClientCertificateStore {
  ClientCertificateStore(this._storage);

  final AtriumSecureStorage _storage;

  /// One key holding everything, so a write cut short can never pair one
  /// file with another file's password.
  static const String _key = 'clientCert';

  /// The saved certificate, or null when none is saved or it no longer
  /// opens.
  Future<ClientCertificate?> load() async {
    final String? raw = await _storage.read(_key);
    if (raw == null) return null;
    try {
      final Map<String, dynamic> json =
          jsonDecode(raw) as Map<String, dynamic>;
      return ClientCertificate.validate(
        bytes: base64Decode(json['bytes'] as String),
        password: json['password'] as String,
        fileName: json['fileName'] as String,
        now: DateTime.parse(json['importedAt'] as String),
      );
    } on Object {
      return null;
    }
  }

  Future<void> save(ClientCertificate certificate) => _storage.write(
        _key,
        jsonEncode(<String, String>{
          'bytes': base64Encode(certificate.bytes),
          'password': certificate.password,
          'fileName': certificate.fileName,
          'importedAt': certificate.importedAt.toUtc().toIso8601String(),
        }),
      );

  Future<void> remove() => _storage.delete(_key);
}
