import 'package:core_models/core_models.dart';
import 'package:flutter_test/flutter_test.dart';

// Ported from Dashboarr's lib/library-search.test.ts and
// hooks/use-library-search-filter.test.ts.

// The real library items carry dozens of fields the matcher never reads;
// these fixtures stay at the three that actually decide a match.
class _Movie {
  _Movie(this.title, {int? tmdbId, this.sortTitle, this.year})
      : tmdbId = tmdbId ?? title.length;

  final int tmdbId;
  final String title;
  final String? sortTitle;
  final int? year;
}

LibraryMatchFields _fields(_Movie m) =>
    LibraryMatchFields(title: m.title, sortTitle: m.sortTitle, year: m.year);

List<String> _titles(List<_Movie> items) =>
    items.map((_Movie m) => m.title).toList();

void main() {
  group('normalizeSearchText', () {
    test('lowercases and strips diacritics', () {
      expect(normalizeSearchText('Amélie'), 'amelie');
      expect(normalizeSearchText('PIÑATA'), 'pinata');
    });

    test('collapses punctuation and whitespace to single spaces', () {
      expect(normalizeSearchText("Marvel's Daredevil"), 'marvel s daredevil');
      expect(
        normalizeSearchText('Spider-Man:  No   Way Home'),
        'spider man no way home',
      );
    });

    test('keeps non-latin scripts instead of blanking them', () {
      expect(normalizeSearchText('君の名は。'), '君の名は。');
      expect(normalizeSearchText('Слово'), 'слово');
    });

    test('returns an empty string for empty or null input', () {
      expect(normalizeSearchText(''), '');
      expect(normalizeSearchText('   '), '');
      expect(() => normalizeSearchText(null), returnsNormally);
      expect(normalizeSearchText(null), '');
    });

    // Not in the TS suite: Dart has no String.normalize, so the fold table
    // stands in for NFD. Spot-check each block it covers.
    test('folds the Latin, Greek and decomposed forms NFD would', () {
      expect(normalizeSearchText('Ångström Œuvre'), 'angstrom œuvre');
      expect(normalizeSearchText('Łódź Šibenik'), 'łodz sibenik');
      expect(normalizeSearchText('Phở Nguyễn'), 'pho nguyen');
      expect(normalizeSearchText('Ἀθῆναι Άλφα'), 'αθηναι αλφα');
      expect(normalizeSearchText('Amélie'), 'amelie');
    });
  });

  group('parseLibraryQuery', () {
    test('splits a trailing year off the text', () {
      expect(
        parseLibraryQuery('inception 2010'),
        (text: 'inception', year: 2010),
      );
    });

    test("keeps a bare year as text so the movie '2012' is still findable", () {
      expect(parseLibraryQuery('2012'), (text: '2012', year: null));
    });

    test('ignores an implausible year', () {
      expect(
        parseLibraryQuery('blade runner 9999'),
        (text: 'blade runner 9999', year: null),
      );
    });

    test('normalizes the query text', () {
      expect(parseLibraryQuery('  Amélie  '), (text: 'amelie', year: null));
    });
  });

  group('filterLibraryIndex matching', () {
    List<_Movie> filter(List<_Movie> library, String query) =>
        filterLibraryIndex(buildLibraryIndex(library, _fields), query);

    test("matches through sortTitle so leading articles don't have to be typed",
        () {
      expect(
        _titles(
          filter(
            <_Movie>[_Movie('The Office', sortTitle: 'Office')],
            'office',
          ),
        ),
        <String>['The Office'],
      );
    });

    test('matches diacritics typed without accents', () {
      expect(
        _titles(filter(<_Movie>[_Movie('Amélie')], 'amelie')),
        <String>['Amélie'],
      );
    });

    test('falls back to out-of-order tokens for multi-word queries', () {
      expect(
        _titles(
          filter(
            <_Movie>[_Movie('Fear and Loathing in Las Vegas')],
            'vegas fear',
          ),
        ),
        <String>['Fear and Loathing in Las Vegas'],
      );
    });

    test('does not match a single token that is absent', () {
      expect(filter(<_Movie>[_Movie('Inception')], 'matrix'), isEmpty);
    });

    test('returns nothing for an empty library', () {
      expect(filter(<_Movie>[], 'dune'), isEmpty);
      expect(
        filterLibraryIndex(buildLibraryIndex<_Movie>(null, _fields), 'dune'),
        isEmpty,
      );
    });

    test('does not throw on items with missing optional fields', () {
      expect(() => filter(<_Movie>[_Movie('Dune')], 'dune'), returnsNormally);
    });
  });

  group('buildLibraryIndex', () {
    test('pre-normalizes both haystacks', () {
      final LibraryIndex<_Movie> index = buildLibraryIndex(
        <_Movie>[_Movie('The Office', sortTitle: 'Office, The')],
        _fields,
      );
      final LibraryIndexEntry<_Movie> entry = index.entries.single;
      expect(entry.title, 'the office');
      expect(entry.sortTitle, 'office the');
    });

    test('returns an empty index for null data (cold cache)', () {
      expect(buildLibraryIndex<_Movie>(null, _fields).entries, isEmpty);
    });
  });

  group('filterLibraryIndex', () {
    final List<_Movie> items = <_Movie>[
      _Movie('The Matrix Reloaded', year: 2003),
      _Movie('Amélie', year: 2001),
      _Movie('The Matrix', year: 1999),
      _Movie('Dune', year: 2021),
    ];
    final LibraryIndex<_Movie> index = buildLibraryIndex(items, _fields);

    test("keeps the caller's order instead of ranking", () {
      expect(
        _titles(filterLibraryIndex(index, 'matrix')),
        <String>['The Matrix Reloaded', 'The Matrix'],
      );
    });

    test('ignores accents and keeps everything for an empty query', () {
      expect(_titles(filterLibraryIndex(index, 'amelie')), <String>['Amélie']);
      expect(filterLibraryIndex(index, '  '), hasLength(4));
    });

    test('keeps a title that ends in a number', () {
      final LibraryIndex<_Movie> idx = buildLibraryIndex(
        <_Movie>[
          _Movie('Blade Runner 2049', year: 2017),
          _Movie('Blade Runner', year: 1982),
        ],
        _fields,
      );
      expect(
        _titles(filterLibraryIndex(idx, 'blade runner 2049')),
        <String>['Blade Runner 2049'],
      );
    });

    test('requires a trailing year to match', () {
      expect(
        _titles(filterLibraryIndex(index, 'matrix 1999')),
        <String>['The Matrix'],
      );
    });
  });

  // use-library-search-filter.test.ts: the hook's index drops year 0
  // (LibraryMatchFields.arr) and its predicate is filterLibraryIndex.
  group('library search over *arr items', () {
    final List<_Movie> items = <_Movie>[
      _Movie('Dune', tmdbId: 1, year: 2021),
      _Movie('Dune', tmdbId: 2, year: 1984),
      _Movie('Foundation', tmdbId: 3, year: 0),
      _Movie('Andor', tmdbId: 4, year: 2022),
    ];
    final LibraryIndex<_Movie> index = buildLibraryIndex(
      items,
      (_Movie m) => LibraryMatchFields.arr(
        title: m.title,
        sortTitle: m.sortTitle,
        year: m.year,
      ),
    );
    List<int> ids(String query) =>
        filterLibraryIndex(index, query).map((_Movie m) => m.tmdbId).toList();

    test('keeps everything for an empty or blank query', () {
      expect(ids(''), <int>[1, 2, 3, 4]);
      expect(ids('   '), <int>[1, 2, 3, 4]);
    });

    test('matches every title containing the query', () {
      expect(ids('dune'), <int>[1, 2]);
    });

    test('narrows by a trailing year', () {
      expect(ids('dune 1984'), <int>[2]);
    });

    test("doesn't let a trailing year hide a title with no year yet (year 0)",
        () {
      expect(ids('foundation 2026'), <int>[3]);
    });
  });
}
