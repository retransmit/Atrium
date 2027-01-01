import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Screens, sheets and search pages have to open on the root navigator.
///
/// Every bottom-nav tab has its own branch navigator, which GoRouter rebuilds
/// declaratively, so a page pushed onto one is not in the route table and the
/// next rebuild sweeps it away: the screen opens, then vanishes. CONTRIBUTING
/// spells out the rule; this keeps the package to it.
void main() {
  final List<File> sources = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where(
        (File file) =>
            file.path.endsWith('.dart') &&
            !file.path.contains('${Platform.pathSeparator}generated'),
      )
      .toList();

  int lineOf(String source, int offset) =>
      source.substring(0, offset).split('\n').length;

  /// Where [source] opens a sheet or search page without
  /// `useRootNavigator: true`.
  List<int> offRoot(String source) {
    final RegExp opener =
        RegExp(r'\bshow(?:ModalBottomSheet|Search)(?=\s*[<(])');
    final RegExp flag = RegExp(r'\buseRootNavigator\s*:\s*true\b');
    final List<int> offenders = <int>[];
    for (final Match match in opener.allMatches(source)) {
      // Only this call's own arguments, so a flag belonging to a later or a
      // nested call cannot stand in for a missing one here.
      final StringBuffer own = StringBuffer();
      int depth = 0;
      for (int i = match.end; i < source.length; i++) {
        if (source[i] == '(') {
          depth++;
        }
        if (source[i] == ')') {
          depth--;
          if (depth == 0) {
            break;
          }
        }
        if (depth == 1) {
          own.write(source[i]);
        }
      }
      if (!flag.hasMatch(own.toString())) {
        offenders.add(match.start);
      }
    }
    return offenders;
  }

  test('the sheet rule sees calls with and without a type', () {
    for (final (String call, bool allowed) in <(String, bool)>[
      ('showModalBottomSheet(context: c, builder: b)', false),
      ('showModalBottomSheet<void>(context: c, builder: b)', false),
      ('showModalBottomSheet<void>(context: c, useRootNavigator: false)', false),
      ('showSearch(context: c, delegate: d)', false),
      ('showSearch(context: c, delegate: d(useRootNavigator: true))', false),
      ('showModalBottomSheet(context: c, useRootNavigator: true)', true),
      ('showSearch<int>(context: c, useRootNavigator: true)', true),
    ]) {
      expect(offRoot(call).isEmpty, allowed, reason: call);
    }
  });

  test('there are sources to check', () {
    expect(sources, isNotEmpty, reason: 'run this from the package directory');
  });

  test('no screen is pushed onto the navigator in scope', () {
    final RegExp rawPush = RegExp(
      r'Navigator\.(?:of\([^)]*\)\.)?push(?:Named)?\s*(?:<[^>]*>)?\s*\(',
    );
    final List<String> offenders = <String>[];
    for (final File file in sources) {
      final String source = file.readAsStringSync();
      for (final Match match in rawPush.allMatches(source)) {
        offenders.add('${file.path}:${lineOf(source, match.start)}');
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: 'use pushScreen from core_ui instead: ${offenders.join(', ')}',
    );
  });

  test('sheets and search pages open on the root navigator', () {
    final List<String> offenders = <String>[];
    for (final File file in sources) {
      final String source = file.readAsStringSync();
      for (final int offset in offRoot(source)) {
        offenders.add('${file.path}:${lineOf(source, offset)}');
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: 'pass useRootNavigator: true: ${offenders.join(', ')}',
    );
  });
}
