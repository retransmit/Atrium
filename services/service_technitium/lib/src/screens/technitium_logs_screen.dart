import 'package:core_models/core_models.dart';
import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/technitium_admin.dart';
import '../models/technitium_settings.dart';
import '../technitium_api.dart';
import '../technitium_providers.dart';

/// Maximum number of characters shown in the inline log preview.
///
/// The whole preview is one `SelectableText`, so an unbounded string costs a
/// single enormous text layout.
const int _maxLogPreviewChars = 20000;

/// Marker Technitium appends when it truncated the download.
const String _logTruncationMarker = '####___TRUNCATED___####';

/// Server log files & query logging configuration screen.
class TechnitiumLogsScreen extends ConsumerWidget {
  const TechnitiumLogsScreen({
    required this.instance,
    super.key,
  });

  final Instance instance;

  Future<void> _viewLog(
    BuildContext context,
    WidgetRef ref,
    String fileName,
  ) async {
    final TechnitiumApi api =
        await ref.read(technitiumApiProvider(instance).future);
    String content = '';
    try {
      content = await api.downloadLog(fileName);
    } catch (e) {
      content = 'Failed to load log: $e';
    }
    if (!context.mounted) return;
    // Technitium returns the *start* of the file, not the tail, so the newest
    // entries are the ones at the end of the download and the ones we drop.
    final bool truncatedByServer = content.contains(_logTruncationMarker);
    final String withoutMarker = truncatedByServer
        ? content
            .substring(0, content.indexOf(_logTruncationMarker))
            .trimRight()
        : content;
    final bool truncatedByPreview = withoutMarker.length > _maxLogPreviewChars;
    final String preview = truncatedByPreview
        ? '${withoutMarker.substring(0, _maxLogPreviewChars)}\n…'
        : withoutMarker;
    final String? notice = truncatedByServer || truncatedByPreview
        ? 'Showing the beginning of this log file'
            '${truncatedByServer ? ', which the server truncated at 1 MiB' : ''}'
            '${truncatedByPreview ? ', limited to the first '
                '${_maxLogPreviewChars ~/ 1000}k characters' : ''}.'
            ' Newest entries may not be shown.'
        : null;
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(fileName),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (notice != null) ...<Widget>[
                  Text(
                    notice,
                    style: Theme.of(ctx).textTheme.labelSmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: Insets.sm),
                ],
                SelectableText(
                  preview.isEmpty ? '(empty log file)' : preview,
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final AsyncValue<List<TechnitiumLogFile>> logsAsync =
        ref.watch(technitiumLogFilesProvider(instance));
    final AsyncValue<TechnitiumSettings> settingsAsync =
        ref.watch(technitiumSettingsProvider(instance));
    final TechnitiumActions actions =
        ref.read(technitiumActionsProvider(instance));

    /// Runs a mutation and surfaces any failure instead of discarding it.
    Future<void> run(
      String failureLabel,
      Future<void> Function() action,
    ) async {
      try {
        await action();
      } catch (e) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$failureLabel: $e')),
        );
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Server Logs'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Delete all logs',
            icon: Icon(Icons.delete_sweep_outlined, color: cs.error),
            onPressed: () => run('Failed to delete log files', () async {
              await actions.deleteAllLogFiles();
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Deleted all log files')),
              );
            }),
          ),
        ],
      ),
      body: EasyRefresh(
        onRefresh: () async {
          ref.invalidate(technitiumLogFilesProvider(instance));
          await actions.refreshSettings();
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(Insets.md),
          children: <Widget>[
            settingsAsync.maybeWhen(
              data: (TechnitiumSettings s) => Card(
                child: Column(
                  children: <Widget>[
                    SwitchListTile(
                      title: const Text('Log DNS Queries'),
                      subtitle: Text('Logging type: ${s.loggingType}'),
                      value: s.logQueries,
                      onChanged: (bool val) => run(
                        'Failed to update logging',
                        () => actions.updateSettings(
                          <String, dynamic>{'logQueries': val},
                        ),
                      ),
                    ),
                    const Divider(height: 1),
                    SwitchListTile(
                      title: const Text('Use Local Time in Logs'),
                      value: s.useLocalTime,
                      onChanged: (bool val) => run(
                        'Failed to update logging',
                        () => actions.updateSettings(
                          <String, dynamic>{'useLocalTime': val},
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              orElse: () => const SizedBox.shrink(),
            ),
            const SizedBox(height: Insets.md),
            Text(
              'Log Files',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.primary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            const SizedBox(height: Insets.xs),
            logsAsync.when(
              data: (List<TechnitiumLogFile> files) {
                if (files.isEmpty) {
                  return const Card(
                    child: ListTile(title: Text('No log files available')),
                  );
                }
                return Card(
                  child: Column(
                    children: <Widget>[
                      for (int i = 0; i < files.length; i++) ...<Widget>[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: Text(files[i].fileName),
                          subtitle: Text(files[i].size),
                          onTap: () =>
                              _viewLog(context, ref, files[i].fileName),
                          trailing: IconButton(
                            tooltip: 'Delete log',
                            icon: Icon(Icons.delete_outline, color: cs.error),
                            onPressed: () => run(
                              'Failed to delete ${files[i].fileName}',
                              () => actions.deleteLogFile(files[i].fileName),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
              loading: () => const Center(child: ExpressiveProgressIndicator()),
              error: (Object e, _) => Text('Failed to load logs: $e'),
            ),
          ],
        ),
      ),
    );
  }
}
