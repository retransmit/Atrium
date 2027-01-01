import 'dart:async';

import 'package:core_models/core_models.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:service_digarr/service_digarr.dart';

import 'fake_digarr.dart';

const Instance _instance = Instance(
  id: 'digarr-1',
  name: 'Home Digarr',
  kind: ServiceKind.digarr,
  localUrl: 'http://digarr.local',
  externalUrl: '',
  urlMode: UrlMode.auto,
  auth: InstanceAuth.apiKey(apiKey: 'token'),
);

const (int, Map<String, dynamic>) _refused = (
  200,
  <String, dynamic>{
    'status': 'add_failed',
    'targetActions': <String, dynamic>{'lidarr-1': 'failed'},
    'targetSummary': <String, dynamic>{
      'failures': <Map<String, dynamic>>[
        <String, dynamic>{'name': 'Lidarr', 'error': 'Disk full'},
      ],
    },
  },
);

const (int, Map<String, dynamic>) _readOnly = (
  403,
  <String, dynamic>{'type': '/problems/token-read-only', 'title': 'No'},
);

void main() {
  late FakeDigarrServer server;
  late ProviderContainer container;

  Future<DigarrPendingNotifier> open(int count) async {
    server = FakeDigarrServer(<Map<String, dynamic>>[
      for (int id = 1; id <= count; id++) recommendation(id),
    ]);
    container = ProviderContainer(
      overrides: <Override>[
        digarrApiProvider(_instance)
            .overrideWith((Ref ref) async => DigarrApi(server.dio)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(digarrPendingProvider(_instance), (_, _) {});
    await container.read(digarrPendingProvider(_instance).future);
    return container.read(digarrPendingProvider(_instance).notifier);
  }

  DigarrPending now() =>
      container.read(digarrPendingProvider(_instance)).requireValue;
  List<int> ids() =>
      <int>[for (final DigarrRecommendation i in now().items) i.id];

  test('loading more after a decision skips and repeats nothing', () async {
    final DigarrPendingNotifier pending = await open(120);
    expect(now().items, hasLength(50));
    expect(now().hasMore, isTrue);

    server.approvals[3] = _refused;
    await pending.approve(now().items[0]);
    await pending.reject(now().items[0]);
    await pending.approve(now().items[0]);
    await pending.loadMore();
    await pending.loadMore();

    // 1 and 2 are gone, 3 failed and stays listed.
    expect(ids(), <int>[for (int id = 3; id <= 120; id++) id]);
    expect(now().hasMore, isFalse);
  });

  test('a failed approval stays with its reason, and can be retried', () async {
    final DigarrPendingNotifier pending = await open(3);
    final DigarrRecommendation item = now().items[1];
    server.approvals[2] = _refused;

    final DigarrApproval approval = await pending.approve(item);
    expect(approval.status, DigarrApprovalStatus.failed);
    expect(ids(), contains(2));
    expect(now().failures[2], contains('Disk full'));
    expect(now().busy, isEmpty);

    // A scan ending must not take the reason away, a manual refresh may.
    await pending.refresh(keepFailures: true);
    expect(now().failures.keys, <int>[2]);

    server.approvals.remove(2);
    await pending.approve(item);
    expect(ids(), <int>[1, 3]);
    expect(now().failures, isEmpty);
  });

  test('a manual refresh drops failed ones', () async {
    final DigarrPendingNotifier pending = await open(2);
    server.approvals[1] = _refused;
    await pending.approve(now().items[0]);
    await pending.refresh();
    expect(ids(), <int>[2]);
    expect(now().failures, isEmpty);
  });

  test('a refused request leaves the item pending', () async {
    final DigarrPendingNotifier pending = await open(2);
    server.approvals[1] = _readOnly;
    await expectLater(
      pending.approve(now().items[0]),
      throwsA(isA<DigarrException>()),
    );
    expect(ids(), <int>[1, 2]);
    expect(now().busy, isEmpty);
    expect(now().failures, isEmpty);
    expect(now().refusals[1], contains('read-only'));
    expect(now().loaded, 2);

    // Like a failure, the reason outlasts a scan but not a manual refresh.
    await pending.refresh(keepFailures: true);
    expect(now().refusals.keys, <int>[1]);
    await pending.refresh();
    expect(now().refusals, isEmpty);
  });

  test('a manual refresh keeps a refusal repeated during it', () async {
    final DigarrPendingNotifier pending = await open(2);
    server.approvals[1] = _readOnly;
    Future<void> approve() => expectLater(
          pending.approve(now().items.first),
          throwsA(isA<DigarrException>()),
        );
    await approve();
    server.beforePage = () async {
      server.beforePage = null;
      await approve();
    };
    await pending.refresh();
    expect(now().refusals.keys, <int>[1]);
  });

  test('a refusal waits for a card that a scan pushed off the page', () async {
    final DigarrPendingNotifier pending = await open(1);
    server.approvals[1] = _readOnly;
    await expectLater(
      pending.approve(now().items.first),
      throwsA(isA<DigarrException>()),
    );
    server.pending = <Map<String, dynamic>>[
      for (int id = 101; id <= 150; id++) recommendation(id),
      ...server.pending,
    ];
    await pending.refresh(keepFailures: true);
    expect(ids(), isNot(contains(1)));
    await pending.loadMore();
    expect(ids(), contains(1));
    expect(now().refusals.keys, <int>[1]);
  });

  test('a failure survives a new API client', () async {
    final DigarrPendingNotifier pending = await open(3);
    server.approvals[1] = _refused;
    await pending.approve(now().items.first);

    container.invalidate(digarrApiProvider(_instance));
    await container.pump();
    await container.read(digarrPendingProvider(_instance).future);
    expect(ids(), <int>[1, 2, 3]);
    expect(now().failures[1], contains('Disk full'));
    expect(now().loaded, 2);
  });

  test('so does an approval on its way, and what becomes of it', () async {
    final DigarrPendingNotifier pending = await open(3);
    server
      ..approvals[1] = _refused
      ..hold = Completer<void>();
    final Future<DigarrApproval> approval = pending.approve(now().items.first);
    await container.pump();

    container.invalidate(digarrApiProvider(_instance));
    await container.pump();
    await container.read(digarrPendingProvider(_instance).future);
    expect(now().busy, <int>{1});

    server.hold!.complete();
    await approval;
    expect(ids(), <int>[1, 2, 3]);
    expect(now().busy, isEmpty);
    expect(now().failures.keys, <int>[1]);
  });

  test('one that is gone on the server leaves the list', () async {
    final DigarrPendingNotifier pending = await open(2);
    server.approvals[1] = (
      404,
      <String, dynamic>{
        'type': '/problems/recommendation-not-found',
        'title': 'Recommendation not found',
      },
    );
    await expectLater(
      pending.reject(now().items[0]),
      throwsA(isA<DigarrException>()),
    );
    expect(ids(), <int>[2]);
  });

  test('a refresh during an approval keeps the card, which then goes',
      () async {
    final DigarrPendingNotifier pending = await open(2);
    server.hold = Completer<void>();
    final Future<DigarrApproval> approval = pending.approve(now().items[0]);
    expect(now().busy, <int>{1});

    await pending.refresh();
    expect(ids(), <int>[1, 2]);
    expect(now().busy, <int>{1});

    server.hold!.complete();
    await approval;
    expect(ids(), <int>[2]);
    expect(now().busy, isEmpty);
  });

  test('a decision asks for the pending count again', () async {
    final DigarrPendingNotifier pending = await open(3);
    container.listen(digarrPendingCountProvider(_instance), (_, _) {});
    expect(
      await container.read(digarrPendingCountProvider(_instance).future),
      3,
    );
    await pending.reject(now().items[0]);
    expect(
      await container.read(digarrPendingCountProvider(_instance).future),
      2,
    );
  });

  test('deciding the whole first page brings the next one', () async {
    final DigarrPendingNotifier pending = await open(52);
    for (final DigarrRecommendation item in now().items) {
      await pending.reject(item);
    }
    await container.read(digarrPendingProvider(_instance).future);
    expect(ids(), <int>[51, 52]);
  });

  test('a refresh waits for the next page that is on its way', () async {
    final DigarrPendingNotifier pending = await open(52);
    final Completer<void> stalled = Completer<void>();
    final List<DigarrRecommendation> first = now().items;
    for (final DigarrRecommendation item in first.skip(1)) {
      await pending.reject(item);
    }
    server.beforePage = () {
      server.beforePage = null;
      return stalled.future;
    };
    await pending.reject(first.first);

    // Were it to overtake, the late page would undo what follows it.
    bool refreshed = false;
    final Future<void> refresh =
        pending.refresh().whenComplete(() => refreshed = true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(refreshed, isFalse);

    stalled.complete();
    await refresh;
    expect(ids(), <int>[51, 52]);
    await pending.reject(now().items.first);
    await container.pump();
    expect(ids(), <int>[52]);
  });

  for (final bool refreshFirst in <bool>[true, false]) {
    test(
        'loading more and a refresh at once lose nothing, '
        '${refreshFirst ? 'refresh' : 'loading'} first', () async {
      final DigarrPendingNotifier pending = await open(260);
      Future<void> refresh() => pending.refresh(keepFailures: true);
      server.beforePage = () async {
        server.beforePage = null;
        await (refreshFirst ? pending.loadMore() : refresh());
      };
      await (refreshFirst ? refresh() : pending.loadMore());
      expect(ids(), <int>[for (int id = 1; id <= 100; id++) id]);

      while (now().canLoadMore) {
        await pending.loadMore();
      }
      expect(ids(), <int>[for (int id = 1; id <= 200; id++) id]);
      expect(now().hasMore, isTrue);

      // Deciding one makes room for the next.
      await pending.reject(now().items.first);
      expect(now().canLoadMore, isTrue);
      await pending.loadMore();
      expect(ids(), <int>[for (int id = 2; id <= 201; id++) id]);
    });
  }

  test('loading more sees what a scan put on top meanwhile', () async {
    final DigarrPendingNotifier pending = await open(60);
    server.pending = <Map<String, dynamic>>[
      for (int id = 101; id <= 160; id++) recommendation(id),
      ...server.pending,
    ];
    await pending.loadMore();
    expect(ids(), <int>[
      for (int id = 101; id <= 160; id++) id,
      for (int id = 1; id <= 40; id++) id,
    ]);
    expect(now().hasMore, isTrue);
  });

  test('an approval with an unclear outcome skips nothing', () async {
    final DigarrPendingNotifier pending = await open(53);
    server.approvals[1] = (200, <String, dynamic>{'status': 'something_new'});
    await expectLater(
      pending.approve(now().items.first),
      throwsA(isA<DigarrApprovalUnclear>()),
    );
    // The server settled it all the same.
    await pending.loadMore();
    expect(ids(), <int>[for (int id = 2; id <= 53; id++) id]);
  });

  test('decisions during every read never bring a card back', () async {
    final DigarrPendingNotifier pending = await open(6);
    int reads = 0;
    server.beforePage = () async {
      if (reads++ < 4) await pending.reject(now().items.first);
    };
    await pending.refresh();
    expect(ids(), <int>[5, 6]);
  });

  test('a manual refresh keeps a failure that arrives during it', () async {
    final DigarrPendingNotifier pending = await open(2);
    server.approvals[1] = _refused;
    server.beforePage = () async {
      server.beforePage = null;
      await pending.approve(now().items.first);
    };
    await pending.refresh();
    expect(ids(), <int>[1, 2]);
    expect(now().failures.keys, <int>[1]);
  });

  test('a failed one put back to pending is an ordinary card again', () async {
    final DigarrPendingNotifier pending = await open(260);
    final List<Map<String, dynamic>> all = server.pending;
    server.approvals[1] = _refused;
    await pending.approve(now().items.first);
    server.pending = all;
    while (now().canLoadMore) {
      await pending.loadMore();
    }
    expect(now().failures, isEmpty);
    expect(ids(), <int>[for (int id = 1; id <= 200; id++) id]);
  });

  test('an empty page ends the list, whatever total it claims', () async {
    // Digarr counts apart from reading, and a scan can add some in between.
    final DigarrPendingNotifier pending = await open(1);
    server
      ..pending = <Map<String, dynamic>>[]
      ..total = 5;
    await pending.refresh();
    expect(now().items, isEmpty);
    expect(now().needsPage, isFalse);

    container.invalidate(digarrPendingProvider(_instance));
    await container.read(digarrPendingProvider(_instance).future);
    expect(now().needsPage, isFalse);
  });

  test('a failure survives leaving the screen, and nothing else does',
      () async {
    await open(2);
    final ProviderContainer own = ProviderContainer(
      overrides: <Override>[
        digarrApiProvider(_instance)
            .overrideWith((Ref ref) async => DigarrApi(server.dio)),
      ],
    );
    addTearDown(own.dispose);

    final ProviderSubscription<AsyncValue<DigarrPending>> screen =
        own.listen(digarrPendingProvider(_instance), (_, _) {});
    await own.read(digarrPendingProvider(_instance).future);
    final DigarrPendingNotifier left =
        own.read(digarrPendingProvider(_instance).notifier);
    server
      ..approvals[1] = _refused
      ..hold = Completer<void>();
    final Future<DigarrApproval> approval = left.approve(
      own.read(digarrPendingProvider(_instance)).requireValue.items.first,
    );
    screen.close();
    await own.pump();
    server.hold!.complete();
    await approval;
    await own.pump();

    expect(own.exists(digarrPendingProvider(_instance)), isTrue);
    expect(
      own.read(digarrPendingProvider(_instance)).requireValue.failures.keys,
      <int>[1],
    );

    await left.refresh();
    await own.pump();
    expect(own.exists(digarrPendingProvider(_instance)), isFalse);
  });

  test('leaving during a refresh is not an error', () async {
    await open(2);
    final ProviderContainer own = ProviderContainer(
      overrides: <Override>[
        digarrApiProvider(_instance)
            .overrideWith((Ref ref) async => DigarrApi(server.dio)),
      ],
    );
    final ProviderSubscription<AsyncValue<DigarrPending>> screen =
        own.listen(digarrPendingProvider(_instance), (_, _) {});
    await own.read(digarrPendingProvider(_instance).future);
    final DigarrPendingNotifier left =
        own.read(digarrPendingProvider(_instance).notifier);
    server.beforePage = () async {
      screen.close();
      await own.pump();
    };
    await left.refresh();
    own.dispose();
  });
}
