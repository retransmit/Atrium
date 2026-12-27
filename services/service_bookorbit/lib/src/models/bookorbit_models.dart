// Hand-written response models for the BookOrbit REST API.
//
// The shapes are parsed defensively, the way the Navidrome module parses
// Subsonic: a field the server does not send reads as empty instead of
// throwing, so a version skew degrades the UI rather than breaking it.
// Verified against a live v3.13 instance (December 2026).

String _text(Object? value, [String fallback = '']) =>
    value is String ? value : (value == null ? fallback : value.toString());

int? _asInt(Object? value) => switch (value) {
      final int n => n,
      final num n => n.toInt(),
      final String s => int.tryParse(s),
      _ => null,
    };

double? _asDouble(Object? value) => value is num ? value.toDouble() : null;

bool _asBool(Object? value) => value == true;

List<String> _asStrings(Object? value) =>
    value is List ? value.whereType<String>().toList() : <String>[];

/// Query items send authors as plain strings; the detail endpoint sends
/// `{id, name, sortName}` objects. Both read as names here.
List<String> _authorNames(Object? value) {
  if (value is! List) return <String>[];
  final List<String> names = <String>[];
  for (final Object? entry in value) {
    if (entry is String) {
      names.add(entry);
    } else if (entry is Map) {
      final Object? name = entry['name'];
      if (name is String && name.isNotEmpty) names.add(name);
    }
  }
  return names;
}

DateTime? _asDate(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return <String, dynamic>{};
}

List<Map<String, dynamic>> _asMaps(Object? value) => value is List
    ? <Map<String, dynamic>>[
        for (final Object? entry in value)
          if (entry is Map) _asMap(entry),
      ]
    : <Map<String, dynamic>>[];

List<T> _parsed<T>(
  Object? value,
  T Function(Map<String, dynamic> json) parse,
) =>
    <T>[
      for (final Map<String, dynamic> entry in _asMaps(value)) parse(entry),
    ];

/// One BookOrbit library ('Audio and Books', a comics shelf, ...).
class BookOrbitLibrary {
  const BookOrbitLibrary({
    required this.id,
    required this.name,
    this.icon = '',
    this.bookCount = 0,
    this.readOnly = false,
  });

  final int id;
  final String name;
  final String icon;
  final int bookCount;
  final bool readOnly;

  factory BookOrbitLibrary.fromJson(Map<String, dynamic> json) =>
      BookOrbitLibrary(
        id: _asInt(json['id']) ?? 0,
        name: _text(json['name']),
        icon: _text(json['icon']),
        bookCount: _asInt(json['bookCount']) ?? 0,
        readOnly: _asBool(json['readOnly']),
      );
}

/// A BookOrbit bookshelf (collection): a user-curated list of books.
///
/// The server sends id, name, icon, description, isPublic, isOwner,
/// displayOrder and bookCount; the optional workCount/memberCount and
/// timestamps are not needed by the tile. Fields the server does not send
/// read as empty, so a version skew degrades the shelf tile rather than
/// breaking it.
class BookOrbitCollection {
  const BookOrbitCollection({
    required this.id,
    required this.name,
    this.icon = '',
    this.description = '',
    this.isPublic = false,
    this.isOwner = false,
    this.displayOrder = 0,
    this.bookCount = 0,
  });

  final int id;
  final String name;
  final String icon;
  final String description;
  final bool isPublic;
  final bool isOwner;
  final int displayOrder;
  final int bookCount;

  factory BookOrbitCollection.fromJson(Map<String, dynamic> json) =>
      BookOrbitCollection(
        id: _asInt(json['id']) ?? 0,
        name: _text(json['name']),
        icon: _text(json['icon']),
        description: _text(json['description']),
        isPublic: _asBool(json['isPublic']),
        isOwner: _asBool(json['isOwner']),
        displayOrder: _asInt(json['displayOrder']) ?? 0,
        bookCount: _asInt(json['bookCount']) ?? 0,
      );
}

/// A book as the query and search endpoints return it.
class BookOrbitBookSummary {
  const BookOrbitBookSummary({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.authors = const <String>[],
    this.seriesName,
    this.seriesIndex,
    this.status = '',
    this.libraryId,
    this.hasCover = false,
    this.coverVersion = '',
    this.readingProgress,
    this.readStatus,
    this.publisher = '',
    this.publishedYear,
    this.language = '',
    this.pageCount,
    this.rating,
    this.genres = const <String>[],
    this.tags = const <String>[],
    this.formats = const <String>[],
    this.libraryName = '',
    this.hasIssue = false,
    this.addedAt,
    this.updatedAt,
  });

