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

/// One file inside a book: an epub, an m4b, a cover image, an opf, ...
class BookOrbitFile {
  const BookOrbitFile({
    required this.id,
    required this.format,
    this.filename = '',
    this.path = '',
    this.sizeBytes,
    this.durationSeconds,
    this.role = '',
  });

  final int id;
  final String format;
  final String filename;
  final String path;
  final int? sizeBytes;
  final int? durationSeconds;
  final String role;

  factory BookOrbitFile.fromJson(Map<String, dynamic> json) => BookOrbitFile(
        id: _asInt(json['id']) ?? 0,
        format: _text(json['format']),
        filename: _text(json['filename']),
        path: _text(json['absolutePath'] ?? json['path']),
        sizeBytes: _asInt(json['sizeBytes']),
        durationSeconds: _asInt(json['durationSeconds']),
        role: _text(json['role']),
      );

  bool get isPrimary => role == 'primary';

  bool get isImage => const <String>{
        'jpg',
        'jpeg',
        'png',
        'webp',
        'gif',
      }.contains(format.toLowerCase());
}

/// The full book record from `GET /books/:id`.
class BookOrbitBookDetail {
  const BookOrbitBookDetail({
    required this.id,
    required this.title,
    this.subtitle = '',
    this.description = '',
    this.authors = const <String>[],
    this.seriesName,
    this.seriesIndex,
    this.status = '',
    this.libraryId,
    this.libraryName = '',
    this.publisher = '',
    this.publishedDate = '',
    this.publishedYear,
    this.language = '',
    this.pageCount,
    this.isbn13 = '',
    this.rating,
    this.genres = const <String>[],
    this.tags = const <String>[],
    this.folderPath = '',
    this.files = const <BookOrbitFile>[],
    this.hasCover = false,
    this.coverVersion = '',
    this.readingProgress,
    this.readStatus,
    this.addedAt,
    this.updatedAt,
  });

  final int id;
  final String title;
  final String subtitle;
  final String description;
  final List<String> authors;
  final String? seriesName;
  final int? seriesIndex;
  final String status;
  final int? libraryId;
  final String libraryName;
  final String publisher;
  final String publishedDate;
  final int? publishedYear;
  final String language;
  final int? pageCount;
  final String isbn13;
  final double? rating;
  final List<String> genres;
  final List<String> tags;
  final String folderPath;
  final List<BookOrbitFile> files;
  final bool hasCover;
  final String coverVersion;
  final double? readingProgress;
  final String? readStatus;
  final DateTime? addedAt;
  final DateTime? updatedAt;

  bool get isPresent => status == 'present';

  factory BookOrbitBookDetail.fromJson(Map<String, dynamic> json) {
    final Object? series = json['seriesName'];
    final Object? read = json['readStatus'];
    return BookOrbitBookDetail(
      id: _asInt(json['id']) ?? 0,
      title: _text(json['title']),
      subtitle: _text(json['subtitle']),
      description: _text(json['description']),
      authors: _authorNames(json['authors']),
      seriesName: series is String ? series : null,
      seriesIndex: _asInt(json['seriesIndex']),
      status: _text(json['status']),
      libraryId: _asInt(json['libraryId']),
      libraryName: _text(json['libraryName']),
      publisher: _text(json['publisher']),
      publishedDate: _text(json['publishedDate']),
      publishedYear: _asInt(json['publishedYear']),
      language: _text(json['language']),
      pageCount: _asInt(json['pageCount']),
      isbn13: _text(json['isbn13']),
      rating: _asDouble(json['rating']),
      genres: _asStrings(json['genres']),
      tags: _asStrings(json['tags']),
      folderPath: _text(json['folderPath']),
      files: _parsed(json['files'], BookOrbitFile.fromJson),
      hasCover: _asBool(json['hasCover']),
      coverVersion: _text(json['coverVersion']),
      readingProgress: _asDouble(json['readingProgress']),
      readStatus: read is String ? read : null,
      addedAt: _asDate(json['addedAt']),
      updatedAt: _asDate(json['updatedAt']),
    );
  }
}

/// Reading progress for one file of one book.
class BookOrbitFileProgress {
  const BookOrbitFileProgress({
    this.fileId,
    this.percentage = 0,
    this.pageNumber,
    this.positionSeconds,
    this.cfi = '',
    this.updatedAt,
  });

  final int? fileId;
  final double percentage;
  final int? pageNumber;
  final int? positionSeconds;
  final String cfi;
  final DateTime? updatedAt;

  factory BookOrbitFileProgress.fromJson(Map<String, dynamic> json) =>
      BookOrbitFileProgress(
        fileId: _asInt(json['fileId']),
        percentage: _asDouble(json['percentage']) ?? 0,
        pageNumber: _asInt(json['pageNumber']),
        positionSeconds: _asInt(json['positionSeconds']),
        cfi: _text(json['cfi']),
        updatedAt: _asDate(json['textUpdatedAt'] ?? json['updatedAt']),
      );
}

/// One reading session of one book.
class BookOrbitSessionItem {
  const BookOrbitSessionItem({
    this.id,
    this.device = '',
    this.format = '',
    this.source = '',
    this.sessionType = '',
    this.startedAt,
    this.endedAt,
    this.durationSeconds,
    this.progressDelta,
    this.endProgress,
  });

  final int? id;
  final String device;
  final String format;
  final String source;
  final String sessionType;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int? durationSeconds;
  final double? progressDelta;
  final double? endProgress;

