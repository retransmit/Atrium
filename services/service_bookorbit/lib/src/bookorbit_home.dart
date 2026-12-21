import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'screens/bookorbit_search_screen.dart';
import 'widgets/bookorbit_library_tab.dart';
import 'widgets/bookorbit_requests_tab.dart';

/// The per-instance BookOrbit home: a library browser and the request
/// queue under one bottom bar.
///
/// The service route has no ancestor Scaffold, so this owns its [Scaffold]
/// through a key of its own rather than `Scaffold.of`. Back goes drawer,
/// then tab zero, then the dashboard - the same ladder every other tabbed
/// service home in Atrium uses. The tabs are keyed by instance, so the
/// drawer's instance switch remounts them with that instance's records
/// instead of keeping the previous one's.
class BookOrbitHome extends StatefulWidget {
  const BookOrbitHome({
    required this.instance,
    this.drawer,
    super.key,
  });

  final Instance instance;
  final Widget? drawer;

  @override
  State<BookOrbitHome> createState() => _BookOrbitHomeState();
}

class _BookOrbitHomeState extends State<BookOrbitHome> {
  int _index = 0;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
          _scaffoldKey.currentState?.closeDrawer();
          return;
        }
        if (_index != 0) {
          setState(() => _index = 0);
          return;
        }
        GoRouter.of(context).go(AtriumRoutes.dashboard);
      },
      child: Scaffold(
        key: _scaffoldKey,
        drawer: widget.drawer,
        appBar: AppBar(
          leading: Builder(
            builder: (BuildContext context) => IconButton(
              icon: const Icon(Icons.menu),
              onPressed: () => Scaffold.of(context).openDrawer(),
              tooltip: 'Menu',
            ),
          ),
          title: Text(
            widget.instance.name,
            style: theme.textTheme.titleLarge,
          ),
          actions: <Widget>[
            IconButton(
              icon: const Icon(Icons.search),
              tooltip: 'Search books',
              onPressed: () => showSearch<void>(
                context: context,
                delegate: BookOrbitSearchDelegate(instance: widget.instance),
              ),
            ),
          ],
        ),
        body: IndexedStack(
          index: _index,
          children: <Widget>[
            // Keyed by instance: the drawer's instance switch remounts the
            // tabs with that instance's records instead of keeping the
            // previous instance's loaded lists.
            BookOrbitLibraryTab(
              key: ValueKey<String>(widget.instance.id),
              instance: widget.instance,
            ),
            BookOrbitRequestsTab(
              key: ValueKey<String>(widget.instance.id),
              instance: widget.instance,
            ),
          ],
        ),
        bottomNavigationBar: AtriumBottomNav(
          visible: true,
          selectedIndex: _index,
          onDestinationSelected: (int index) =>
              setState(() => _index = index),
          destinations: const <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.local_library_outlined),
              selectedIcon: Icon(Icons.local_library),
              label: 'Library',
            ),
            NavigationDestination(
              icon: Icon(Icons.playlist_add_check_outlined),
              selectedIcon: Icon(Icons.playlist_add_check),
              label: 'Requests',
            ),
          ],
        ),
      ),
    );
  }
}