  final int id;
  final String title;
  final String subtitle;
  final List<String> authors;
  final String? seriesName;
  final int? seriesIndex;

  /// 'present' when the files are on disk, 'missing' otherwise.
  final String status;
  final int? libraryId;
  final bool hasCover;
  final String coverVersion;
  final double? readingProgress;
  final String? readStatus;
  final String publisher;
  final int? publishedYear;
  final String language;
  final int? pageCount;
  final double? rating;
  final List<String> genres;
  final List<String> tags;

  /// Only the search endpoint sends these.
  final List<String> formats;
  final String libraryName;

  /// Whether the entry carries issue data. Magazine issues have it; books
  /// and comics read null, so the recently-added row can label each entry
  /// by kind without guessing from the (renamable) library name.
  final bool hasIssue;
  final DateTime? addedAt;
  final DateTime? updatedAt;

  factory BookOrbitBookSummary.fromJson(Map<String, dynamic> json) {
    final Object? series = json['seriesName'];
    final Object? read = json['readStatus'];
    return BookOrbitBookSummary(
      id: _asInt(json['id']) ?? 0,
      title: _text(json['title']),
      subtitle: _text(json['subtitle']),
      authors: _authorNames(json['authors']),
      seriesName: series is String ? series : null,
      seriesIndex: _asInt(json['seriesIndex']),
      status: _text(json['status']),
      libraryId: _asInt(json['libraryId']),
      hasCover: _asBool(json['hasCover']),
      coverVersion: _text(json['coverVersion']),
      readingProgress: _asDouble(json['readingProgress']),
      readStatus: read is String ? read : null,
      publisher: _text(json['publisher']),
      publishedYear: _asInt(json['publishedYear']),
      language: _text(json['language']),
      pageCount: _asInt(json['pageCount']),
      rating: _asDouble(json['rating']),
      genres: _asStrings(json['genres']),
      tags: _asStrings(json['tags']),
      formats: _asStrings(json['formats']),
      libraryName: _text(json['libraryName']),
      hasIssue: json['issue'] != null,
      addedAt: _asDate(json['addedAt']),
      updatedAt: _asDate(json['updatedAt']),
    );
  }

  bool get isPresent => status == 'present';
}

/// One page of `POST /books/query`.
class BookOrbitBookPage {
  const BookOrbitBookPage({required this.total, required this.items});

  final int total;
  final List<BookOrbitBookSummary> items;

  factory BookOrbitBookPage.fromJson(Map<String, dynamic> json) =>
      BookOrbitBookPage(
        total: _asInt(json['total']) ?? 0,
        items: _parsed(json['items'], BookOrbitBookSummary.fromJson),
      );
}

/// One book request. The server sends ids as strings ('424'); they are kept
/// as strings so the cancel/dismiss routes can echo them back verbatim.
class BookOrbitRequest {
  const BookOrbitRequest({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.mediaKind = '',
    this.status = '',
    this.authors = const <String>[],
    this.seriesName,
    this.seriesIndex,
    this.requesterName = '',
    this.requesterUsername = '',
    this.targetLibraryId,
    this.targetLibraryName = '',
    this.note = '',
    this.preferredFormats = const <String>[],
    this.isbn13 = '',
    this.publishedYear,
    this.language = '',
    this.createdAt,
    this.updatedAt,
    this.decidedAt,
    this.decidedByName = '',
    this.decisionNote = '',
    this.failureCode = '',
    this.statusReason = '',
    this.coverUrl = '',
    this.dismissed = false,
    this.matchedBookId,
    this.targetBookId,
    this.errorMessage = '',
    this.progressPercent,
    this.downloadedBytes,
    this.releaseTitle = '',
    this.grabbedAt,
    this.completedAt,
    this.indexerName = '',
    this.downloadClientName = '',
  });

  final String id;
  final String title;
  final String subtitle;

  /// 'ebook' or 'audiobook'.
  final String mediaKind;

  /// pending, approved, rejected, cancelled, searching, grabbed,
  /// downloading, importing, needs_review, available, failed.
  final String status;
  final List<String> authors;
  final String? seriesName;
  final int? seriesIndex;
  final String requesterName;
  final String requesterUsername;
  final int? targetLibraryId;
  final String targetLibraryName;
  final String note;
  final List<String> preferredFormats;
  final String isbn13;
  final int? publishedYear;
  final String language;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? decidedAt;
  final String decidedByName;
  final String decisionNote;
  final String failureCode;
  final String statusReason;
  final String coverUrl;
  final bool dismissed;
  final int? matchedBookId;

