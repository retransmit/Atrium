import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:core_networking/core_networking.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the Dio factory rebuilds when the proxy revision changes', () {
    final ProviderContainer container = ProviderContainer(
      overrides: <Override>[
        connectionResolverProvider.overrideWithValue(
          ConnectionResolver(connectivity: Connectivity()),
        ),
      ],
    );
    addTearDown(container.dispose);
    final DioFactory first = container.read(dioFactoryProvider);
    container.read(proxyRevisionProvider.notifier).state++;
    expect(identical(container.read(dioFactoryProvider), first), isFalse);
  });
}
