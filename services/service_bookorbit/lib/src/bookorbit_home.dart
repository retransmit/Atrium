import 'package:core_models/core_models.dart';
import 'package:core_router/core_router.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'screens/bookorbit_search_screen.dart';
import 'widgets/bookorbit_history_tab.dart';
import 'widgets/bookorbit_library_tab.dart';
import 'widgets/bookorbit_requests_tab.dart';

/// The per-instance BookOrbit home: a library browser, the request queue,
/// and the reading history under one bottom bar.
///
/// Owns its [Scaffold] like the Navidrome home does, so the app's detail
/// screen hands it the whole body and the service drawer hangs off this app
/// bar. Back goes drawer, then tab zero, then the dashboard - the same
/// ladder every other tabbed service home in Atrium uses.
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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (didPop) return;
        if (Scaffold.of(context).isDrawerOpen) {
          Navigator.of(context).pop();
          return;
        }
        if (_index != 0) {
          setState(() => _index = 0);
          return;
        }
        GoRouter.of(context).go(AtriumRoutes.dashboard);
      },
      child: Scaffold(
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
            BookOrbitLibraryTab(instance: widget.instance),
            BookOrbitRequestsTab(instance: widget.instance),
            BookOrbitHistoryTab(instance: widget.instance),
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
            NavigationDestination(
              icon: Icon(Icons.auto_stories_outlined),
              selectedIcon: Icon(Icons.auto_stories),
              label: 'Reading',
            ),
          ],
        ),
      ),
    );
  }
}