  /// The book a format request joins when it is filed against an existing
  /// one; the cover fallback when nothing has matched yet.
  final int? targetBookId;

  /// Why the request sits where it does: the server's own words, when it
  /// has them (a stalled search, an approval hold, an import failure).
  final String errorMessage;

  /// Download progress, 0-100, while a release is being fetched.
  final int? progressPercent;
  final int? downloadedBytes;

  /// The release this request grabbed, once it has one.
  final String releaseTitle;
  final DateTime? grabbedAt;
  final DateTime? completedAt;

  /// Where the release came from and where the file is headed.
  final String indexerName;
  final String downloadClientName;

  static const Set<String> _cancelable = <String>{
    'pending',
    'approved',
    'searching',
    'grabbed',
    'downloading',
    'importing',
    'needs_review',
  };

  bool get canCancel => _cancelable.contains(status);

  bool get isAudiobook => mediaKind == 'audiobook';

  /// The admin decision the engine waits on: approve and reject only
  /// apply while a request is pending, so pending means "waiting on an
  /// admin to say it is ok to get the book".
  bool get isAwaitingApproval => status == 'pending';

  bool get needsReview => status == 'needs_review';

  bool get isFailed => status == 'failed';

  bool get isSettled => const <String>{
        'rejected',
        'cancelled',
        'available',
        'failed',
      }.contains(status);

  String get mediaKindLabel =>
      const <String, String>{
        'ebook': 'Ebook',
        'audiobook': 'Audiobook',
      }[mediaKind] ??
      mediaKind;

  bool get hasDownloadProgress =>
      status == 'downloading' &&
      (progressPercent != null || downloadedBytes != null);

  factory BookOrbitRequest.fromJson(Map<String, dynamic> json) {
    final Object? series = json['seriesName'];
    final Object? createdAt = json['createdAt'];
    final Object? updatedAt = json['updatedAt'];
    final Object? decidedAt = json['decidedAt'];
    final Object? matched = json['matchedBookId'];
    final Object? target = json['targetBookId'];
    return BookOrbitRequest(
      id: _text(json['id']),
      title: _text(json['title']),
      subtitle: _text(json['subtitle']),
      mediaKind: _text(json['mediaKind']),
      status: _text(json['status']),
      authors: _authorNames(json['authors']),
      seriesName: series is String ? series : null,
      seriesIndex: _asInt(json['seriesIndex']),
      requesterName: _text(json['requesterName']),
      requesterUsername: _text(json['requesterUsername']),
      targetLibraryId: _asInt(json['targetLibraryId']),
      targetLibraryName: _text(json['targetLibraryName']),
      note: _text(json['note']),
      preferredFormats: _asStrings(json['preferredFormats']),
      isbn13: _text(json['isbn13']),
      publishedYear: _asInt(json['publishedYear']),
      language: _text(json['language']),
      createdAt: _asDate(createdAt),
      updatedAt: _asDate(updatedAt),
      decidedAt: _asDate(decidedAt),
      decidedByName: _text(json['decidedByName']),
      decisionNote: _text(json['decisionNote']),
      failureCode: _text(json['failureCode']),
      statusReason: _text(json['statusReason']),
      coverUrl: _text(json['coverUrl']),
      dismissed: _asBool(json['dismissed']),
      matchedBookId: matched is num ? matched.toInt() : _asInt(matched),
      targetBookId: target is num ? target.toInt() : _asInt(target),
      errorMessage: _text(json['errorMessage']),
      progressPercent: _asInt(json['progressPercent']),
      downloadedBytes: _asInt(json['downloadedBytes']),
      releaseTitle: _text(json['releaseTitle']),
      grabbedAt: _asDate(json['grabbedAt']),
      completedAt: _asDate(json['completedAt']),
      indexerName: _text(json['indexerName']),
      downloadClientName: _text(json['downloadClientName']),
    );
  }
}

/// `GET /book-requests`.
class BookOrbitRequestPage {
  const BookOrbitRequestPage({required this.items, required this.total});

  final List<BookOrbitRequest> items;
  final int total;

  factory BookOrbitRequestPage.fromJson(Map<String, dynamic> json) =>
      BookOrbitRequestPage(
        items: _parsed(json['items'], BookOrbitRequest.fromJson),
        total: _asInt(json['total']) ?? 0,
      );
}

