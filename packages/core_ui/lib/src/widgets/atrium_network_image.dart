import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:core_networking/core_networking.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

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

/// Fetches artwork, presenting the client certificate only to the hosts of
/// instances that opted in.
///
/// The default image cache builds one HTTP client for the whole session, so
/// this keeps its own: a plain one for every other host, and one carrying
/// the certificate, rebuilt when [ClientCertificateTrust.revision] or
/// [ProxyRouting.revision] moves so a change applies without a restart.
class CertificateAwareFileService extends FileService {
  CertificateAwareFileService({
    http.Client Function()? plainClient,
    http.Client Function(ClientCertificate certificate)? certificateClient,
  })  : _makePlainClient = plainClient ?? http.Client.new,
        _makeCertificateClient = certificateClient ??
            ((ClientCertificate c) =>
                IOClient(HttpClient(context: c.context())));

  static const int _maxRedirects = 5;

  final http.Client Function() _makePlainClient;
  final http.Client Function(ClientCertificate) _makeCertificateClient;
  http.Client? _plainClient;
  int _plainProxyRevision = -1;
  (int, int) _revision = (-1, -1);
  http.Client? _withCertificate;

  // Built on demand and again after a proxy change: the proxy is fixed
  // into a client when it is built.
  http.Client get _plain {
    if (_plainClient == null ||
        _plainProxyRevision != ProxyRouting.revision) {
      _plainProxyRevision = ProxyRouting.revision;
      _plainClient?.close();
      _plainClient = _makePlainClient();
    }
    return _plainClient!;
  }

  http.Client _clientFor(String url) {
    final ClientCertificate? cert = ClientCertificateTrust.current;
    if (cert == null) {
      // Removed: drop the old certificate connection now.
      _withCertificate?.close();
      _withCertificate = null;
      _revision = (-1, -1);
      return _plain;
    }
    if (!ClientCertificateTrust.presentsTo(url)) return _plain;
    final (int, int) now =
        (ClientCertificateTrust.revision, ProxyRouting.revision);
    if (_revision != now || _withCertificate == null) {
      _revision = now;
      _withCertificate?.close();
      _withCertificate = _makeCertificateClient(cert);
    }
    return _withCertificate!;
  }

  @visibleForTesting
  Object debugClientFor(String url) => _clientFor(url);

  @visibleForTesting
  bool debugUsesCertificate(String url) => !identical(_clientFor(url), _plain);

  /// Follows redirects itself, choosing the client again at every hop, so a
  /// redirect off an opted-in host never carries the certificate onward.
  /// The instance's headers only go to the host they were meant for.
  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final Uri origin = Uri.parse(url);
    Uri target = origin;
    for (int hop = 0; ; hop++) {
      final http.Request request = http.Request('GET', target)
        ..followRedirects = false;
      final bool sameOrigin = target.scheme == origin.scheme &&
          target.host == origin.host &&
          target.port == origin.port;
      if (headers != null && sameOrigin) {
        request.headers.addAll(headers);
      }
      // The certificate only goes to the scheme, host and port the request
      // started on, even if a redirect lands on another opted-in host.
      final http.Client client =
          sameOrigin ? _clientFor(target.toString()) : _plain;
      final http.StreamedResponse response = await client.send(request);
      final String? location = response.headers['location'];
      final bool redirect = response.statusCode >= 300 &&
          response.statusCode < 400 &&
          location != null;
      if (!redirect || hop >= _maxRedirects) {
        return HttpGetResponse(response);
      }
      await response.stream.drain<void>();
      target = target.resolve(location);
    }
  }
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
