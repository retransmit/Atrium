import 'package:easy_refresh/easy_refresh.dart'
    show ClassicHeader, IndicatorPosition;
import 'package:flutter/material.dart';

import '../design_tokens.dart';
import 'atrium_network_image.dart';
import 'collapsed_title.dart';
import 'easy_refresh_wrapper.dart';
import 'expressive_progress_indicator.dart';

// The layout of a movie or series detail page, shared by the services that
// have one: a backdrop app bar that collapses to the title, round back and
// menu buttons that stay legible over the image, a poster card, info rows
// and a back-to-top button.

/// Height of the backdrop app bar before it collapses.
const double mediaBackdropHeight = 250;

/// A detail page: pull to refresh, a [MediaDetailSliverAppBar] and
/// [children] in a padded list, with a back-to-top button once scrolled.
///
/// [controller] is the caller's, so the page can scroll itself (to a
/// section, say).
class MediaDetailScaffold extends StatelessWidget {
  const MediaDetailScaffold({
    required this.controller,
    required this.title,
    required this.children,
    this.backdropUrl,
    this.actions = const <Widget>[],
    this.onRefresh,
    super.key,
  });

  final ScrollController controller;
  final String title;
  final String? backdropUrl;

  /// App bar actions; see [MediaAppBarButton].
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;
  final List<Widget> children;

  static const ClassicHeader _refreshHeader = ClassicHeader(
    position: IndicatorPosition.locator,
    dragText: 'Pull to refresh',
    armedText: 'Release ready',
    readyText: 'Refreshing...',
    processingText: 'Refreshing...',
    processedText: 'Succeeded',
    failedText: 'Failed',
    messageText: 'Last updated at %T',
  );

  @override
  Widget build(BuildContext context) {
    final Widget scrollView = CustomScrollView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: <Widget>[
        MediaDetailSliverAppBar(
          controller: controller,
          title: title,
          backdropUrl: backdropUrl,
          actions: actions,
        ),
        // The locator needs an EasyRefresh above it, which only a page with
        // pull to refresh gets.
        if (onRefresh != null) const HeaderLocator.sliver(),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            Insets.lg,
            Insets.sm,
            Insets.lg,
            Insets.xl,
          ),
          sliver: SliverList.list(children: children),
        ),
      ],
    );
    return Scaffold(
      floatingActionButton: MediaBackToTopButton(controller: controller),
      body: onRefresh == null
          ? scrollView
          : EasyRefresh(
              header: _refreshHeader,
              onRefresh: onRefresh,
              child: scrollView,
            ),
    );
  }
}

/// The pinned app bar of a detail page: [backdropUrl] behind it while
/// expanded, the title once collapsed.
class MediaDetailSliverAppBar extends StatelessWidget {
  const MediaDetailSliverAppBar({
    required this.controller,
    required this.title,
    this.backdropUrl,
    this.actions = const <Widget>[],
    super.key,
  });

  final ScrollController controller;
  final String title;
  final String? backdropUrl;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    return SliverAppBar(
      expandedHeight: mediaBackdropHeight,
      pinned: true,
      backgroundColor: cs.surface,
      surfaceTintColor: cs.surfaceTint,
      leading: MediaAppBarButton(
        controller: controller,
        margin: EdgeInsets.zero,
        builder: (Color iconColor) => IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          icon: Icon(Icons.arrow_back, size: 20, color: iconColor),
          onPressed: () => Navigator.maybePop(context),
          padding: EdgeInsets.zero,
        ),
      ),
      actions: actions,
      title: CollapsedTitle(controller: controller, title: title),
      flexibleSpace: FlexibleSpaceBar(
        background: MediaBackdrop(imageUrl: backdropUrl),
      ),
    );
  }
}

/// A round app bar button that stays legible over the backdrop: white on a
/// dark bubble while expanded, fading to a plain icon as the bar collapses.
/// [builder] gets the icon color for the current scroll position.
class MediaAppBarButton extends StatefulWidget {
  const MediaAppBarButton({
    required this.controller,
    required this.builder,
    this.margin = const EdgeInsets.only(right: 16),
    super.key,
  });

  final ScrollController controller;
  final Widget Function(Color iconColor) builder;
  final EdgeInsetsGeometry margin;

  @override
  State<MediaAppBarButton> createState() => _MediaAppBarButtonState();
}

class _MediaAppBarButtonState extends State<MediaAppBarButton> {
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void didUpdateWidget(covariant MediaAppBarButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || !widget.controller.hasClients) return;
    const double collapseAt = mediaBackdropHeight - kToolbarHeight;
    final double progress =
        (widget.controller.offset / collapseAt).clamp(0.0, 1.0);
    if (progress != _progress) {
      setState(() => _progress = progress);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final Color iconColor = Color.lerp(Colors.white, cs.onSurface, _progress)!;
    return Center(
      child: Container(
        width: 38,
        height: 38,
        margin: widget.margin,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.35 * (1 - _progress)),
        ),
        child: widget.builder(iconColor),
      ),
    );
  }
}

