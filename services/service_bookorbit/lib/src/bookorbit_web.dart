import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Handoff helpers: BookOrbit web pages go to the external browser, and
/// the BookOrbit app itself launches by package. Approvals, release
/// selection, book details, and most request management live on the web
/// side; the app hands them off instead of rebuilding them.
Future<void> openBookOrbitWeb(BuildContext context, String url) async {
  bool launched = false;
  try {
    launched = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } on Object {
    launched = false;
  }
  if (!launched && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Could not open a browser for BookOrbit.')),
    );
  }
}

/// The official BookOrbit Android client, as listed on Google Play.
const String bookOrbitAppPackage = 'app.bookorbit.reader';
const String bookOrbitPlayUrl =
    'https://play.google.com/store/apps/details?id=app.bookorbit.reader';

/// Opens the BookOrbit app itself through Atrium's native launcher
/// channel - the same proven path the Plex deep link uses. The app
/// registers no book deep links (its only VIEW filter is the OIDC
/// redirect scheme), so this lands on the app's own screen; a
/// book-specific handoff belongs to the browser path. Not installed:
/// the Play listing, and failing that, the web page.
Future<void> openBookOrbitApp(
  BuildContext context, {
  required String fallbackWebUrl,
}) async {
  if (Platform.isAndroid) {
    try {
      const MethodChannel channel = MethodChannel('app.atrium/launcher');
      final bool launched = await channel.invokeMethod<bool>(
            'launchPackage',
            <String, dynamic>{'package': bookOrbitAppPackage},
          ) ??
          false;
      if (launched) return;
    } on Object {
      // No channel handler: fall through to the listing.
    }
  }
  bool storeOpened = false;
  try {
    storeOpened = await launchUrl(
      Uri.parse(bookOrbitPlayUrl),
      mode: LaunchMode.externalApplication,
    );
  } on Object {
    storeOpened = false;
  }
  if (!storeOpened && context.mounted) {
    await openBookOrbitWeb(context, fallbackWebUrl);
  }
}
