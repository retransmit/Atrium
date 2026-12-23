import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_ui/core_ui.dart';
import 'package:dio/dio.dart';

/// The credentials a BookOrbit instance signs in with.
///
/// BookOrbit hands out a short-lived JWT (fifteen minutes by default) from
/// `POST /api/v1/auth/login`, and the API expects it as a Bearer header on
/// every call. An instance may instead carry a long-lived API key (the
/// `bok_` prefix), which the same Bearer header accepts verbatim - no
/// sign-in, no expiry dance, and a refusal is final. The credentials live
/// in the instance's existing auth variants, so nothing new reaches the
/// profile store.
class BookOrbitSignIn {
  const BookOrbitSignIn({required this.username, required this.password})
      : apiKey = '';

  const BookOrbitSignIn.withApiKey(this.apiKey)
      : username = '',
        password = '';

  final String username;
  final String password;

  /// The API key this sign-in rides, empty for a password sign-in.
  final String apiKey;

  bool get usesApiKey => apiKey.isNotEmpty;

  static BookOrbitSignIn? fromAuth(InstanceAuth auth) => switch (auth) {
        InstanceAuthUserPass(
          :final String username,
          :final String password,
        ) =>
          BookOrbitSignIn(username: username, password: password),
        InstanceAuthCookie(
          :final String username,
          :final String password,
        ) =>
          BookOrbitSignIn(username: username, password: password),
        InstanceAuthApiKey(:final String apiKey)
            when apiKey.trim().isNotEmpty =>
          BookOrbitSignIn.withApiKey(apiKey.trim()),
        InstanceAuthApiKey() || InstanceAuthPlex() => null,
      };
}

/// Builds the Dio a BookOrbit instance talks through.
///
/// The factory's client carries the base URL, profile headers, TLS and the
/// rate limiter; the session interceptor below adds the sign-in and the
/// Bearer header. [publishArtwork] false keeps the credentials out of the
/// shared artwork lookup: a connection test verifies a candidate without
/// publishing credentials for an instance that may never be saved.
Future<Dio> createBookOrbitDio(
  DioFactory factory,
  Instance instance, {
  bool publishArtwork = true,
}) async {
  final Dio dio = await factory.create(instance);
  attachBookOrbitSession(
    dio,
    instance.auth,
    publishArtwork: publishArtwork,
  );
  return dio;
}

/// Request `extra` key for the interceptor's own login call, which must not
/// wait on a sign-in.
const String bookorbitNoSession = 'bookorbit.session.own';

/// Gives [dio] a BookOrbit session when [auth] carries credentials.
///
/// [publishArtwork] false keeps the credentials out of the shared artwork
/// lookup ([ArtworkHeaders]), which is keyed by base URL: a token published
/// by a client that is only probing (a connection test) would outlive it and
/// ride cover fetches for whatever instance already lives at that base.
void attachBookOrbitSession(
  Dio dio,
  InstanceAuth auth, {
  bool publishArtwork = true,
}) {
  final BookOrbitSignIn? signIn = BookOrbitSignIn.fromAuth(auth);
  if (signIn == null) {
    return;
  }
  if (signIn.usesApiKey && publishArtwork) {
    // Artwork is fetched outside Dio and BookOrbit's covers refuse
    // query-parameter auth, so the image requests need the same Bearer
    // header the API calls carry. A key needs no sign-in first, so it is
    // registered here rather than after one.
    ArtworkHeaders.setSession(
      dio.options.baseUrl,
      <String, String>{'Authorization': 'Bearer ${signIn.apiKey}'},
    );
  }
  dio.interceptors.add(
    BookOrbitSessionInterceptor(
      dio: dio,
      signIn: signIn,
      publishArtwork: publishArtwork,
    ),
  );
}

