import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'client_certificate.dart';
import 'self_signed_cert_trust.dart';

/// Whether an instance's clients need a custom [HttpClient] at all.
///
/// False when the instance doesn't skip certificate checks and no client
/// certificate is loaded, so those users keep Dio's default client exactly
/// as before.
bool needsTlsHttpClient({required bool allowSelfSigned}) =>
    allowSelfSigned || ClientCertificateTrust.current != null;

/// An [HttpClient] for one instance's connections.
///
/// Presents the loaded client certificate when [presentClientCertificate]
/// is true. Otherwise it passes an explicit plain context, so
/// [AtriumHttpOverrides] doesn't add the certificate to an instance that
/// opted out. [allowSelfSigned] accepts any server certificate, as the
/// instance's "Allow self-signed certificates" switch promises.
HttpClient buildTlsHttpClient({
  required bool allowSelfSigned,
  required bool presentClientCertificate,
}) {
  final ClientCertificate? cert = ClientCertificateTrust.current;
  final SecurityContext context = presentClientCertificate && cert != null
      ? cert.context()
      : SecurityContext(withTrustedRoots: true);
  final HttpClient client = HttpClient(context: context);
  client.badCertificateCallback = allowSelfSigned
      ? (X509Certificate _, String __, int ___) => true
      : (X509Certificate _, String host, int port) =>
          SelfSignedCertTrust.allows(host: host, port: port);
  return client;
}

/// Sets up [dio]'s TLS for one instance: self-signed trust and the client
/// certificate. Leaves the adapter alone when neither applies, so users
/// without either keep Dio's default client.
void configureTlsAdapter(
  Dio dio, {
  required bool allowSelfSigned,
  required bool presentClientCertificate,
}) {
  if (!needsTlsHttpClient(allowSelfSigned: allowSelfSigned)) return;
  (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () =>
      buildTlsHttpClient(
        allowSelfSigned: allowSelfSigned,
        presentClientCertificate: presentClientCertificate,
      );
}