/// The backdrop image, darkened at the top for the status bar and buttons
/// and melting into the surface at the bottom. Without an image, a tonal
/// fill.
class MediaBackdrop extends StatelessWidget {
  const MediaBackdrop({this.imageUrl, super.key});

  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String? url = imageUrl;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (url != null)
          AtriumNetworkImage(
            imageUrl: url,
            fit: BoxFit.cover,
            memCacheWidth: 1080,
            errorWidget: (_, __, ___) =>
                ColoredBox(color: cs.surfaceContainerHigh),
          )
        else
          ColoredBox(color: cs.surfaceContainerHigh),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.black.withValues(alpha: 0.45),
                Colors.transparent,
              ],
              stops: const <double>[0.0, 0.45],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                cs.surface.withValues(alpha: 0.0),
                cs.surface.withValues(alpha: 0.6),
                cs.surface,
              ],
              stops: const <double>[0.3, 0.75, 1.0],
            ),
          ),
        ),
      ],
    );
  }
}

/// A 110×165 poster with a soft shadow; [fallbackIcon] while there's no
/// image or it fails to load. [heroTag] animates it from a list's poster.
class MediaPoster extends StatelessWidget {
  const MediaPoster({
    required this.fallbackIcon,
    this.imageUrl,
    this.heroTag,
    super.key,
  });

  final String? imageUrl;
  final IconData fallbackIcon;
  final Object? heroTag;

  @override
  Widget build(BuildContext context) {
    final ColorScheme cs = Theme.of(context).colorScheme;
    final String? url = imageUrl;
    final Widget fallback = ColoredBox(
      color: cs.surfaceContainerHighest,
      child: Center(child: Icon(fallbackIcon, color: cs.outline, size: 32)),
    );
    final Widget poster = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Radii.md),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.md),
        child: SizedBox(
          width: 110,
          height: 165,
          child: url == null
              ? fallback
              : AtriumNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  memCacheWidth: 500,
                  placeholder: (_, __) => ColoredBox(
                    color: cs.surfaceContainerHighest,
                    child: const Center(
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: ExpressiveProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                  errorWidget: (_, __, ___) => fallback,
                ),
        ),
      ),
    );
    final Object? tag = heroTag;
    return tag == null ? poster : Hero(tag: tag, child: poster);
  }
}

/// The card at the top of a detail page: [poster], the title, [chips]
/// (year, runtime, …), a [status] pill and any [children] below it.
class MediaHeroCard extends StatelessWidget {
  const MediaHeroCard({
    required this.poster,
    required this.title,
    this.chips = const <Widget>[],
    this.status,
    this.children = const <Widget>[],
    super.key,
  });

  final Widget poster;
  final String title;

  /// Usually [MediaMetaChip]s.
  final List<Widget> chips;
  final Widget? status;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    final Widget? status = this.status;
    return Container(
      decoration: BoxDecoration(
        color: cs.primaryContainer.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(Radii.xl),
      ),
      padding: const EdgeInsets.all(Insets.lg),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          poster,
          const SizedBox(width: Insets.lg),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                if (chips.isNotEmpty) ...<Widget>[
                  const SizedBox(height: Insets.md),
                  Wrap(
                    spacing: Insets.xs,
                    runSpacing: Insets.xs,
                    children: chips,
                  ),
                ],
                if (status != null) ...<Widget>[
                  const SizedBox(height: Insets.md),
                  status,
                ],
                if (children.isNotEmpty) ...<Widget>[
                  const SizedBox(height: Insets.md),
                  ...children,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A small pill for one fact in a [MediaHeroCard]: "2010", "112 min".
class MediaMetaChip extends StatelessWidget {
  const MediaMetaChip({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: cs.outlineVariant.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(Radii.xl),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: cs.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// A tonal card of [MediaInfoRow]s (path, dates, ids).
class MediaInfoCard extends StatelessWidget {
  const MediaInfoCard({required this.rows, this.title, super.key});

  final List<Widget> rows;

  /// Shown above the rows, like the page's other section titles.
  final String? title;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? title = this.title;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Insets.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(Radii.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (title != null) ...<Widget>[
            Text(
              title,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: Insets.md),
          ],
          for (int i = 0; i < rows.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(height: Insets.sm),
            rows[i],
          ],
        ],
      ),
    );
  }
}

/// An icon, a small label and its value, for a [MediaInfoCard].
class MediaInfoRow extends StatelessWidget {
  const MediaInfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.maxLines = 2,
    super.key,
  });

  final IconData icon;
  final String label;
  final String value;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme cs = theme.colorScheme;
    return MergeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 16, color: cs.outline),
          const SizedBox(width: Insets.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: cs.outline,
                  ),
                ),
                Text(
                  value,
                  style: theme.textTheme.bodySmall,
                  maxLines: maxLines,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A small floating button that scrolls [controller] back to the top; it
/// appears once the page is scrolled half a screen down.
class MediaBackToTopButton extends StatefulWidget {
  const MediaBackToTopButton({required this.controller, super.key});

  final ScrollController controller;

  @override
  State<MediaBackToTopButton> createState() => _MediaBackToTopButtonState();
}

class _MediaBackToTopButtonState extends State<MediaBackToTopButton> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void didUpdateWidget(covariant MediaBackToTopButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScroll);
      widget.controller.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (!mounted) return;
    final bool show = widget.controller.hasClients &&
        widget.controller.offset >= MediaQuery.sizeOf(context).height * 0.5;
    if (show != _show) {
      setState(() => _show = show);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _show ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      child: AnimatedOpacity(
        opacity: _show ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        child: FloatingActionButton.small(
          tooltip: 'Back to top',
          onPressed: () => widget.controller.animateTo(
            0,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          ),
          child: const Icon(Icons.arrow_upward),
        ),
      ),
    );
  }
}