/// Keeps a BookOrbit session alive for a signed-in instance.
///
/// BookOrbit answers 401 to a request whose JWT expired or was evicted (a
/// concurrent login replaces the previous session). The interceptor first
/// renews the session with the refresh credential a native sign-in handed
/// back, and signs in again only when that is impossible or refused: a
/// fresh login evicts the account's other sessions and spends the login
/// limiter. A sign-in the server refuses is remembered for the life of this
/// client: logins are rate-limited, and a polling screen retrying a wrong
/// password would only dig the hole deeper.
///
/// An API-key sign-in bypasses all of it: the key rides every request as
/// the Bearer header, and a refusal is passed through - there is no
/// sign-in to fall back on.
class BookOrbitSessionInterceptor extends Interceptor {
  BookOrbitSessionInterceptor({
    required Dio dio,
    required this.signIn,
    this.publishArtwork = true,
  }) : _dio = dio;

  final Dio _dio;
  final BookOrbitSignIn signIn;

  /// Whether a successful sign-in may publish its token for artwork.
  ///
  /// A client that only probes (a connection test) keeps false: the
  /// credentials belong to a candidate that may never be saved, and the
  /// artwork lookup is keyed by base URL, so a published token would outlive
  /// the probe and ride cover fetches for the instance already at that base.
  final bool publishArtwork;

  /// Marks the interceptor's own requests, which must not wait on a sign-in.
  static const String _ownRequest = bookorbitNoSession;

  /// Marks a request already sent again after a fresh sign-in.
  static const String _retried = 'bookorbit.session.retried';

  /// The sign-in generation a request was sent under.
  static const String _sentUnder = 'bookorbit.session.generation';

  /// Counts sign-ins. Zero means no session yet.
  int _generation = 0;
  Future<void>? _signingIn;
  String? _jwt;

  /// The refresh credential the last native sign-in handed back, null when
  /// the server did not send one.
  String? _refreshToken;

  /// One refresh shared between every request waiting on it.
  Future<bool>? _refreshing;

  /// The answer to credentials BookOrbit refused, given from then on without
  /// asking again.
  DioException? _refused;

  /// When a rate-limited sign-in lets further sign-ins through again.
  DateTime? _heldUntil;

  /// The rate-limit refusal held during [_heldUntil].
  DioException? _heldRefusal;

  /// Signs in, sharing one attempt between every request waiting on it.
  Future<void> _signIn() {
    final DioException? refused = _refused;
    if (refused != null) {
      return Future<void>.error(refused);
    }
    final DateTime? heldUntil = _heldUntil;
    final DioException? held = _heldRefusal;
    if (held != null &&
        heldUntil != null &&
        DateTime.now().isBefore(heldUntil)) {
      // The limiter is still exhausted: hand back the held refusal rather
      // than spend another doomed attempt on it.
      return Future<void>.error(held);
    }
    return _signingIn ??= _postSignIn().whenComplete(() => _signingIn = null);
  }

  Future<void> _postSignIn() async {
    try {
      final Response<dynamic> response = await _dio.post<dynamic>(
        'api/v1/auth/login',
        data: <String, dynamic>{
          'username': signIn.username,
          'password': signIn.password,
          // The native client kind is what tells BookOrbit this is an app:
          // the answer carries the refresh credential in its body (a web
          // client gets it only as a cookie, which Dio would never keep),
          // and the session is recorded as native so a later refresh of it
          // matches.
          'clientKind': 'native',
          'deviceLabel': 'Atrium',
        },
        options: Options(
          extra: <String, dynamic>{
            _ownRequest: true,
            // The shared limiter must not replay a sign-in: this session
            // starts its own hold on a 429, and every replay is one more
            // doomed attempt at an exhausted limiter.
            RateLimitInterceptor.skipKey: true,
          },
        ),
      );
      final Object? data = response.data;
      final String jwt = data is Map ? _text(data['accessToken']) : '';
      if (jwt.isEmpty) {
        throw DioException(
          requestOptions: response.requestOptions,
          type: DioExceptionType.badResponse,
          response: Response<dynamic>(
            requestOptions: response.requestOptions,
            statusCode: response.statusCode,
            data: <String, String>{
              'message': 'BookOrbit answered the sign-in without a token.',
            },
          ),
        );
      }
      _jwt = jwt;
      // A native sign-in answers with the refresh credential beside the
      // token; keep it so an expired token can renew the session instead
      // of burning another login.
      final Object? refresh = data is Map ? data['refreshToken'] : null;
      _refreshToken = refresh is String && refresh.isNotEmpty ? refresh : null;
      _generation++;
      // Artwork is fetched outside Dio, and BookOrbit's covers refuse
      // query-parameter auth, so the image requests need the same Bearer
      // header the API calls carry.
      if (publishArtwork) {
        ArtworkHeaders.setSession(
          _dio.options.baseUrl,
          <String, String>{'Authorization': 'Bearer $_jwt'},
        );
      }
    } on DioException catch (e) {
      final int? status = e.response?.statusCode;
      // A rate limit (429) is held for a minute: the limiter clears on its
      // own, and every polling request burning another doomed attempt only
      // digs the hole deeper.
      if (status == 429) {
        _heldRefusal = _rateLimitFailure(e);
        _heldUntil = DateTime.now().add(const Duration(minutes: 1));
        throw _heldRefusal!;
      }
      // Only the credentials being refused sticks. A server problem can
      // clear up by itself.
      if (status == 401 || status == 403) {
        _refused = _signInFailure(e);
      }
      throw _signInFailure(e);
    }
  }

