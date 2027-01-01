import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:service_digarr/service_digarr.dart';

import 'fake_digarr.dart';

void main() {
  late FakeDigarr server;
  late DigarrApi api;

  void serve(Object? body, {int status = 200}) {
    server = FakeDigarr((RequestOptions _) => (status, body));
    api = DigarrApi(server.dio);
  }

  const DigarrRecommendation artist = DigarrRecommendation(
    id: 7,
    artistName: 'Vela Station',
    score: 0.94,
  );
  const DigarrRecommendation album = DigarrRecommendation(
    id: 8,
    artistName: 'Glass Harbor Trio',
    score: 0.91,
    isAlbum: true,
    albumTitle: 'Glass Harbor',
  );

  Map<String, dynamic> answer(
    String status, {
    Map<String, dynamic> actions = const <String, dynamic>{},
    List<String> errors = const <String>[],
    List<String> warnings = const <String>[],
  }) =>
      <String, dynamic>{
        'status': status,
        'targetActions': actions,
        'targetSummary': <String, dynamic>{
          'failures': <Map<String, dynamic>>[
            for (final String error in errors)
              <String, dynamic>{
                'id': 'lidarr-1',
                'name': 'Lidarr',
                'error': error,
              },
          ],
          'warnings': warnings,
        },
      };

  group('pending recommendations', () {
    test('asks for pending ones by score and reads artist and album', () async {
      serve(<String, dynamic>{
        'items': <Map<String, dynamic>>[
          recommendation(
            7,
            name: 'Vela Station',
            score: 0.944,
            genres: <Object?>['dream pop', ' ', null, 'shoegaze'],
            imageUrl: 'https://img.example.test/vela.jpg',
          ),
          recommendation(
            8,
            name: 'Glass Harbor Trio',
            kind: 'album',
            albumTitle: 'Glass Harbor',
          ),
        ],
        'total': 12,
      });

      final DigarrRecommendationPage page =
          await api.getPending(limit: 2, offset: 4);

      final RequestOptions request = server.requests.single;
      expect(request.method, 'GET');
      expect(request.uri.path, '/api/v1/recommendations');
      expect(request.uri.queryParameters, <String, String>{
        'status': 'pending',
        'sort': 'score_desc',
        'limit': '2',
        'offset': '4',
      });
      expect(page.total, 12);
      final DigarrRecommendation first = page.items.first;
      expect(first.title, 'Vela Station');
      expect(first.isAlbum, isFalse);
      expect(first.scorePercent, 94);
      expect(first.genres, <String>['dream pop', 'shoegaze']);
      expect(first.imageUrl, 'https://img.example.test/vela.jpg');
      final DigarrRecommendation second = page.items.last;
      expect(second.title, 'Glass Harbor');
      expect(second.isAlbum, isTrue);
      expect(second.artistName, 'Glass Harbor Trio');
      expect(second.genres, isEmpty);
      expect(second.imageUrl, isNull);
    });

    test('an album without its id is the artist Digarr would add', () async {
      serve(<String, dynamic>{
        'items': <Map<String, dynamic>>[
          recommendation(
            1,
            name: 'Vela Station',
            kind: 'album',
            albumTitle: 'Old Title',
            albumId: null,
          ),
        ],
        'total': 1,
      });
      final DigarrRecommendation item = (await api.getPending()).items.single;
      expect(item.isAlbum, isFalse);
      expect(item.title, 'Vela Station');
    });

    test('takes only a web address for artwork', () async {
      for (final String url in <String>['', '/art/1.jpg', 'file:///etc/hosts']) {
        serve(<String, dynamic>{
          'items': <Map<String, dynamic>>[recommendation(1, imageUrl: url)],
          'total': 1,
        });
        expect((await api.getPending()).items.single.imageUrl, isNull);
      }
    });

    test('counts them from the total, reading one item', () async {
      serve(<String, dynamic>{
        'items': <Map<String, dynamic>>[recommendation(1)],
        'total': 57,
      });
      expect(await api.getPendingCount(), 57);
      expect(server.requests.single.uri.queryParameters['limit'], '1');
    });

    test('an answer that is not Digarr\'s is an error, not an empty list',
        () async {
      for (final Object? body in <Object?>[
        '<html>Sign in</html>',
        <String, dynamic>{'ok': true},
      ]) {
        serve(body);
        await expectLater(
          api.getPending(),
          throwsA(isA<DigarrException>()),
          reason: 'body: $body',
        );
      }
    });
  });

  group('approve', () {
    test('sends only the decision, and waits longer than usual', () async {
      serve(answer('added_to_lidarr'));
      await api.approve(7);
      final RequestOptions request = server.requests.single;
      expect(request.method, 'PATCH');
      expect(request.uri.path, '/api/v1/recommendations/7');
      expect(request.data, <String, dynamic>{'status': 'approved'});
      expect(request.receiveTimeout, DigarrApi.approvalTimeout);
    });

    const Map<String, dynamic> sent = <String, dynamic>{
      'lidarr-1': <String, dynamic>{'status': 'added'},
    };
    final List<
        (
          String,
          DigarrRecommendation,
          Map<String, dynamic>,
          DigarrApprovalStatus,
          String,
        )> cases = <(
      String,
      DigarrRecommendation,
      Map<String, dynamic>,
      DigarrApprovalStatus,
      String,
    )>[
      (
        'an added artist says nothing is monitored',
        artist,
        answer('added_to_lidarr', actions: sent),
        DigarrApprovalStatus.added,
        'Vela Station was added to Lidarr. Approving does not monitor any '
            'albums.',
      ),
      (
        'an added album is named, not its artist',
        album,
        answer('added_to_lidarr', actions: sent),
        DigarrApprovalStatus.added,
        'Glass Harbor was added to Lidarr.',
      ),
      (
        'a warning beside a success is kept',
        album,
        answer(
          'added_to_lidarr',
          actions: sent,
          warnings: <String>['Search did not start'],
        ),
        DigarrApprovalStatus.added,
        'Glass Harbor was added to Lidarr. Search did not start',
      ),
      (
        'an account without a target learns nothing was added',
        artist,
        answer('approved'),
        DigarrApprovalStatus.approved,
        'Vela Station was approved, but nothing was added: your Digarr '
            'account has no download target.',
      ),
      (
        'another target took it',
        artist,
        answer('approved', actions: sent),
        DigarrApprovalStatus.approved,
        'Vela Station was approved and sent on.',
      ),
      (
        'Lidarr is down and Digarr retries',
        artist,
        answer('waiting', actions: sent),
        DigarrApprovalStatus.waiting,
        'Lidarr could not take Vela Station right now. Digarr keeps retrying '
            'for 24 hours.',
      ),
      (
        'Lidarr refused, in its own words',
        artist,
        answer(
          'add_failed',
          actions: sent,
          errors: <String>[
            'HTTP 400 from http://lidarr.test/api/v1/artist: [{"propertyName":'
                ' "Path", "errorMessage": "Path is already configured"}]',
          ],
        ),
        DigarrApprovalStatus.failed,
        'Vela Station could not be added. Lidarr: Path is already configured',
      ),
      (
        'a proxy\'s page is cut down to its status',
        artist,
        answer(
          'add_failed',
          actions: sent,
          errors: <String>['HTTP 502 from http://lidarr.test/: <html>'],
        ),
        DigarrApprovalStatus.failed,
        'Vela Station could not be added. Lidarr: HTTP 502',
      ),
      (
        'Digarr\'s own note beside a status is kept',
        artist,
        answer(
          'add_failed',
          actions: sent,
          errors: <String>[
            'HTTP 302 from http://lidarr.test/: Redirect blocked: /login',
            'HTTP 200 from http://lidarr.test/: Invalid JSON: <html>',
          ],
        ),
        DigarrApprovalStatus.failed,
        'Vela Station could not be added. Lidarr: HTTP 302, Redirect '
            'blocked: /login. Lidarr: HTTP 200, Invalid JSON',
      ),
      (
        'an album without a target fails',
        album,
        answer('add_failed'),
        DigarrApprovalStatus.failed,
        'Glass Harbor could not be added: your Digarr account has no '
            'download target for it.',
      ),
      (
        'an account that needs approval files a request',
        artist,
        <String, dynamic>{'status': 'requested', 'requestId': 3},
        DigarrApprovalStatus.requested,
        'Vela Station was sent to an admin for approval.',
      ),
    ];
    for (final (
          String name,
          DigarrRecommendation item,
          Map<String, dynamic> body,
          DigarrApprovalStatus status,
          String words,
        ) in cases) {
      test(name, () async {
        serve(body, status: status == DigarrApprovalStatus.requested ? 202 : 200);
        final DigarrApproval approval = await api.approve(item.id);
        expect(approval.status, status);
        expect(approval.describe(item), words);
      });
    }

    test('an outcome it does not know is unclear, not a success', () async {
      for (final Map<String, dynamic> body in <Map<String, dynamic>>[
        answer('something_new'),
        <String, dynamic>{'ok': false},
      ]) {
        serve(body);
        await expectLater(
          api.approve(7),
          throwsA(isA<DigarrApprovalUnclear>()),
        );
      }
    });
  });

  test('only an unanswered approval is one Digarr may still be working on',
      () async {
    for (final (DioExceptionType type, Matcher expected)
        in <(DioExceptionType, Matcher)>[
      (DioExceptionType.receiveTimeout, isA<DigarrApprovalUnclear>()),
      (DioExceptionType.connectionTimeout, isA<NetworkTimeoutException>()),
      (DioExceptionType.sendTimeout, isA<NetworkTimeoutException>()),
    ]) {
      api = DigarrApi(
        FakeDigarr(
          (RequestOptions r) =>
              throw DioException(requestOptions: r, type: type),
        ).dio,
      );
      await expectLater(api.approve(7), throwsA(expected), reason: '$type');
    }
  });

  test('a proxy that stops waiting leaves the outcome unclear', () async {
    serve('<html>Gateway timeout</html>', status: 504);
    await expectLater(api.approve(7), throwsA(isA<DigarrApprovalUnclear>()));
  });

  test('an approval whose success cannot be read is unclear', () async {
    for (final Object? body in <Object?>['<html>Sign in</html>', '', null]) {
      serve(body);
      await expectLater(
        api.approve(7),
        throwsA(isA<DigarrApprovalUnclear>()),
        reason: 'body: $body',
      );
    }
    api = DigarrApi(
      FakeDigarr(
        (RequestOptions r) => throw DioException(
          requestOptions: r,
          error: const FormatException('Unexpected end of input'),
        ),
      ).dio,
    );
    await expectLater(api.approve(7), throwsA(isA<DigarrApprovalUnclear>()));
  });

  test('reject sends only the decision', () async {
    serve(<String, dynamic>{'id': 7, 'status': 'rejected'});
    await api.reject(7);
    expect(server.requests.single.method, 'PATCH');
    expect(
      server.requests.single.data,
      <String, dynamic>{'status': 'rejected'},
    );
  });

  group('refusals', () {
    for (final (int status, String type, String? detail, String words)
        in <(int, String, String?, String)>[
      (401, 'not-authenticated', null, 'It may have expired or been revoked'),
      (403, 'token-read-only', null, 'This API token is read-only'),
      (409, 'approval-request-limit', 'Too many open requests', 'Too many open'),
      (404, 'recommendation-not-found', null, 'The title'),
    ]) {
      test('$status $type', () async {
        serve(
          <String, dynamic>{
            'type': '/problems/$type',
            'title': 'The title',
            'status': status,
            'detail': ?detail,
          },
          status: status,
        );
        await expectLater(
          api.approve(7),
          throwsA(
            isA<DigarrException>()
                .having((DigarrException e) => e.status, 'status', status)
                .having(
                  (DigarrException e) => e.message,
                  'message',
                  contains(words),
                ),
          ),
        );
      });
    }

    test('a proxy\'s error page stays a network error', () async {
      serve('<html>Bad gateway</html>', status: 502);
      await expectLater(api.approve(7), throwsA(isA<NetworkException>()));
    });
  });

  group('scan', () {
    test('reads idle, running and queued', () async {
      serve(<String, dynamic>{'running': false, 'queuePosition': 0});
      expect((await api.getScanStatus()).active, isFalse);

      serve(<String, dynamic>{
        'running': true,
        'stage': 'scoring',
        'message': 'Scoring artists',
      });
      final DigarrScanStatus running = await api.getScanStatus();
      expect(running.active, isTrue);
      expect(running.queued, isFalse);
      expect(running.message, 'Scoring artists');

      serve(<String, dynamic>{'running': false, 'queuePosition': 2});
      expect((await api.getScanStatus()).queued, isTrue);
    });

    test('starting one tells started, queued and already active apart',
        () async {
      for (final (String status, DigarrScanStart start)
          in <(String, DigarrScanStart)>[
        ('started', DigarrScanStart.started),
        ('queued', DigarrScanStart.queued),
        ('duplicate', DigarrScanStart.alreadyActive),
      ]) {
        serve(<String, dynamic>{'status': status}, status: 202);
        expect(await api.startScan(), start);
        expect(server.requests.single.method, 'POST');
        expect(server.requests.single.uri.path, '/api/v1/pipeline/run');
      }
    });

    test('an answer without a known status confirms no start', () async {
      for (final Map<String, dynamic> body in <Map<String, dynamic>>[
        <String, dynamic>{'ok': false},
        <String, dynamic>{'status': 'something_new'},
      ]) {
        serve(body);
        expect(await api.startScan(), DigarrScanStart.unconfirmed);
      }
    });
  });
}
