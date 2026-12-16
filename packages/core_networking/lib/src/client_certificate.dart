import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_storage/core_storage.dart';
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
    } on TlsException {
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

  /// The loaded certificate, or null.
  static ClientCertificate? get current => _current;

  /// Replaces the loaded certificate. Pass null to stop presenting one.
  static void set(ClientCertificate? certificate) => _current = certificate;
}

/// Keeps the client certificate in secure storage.
class ClientCertificateStore {
  ClientCertificateStore(this._storage);

  final AtriumSecureStorage _storage;

  static const String _bytesKey = 'clientCert:bytes';
  static const String _passwordKey = 'clientCert:password';
  static const String _fileNameKey = 'clientCert:fileName';
  static const String _importedAtKey = 'clientCert:importedAt';

  /// The saved certificate, or null when none is saved or it no longer
  /// opens.
  Future<ClientCertificate?> load() async {
    final String? bytes = await _storage.read(_bytesKey);
    final String? password = await _storage.read(_passwordKey);
    final String? fileName = await _storage.read(_fileNameKey);
    final String? importedAt = await _storage.read(_importedAtKey);
    if (bytes == null ||
        password == null ||
        fileName == null ||
        importedAt == null) {
      return null;
    }
    try {
      return ClientCertificate.validate(
        bytes: base64Decode(bytes),
        password: password,
        fileName: fileName,
        now: DateTime.parse(importedAt),
      );
    } on Object {
      return null;
    }
  }

  Future<void> save(ClientCertificate certificate) async {
    await _storage.write(_bytesKey, base64Encode(certificate.bytes));
    await _storage.write(_passwordKey, certificate.password);
    await _storage.write(_fileNameKey, certificate.fileName);
    await _storage.write(
      _importedAtKey,
      certificate.importedAt.toUtc().toIso8601String(),
    );
  }

  Future<void> remove() async {
    await _storage.delete(_bytesKey);
    await _storage.delete(_passwordKey);
    await _storage.delete(_fileNameKey);
    await _storage.delete(_importedAtKey);
  }
}
