import 'package:flutter/material.dart';

/// Human labels for the book-request pipeline statuses, shared by the
/// requests tab and the dashboard widget so both word a request the same
/// way. An unknown status falls through to its raw value.
const Map<String, String> bookorbitStatusLabels = <String, String>{
  'pending': 'Awaiting approval',
  'approved': 'Approved',
  'searching': 'Searching',
  'grabbed': 'Grabbed',
  'downloading': 'Downloading',
  'importing': 'Importing',
  'needs_review': 'Needs review',
  'available': 'Available',
  'failed': 'Failed',
  'rejected': 'Rejected',
  'cancelled': 'Cancelled',
};

/// Accent color and icon for each status.
const Map<String, (Color, IconData)> bookorbitStatusStyles =
    <String, (Color, IconData)>{
  'pending': (Colors.amber, Icons.hourglass_top),
  'approved': (Colors.lightBlue, Icons.check_circle_outline),
  'searching': (Colors.indigo, Icons.search),
  'grabbed': (Colors.deepPurple, Icons.download_outlined),
  'downloading': (Colors.deepPurple, Icons.download),
  'importing': (Colors.teal, Icons.file_download_outlined),
  'needs_review': (Colors.orange, Icons.rate_review_outlined),
  'available': (Colors.green, Icons.auto_stories),
  'failed': (Colors.red, Icons.error_outline),
  'rejected': (Colors.red, Icons.block),
  'cancelled': (Colors.grey, Icons.cancel_outlined),
};

/// The label for [status], falling back to the raw value.
String bookorbitStatusLabel(String status) =>
    bookorbitStatusLabels[status] ?? status;

/// The (color, icon) for [status], falling back to grey and help.
(Color, IconData) bookorbitStatusStyle(String status) =>
    bookorbitStatusStyles[status] ??
    (Colors.grey, Icons.help_outline);
