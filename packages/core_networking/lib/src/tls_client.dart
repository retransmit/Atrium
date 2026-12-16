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
  // dart:io follows redirects on the same connection, so a redirect to
  // another host would carry the certificate there. Follow them here
  // instead, and only within the same host.
  if (presentClientCertificate && dio.options.followRedirects) {
    dio.options.followRedirects = false;
    dio.interceptors.add(SameHostRedirectInterceptor(dio));
  }
}

/// Follows redirects for a client that presents the client certificate,
/// refusing any that leave the original scheme, host and port.
class SameHostRedirectInterceptor extends Interceptor {
  SameHostRedirectInterceptor(this._dio);

  final Dio _dio;

  static const int maxRedirects = 5;
  static const String _hopsKey = 'atrium.redirectHops';

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final Response<dynamic>? response = err.response;
    final int status = response?.statusCode ?? 0;
    final String? location = response?.headers.value('location');
    if (status < 300 || status >= 400 || location == null) {
      return handler.next(err);
    }
    final RequestOptions from = err.requestOptions;
    final Uri target = from.uri.resolve(location);
    final int hops = (from.extra[_hopsKey] as int? ?? 0) + 1;
    if (!_sameOrigin(from.uri, target) || hops > maxRedirects) {
      return handler.reject(
        DioException(
          requestOptions: from,
          response: response,
          type: DioExceptionType.badResponse,
          message: hops > maxRedirects
              ? 'Too many redirects'
              : 'Redirect to another host refused: the client certificate '
                  'is only presented to this instance',
        ),
      );
    }
    final bool toGet = status == 303 ||
        ((status == 301 || status == 302) && from.method != 'HEAD');
    try {
      final Response<dynamic> next = await _dio.fetch<dynamic>(
        from.copyWith(
          path: target.toString(),
          baseUrl: '',
          queryParameters: <String, dynamic>{},
          method: toGet ? 'GET' : from.method,
          data: toGet ? null : from.data,
          extra: <String, dynamic>{...from.extra, _hopsKey: hops},
        ),
      );
      handler.resolve(next);
    } on DioException catch (e) {
      handler.reject(e);
    }
  }

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;
}