  /// Renews the session with the refresh credential, without a new login.
  ///
  /// A full sign-in evicts the account's other sessions and spends the
  /// login limiter; a refresh renews the same session and answers with the
  /// next credential pair. Returns false when there is nothing to refresh
  /// with or the server refuses it - the caller then falls back to signing
  /// in again.
  Future<bool> _refresh() async {
    final String? token = _refreshToken;
    if (token == null || token.isEmpty) {
      return false;
    }
    // The generation this refresh started under: a sign-in that
    // completes while the refresh is in flight supersedes it, and the
    // server may have evicted the older pair when that sign-in landed.
    final int startedUnder = _generation;
    try {
      final Response<dynamic> response = await _dio.post<dynamic>(
        'api/v1/auth/refresh',
        data: <String, dynamic>{'refreshToken': token},
        options: Options(
          extra: <String, dynamic>{
            _ownRequest: true,
            // A refused refresh must not hold the limiter for sign-ins:
            // the fallback sign-in below is the one that counts.
            RateLimitInterceptor.skipKey: true,
          },
        ),
      );
      final Object? data = response.data;
      final String jwt = data is Map ? _text(data['accessToken']) : '';
      if (jwt.isEmpty) {
        return false;
      }
      if (_generation != startedUnder) {
        // A newer sign-in completed while this refresh was in flight.
        // Its state is the most recent accepted one; the pair this
        // refresh carries may already be refused.
        return false;
      }
      _jwt = jwt;
      // Refresh rotates the credential: keep whatever the answer carries.
      final Object? next = data is Map ? data['refreshToken'] : null;
      if (next is String && next.isNotEmpty) {
        _refreshToken = next;
      }
      _generation++;
      if (publishArtwork) {
        ArtworkHeaders.setSession(
          _dio.options.baseUrl,
          <String, String>{'Authorization': 'Bearer $_jwt'},
        );
      }
      return true;
    } on DioException {
      return false;
    }
  }

  /// [_refresh] shared between every request that hits an expired token.
  Future<bool> _refreshShared() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  /// Rewrites a rate-limited sign-in as the hold it is.
  DioException _rateLimitFailure(DioException e) {
    return DioException(
      requestOptions: e.requestOptions,
      type: DioExceptionType.badResponse,
      response: Response<dynamic>(
        requestOptions: e.requestOptions,
        statusCode: 429,
        data: <String, String>{
          'message': 'BookOrbit is rate-limiting sign-ins. Wait a minute '
              'or two, then try again.',
        },
      ),
    );
  }

