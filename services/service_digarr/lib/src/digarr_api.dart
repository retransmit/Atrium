import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';

import 'models/digarr_models.dart';

/// Digarr refused a request, or something that is not Digarr answered it.
class DigarrException implements Exception {
  const DigarrException(this.message, {this.status});

  final String message;

  /// The HTTP status, or null when the answer was not Digarr's.
  final int? status;

  @override
  String toString() => message;
}

/// Digarr took an approval, but what became of it is not known: it did not
/// say in time, or said something this version does not know.
class DigarrApprovalUnclear implements Exception {
  const DigarrApprovalUnclear();
}

/// Client for Digarr's REST API, authenticated with a personal API token
/// (`Authorization: Bearer`, attached by [AuthInterceptor]).
///
/// Every call acts as the token's user and sees only that user's
/// recommendations.
class DigarrApi {
  const DigarrApi(this._dio);

  final Dio _dio;

  static const String _base = 'api/v1';

  static const int pageSize = 50;

  /// The most Digarr returns at once.
  static const int maxPageSize = 200;

  /// An approval waits for Lidarr to add the artist and, for an album, to
  /// list its albums, which takes longer than an ordinary call.
  static const Duration approvalTimeout = Duration(minutes: 2);

  Future<Map<String, dynamic>> _send(
    Future<Response<dynamic>> Function() call,
  ) async {
    final Object? data;
    try {
      data = (await call()).data;
    } on DioException catch (e) {
      throw _refusal(e) ?? NetworkException.fromDio(e);
    }
    if (data is! Map) {
      throw const DigarrException('Digarr did not answer at this address.');
    }
    return data.cast<String, dynamic>();
  }

  /// `GET recommendations`, only the pending ones, best score first.
  Future<DigarrRecommendationPage> getPending({
    int limit = pageSize,
    int offset = 0,
  }) async {
    final Map<String, dynamic> data = await _send(
      () => _dio.get<dynamic>(
        '$_base/recommendations',
        queryParameters: <String, dynamic>{
          'status': 'pending',
          'sort': 'score_desc',
          'limit': limit,
          'offset': offset,
        },
      ),
    );
    final Object? items = data['items'];
    final Object? total = data['total'];
    if (items is! List || total is! num) {
      throw const DigarrException('Digarr did not answer at this address.');
    }
    return DigarrRecommendationPage(
      items: <DigarrRecommendation>[
        for (final Object? item in items)
          if (item is Map)
            DigarrRecommendation.fromJson(item.cast<String, dynamic>()),
      ],
      total: total.toInt(),
    );
  }

  /// How many recommendations are pending. The list route carries the total,
  /// so one item is enough to learn it.
  Future<int> getPendingCount() async => (await getPending(limit: 1)).total;

  /// `PATCH recommendations/{id}`, with no options: Digarr's own targets,
  /// quality profile and root folder apply. An artist is added without
  /// monitoring any album; an album is added on its own.
  Future<DigarrApproval> approve(int id) async {
    final Map<String, dynamic> data;
    try {
      data = await _send(() async {
        try {
          return await _dio.patch<dynamic>(
            '$_base/recommendations/$id',
            data: const <String, dynamic>{'status': 'approved'},
            options: Options(receiveTimeout: approvalTimeout),
          );
        } on DioException catch (e) {
          // Only here did the request arrive: nobody answered it in time, a
          // proxy gave up waiting, or the answer was cut short. Any other
          // timeout is the network's.
          if (e.type == DioExceptionType.receiveTimeout ||
              e.response?.statusCode == 504 ||
              e.error is FormatException) {
            throw const DigarrApprovalUnclear();
          }
          rethrow;
        }
      });
    } on DigarrException catch (e) {
      // A success that cannot be read may still have gone through.
      if (e.status == null) throw const DigarrApprovalUnclear();
      rethrow;
    }
    return DigarrApproval.fromJson(data) ?? (throw const DigarrApprovalUnclear());
  }

  /// `PATCH recommendations/{id}`, rejecting without a reason or a block.
  Future<void> reject(int id) => _send(
        () => _dio.patch<dynamic>(
          '$_base/recommendations/$id',
          data: const <String, dynamic>{'status': 'rejected'},
        ),
      );

  /// `GET pipeline/status`.
  Future<DigarrScanStatus> getScanStatus() async => DigarrScanStatus.fromJson(
        await _send(() => _dio.get<dynamic>('$_base/pipeline/status')),
      );

  /// `POST pipeline/run`. Digarr runs one scan at a time and queues the rest.
  Future<DigarrScanStart> startScan() async {
    final Map<String, dynamic> data =
        await _send(() => _dio.post<dynamic>('$_base/pipeline/run'));
    return switch (data['status']) {
      'queued' => DigarrScanStart.queued,
      'duplicate' => DigarrScanStart.alreadyActive,
      'started' => DigarrScanStart.started,
      _ => DigarrScanStart.unconfirmed,
    };
  }

  /// Digarr's own reason for refusing, or null when it gave none.
  ///
  /// Errors are RFC 9457 problems, whose `title` and `detail`
  /// [NetworkException] does not read.
  static DigarrException? _refusal(DioException e) {
    final int? status = e.response?.statusCode;
    final Object? body = e.response?.data;
    if (status == null || body is! Map) return null;
    final Object? type = body['type'];
    if (type is! String || !type.startsWith('/problems/')) return null;

    if (status == 401) {
      return DigarrException(
        'Digarr refused the API token. It may have expired or been revoked.',
        status: status,
      );
    }
    if (type == '/problems/token-read-only') {
      return DigarrException(
        'This API token is read-only. Create one with write scope in Digarr '
        'under Settings, Account.',
        status: status,
      );
    }
    for (final String key in const <String>['detail', 'title']) {
      final Object? reason = body[key];
      if (reason is String && reason.trim().isNotEmpty) {
        return DigarrException(reason.trim(), status: status);
      }
    }
    return null;
  }
}
