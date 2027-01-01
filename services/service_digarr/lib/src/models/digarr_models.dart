import 'dart:convert';

/// One recommendation waiting for a decision: an artist, or one album by an
/// artist.
class DigarrRecommendation {
  const DigarrRecommendation({
    required this.id,
    required this.artistName,
    required this.score,
    this.isAlbum = false,
    this.albumTitle,
    this.genres = const <String>[],
    this.imageUrl,
  });

  factory DigarrRecommendation.fromJson(Map<String, dynamic> json) {
    final Object? rawArtist = json['artist'];
    final Map<dynamic, dynamic> artist =
        rawArtist is Map ? rawArtist : const <dynamic, dynamic>{};
    final Object? genres = artist['genres'];
    return DigarrRecommendation(
      id: (json['id'] as num).toInt(),
      artistName: _text(artist['name']) ?? 'Unknown artist',
      score: switch (json['score']) {
        final num n => n.toDouble(),
        _ => 0,
      },
      // Without its id Digarr cannot add the album, and adds the artist.
      isAlbum: json['kind'] == 'album' &&
          _text(json['recommendedReleaseGroupId']) != null,
      albumTitle: _text(json['recommendedReleaseGroupTitle']),
      genres: <String>[
        if (genres is List)
          for (final Object? genre in genres) ?_text(genre),
      ],
      imageUrl: _webUrl(artist['imageUrl']),
    );
  }

  final int id;
  final String artistName;

  /// Digarr's score, from 0 to 1.
  final double score;

  /// Whether approving adds one album rather than the artist.
  final bool isAlbum;
  final String? albumTitle;
  final List<String> genres;

  /// The artist's picture. Digarr sends the address of the provider it found
  /// the picture at, not one of its own.
  final String? imageUrl;

  /// What is being recommended: the album for an album, else the artist.
  String get title => isAlbum ? albumTitle ?? artistName : artistName;

  int get scorePercent => (score.clamp(0, 1) * 100).round();
}

/// One page of `GET recommendations`.
class DigarrRecommendationPage {
  const DigarrRecommendationPage({required this.items, required this.total});

  final List<DigarrRecommendation> items;

  /// How many recommendations match on the server, this page included.
  final int total;

  /// Whether a page read from the top leaves some out. Digarr counts apart
  /// from reading, so an empty page can come with a total.
  bool get hasMore => items.isNotEmpty && items.length < total;
}

/// What became of an approval.
enum DigarrApprovalStatus {
  /// Lidarr has it.
  added,

  /// Approved, without Lidarr: another target took it, or none is set up.
  approved,

  /// Lidarr was unavailable, and Digarr keeps retrying by itself.
  waiting,

  /// No target took it.
  failed,

  /// The account needs an admin's approval, and the request is filed.
  requested,
}

/// Digarr's answer to an approval.
///
/// Digarr answers 200 even when every target refused, so the outcome is in
/// the body and never in the HTTP status.
class DigarrApproval {
  const DigarrApproval({
    required this.status,
    this.reachedTarget = false,
    this.problems = const <String>[],
  });

  /// Null when Digarr names an outcome this version does not know.
  static DigarrApproval? fromJson(Map<String, dynamic> json) {
    final DigarrApprovalStatus? status = switch (json['status']) {
      'added_to_lidarr' => DigarrApprovalStatus.added,
      'approved' => DigarrApprovalStatus.approved,
      'waiting' => DigarrApprovalStatus.waiting,
      'add_failed' => DigarrApprovalStatus.failed,
      'requested' => DigarrApprovalStatus.requested,
      _ => null,
    };
    if (status == null) return null;
    final Object? actions = json['targetActions'];
    final Object? summary = json['targetSummary'];
    final Object? failures = summary is Map ? summary['failures'] : null;
    final Object? warnings = summary is Map ? summary['warnings'] : null;
    return DigarrApproval(
      status: status,
      reachedTarget: actions is Map && actions.isNotEmpty,
      problems: <String>[
        if (failures is List)
          for (final Object? failure in failures)
            if (failure is Map)
              '${_text(failure['name']) ?? 'Target'}: '
                  '${_targetReason(failure['error'])}',
        if (warnings is List)
          for (final Object? warning in warnings) ?_text(warning),
      ],
    );
  }

