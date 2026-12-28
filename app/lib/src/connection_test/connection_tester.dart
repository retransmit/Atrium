import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:service_adguard_home/service_adguard_home.dart';
import 'package:service_beszel/service_beszel.dart';
import 'package:service_bookorbit/service_bookorbit.dart';
import 'package:service_emby/service_emby.dart';
import 'package:service_jellyfin/service_jellyfin.dart';
import 'package:service_navidrome/service_navidrome.dart';
import 'package:service_plex/service_plex.dart';
import 'package:service_qbittorrent/service_qbittorrent.dart';
import 'package:service_rtorrent/service_rtorrent.dart';
import 'package:service_seerr/service_seerr.dart';
import 'package:service_technitium/service_technitium.dart';

import 'connection_test_result.dart';

/// How the Aurral half of a Navidrome connection test went.
enum _AurralKeyVerdict {
  /// The key was accepted.
  ok,

  /// The key was rejected.
  rejected,

  /// The Aurral surface did not answer.
  unreachable,
}

/// Tests one URL of a not-yet-saved [Instance] and reports whether it is
/// reachable and whether its credentials are valid.
///
/// The URL under test is chosen by forcing [UrlMode]: `forceLocal` tests the
/// LAN URL, `forceExternal` tests the WAN URL. The form calls this once per
/// filled-in URL.
///
/// Key and token services (the *arr family, Tautulli, SABnzbd, Glances,
/// Speedtest) are verified by [HealthProbe], whose authed endpoints already
/// return 401/403 on a bad key. The session services log in for real, since
/// that is the only way to check their credentials: Jellyfin and Emby each
/// expose `login()`, and Plex is verified against its token-gated
/// `getLibraries()`. qBittorrent logs in for cookie auth, but an API key is
/// stateless (Authorization: Bearer) and cannot use the login endpoint, so it
/// is verified against an authed endpoint instead. Beszel logs in through
/// PocketBase's auth-with-password: its `api/health` endpoint is public (a
/// lightweight probe would pass with any password), so it must attempt the real
/// login, where a rejected email or password comes back as HTTP 400.
///
/// Seerr is asked who it is talking to. Its status endpoint answers anyone, so
/// it proves neither an API key nor a sign-in; `auth/me` needs either, and
/// a sign-in instance signs in for it first.
///
/// BookOrbit is asked the same way: its health endpoint is public, and its
/// login is rate-limited, so the test signs in once and reads `auth/me`.
///
/// AdGuard Home is asked once, signed. Its health probe carries no password,
/// because AdGuard Home locks an address out after a few wrong ones, so the
/// probe proves nothing about the credentials.
class ConnectionTester {
  ConnectionTester(this._ref, {DateTime Function()? now})
      : _now = now ?? DateTime.now;

  final Ref _ref;

  /// The clock. Tests hand in their own.
  final DateTime Function() _now;

  /// How long a refused AdGuard Home sign-in is remembered.
  static const Duration _adguardHomeRefusalMemory = Duration(seconds: 30);

  /// The AdGuard Home candidate whose sign-in was last refused, and when.
  ///
  /// The form tests the local address and then the external one. AdGuard
  /// Home counts every wrong password towards a lockout, so the second
  /// address must not send what the first was just refused with. Anything
  /// changed on the form makes a different candidate, and that is tried.
  Instance? _adguardHomeRefused;
  DateTime? _adguardHomeRefusedAt;

  Future<ConnectionTestResult> test({
    required Instance candidate,
    required UrlMode url,
  }) =>
      // The form's own "Use proxy" switch and external URL, not the saved
      // ones, decide what goes through the proxy during the test.
      ProxyRouting.whileTesting(candidate, () => _test(candidate, url));

