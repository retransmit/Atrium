import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';

import 'models/bazarr_models.dart';

// What Bazarr's movie and series pages add to the shared media layout.

/// The hero card's status: subtitles complete, or how many are missing.
/// Styled like Radarr's Downloaded / Missing pill.
class BazarrSubtitleStatusPill extends StatelessWidget {
  const BazarrSubtitleStatusPill({
    required this.missing,
    required this.missingLabel,
    super.key,
  });

  /// Missing languages (a movie) or episodes missing one (a series).
  final int missing;

  /// "2 missing", "3 episodes missing".
  final String missingLabel;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final bool complete = missing == 0;
    final Color tint = complete ? cs.onPrimaryContainer : cs.onErrorContainer;
    return Container(
      decoration: BoxDecoration(
        color: complete ? cs.primaryContainer : cs.errorContainer,
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            complete ? Icons.check : Icons.warning_amber_rounded,
            size: 14,
            color: tint,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              complete ? 'Subtitles complete' : missingLabel,
              style: theme.textTheme.labelSmall?.copyWith(
                color: tint,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The rows of a Bazarr page's Details card, for the facts Bazarr has.
List<Widget> bazarrDetailRows({
  required List<BazarrLanguage> audio,
  required List<String> tags,
  String? path,
  String? sceneName,
  String? imdbId,
  int? tvdbId,
  String? lastAired,
}) {
  final String? aired = _formatDate(lastAired);
  return <Widget>[
    if (audio.isNotEmpty)
      MediaInfoRow(
        icon: Icons.volume_up_outlined,
        label: 'Audio',
        value: audio.map((BazarrLanguage l) => l.name).join(', '),
      ),
    if (aired != null)
      MediaInfoRow(icon: Icons.history, label: 'Last aired', value: aired),
    if (sceneName != null && sceneName.isNotEmpty)
      MediaInfoRow(
        icon: Icons.label_outline,
        label: 'Release',
        value: sceneName,
        maxLines: 3,
      ),
    if (path != null && path.isNotEmpty)
      MediaInfoRow(
        icon: Icons.folder_outlined,
        label: 'Path',
        value: path,
        maxLines: 3,
      ),
    if (tags.isNotEmpty)
      MediaInfoRow(
        icon: Icons.sell_outlined,
        label: 'Tags',
        value: tags.join(', '),
      ),
    if (imdbId != null && imdbId.isNotEmpty)
      MediaInfoRow(icon: Icons.tag, label: 'IMDb', value: imdbId),
    if (tvdbId != null && tvdbId > 0)
      MediaInfoRow(icon: Icons.tag, label: 'TVDB', value: '$tvdbId'),
  ];
}

/// "2010-03-01" from an ISO 8601 time; null when it doesn't parse.
String? _formatDate(String? iso) {
  if (iso == null || iso.isEmpty) return null;
  final DateTime? dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return null;
  return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';
}