/// `GET /book-requests/summary`.
class BookOrbitRequestSummary {
  const BookOrbitRequestSummary({
    this.pending = 0,
    this.active = 0,
    this.mine = 0,
    this.mineTotal = 0,
    this.allTotal = 0,
  });

  final int pending;
  final int active;
  final int mine;
  final int mineTotal;
  final int allTotal;

  factory BookOrbitRequestSummary.fromJson(Map<String, dynamic> json) =>
      BookOrbitRequestSummary(
        pending: _asInt(json['pending']) ?? 0,
        active: _asInt(json['active']) ?? 0,
        mine: _asInt(json['mine']) ?? 0,
        mineTotal: _asInt(json['mineTotal']) ?? 0,
        allTotal: _asInt(json['allTotal']) ?? 0,
      );
}

/// The signed-in account (`GET /auth/me`).
class BookOrbitUser {
  const BookOrbitUser({
    this.id,
    this.username = '',
    this.email = '',
    this.displayName = '',
    this.permissions = const <String>[],
    this.isSuperuser = false,
  });

  final int? id;
  final String username;
  final String email;
  final String displayName;

  /// The wire permissions the account carries; the request form checks it
  /// for the auto-approve grant that makes a destination library mandatory.
  final List<String> permissions;

  /// Whether the account is the instance's superuser: such requests are
  /// approved without review, so they must name a destination.
  final bool isSuperuser;

  factory BookOrbitUser.fromJson(Map<String, dynamic> json) {
    final Object? display = json['displayName'] ?? json['name'];
    final Object? permissions = json['permissions'];
    return BookOrbitUser(
      id: _asInt(json['id']),
      username: _text(json['username']),
      email: _text(json['email']),
      displayName: display is String ? display : '',
      permissions: permissions is List
          ? permissions.whereType<String>().toList()
          : const <String>[],
      isSuperuser: json['isSuperuser'] == true,
    );
  }
}

/// One metadata provider's record of a work, as the request search streams
/// it. A filed request carries the chosen record (and its siblings under
/// the same ISBN) so the engine has a real provider match to search
/// releases against, instead of a bare title nobody can find.
class BookOrbitMetadataCandidate {
  const BookOrbitMetadataCandidate({
    required this.provider,
    required this.providerId,
    this.title,
    this.displayTitle,
    this.subtitle,
    this.authors = const <String>[],
    this.publishedYear,
    this.language,
    this.isbn10,
    this.isbn13,
    this.seriesName,
    this.coverUrl,
  });

  final String provider;
  final String providerId;
  final String? title;
  final String? displayTitle;
  final String? subtitle;
  final List<String> authors;
  final int? publishedYear;
  final String? language;
  final String? isbn10;
  final String? isbn13;
  final String? seriesName;
  final String? coverUrl;

  factory BookOrbitMetadataCandidate.fromJson(Map<String, dynamic> json) {
    final Object? authors = json['authors'];
    return BookOrbitMetadataCandidate(
      provider: _text(json['provider']),
      providerId: _text(json['providerId']),
      title: json['title'] is String ? json['title'] as String : null,
      displayTitle: json['displayTitle'] is String
          ? json['displayTitle'] as String
          : null,
      subtitle: json['subtitle'] is String ? json['subtitle'] as String : null,
      authors: authors is List
          ? authors.whereType<String>().toList()
          : const <String>[],
      publishedYear: _asInt(json['publishedYear']),
      language: json['language'] is String ? json['language'] as String : null,
      isbn10: json['isbn10'] is String ? json['isbn10'] as String : null,
      isbn13: json['isbn13'] is String ? json['isbn13'] as String : null,
      seriesName:
          json['seriesName'] is String ? json['seriesName'] as String : null,
      coverUrl: json['coverUrl'] is String ? json['coverUrl'] as String : null,
    );
  }
}

/// One provider record riding along with a filed request, as the server's
/// `metadataSources` carries them. The label is for people; the key and
/// the id are what the engine searches against.
class BookOrbitMetadataSource {
  const BookOrbitMetadataSource({
    required this.providerKey,
    required this.providerId,
    required this.providerLabel,
    this.isbn10,
    this.isbn13,
  });

  final String providerKey;
  final String providerId;
  final String providerLabel;
  final String? isbn10;
  final String? isbn13;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'providerKey': providerKey,
        'providerId': providerId,
        'providerLabel': providerLabel,
        if (isbn10 != null && isbn10!.isNotEmpty) 'isbn10': isbn10,
        if (isbn13 != null && isbn13!.isNotEmpty) 'isbn13': isbn13,
      };
}
