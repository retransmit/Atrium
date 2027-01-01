import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('aria2 JSON-RPC health', _aria2Tests);
  group('AdGuard Home anonymous health', _adguardHomeTests);
  group('Technitium DNS public health', _technitiumTests);
  group('proxy interception', _interceptionTests);
  group('Navidrome Subsonic health', _navidromeTests);
  group('Gluetun VPN health', _gluetunTests);
  group('Unraid GraphQL health', () {
    test('a query that actually ran is online', () {
      expect(
        interpretServiceHealthResponse(
          ServiceKind.unraid,
          200,
          <String, dynamic>{
            'data': <String, dynamic>{'__typename': 'Query'},
          },
        ),
        Health.ok,
      );
    });

    test('a refused key is a warning even though it answers 200', () {
      // The reason this case exists: GraphQL reports auth failures in the
      // body, so status alone would call a bad key healthy.
      expect(
        interpretServiceHealthResponse(
          ServiceKind.unraid,
          200,
          <String, dynamic>{
            'errors': <dynamic>[
              <String, dynamic>{'message': 'Unauthorized'},
            ],
          },
        ),
        Health.warning,
      );
    });

    test('a proxy or web page answering 200 is a warning, not online', () {
      for (final Object? body in <Object?>[
        '<html>Sign in</html>',
        <String, dynamic>{'data': <String, dynamic>{}},
        null,
      ]) {
        expect(
          interpretServiceHealthResponse(ServiceKind.unraid, 200, body),
          Health.warning,
          reason: 'body: $body',
        );
      }
    });
  });

  test('Digarr is online only when it names the account', () {
    for (final (Object? body, Health health) in <(Object?, Health)>[
      (<String, dynamic>{'id': 1, 'username': 'iris'}, Health.ok),
      (<String, dynamic>{'error': 'Bad gateway'}, Health.warning),
      (<String, dynamic>{}, Health.warning),
      (null, Health.warning),
    ]) {
      expect(
        interpretServiceHealthResponse(ServiceKind.digarr, 200, body),
        health,
        reason: 'body: $body',
      );
    }
  });

  group('Speedtest Tracker authenticated health', () {
    test('recognizable results JSON is online', () {
      expect(
        interpretServiceHealthResponse(
          ServiceKind.speedtestTracker,
          200,
          <String, dynamic>{'data': <dynamic>[], 'meta': <String, dynamic>{}},
        ),
        Health.ok,
      );
    });

    test('HTML and malformed successful responses are warnings', () {
      for (final Object? body in <Object?>[
        '<html>Sign in</html>',
        <String, dynamic>{'message': 'Login required'},
        null,
      ]) {
        expect(
          interpretServiceHealthResponse(
            ServiceKind.speedtestTracker,
            200,
            body,
          ),
          Health.warning,
        );
      }
    });

    test('reachable API errors and redirects are warnings', () {
      for (final int status in <int>[301, 401, 403, 404, 422, 503]) {
        expect(
          interpretServiceHealthResponse(
            ServiceKind.speedtestTracker,
            status,
            'potentially sensitive response body',
          ),
          Health.warning,
        );
      }
    });

    test('MySpeed 200 is ok, 401/403 auth error is warning', () {
      expect(
        interpretServiceHealthResponse(
          ServiceKind.myspeed,
          200,
          <dynamic>[],
        ),
        Health.ok,
      );
      expect(
        interpretServiceHealthResponse(
          ServiceKind.myspeed,
          401,
          <String, dynamic>{'message': 'Please provide the correct password in the header'},
        ),
        Health.warning,
      );
      expect(
        interpretServiceHealthResponse(
          ServiceKind.myspeed,
          403,
          <String, dynamic>{'message': 'Forbidden'},
        ),
        Health.warning,
      );
    });
  });
}

// ---

/// A forward-auth proxy answering instead of the service.
///
/// Reproduced against real Authelia behind nginx: an unauthenticated probe is
/// redirected to the login portal, the client follows it, and the portal
/// answers 200 with text/html. Every health endpoint here speaks JSON or
/// XML-RPC, so a page is proof the service never saw the request.
void _interceptionTests() {
  const String html = 'text/html; charset=utf-8';
  const String json = 'application/json';

  test('a 200 page is not a healthy service', () {
    expect(
      interpretServiceHealthResponse(
        ServiceKind.sonarr, 200, '<!--SPDX--><!DOCTYPE html>',
        contentType: html,
      ),
      Health.warning,
    );
  });

  test('it applies to the public-endpoint services too', () {
    expect(
      interpretServiceHealthResponse(
        ServiceKind.jellyfin, 200, '<html>', contentType: html,
      ),
      Health.warning,
    );
  });

  test('and to the ones judged only on reachability', () {
    // qBittorrent is called healthy on any answer at all, which would happily
    // accept a login portal.
    expect(
      interpretServiceHealthResponse(
        ServiceKind.qbittorrent, 200, '<html>', contentType: html,
      ),
      Health.warning,
    );
  });

  test('a real json answer is still healthy', () {
    expect(
      interpretServiceHealthResponse(
        ServiceKind.sonarr, 200, <String, dynamic>{'version': '4.0'},
        contentType: json,
      ),
      Health.ok,
    );
  });

  test('transmission answering 409 with a page is left alone', () {
    // Its own conflict response is markup and means the daemon is up. Only
    // 2xx is treated as an interception for exactly this reason.
    expect(
      interpretServiceHealthResponse(
        ServiceKind.transmission, 409, '<h1>409: Conflict</h1>',
        contentType: html,
      ),
      Health.ok,
    );
  });

  test('rtorrent answering 502 with a page is left alone', () {
    expect(
      interpretServiceHealthResponse(
        ServiceKind.rtorrent, 502, '<html>502</html>', contentType: html,
      ),
      Health.warning,
    );
  });

  test('rtorrent xml-rpc is not mistaken for a page', () {
    // XML-RPC opens with a tag too, which is why this reads the content type
    // rather than sniffing the body.
    expect(
      interpretServiceHealthResponse(
        ServiceKind.rtorrent, 200,
        '<?xml version="1.0"?><methodResponse></methodResponse>',
        contentType: 'text/xml',
      ),
      Health.ok,
    );
  });

  test('no content type at all changes nothing', () {
    expect(
      interpretServiceHealthResponse(ServiceKind.sonarr, 200, <String, dynamic>{}),
      Health.ok,
    );
  });
}