  Future<ConnectionTestResult> _test(Instance candidate, UrlMode url) async {
    final Instance forced = candidate.copyWith(urlMode: url);
    switch (forced.kind) {
      case ServiceKind.qbittorrent:
        return _verify(() async {
          final QbittorrentClient client =
              await _ref.read(qbittorrentClientProvider(forced).future);
          // qBit 5.2+ API keys are stateless (Authorization: Bearer) and cannot
          // use the cookie login endpoint, so an empty-credential login() would
          // always report the key as rejected. Verify it against an authed
          // endpoint instead; a bad key 403s there just the same.
          if (forced.auth is InstanceAuthApiKey) {
            await client.getTransferInfo();
          } else {
            await client.login();
          }
        });
      case ServiceKind.jellyfin:
        return _verify(() async {
          final JellyfinClient client =
              await _ref.read(jellyfinClientProvider(forced).future);
          await client.login();
        });
      case ServiceKind.emby:
        return _verify(() async {
          final EmbyClient client =
              await _ref.read(embyClientProvider(forced).future);
          await client.login();
        });
      case ServiceKind.plex:
        return _verify(() async {
          final PlexApi api = await _ref.read(plexApiProvider(forced).future);
          await api.getLibraries();
        });
      case ServiceKind.beszel:
        return _verify(() async {
          // `api/health` is public, so a probe can't tell a good password from a
          // bad one; log in against PocketBase for real and let a rejection (a
          // 400 from auth-with-password) surface as an auth failure.
          final Dio dio = await _ref.read(dioFactoryProvider).create(forced);
          try {
            await verifyBeszelConnection(dio, forced.auth);
          } finally {
            dio.close(force: true);
          }
        });
      case ServiceKind.adguardHome:
        return _testAdguardHome(candidate, forced);
      case ServiceKind.slskd:
        return _testSlskd(forced);
      case ServiceKind.seerr:
        return _testSeerr(forced);
      case ServiceKind.bookorbit:
        return _testBookOrbit(forced);
      case ServiceKind.rtorrent:
        return _testRtorrent(forced);
      case ServiceKind.technitium:
        return _testTechnitium(forced);
      case ServiceKind.navidrome || ServiceKind.aurral:
        return _testNavidrome(forced);
      default:
        final HealthProbe probe =
            HealthProbe(dioFactory: _ref.read(dioFactoryProvider));
        // Only whether the URL and credentials work. A problem the service
        // reports about itself, such as a stopped Gluetun VPN, is not a
        // failed connection and would otherwise read as a rejected key.
        return connectionResultFromHealth(
          await probe.check(forced, connectionOnly: true),
        );
    }
  }

  /// One signed request, unless this exact [candidate] was refused a moment
  /// ago. [forced] is the candidate pinned to the address under test.
  Future<ConnectionTestResult> _testAdguardHome(
    Instance candidate,
    Instance forced,
  ) async {
    final DateTime? refusedAt = _adguardHomeRefusedAt;
    if (candidate == _adguardHomeRefused &&
        refusedAt != null &&
        _now().difference(refusedAt) < _adguardHomeRefusalMemory) {
      return const ConnectionTestResult(
        ConnectionOutcome.authFailed,
        'Not tried, because this sign-in was refused a moment ago',
      );
    }
    Dio? dio;
    try {
      dio = await _ref.read(dioFactoryProvider).create(forced);
      await AdguardHomeApi(dio, AdguardHomeSession()).getStatus();
      return const ConnectionTestResult(
        ConnectionOutcome.connected,
        'Connected',
      );
    } on AdguardHomeSignInRefused {
      if (!adguardHomeHasCredentials(candidate)) {
        // No username or password went out, so the server counted nothing:
        // there is no lockout to warn about, and nothing to hold back from
        // the next address.
        return const ConnectionTestResult(
          ConnectionOutcome.authFailed,
          'This AdGuard Home asks for a sign-in. Enter its username and '
          'password',
        );
      }
      _adguardHomeRefused = candidate;
      _adguardHomeRefusedAt = _now();
      return const ConnectionTestResult(
        ConnectionOutcome.authFailed,
        'Sign-in refused. By default AdGuard Home blocks an address for 15 '
        'minutes after five wrong tries',
      );
    } on Object catch (error) {
      if (error is AdguardHomeUnexpectedAnswer ||
          error is AdguardHomeRequestRefused ||
          error is NetworkNotFoundException) {
        // Something answered, but not AdGuard Home's API: another server, a
        // proxy's sign-in page, or a wrong base path.
        return const ConnectionTestResult(
          ConnectionOutcome.authFailed,
          'Reachable, but AdGuard Home did not answer at this address',
        );
      }
      return connectionResultFromError(error);
    } finally {
      dio?.close(force: true);
    }
  }