  factory BookOrbitSessionItem.fromJson(Map<String, dynamic> json) =>
      BookOrbitSessionItem(
        id: _asInt(json['id']),
        device: _text(json['device']),
        format: _text(json['format']),
        source: _text(json['source']),
        sessionType: _text(json['sessionType']),
        startedAt: _asDate(json['startedAt']),
        endedAt: _asDate(json['endedAt']),
        durationSeconds: _asInt(json['durationSeconds']),
        progressDelta: _asDouble(json['progressDelta']),
        endProgress: _asDouble(json['endProgress']),
      );
}

/// The aggregate reading statistics that ride with the sessions page.
class BookOrbitSessionStats {
  const BookOrbitSessionStats({
    this.totalSessions = 0,
    this.totalSeconds = 0,
    this.avgDurationSeconds,
    this.firstSessionAt,
    this.lastSessionAt,
    this.lastReadAt,
  });

  final int totalSessions;
  final int totalSeconds;
  final double? avgDurationSeconds;
  final DateTime? firstSessionAt;
  final DateTime? lastSessionAt;
  final DateTime? lastReadAt;

  factory BookOrbitSessionStats.fromJson(Map<String, dynamic> json) =>
      BookOrbitSessionStats(
        totalSessions: _asInt(json['totalSessions']) ?? 0,
        totalSeconds: _asInt(json['totalSeconds']) ?? 0,
        avgDurationSeconds: _asDouble(json['avgDurationSeconds']),
        firstSessionAt: _asDate(json['firstSessionAt']),
        lastSessionAt: _asDate(json['lastSessionAt']),
        lastReadAt: _asDate(json['lastReadAt']),
      );
}

/// `GET /books/:id/sessions`.
class BookOrbitSessions {
  const BookOrbitSessions({
    required this.items,
    required this.total,
    required this.stats,
  });

  final List<BookOrbitSessionItem> items;
  final int total;
  final BookOrbitSessionStats stats;

  factory BookOrbitSessions.fromJson(Map<String, dynamic> json) =>
      BookOrbitSessions(
        items: _parsed(json['items'], BookOrbitSessionItem.fromJson),
        total: _asInt(json['total']) ?? 0,
        stats: BookOrbitSessionStats.fromJson(_asMap(json['stats'])),
      );
}

/// One entry of the per-user reading history.
class BookOrbitHistoryItem {
  const BookOrbitHistoryItem({
    this.id,
    this.bookId,
    this.title = '',
    this.authors = const <String>[],
    this.seriesName,
    this.seriesIndex,
    this.format = '',
    this.outcome = '',
    this.progressPercent,
    this.readNumber,
    this.completedReads,
    this.sessions,
    this.seconds,
    this.startedOn,
    this.endedOn,
    this.pageCount,
    this.coverVersion = '',
  });

  final int? id;
  final int? bookId;
  final String title;
  final List<String> authors;
  final String? seriesName;
  final int? seriesIndex;
  final String format;

  /// 'completed' when the read was finished, otherwise the stopping point.
  final String outcome;
  final double? progressPercent;
  final int? readNumber;
  final int? completedReads;
  final int? sessions;
  final int? seconds;
  final DateTime? startedOn;
  final DateTime? endedOn;
  final int? pageCount;
  final String coverVersion;

  factory BookOrbitHistoryItem.fromJson(Map<String, dynamic> json) {
    final Object? series = json['seriesName'];
    return BookOrbitHistoryItem(
      id: _asInt(json['id']),
      bookId: _asInt(json['bookId']),
      title: _text(json['title']),
      authors: _authorNames(json['authors']),
      seriesName: series is String ? series : null,
      seriesIndex: _asInt(json['seriesIndex']),
      format: _text(json['format']),
      outcome: _text(json['outcome']),
      progressPercent: _asDouble(json['progressPercent']),
      readNumber: _asInt(json['readNumber']),
      completedReads: _asInt(json['completedReads']),
      sessions: _asInt(json['sessions']),
      seconds: _asInt(json['seconds']),
      startedOn: _asDate(json['startedOn']),
      endedOn: _asDate(json['endedOn']),
      pageCount: _asInt(json['pageCount']),
      coverVersion: _text(json['coverVersion']),
    );
  }
}

/// `GET /reading-history`.
class BookOrbitHistory {
  const BookOrbitHistory({
    required this.items,
    required this.total,
    required this.limit,
    required this.offset,
  });

  final List<BookOrbitHistoryItem> items;
  final int total;
  final int limit;
  final int offset;

  factory BookOrbitHistory.fromJson(Map<String, dynamic> json) =>
      BookOrbitHistory(
        items: _parsed(json['items'], BookOrbitHistoryItem.fromJson),
        total: _asInt(json['total']) ?? 0,
        limit: _asInt(json['limit']) ?? 0,
        offset: _asInt(json['offset']) ?? 0,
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

  bool get isSettled =>
      const <String>{'rejected', 'cancelled', 'available', 'failed'}
          .contains(status);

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
  });

  final int? id;
  final String username;
  final String email;
  final String displayName;

  factory BookOrbitUser.fromJson(Map<String, dynamic> json) {
    final Object? display = json['displayName'] ?? json['name'];
    return BookOrbitUser(
      id: _asInt(json['id']),
      username: _text(json['username']),
      email: _text(json['email']),
      displayName: display is String ? display : '',
    );
  }
}