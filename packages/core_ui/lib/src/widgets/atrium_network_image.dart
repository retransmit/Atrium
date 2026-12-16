import 'package:cached_network_image/cached_network_image.dart';
import 'package:core_networking/core_networking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';

import '../artwork_headers.dart';

/// A network image that carries the instance's configured headers.
///
/// Use this rather than `CachedNetworkImage` directly for anything served by
/// a user's own instance. It is a drop-in for the parameters the app actually
/// uses; the only difference is that it resolves the headers for the URL and
/// passes them along, which is what makes artwork work behind a forward-auth
/// proxy. See [ArtworkHeaders] for why that lookup is by URL.
class AtriumNetworkImage extends StatelessWidget {
  const AtriumNetworkImage({
    required this.imageUrl,
    super.key,
    this.fit,
    this.width,
    this.height,
    this.memCacheWidth,
    this.memCacheHeight,
    this.maxWidthDiskCache,
    this.maxHeightDiskCache,
    this.placeholder,
    this.errorWidget,
    this.imageBuilder,
    this.alignment = Alignment.center,
    this.filterQuality = FilterQuality.low,
    this.fadeInDuration = const Duration(milliseconds: 500),
    this.color,
    this.colorBlendMode,
  });

  final String imageUrl;
  final BoxFit? fit;
  final double? width;
  final double? height;
  final int? memCacheWidth;
  final int? memCacheHeight;
  final int? maxWidthDiskCache;
  final int? maxHeightDiskCache;
  final PlaceholderWidgetBuilder? placeholder;
  final LoadingErrorWidgetBuilder? errorWidget;
  final ImageWidgetBuilder? imageBuilder;
  final Alignment alignment;
  final FilterQuality filterQuality;
  final Duration fadeInDuration;
  final Color? color;
  final BlendMode? colorBlendMode;

  @override
  Widget build(BuildContext context) => CachedNetworkImage(
        imageUrl: imageUrl,
        cacheManager: atriumImageCacheManager,
        httpHeaders: ArtworkHeaders.forUrl(imageUrl),
        fit: fit,
        width: width,
        height: height,
        memCacheWidth: memCacheWidth,
        memCacheHeight: memCacheHeight,
        maxWidthDiskCache: maxWidthDiskCache,
        maxHeightDiskCache: maxHeightDiskCache,
        placeholder: placeholder,
        errorWidget: errorWidget,
        imageBuilder: imageBuilder,
        alignment: alignment,
        filterQuality: filterQuality,
        fadeInDuration: fadeInDuration,
        color: color,
        colorBlendMode: colorBlendMode,
      );
}

/// The same idea as [AtriumNetworkImage] for the places that need an
/// `ImageProvider` rather than a widget: `DecorationImage` backgrounds and
/// `PaletteGenerator`, which pulls the poster colours for the now-playing
/// cards and would otherwise fetch a login page and theme the card from it.
CachedNetworkImageProvider atriumImageProvider(
  String url, {
  int? maxWidth,
  int? maxHeight,
}) =>
    CachedNetworkImageProvider(
      url,
      headers: ArtworkHeaders.forUrl(url),
      cacheManager: atriumImageCacheManager,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );

/// Fetches artwork with a connection that follows the client certificate.
///
/// The default image cache builds one HTTP client for the whole session, at
/// the first image. Importing or removing a client certificate later would
/// not reach it until a restart, so posters behind mutual TLS stayed broken
/// (or kept presenting a removed certificate). This swaps the client when
/// [ClientCertificateTrust.revision] moves.
class CertificateAwareFileService extends FileService {
  int _revision = ClientCertificateTrust.revision;
  HttpFileService _inner = HttpFileService();

  HttpFileService get _current {
    if (_revision != ClientCertificateTrust.revision) {
      _revision = ClientCertificateTrust.revision;
      _inner = HttpFileService();
    }
    return _inner;
  }

  @visibleForTesting
  Object get debugInner => _current;

  @override
  Future<FileServiceResponse> get(String url, {Map<String, String>? headers}) =>
      _current.get(url, headers: headers);
}

class _AtriumImageCacheManager extends CacheManager with ImageCacheManager {
  _AtriumImageCacheManager()
      : super(
          Config(
            'atriumImageCache',
            fileService: CertificateAwareFileService(),
          ),
        );
}

/// The image cache every Atrium artwork widget uses. Pass it to
/// `CachedNetworkImage.evictFromCache` too.
final CacheManager atriumImageCacheManager = _AtriumImageCacheManager();
