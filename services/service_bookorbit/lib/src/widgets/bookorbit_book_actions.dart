import 'dart:io';

import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../bookorbit_api.dart';
import '../bookorbit_providers.dart';
import '../bookorbit_web.dart';

/// The handoff sheet for one book. Atrium deliberately has no reading
/// page of its own - reading belongs to the BookOrbit app and the web
/// UI - so tapping a book offers the two destinations that can open
/// it: the app itself (which lands on its home screen; it registers
/// no book deep links), or the web UI's book page in the external
/// browser.
Future<void> showBookOrbitHandoffs(
  BuildContext context, {
  required WidgetRef ref,
  required Instance instance,
  required int bookId,
  required String title,
}) async {
  final String? choice = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Insets.lg,
              Insets.md,
              Insets.lg,
              Insets.sm,
            ),
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(sheetContext).textTheme.titleSmall,
            ),
          ),
          // The app is an Android package; on other platforms the browser
          // is the only honest destination (the fallback store is Play).
          if (Platform.isAndroid)
            ListTile(
              leading: const Icon(Icons.menu_book),
              title: const Text('Open in BookOrbit app'),
              onTap: () => Navigator.of(sheetContext).pop('app'),
            ),
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text('Open in browser'),
            onTap: () => Navigator.of(sheetContext).pop('web'),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  try {
    final BookOrbitApi api =
        await ref.read(bookorbitApiProvider(instance).future);
    if (!context.mounted) return;
    final String webUrl = api.webBookUrl(bookId);
    if (choice == 'app') {
      await openBookOrbitApp(context, fallbackWebUrl: webUrl);
    } else {
      await openBookOrbitWeb(context, webUrl);
    }
  } on Object catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(bookorbitErrorReason(error))),
    );
  }
}