/// Subsonic reports every error inside a 200, so the envelope is the only
/// thing that separates a working server from a rejected password.
///
/// The bodies below are real responses from Navidrome 0.64.0, captured while
/// reviewing the service: the app used to call all three of them Online.
void _navidromeTests() {
  Map<String, dynamic> envelope(Map<String, dynamic> extra) =>
      <String, dynamic>{
        'subsonic-response': <String, dynamic>{
          'version': '1.16.1',
          'type': 'navidrome',
          'serverVersion': '0.64.0',
          'openSubsonic': true,
          ...extra,
        },
      };

  test('a signed request that succeeded is online', () {
    expect(
      interpretServiceHealthResponse(
        ServiceKind.navidrome,
        200,
        envelope(<String, dynamic>{'status': 'ok'}),
      ),
      Health.ok,
    );
  });

  test('a rejected password is a warning, not online', () {
    expect(
      interpretServiceHealthResponse(
        ServiceKind.navidrome,
        200,
        envelope(<String, dynamic>{
          'status': 'failed',
          'error': <String, dynamic>{
            'code': 40,
            'message': 'Wrong username or password',
          },
        }),
      ),
      Health.warning,
    );
  });

  test('an unauthenticated probe is a warning, not online', () {
    // What the probe itself used to send before the interceptor learned to
    // sign Subsonic requests.
    expect(
      interpretServiceHealthResponse(
        ServiceKind.navidrome,
        200,
        envelope(<String, dynamic>{
          'status': 'failed',
          'error': <String, dynamic>{
            'code': 10,
            'message': "missing parameter: 'u'",
          },
        }),
      ),
      Health.warning,
    );
  });

  test('some other server answering json on that url is a warning', () {
    for (final Object? body in <Object?>[
      <String, dynamic>{'hello': 'world'},
      <String, dynamic>{'subsonic-response': 'not an object'},
      'plain text',
      null,
    ]) {
      expect(
        interpretServiceHealthResponse(ServiceKind.navidrome, 200, body),
        Health.warning,
        reason: 'body $body should not read as a healthy Navidrome',
      );
    }
  });

  test('an unreachable host is still offline', () {
    expect(
      interpretServiceHealthResponse(ServiceKind.navidrome, 0, null),
      Health.error,
    );
  });
}

/// Gluetun's control server answers 200 whether or not its tunnel is up, so
/// the VPN status in the body is the only thing that separates a working VPN
/// from a stopped one. The app used to call both Online.
void _gluetunTests() {
  // What Gluetun actually sends: JSON labelled text/plain, which Dio leaves
  // as a string. Checked against a live Gluetun.
  const String plain = 'text/plain; charset=utf-8';

  Health gluetun(
    int status,
    Object? body, {
    bool connectionOnly = false,
  }) =>
      interpretServiceHealthResponse(
        ServiceKind.gluetun,
        status,
        body,
        contentType: plain,
        connectionOnly: connectionOnly,
      );

  test('a running VPN is online', () {
    expect(gluetun(200, '{"status":"running"}'), Health.ok);
    // And once decoded, should something in between relabel it as JSON.
    expect(gluetun(200, <String, dynamic>{'status': 'running'}), Health.ok);
  });

  test('a VPN that is not running is a warning, not online', () {
    for (final String vpn in <String>['stopped', 'crashed', 'starting']) {
      expect(gluetun(200, '{"status":"$vpn"}'), Health.warning, reason: vpn);
    }
  });

  test('a connection test is not failed by a stopped VPN', () {
    // The URL and the key are fine; the tunnel being down is not something
    // Test connection is asking about.
    expect(
      gluetun(200, '{"status":"stopped"}', connectionOnly: true),
      Health.ok,
    );
  });

  test('something other than Gluetun answering 200 is a warning', () {
    for (final Object? body in <Object?>[
      'plain text',
      '{"hello":"world"}',
      '{"status":7}',
      null,
    ]) {
      for (final bool connectionOnly in <bool>[false, true]) {
        expect(
          gluetun(200, body, connectionOnly: connectionOnly),
          Health.warning,
          reason: 'body $body, connectionOnly $connectionOnly',
        );
      }
    }
  });

  test('a refused key is a warning and no answer is offline', () {
    expect(gluetun(401, 'Unauthorized'), Health.warning);
    expect(gluetun(0, null), Health.error);
  });
}

