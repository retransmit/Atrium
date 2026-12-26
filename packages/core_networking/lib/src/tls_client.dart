import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

import 'client_certificate.dart';
import 'proxy_client.dart';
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
  final BadCertificateCheck check = allowSelfSigned
      ? (X509Certificate _, String __, int ___) => true
      : (X509Certificate _, String host, int port) =>
          SelfSignedCertTrust.allows(host: host, port: port);
  client.badCertificateCallback = check;
  installProxyRouting(client, context: context, onBadCertificate: check);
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
  if (presentClientCertificate) {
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
  static const String _followKey = 'atrium.followSameHost';

  // Requests that want redirects followed get them followed here, not by
  // dart:io. A request that turned redirects off keeps the 3xx: it handles
  // redirects itself.
  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (options.followRedirects) {
      options
        ..followRedirects = false
        ..extra[_followKey] = true;
    }
    handler.next(options);
  }

  // Callers that accept every status (sign-in, health checks) get the
  // redirect as a normal response, so it is followed here too.
  @override
  Future<void> onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) async {
    if (!_wantsFollow(response.requestOptions) || !_isRedirect(response)) {
      return handler.next(response);
    }
    final Object outcome = await _follow(response.requestOptions, response);
    if (outcome is Response<dynamic>) return handler.resolve(outcome);
    handler.reject(outcome as DioException);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final Response<dynamic>? response = err.response;
    if (response == null ||
        !_wantsFollow(err.requestOptions) ||
        !_isRedirect(response)) {
      return handler.next(err);
    }
    final Object outcome = await _follow(err.requestOptions, response);
    if (outcome is Response<dynamic>) return handler.resolve(outcome);
    handler.reject(outcome as DioException);
  }

  static bool _wantsFollow(RequestOptions options) =>
      options.extra[_followKey] == true;

  static bool _isRedirect(Response<dynamic> response) {
    final int status = response.statusCode ?? 0;
    return status >= 300 &&
        status < 400 &&
        (response.headers['location']?.isNotEmpty ?? false);
  }

  /// Returns the final [Response], or the [DioException] to reject with.
  /// Never throws, so the handler always completes.
  Future<Object> _follow(
    RequestOptions from,
    Response<dynamic> response,
  ) async {
    DioException fail(String message) => DioException(
          requestOptions: from,
          response: response,
          type: DioExceptionType.badResponse,
          message: message,
        );
    try {
      final int status = response.statusCode ?? 0;
      final List<String> locations =
          response.headers['location'] ?? const <String>[];
      // dart:io folds repeated headers into one "a, b" value; a real
      // Location never contains whitespace.
      if (locations.length != 1 || locations.single.contains(RegExp(r'\s'))) {
        return fail('Redirect with more than one Location header');
      }
      final Uri target;
      try {
        target = from.uri.resolve(locations.single);
      } on FormatException {
        return fail('Redirect with an unreadable Location header');
      }
      final int hops = (from.extra[_hopsKey] as int? ?? 0) + 1;
      if (hops > maxRedirects) return fail('Too many redirects');
      if (!_sameOrigin(from.uri, target)) {
        return fail(
          'Redirect to another host refused: the client certificate '
          'is only presented to this instance',
        );
      }
      // As browsers and dart:io do: 303 becomes a GET (HEAD stays HEAD),
      // and 301/302 only turn a POST into a GET. PUT and DELETE keep their
      // method and body, so a redirected delete still deletes.
      final String method = from.method.toUpperCase();
      final bool toGet = (status == 303 && method != 'HEAD') ||
          ((status == 301 || status == 302) && method == 'POST');
      final RequestOptions next = from.copyWith(
        path: target.toString(),
        baseUrl: '',
        queryParameters: <String, dynamic>{},
        method: toGet ? 'GET' : from.method,
        extra: <String, dynamic>{...from.extra, _hopsKey: hops},
      );
      if (toGet) {
        // copyWith(data: null) keeps the old body, so clear it by hand: a
        // sign-in POST must not resend its credentials with the GET.
        next.data = null;
        next.headers.remove(Headers.contentTypeHeader);
        next.headers.remove(Headers.contentLengthHeader);
      } else if (from.data is FormData) {
        // A sent FormData can't be sent again.
        next.data = (from.data as FormData).clone();
      }
      return await _dio.fetch<dynamic>(next);
    } on DioException catch (e) {
      return e;
    } on Object catch (e) {
      return fail('Redirect failed: $e');
    }
  }

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host == b.host && a.port == b.port;
}
