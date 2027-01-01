import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:atrium/src/screens/service_detail_screen.dart';
import 'package:core_models/core_models.dart';
import 'package:core_networking/core_networking.dart';
import 'package:core_profile/core_profile.dart';
import 'package:core_router/core_router.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Instance _account(String name) => Instance(
      id: name,
      name: name,
      kind: ServiceKind.digarr,
      localUrl: 'http://digarr.test',
      externalUrl: '',
      urlMode: UrlMode.forceLocal,
      auth: InstanceAuth.apiKey(apiKey: name),
    );

/// The route keeps its page from one instance to the next, and an approval
/// can take a minute, so its answer can arrive on another account's screen.
void main() {
  testWidgets('an answer for one account does not show on another\'s screen',
      (WidgetTester tester) async {
    final Instance mine = _account('mine');
    final Instance theirs = _account('theirs');
    final Completer<void> approval = Completer<void>();
    final GoRouter router = GoRouter(
      initialLocation: AtriumRoutes.servicePath(mine.kind.name, mine.id),
      routes: <RouteBase>[
        GoRoute(
          path: AtriumRoutes.service,
          name: AtriumRoutes.serviceName,
          builder: (BuildContext _, GoRouterState state) => ServiceDetailScreen(
            kindName: state.pathParameters['kind']!,
            instanceId: state.pathParameters['instanceId']!,
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    Future<void> settle() async {
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.pumpWidget(
      ProviderScope(
        retry: (int _, Object __) => null,
        overrides: <Override>[
          activeProfileProvider.overrideWithValue(
            Profile(
              id: 'p',
              name: 'Default',
              instances: <Instance>[mine, theirs],
            ),
          ),
          for (final Instance i in <Instance>[mine, theirs])
            instanceDioProvider(i).overrideWith(
              (Ref ref) async => Dio(BaseOptions(baseUrl: 'http://digarr.test/'))
                ..httpClientAdapter = _Digarr('Artist of ${i.name}', approval),
            ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await settle();
    await tester.tap(find.text('Approve'));
    await settle();

    router.go(AtriumRoutes.servicePath(theirs.kind.name, theirs.id));
    await settle();
    expect(find.text('Artist of theirs'), findsOneWidget);

    approval.complete();
    await settle();
    expect(find.textContaining('Artist of mine'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

/// One pending artist, whose approval waits for [approval].
class _Digarr implements HttpClientAdapter {
  _Digarr(this.artist, this.approval);

  final String artist;
  final Completer<void> approval;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'PATCH') await approval.future;
    return ResponseBody.fromString(
      jsonEncode(<String, dynamic>{
        'status': 'added_to_lidarr',
        'running': false,
        'items': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 1,
            'score': 0.5,
            'kind': 'artist',
            'artist': <String, dynamic>{'name': artist},
          },
        ],
        'total': 1,
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