  final DigarrApprovalStatus status;

  /// Whether the approval was sent to any download target at all.
  final bool reachedTarget;

  /// What went wrong at single targets, which can happen beside a success.
  final List<String> problems;

  /// The outcome in words, for [item].
  String describe(DigarrRecommendation item) {
    final String title = item.title;
    final String outcome = switch (status) {
      DigarrApprovalStatus.added => item.isAlbum
          ? '$title was added to Lidarr.'
          : '$title was added to Lidarr. Approving does not monitor any '
              'albums.',
      DigarrApprovalStatus.approved => reachedTarget
          ? '$title was approved and sent on.'
          : '$title was approved, but nothing was added: your Digarr account '
              'has no download target.',
      DigarrApprovalStatus.waiting =>
        'Lidarr could not take $title right now. Digarr keeps retrying for '
            '24 hours.',
      DigarrApprovalStatus.failed => reachedTarget
          ? '$title could not be added.'
          : '$title could not be added: your Digarr account has no download '
              'target for it.',
      DigarrApprovalStatus.requested =>
        '$title was sent to an admin for approval.',
    };
    return problems.isEmpty ? outcome : '$outcome ${problems.join('. ')}';
  }
}

/// Whether a discovery scan is running or waiting its turn.
///
/// An admin token sees every scan. Any other token sees only its own user's.
class DigarrScanStatus {
  const DigarrScanStatus({
    this.running = false,
    this.stage,
    this.message,
    this.queuePosition = 0,
  });

  factory DigarrScanStatus.fromJson(Map<String, dynamic> json) =>
      DigarrScanStatus(
        running: json['running'] == true,
        stage: _text(json['stage']),
        message: _text(json['message']),
        queuePosition: switch (json['queuePosition']) {
          final num n => n.toInt(),
          _ => 0,
        },
      );

  final bool running;
  final String? stage;

  /// What the scan is doing, in the language set in Digarr.
  final String? message;

  /// This user's place in the queue, or 0 when not queued.
  final int queuePosition;

  bool get queued => !running && queuePosition > 0;

  bool get active => running || queued;
}

/// How Digarr took a request to start a scan.
enum DigarrScanStart {
  started,
  queued,
  alreadyActive,

  /// It answered, but with nothing that says what became of the request.
  unconfirmed,
}

/// Why a target refused, from Digarr's text for it.
///
/// For an HTTP error that text is the status, the target's address and its
/// raw answer. Lidarr's answer holds its own sentence, which reads better.
String _targetReason(Object? error) {
  final String? text = _text(error);
  if (text == null) return 'no reason given';
  final RegExpMatch? http =
      RegExp(r'^(HTTP \d+) from \S+: (.+)$', dotAll: true).firstMatch(text);
  if (http == null) return text;
  // Digarr's own note is worth showing. A proxy's page is not.
  final String note = http
      .group(2)!
      .split('<')
      .first
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceFirst(RegExp(r'[:\s]+$'), '');
  final String fallback = note.isEmpty || note.length > 160
      ? http.group(1)!
      : '${http.group(1)}, $note';
  final Object? answer;
  try {
    answer = jsonDecode(http.group(2)!);
  } on FormatException {
    return fallback;
  }
  final List<String> reasons = <String>[
    for (final Object? part in answer is List ? answer : <Object?>[answer])
      if (part is Map) ?(_text(part['errorMessage']) ?? _text(part['message'])),
  ];
  return reasons.isEmpty ? http.group(1)! : reasons.join('. ');
}

String? _text(Object? value) {
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String? _webUrl(Object? value) {
  final String? text = _text(value);
  final Uri? uri = text == null ? null : Uri.tryParse(text);
  return uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty
      ? text
      : null;
}
