import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter_test/flutter_test.dart';

/// Artwork keeps one HTTP connection for the whole session. Importing or
/// removing a client certificate has to swap it, or posters behind mutual
/// TLS stay broken (or keep presenting a removed certificate) until a
/// restart.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => ClientCertificateTrust.set(null));

  test('the artwork connection is replaced when the certificate changes', () {
    final CertificateAwareFileService service = CertificateAwareFileService();
    final Object first = service.debugInner;
    expect(identical(service.debugInner, first), isTrue);

    ClientCertificateTrust.set(null);

    expect(identical(service.debugInner, first), isFalse);
  });

  test('images use that service', () {
    expect(
      atriumImageCacheManager.config.fileService,
      isA<CertificateAwareFileService>(),
    );
  });
}
