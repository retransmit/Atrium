import 'dart:typed_data';

import 'package:core_networking/core_networking.dart';
import 'package:core_storage/core_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where the client certificate is kept. Overridden in tests.
final Provider<ClientCertificateStore> clientCertificateStoreProvider =
    Provider<ClientCertificateStore>(
  (Ref ref) => ClientCertificateStore(AtriumSecureStorage()),
);

/// The client certificate the app presents for mutual TLS, or null.
///
/// Mirrors [ClientCertificateTrust], which the networking code reads, and
/// rebuilds the Dio clients when it changes so instances pick it up at once.
final NotifierProvider<ClientCertificateController, ClientCertificate?>
    clientCertificateProvider =
    NotifierProvider<ClientCertificateController, ClientCertificate?>(
  ClientCertificateController.new,
);

class ClientCertificateController extends Notifier<ClientCertificate?> {
  @override
  ClientCertificate? build() => ClientCertificateTrust.current;

  /// Checks and saves a new certificate. Throws
  /// [ClientCertificateException] and keeps the current one when the file or
  /// password doesn't work.
  Future<void> import({
    required Uint8List bytes,
    required String password,
    required String fileName,
  }) async {
    final ClientCertificate cert = ClientCertificate.validate(
      bytes: bytes,
      password: password,
      fileName: fileName,
    );
    await ref.read(clientCertificateStoreProvider).save(cert);
    _apply(cert);
  }

  Future<void> remove() async {
    await ref.read(clientCertificateStoreProvider).remove();
    _apply(null);
  }

  void _apply(ClientCertificate? cert) {
    ClientCertificateTrust.set(cert);
    state = cert;
    // Rebuilds the Dio factory and the self-built service clients, so their
    // cached connections pick up the change without a restart.
    ref.read(clientCertificateRevisionProvider.notifier).state++;
  }
}

/// Loads the saved certificate at startup. Any storage failure means no
/// certificate rather than a failed launch.
Future<ClientCertificate?> loadClientCertificate(
  ClientCertificateStore store,
) async {
  try {
    return await store.load();
  } on Object {
    return null;
  }
}