  /// Verifies a slskd candidate.
  ///
  /// slskd allows anonymous access when SLSKD_NO_AUTH=true, in which case
  /// GET /api/v0/application answers 200 without authentication. If
  /// authentication is enabled, an API key (SLSKD_API_KEY) is required.
  Future<ConnectionTestResult> _testSlskd(Instance forced) async {
    Dio? dio;
    try {
      dio = await _ref.read(dioFactoryProvider).create(forced);
      final String key = switch (forced.auth) {
        InstanceAuthApiKey(:final String apiKey) => apiKey.trim(),
        _ => '',
      };

      final Response<dynamic> response =
          await dio.get<dynamic>('api/v0/application');
      // A forward-auth login portal answers 200 with a web page. The API
      // always answers with a JSON object, so anything else did not reach it.
      final String contentType =
          response.headers.value(Headers.contentTypeHeader)?.toLowerCase() ??
              '';
      if (contentType.contains('text/html') || response.data is! Map) {
        return connectionResultFromHealth(Health.warning);
      }
      if (response.statusCode == 200) {
        return ConnectionTestResult(
          ConnectionOutcome.connected,
          key.isEmpty ? 'Connected (no auth required)' : 'Connected',
        );
      }
      return const ConnectionTestResult(
        ConnectionOutcome.unreachable,
        'slskd did not answer successfully',
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 401 ||
          error.response?.statusCode == 403) {
        final String key = switch (forced.auth) {
          InstanceAuthApiKey(:final String apiKey) => apiKey.trim(),
          _ => '',
        };
        if (key.isEmpty) {
          return const ConnectionTestResult(
            ConnectionOutcome.authFailed,
            'Authentication required: this slskd server has authentication '
            'enabled. Configure SLSKD_API_KEY (or in slskd.yml) and enter it here.',
          );
        }
        return const ConnectionTestResult(
          ConnectionOutcome.authFailed,
          'Authentication failed. Verify the API key matches SLSKD_API_KEY or '
          'slskd.yml, and ensure your client IP is allowed by its CIDR rules.',
        );
      }
      return connectionResultFromError(error);
    } on Object catch (error) {
      return connectionResultFromError(error);
    } finally {
      dio?.close(force: true);
    }
  }

  /// Verifies an rTorrent candidate, and looks for its XML-RPC nearby when
  /// the address answers with something else.
  ///
  /// People mostly have the ruTorrent page to hand, and on a seedbox rTorrent
  /// is only reachable through ruTorrent's httprpc plugin beneath it. That
  /// page answers fine, so without looking further the test could only say
  /// the check did not pass.
  Future<ConnectionTestResult> _testRtorrent(Instance forced) async {
    switch (await _rtorrentAnswer(forced)) {
      case RtorrentEndpointAnswer.xmlRpc:
        return const ConnectionTestResult(
          ConnectionOutcome.connected,
          'Connected',
        );
      case RtorrentEndpointAnswer.refused:
        return const ConnectionTestResult(
          ConnectionOutcome.authFailed,
          'Reachable, but the credentials were rejected',
        );
      case RtorrentEndpointAnswer.unreachable:
        return const ConnectionTestResult(
          ConnectionOutcome.unreachable,
          'Could not reach the server',
        );
      case RtorrentEndpointAnswer.notXmlRpc:
        break;
    }
    final bool external = forced.urlMode == UrlMode.forceExternal;
    final String url = external ? forced.externalUrl : forced.localUrl;
    for (final String path in rtorrentEndpointGuesses) {
      final String? guess = rtorrentGuessUrl(url, path);
      if (guess == null) {
        break;
      }
      final Instance there = external
          ? forced.copyWith(externalUrl: guess)
          : forced.copyWith(localUrl: guess);
      if (await _rtorrentAnswer(there) == RtorrentEndpointAnswer.xmlRpc) {
        return ConnectionTestResult(
          ConnectionOutcome.authFailed,
          'Reachable, but rTorrent is not at this address. It answers at '
          '$guess',
          suggestedUrl: guess,
        );
      }
    }
    return const ConnectionTestResult(
      ConnectionOutcome.authFailed,
      'Reachable, but rTorrent did not answer here. Behind ruTorrent, as on '
      'most seedboxes, the address ends in /plugins/httprpc/action.php. '
      'Otherwise rTorrent is usually at /RPC2 or on port 8000',
    );
  }

  Future<RtorrentEndpointAnswer> _rtorrentAnswer(Instance instance) async {
    Dio? dio;
    try {
      dio = await _ref.read(dioFactoryProvider).create(instance);
      return await checkRtorrentEndpoint(dio);
    } on Object {
      return RtorrentEndpointAnswer.unreachable;
    } finally {
      dio?.close(force: true);
    }
  }