  /// Rewrites a failed sign-in as the refusal it is.
  DioException _signInFailure(DioException e) {
    final int? status = e.response?.statusCode;
    if (status == null || (status != 401 && status != 403)) {
      return e;
    }
    final String? reason = _reason(e.response?.data);
    final String message = reason == null
        ? 'BookOrbit rejected the sign-in. Check the username and password.'
        : 'BookOrbit refused the sign-in: $reason';
    return DioException(
      requestOptions: e.requestOptions,
      type: DioExceptionType.badResponse,
      response: Response<dynamic>(
        requestOptions: e.requestOptions,
        statusCode: 401,
        data: <String, String>{'message': message},
      ),
    );
  }

  /// Rewrites a refusal of the API key as what it is.
  DioException _keyRefusal(DioException e) {
    final String? reason = _reason(e.response?.data);
    final String message = reason == null
        ? 'BookOrbit rejected the API key. It may be wrong, revoked, or '
            'expired.'
        : 'BookOrbit refused the API key: $reason';
    return DioException(
      requestOptions: e.requestOptions,
      type: DioExceptionType.badResponse,
      response: Response<dynamic>(
        requestOptions: e.requestOptions,
        statusCode: e.response?.statusCode ?? 401,
        data: <String, String>{'message': message},
      ),
    );
  }

  static String _text(Object? value) =>
      value is String ? value : (value?.toString() ?? '');

  /// Pulls the server's own reason out of a refusal body, which NestJS sends
  /// as a string or a list of validation messages.
  static String? _reason(Object? data) {
    if (data is Map) {
      final Object? message = data['message'] ?? data['error'];
      if (message is String && message.isNotEmpty) {
        return message;
      }
      if (message is List) {
        final String joined = message.whereType<String>().join(', ').trim();
        if (joined.isNotEmpty) {
          return joined;
        }
      }
    }
    return null;
  }

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (options.extra[_ownRequest] == true) {
      handler.next(options);
      return;
    }
    if (signIn.usesApiKey) {
      // The key is the credential: no sign-in to wait on, nothing to
      // refresh. BookOrbit tells keys from session tokens by the bok_
      // prefix, so the same Bearer header carries both.
      options.headers['Authorization'] = 'Bearer ${signIn.apiKey}';
      handler.next(options);
      return;
    }
    if (_jwt == null) {
      try {
        await _signIn();
      } on DioException catch (e) {
        handler.reject(e, true);
        return;
      }
    }
    options.headers['Authorization'] = 'Bearer $_jwt';
    options.extra[_sentUnder] = _generation;
    handler.next(options);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final RequestOptions options = err.requestOptions;
    final int? status = err.response?.statusCode;
    if (signIn.usesApiKey) {
      // A key is accepted or it is not; there is no fresh sign-in to
      // fetch. Rewrite the refusal so it says which credential failed.
      if (status == 401 || status == 403) {
        handler.next(_keyRefusal(err));
        return;
      }
      handler.next(err);
      return;
    }
    if (status != 401 ||
        options.extra[_ownRequest] == true ||
        options.extra[_retried] == true) {
      handler.next(err);
      return;
    }
    try {
      final Object? sentUnder = options.extra[_sentUnder];
      if (sentUnder != _generation) {
        // Another request already signed in since this one left, so the
        // current token is newer than the one that failed. Resend under it
        // without burning another login.
        options.extra[_retried] = true;
        options.headers['Authorization'] = 'Bearer $_jwt';
        handler.resolve(await _dio.fetch<dynamic>(options));
        return;
      }
      // The current token was refused. Prefer renewing it: a refresh keeps
      // the same session, while a fresh sign-in evicts the account's other
      // sessions and spends the login limiter. Fall back to signing in
      // only when there is no refresh credential or it is refused too -
      // and only while no other request has signed in meanwhile, so a
      // second waiting request retries under the first one's fresh session
      // instead of running a login of its own.
      final int refreshedUnder = _generation;
      if (!await _refreshShared() && _generation == refreshedUnder) {
        await _signIn();
      }
      options.extra[_retried] = true;
      options.headers['Authorization'] = 'Bearer $_jwt';
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (e) {
      handler.next(e);
    }
  }
}
