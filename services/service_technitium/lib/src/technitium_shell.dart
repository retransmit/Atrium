import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';

import 'tabs/technitium_filtering_tab.dart';
import 'tabs/technitium_overview_tab.dart';
import 'tabs/technitium_query_log_tab.dart';
import 'tabs/technitium_settings_tab.dart';
import 'tabs/technitium_zones_tab.dart';

/// Currently active tab for a Technitium shell session.
final technitiumTabProvider =
    StateProvider.family<int, Instance>((Ref ref, Instance _) => 0);

/// Main shell scaffold for Technitium DNS Server.
class TechnitiumShell extends ConsumerStatefulWidget {
  const TechnitiumShell({
    required this.instance,
    this.drawer,
    this.now = DateTime.now,
    super.key,
  });

  final Instance instance;
  final Widget? drawer;
  final DateTime Function() now;

  @override
  ConsumerState<TechnitiumShell> createState() => _TechnitiumShellState();
}

class _TechnitiumShellState extends ConsumerState<TechnitiumShell> {
  static const int _overview = 0;
  static const int _queryLog = 1;
  static const int _filtering = 2;
  static const int _zones = 3;
  static const int _settings = 4;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Set<int> _shown = <int>{0};

  Instance get _instance => widget.instance;

  void _show(int tab) =>
      ref.read(technitiumTabProvider(_instance).notifier).state = tab;

  /// A tab that only exists once it has been visited, and that stops ticking
  /// while another tab is in front. [IndexedStack] lays hidden children out
  /// anyway, so a tab whose list reads a page whenever its end comes into view
  /// would keep reading pages after the user moved away.
  Widget _tab(int index, int current, Widget child) {
    if (!_shown.contains(index)) return const SizedBox.shrink();
    return TickerMode(enabled: index == current, child: child);
  }

  @override
  Widget build(BuildContext context) {
    final int tab = ref.watch(technitiumTabProvider(_instance));
    _shown.add(tab);

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        final ScaffoldState? scaffold = _scaffoldKey.currentState;
        if (scaffold?.isDrawerOpen ?? false) {
          scaffold!.closeDrawer();
          return;
        }
        if (ref.read(technitiumTabProvider(_instance)) != _overview) {
          _show(_overview);
          return;
        }
        GoRouter.of(context).go(AtriumRoutes.dashboard);
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawerEdgeDragWidth: widget.drawer != null ? 32 : null,
        drawer: widget.drawer,
        appBar: AppBar(
          leading: widget.drawer == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.menu),
                  tooltip: 'Services',
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                ),
          title: Row(
            children: <Widget>[
              Flexible(
                child: Text(
                  _instance.name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_instance.kind.isBeta) ...<Widget>[
                const SizedBox(width: Insets.sm),
                const BetaBadge(),
              ],
            ],
          ),
        ),
        body: IndexedStack(
          index: tab,
          children: <Widget>[
            TechnitiumOverviewTab(instance: _instance, now: widget.now),
            _tab(_queryLog, tab, TechnitiumQueryLogTab(instance: _instance)),
            _tab(_filtering, tab, TechnitiumFilteringTab(instance: _instance)),
            _tab(_zones, tab, TechnitiumZonesTab(instance: _instance)),
            _tab(_settings, tab, TechnitiumSettingsTab(instance: _instance)),
          ],
        ),
        bottomNavigationBar: AtriumBottomNav(
          visible: true,
          selectedIndex: tab,
          onDestinationSelected: _show,
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded),
              label: 'Overview',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded),
              label: 'Query log',
            ),
            NavigationDestination(
              icon: Icon(Icons.shield_outlined),
              selectedIcon: Icon(Icons.shield_rounded),
              label: 'Filtering',
            ),
            NavigationDestination(
              icon: Icon(Icons.dns_outlined),
              selectedIcon: Icon(Icons.dns_rounded),
              label: 'Zones',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings_rounded),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }
}