  Future<ConnectionTestResult> _testSeerr(Instance forced) async {
    Dio? dio;
    try {
      dio = await createSeerrDio(_ref.read(dioFactoryProvider), forced);
      final SeerrUser me = await SeerrApi(dio).me();
      if (SeerrSignIn.fromAuth(forced.auth) == null) {
        return const ConnectionTestResult(
          ConnectionOutcome.connected,
          'Connected',
        );
      }
      final String name =
          me.displayName.isNotEmpty ? me.displayName : me.username;
      return ConnectionTestResult(
        ConnectionOutcome.connected,
        name.isEmpty ? 'Signed in' : 'Signed in as $name',
      );
    } on NetworkAuthException catch (e) {
      // The sign-in's own reason, such as a wrong password or a sign-in
      // method switched off in Seerr, says more than a generic refusal.
      return SeerrSignIn.fromAuth(forced.auth) == null
          ? connectionResultFromError(e)
          : ConnectionTestResult(ConnectionOutcome.authFailed, e.message);
    } on Object catch (error) {
      return connectionResultFromError(error);
    } finally {
      dio?.close(force: true);
    }
  }

  Future<ConnectionTestResult> _testBookOrbit(Instance forced) async {
    Dio? dio;
    try {
      // A candidate's credentials must not publish for artwork: the test
      // may never be saved, and the artwork lookup is keyed by base URL, so
      // a published token would ride cover fetches for whatever instance
      // already lives at that base.
      dio = await createBookOrbitDio(
        _ref.read(dioFactoryProvider),
        forced,
        publishArtwork: false,
      );
      final BookOrbitUser me = await BookOrbitApi(dio).me();
      if (BookOrbitSignIn.fromAuth(forced.auth) == null) {
        return const ConnectionTestResult(
          ConnectionOutcome.connected,
          'Connected',
        );
      }
      final String name =
          me.displayName.isNotEmpty ? me.displayName : me.username;
      return ConnectionTestResult(
        ConnectionOutcome.connected,
        name.isEmpty ? 'Signed in' : 'Signed in as $name',
      );
    } on NetworkAuthException catch (e) {
      // The sign-in's own reason - a wrong password, usually - says more
      // than a generic refusal.
      return BookOrbitSignIn.fromAuth(forced.auth) == null
          ? connectionResultFromError(e)
          : ConnectionTestResult(ConnectionOutcome.authFailed, e.message);
    } on DioException catch (e) {
      // BookOrbit refuses with a DioException, not the shared auth
      // exception: a wrong password or key is an auth failure carrying the
      // server's own reason, not an unreachable server.
      final int? status = e.response?.statusCode;
      if (status == 401 || status == 403 || status == 429) {
        return ConnectionTestResult(
          ConnectionOutcome.authFailed,
          bookorbitErrorReason(e),
        );
      }
      return connectionResultFromError(e);
    } on Object catch (error) {
      return connectionResultFromError(error);
    } finally {
      dio?.close(force: true);
    }
  }

  Future<ConnectionTestResult> _testTechnitium(Instance forced) async {
    Dio? dio;
    try {
      dio = await _ref.read(dioFactoryProvider).create(forced);
      final TechnitiumApi api = TechnitiumApi(dio);
      await api.getSettings();
      return const ConnectionTestResult(
        ConnectionOutcome.connected,
        'Connected',
      );
    } on TechnitiumAuthException catch (e) {
      return ConnectionTestResult(
        ConnectionOutcome.authFailed,
        e.message.isNotEmpty ? e.message : 'Invalid API key',
      );
    } on Object catch (error) {
      if (error is TechnitiumUnexpectedAnswer ||
          error is NetworkNotFoundException) {
        return const ConnectionTestResult(
          ConnectionOutcome.unreachable,
          'Reachable, but Technitium DNS did not answer at this address',
        );
      }
      return connectionResultFromError(error);
    } finally {
      dio?.close(force: true);
    }
  }