/// aria2 answers over JSON-RPC, so the probe reads the envelope rather than
/// trusting the status alone.
void _aria2Tests() {
  Health health(int status, {Object? data, String? contentType}) =>
      interpretServiceHealthResponse(
        ServiceKind.aria2,
        status,
        data,
        contentType: contentType,
      );

  test('a version answer is online', () {
    expect(
      health(
        200,
        data: <String, dynamic>{
          'id': 'atrium',
          'jsonrpc': '2.0',
          'result': <String, dynamic>{'version': '1.37.0'},
        },
      ),
      Health.ok,
    );
  });

  test('the answer is read as text too, since the probe asks for plain', () {
    // The probe posts with `ResponseType.plain`, so the body arrives as the
    // string aria2 sent.
    expect(
      health(
        200,
        data: '{"id":"atrium","jsonrpc":"2.0",'
            '"result":{"version":"1.37.0"}}',
        contentType: 'application/json-rpc',
      ),
      Health.ok,
    );
  });

  test('a refused secret is a warning, not a broken server', () {
    // aria2 answers a wrong secret with HTTP 400 and an `error` envelope.
    expect(health(400), Health.warning);
    expect(health(401), Health.warning);
    expect(health(500), Health.warning);
  });

  test('a 200 that is not aria2 is a warning', () {
    for (final Object? body in <Object?>[
      <String, dynamic>{'hello': 'world'},
      '{"hello":"world"}',
      'not json at all',
      null,
    ]) {
      expect(health(200, data: body), Health.warning, reason: 'body: $body');
    }
  });

  test('a web page where the RPC endpoint should be is a warning', () {
    expect(
      health(200, data: '<html>Sign in</html>', contentType: 'text/html'),
      Health.warning,
    );
  });

  test('no answer at all is offline', () {
    expect(health(0), Health.error);
  });
}

/// AdGuard Home is probed with no credentials, so the answer a healthy,
/// password-protected server gives is a bare 401.
void _adguardHomeTests() {
  Health health(int status, {Object? data, String? contentType}) =>
      interpretServiceHealthResponse(
        ServiceKind.adguardHome,
        status,
        data,
        contentType: contentType,
      );

  test('it is the only kind probed without credentials', () {
    for (final ServiceKind kind in ServiceKind.values) {
      expect(
        probesAnonymously(kind),
        kind == ServiceKind.adguardHome,
        reason: kind.name,
      );
    }
  });

  test('a protected server refusing the probe is online', () {
    expect(health(401), Health.ok);
    expect(health(403), Health.ok);
  });

  test('a server with no users answering the probe is online', () {
    expect(
      health(
        200,
        data: <String, dynamic>{'version': 'v0.107.79', 'running': true},
        contentType: 'application/json',
      ),
      Health.ok,
    );
  });

  test('anything else that answers is a warning', () {
    // Some other server on that address, or AdGuard Home in trouble.
    expect(health(404), Health.warning);
    expect(health(500), Health.warning);
    expect(health(502), Health.warning);
  });

  test('a web page where the API should be is a warning', () {
    expect(
      health(200, data: '<html>Sign in</html>', contentType: 'text/html'),
      Health.warning,
    );
  });

  test('no answer at all is offline', () {
    expect(health(0), Health.error);
  });
}

void _technitiumTests() {
  Health health(int status, {Object? data, String? contentType}) =>
      interpretServiceHealthResponse(
        ServiceKind.technitium,
        status,
        data,
        contentType: contentType,
      );

  test('status 200 with ok status envelope is online', () {
    expect(
      health(
        200,
        data: <String, dynamic>{'status': 'ok'},
        contentType: 'application/json',
      ),
      Health.ok,
    );
    expect(
      health(
        200,
        data: '{"status":"ok"}',
        contentType: 'application/json',
      ),
      Health.ok,
    );
  });

  test('status 200 with non-ok status or bad envelope is warning', () {
    expect(
      health(200, data: <String, dynamic>{'status': 'error'}),
      Health.warning,
    );
    expect(
      health(200, data: <String, dynamic>{'hello': 'world'}),
      Health.warning,
    );
    expect(
      health(200, data: 'not json at all'),
      Health.warning,
    );
    expect(health(200), Health.warning);
  });

  test('status 200 with HTML interception is warning', () {
    expect(
      health(200, data: '<html>Login</html>', contentType: 'text/html'),
      Health.warning,
    );
  });

  test('non-200 responses are error', () {
    expect(health(401), Health.error);
    expect(health(404), Health.error);
    expect(health(500), Health.error);
    expect(health(0), Health.error);
  });
}