  /// Verifies a Navidrome-family candidate.
  ///
  /// An Aurral app instance is driven by its API key alone, so the key is the
  /// credential the test leads with and the Subsonic u/p pair is optional -
  /// probed only when one is present, so a key-only instance is not sent on a
  /// doomed probe. A plain Navidrome server, with or without a key for its
  /// Requests tab, still leads with Subsonic, its library protocol; with a key
  /// present both halves are reported together so a wrong Subsonic password
  /// and a wrong Aurral key are told apart.
  Future<ConnectionTestResult> _testNavidrome(Instance forced) async {
    final HealthProbe probe =
        HealthProbe(dioFactory: _ref.read(dioFactoryProvider));
    final String aurralKey = aurralApiKey(forced).trim();

    if (forced.kind == ServiceKind.aurral && aurralKey.isNotEmpty) {
      return _testAurralNative(forced, probe, aurralKey);
    }

    final Health subsonic = await probe.check(forced, connectionOnly: true);
    if (aurralKey.isEmpty) {
      // A plain Navidrome server: the Subsonic probe is the whole test.
      return connectionResultFromHealth(subsonic);
    }

    final ConnectionTestResult subsonicResult =
        connectionResultFromHealth(subsonic);
    if (subsonicResult.outcome != ConnectionOutcome.connected) {
      // The server is unreachable or refused the Subsonic login; the Aurral
      // half cannot redeem that, so surface the Subsonic verdict.
      return subsonicResult;
    }

    return switch (await _verifyAurralKey(forced, aurralKey)) {
      _AurralKeyVerdict.ok => const ConnectionTestResult(
          ConnectionOutcome.connected,
          'Connected — Subsonic and Aurral API key both OK',
        ),
      _AurralKeyVerdict.rejected => const ConnectionTestResult(
          ConnectionOutcome.authFailed,
          'Subsonic connected, but Aurral rejected the API key',
        ),
      _AurralKeyVerdict.unreachable => const ConnectionTestResult(
          ConnectionOutcome.unreachable,
          'Subsonic connected, but the Aurral API did not answer',
        ),
    };
  }

  /// The Aurral app's own test: the API key is the credential, verified
  /// against the native API. Subsonic is probed only when a u/p pair is
  /// present, and never gates the verdict - the key alone connects.
  Future<ConnectionTestResult> _testAurralNative(
    Instance forced,
    HealthProbe probe,
    String aurralKey,
  ) async {
    switch (await _verifyAurralKey(forced, aurralKey)) {
      case _AurralKeyVerdict.rejected:
        return const ConnectionTestResult(
          ConnectionOutcome.authFailed,
          'Aurral rejected the API key',
        );
      case _AurralKeyVerdict.unreachable:
        return const ConnectionTestResult(
          ConnectionOutcome.unreachable,
          'The Aurral API did not answer',
        );
      case _AurralKeyVerdict.ok:
        break;
    }
    final InstanceAuth auth = forced.auth;
    final bool hasSubsonicCreds =
        auth is InstanceAuthUserPass && auth.username.trim().isNotEmpty;
    if (!hasSubsonicCreds) {
      return const ConnectionTestResult(
        ConnectionOutcome.connected,
        'Connected — Aurral API key OK',
      );
    }
    final Health subsonic = await probe.check(forced, connectionOnly: true);
    if (connectionResultFromHealth(subsonic).outcome ==
        ConnectionOutcome.connected) {
      return const ConnectionTestResult(
        ConnectionOutcome.connected,
        'Connected — Aurral API key and Subsonic both OK',
      );
    }
    return const ConnectionTestResult(
      ConnectionOutcome.connected,
      'Connected — Aurral API key OK, but Subsonic did not connect',
    );
  }

  /// Asks Aurral's private API to prove [apiKey] works. A 401 or 403 means
  /// the key was rejected; anything else that goes wrong means the Aurral
  /// surface did not answer.
  Future<_AurralKeyVerdict> _verifyAurralKey(
    Instance forced,
    String apiKey,
  ) async {
    Dio? dio;
    try {
      dio = await _ref.read(dioFactoryProvider).create(forced);
      final AurralClient client =
          AurralClient(instance: forced, dio: dio, apiKey: apiKey);
      await client.verifyApiKey();
      return _AurralKeyVerdict.ok;
    } on DioException catch (error) {
      final int? status = error.response?.statusCode;
      if (status == 401 || status == 403) {
        return _AurralKeyVerdict.rejected;
      }
      return _AurralKeyVerdict.unreachable;
    } on Object catch (_) {
      return _AurralKeyVerdict.unreachable;
    } finally {
      dio?.close(force: true);
    }
  }

  Future<ConnectionTestResult> _verify(Future<void> Function() action) async {
    try {
      await action();
      return const ConnectionTestResult(
        ConnectionOutcome.connected,
        'Connected',
      );
    } on Object catch (error) {
      return connectionResultFromError(error);
    }
  }
}

final Provider<ConnectionTester> connectionTesterProvider =
    Provider<ConnectionTester>((Ref ref) => ConnectionTester(ref));
