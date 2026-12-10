import 'package:core_networking/core_networking.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'models/glances_stats.dart';

class GlancesApi {
  GlancesApi(this._dio);

  final Dio _dio;

  String? _apiPrefix;

  /// `api/5` for Glances 5, `api/4` for Glances 4, null until the first
  /// [getStats] has found out.
  @visibleForTesting
  String? get apiPrefix => _apiPrefix;

  /// Glances 5 serves only `/api/5` and Glances 4 only `/api/4`, each
  /// answering 404 on the other's. Asked once, and asked again after a
  /// failed check or a 404 on the stats (a server upgraded since). Only a
  /// JSON answer counts as Glances 5: a proxy may answer any path with a page.
  Future<String> _prefix() async {
    final String? known = _apiPrefix;
    if (known != null) {
      return known;
    }
    try {
      final Response<dynamic> resp = await _dio.get<dynamic>('api/5/core');
      return _apiPrefix = resp.data is Map ? 'api/5' : 'api/4';
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return _apiPrefix = 'api/4';
      }
      rethrow;
    }
  }

  /// Glances 5 wraps list plugins as `{"data": [...]}`; Glances 4 sends the
  /// list itself.
  static List<dynamic> _list(dynamic body) {
    if (body is List) {
      return body;
    }
    if (body is Map && body['data'] is List) {
      return body['data'] as List<dynamic>;
    }
    return const <dynamic>[];
  }

  Future<GlancesStats> getStats() async {
    try {
      final String api = await _prefix();
      final bool v5 = api == 'api/5';
      final List<Response<dynamic>> responses =
          await Future.wait(<Future<Response<dynamic>>>[
        _dio.get<dynamic>('$api/cpu'),
        _dio.get<dynamic>('$api/percpu'),
        _dio.get<dynamic>('$api/core'),
        _dio.get<dynamic>('$api/sensors'),
        _dio.get<dynamic>('$api/mem'),
        _dio.get<dynamic>('$api/memswap'),
        _dio.get<dynamic>('$api/network'),
        _dio.get<dynamic>('$api/fs'),
        _dio.get<dynamic>('$api/uptime'),
      ]);

      final Map<String, dynamic> cpuData =
          responses[0].data as Map<String, dynamic>;
      final List<dynamic> perCpuData = _list(responses[1].data);
      final Map<String, dynamic> coreData =
          responses[2].data as Map<String, dynamic>;
      final List<dynamic> sensorsData = _list(responses[3].data);
      final Map<String, dynamic> memData =
          responses[4].data as Map<String, dynamic>;
      final Map<String, dynamic> swapData =
          responses[5].data as Map<String, dynamic>;
      final List<dynamic> networkData = _list(responses[6].data);
      final List<dynamic> fsData = _list(responses[7].data);
      final dynamic uptimeData = responses[8].data;

      final int physCores = (coreData['phys'] as num?)?.toInt() ?? 0;
      final int logCores = (coreData['log'] as num?)?.toInt() ?? 0;
      final double cpuTotal = (cpuData['total'] as num?)?.toDouble() ?? 0.0;

      double packageTemp = 0.0;
      if (sensorsData.isNotEmpty) {
        final Iterable<dynamic> packageSensors = sensorsData.where(
          (dynamic s) => ((s as Map<String, dynamic>)['label'] as String)
              .toLowerCase()
              .contains('package'),
        );
        if (packageSensors.isNotEmpty) {
          packageTemp =
              ((packageSensors.first as Map<String, dynamic>)['value'] as num)
                  .toDouble();
        } else {
          final Iterable<dynamic> coreSensors = sensorsData.where(
            (dynamic s) => ((s as Map<String, dynamic>)['label'] as String)
                .toLowerCase()
                .contains('core'),
          );
          if (coreSensors.isNotEmpty) {
            double sum = 0;
            for (final dynamic s in coreSensors) {
              sum += ((s as Map<String, dynamic>)['value'] as num).toDouble();
            }
            packageTemp = sum / coreSensors.length;
          }
        }
      }

      final List<GlancesCpuCore> cores = perCpuData.map((dynamic c) {
        final Map<String, dynamic> cMap = c as Map<String, dynamic>;
        final int id = (cMap['cpu_number'] as num?)?.toInt() ?? 0;
        final double usage = (cMap['total'] as num?)?.toDouble() ?? 0.0;

        double coreTemp = 0.0;
        final Iterable<dynamic> coreSensor = sensorsData.where(
          (dynamic s) =>
              ((s as Map<String, dynamic>)['label'] as String).toLowerCase() ==
              'core $id',
        );
        if (coreSensor.isNotEmpty) {
          coreTemp =
              ((coreSensor.first as Map<String, dynamic>)['value'] as num)
                  .toDouble();
        }

        return GlancesCpuCore(id: id, usage: usage, temp: coreTemp);
      }).toList();

      final GlancesMemory memory = GlancesMemory(
        percentage: (memData['percent'] as num?)?.toDouble() ?? 0.0,
        used: (memData['used'] as num?)?.toInt() ?? 0,
        total: (memData['total'] as num?)?.toInt() ?? 0,
      );

      final GlancesSwap swap = GlancesSwap(
        percentage: (swapData['percent'] as num?)?.toDouble() ?? 0.0,
        used: (swapData['used'] as num?)?.toInt() ?? 0,
        total: (swapData['total'] as num?)?.toInt() ?? 0,
      );

      final List<GlancesNetwork> network = networkData.map((dynamic n) {
        final Map<String, dynamic> map = n as Map<String, dynamic>;
        return GlancesNetwork(
          interface: map['interface_name'] as String? ?? 'Unknown',
          // Glances 5 renamed the per-second rates to bytes_recv/bytes_sent;
          // in Glances 4 those names are counters.
          rxSpeed: (map[v5 ? 'bytes_recv' : 'bytes_recv_rate_per_sec']
                      as num?)
                  ?.toInt() ??
              0,
          txSpeed: (map[v5 ? 'bytes_sent' : 'bytes_sent_rate_per_sec']
                      as num?)
                  ?.toInt() ??
              0,
        );
      }).toList();

      final List<GlancesDisk> disks = fsData.map((dynamic d) {
        final Map<String, dynamic> map = d as Map<String, dynamic>;
        return GlancesDisk(
          path: map['mnt_point'] as String? ?? 'Unknown',
          percentage: (map['percent'] as num?)?.toDouble() ?? 0.0,
          used: (map['used'] as num?)?.toInt() ?? 0,
          total: (map['size'] as num?)?.toInt() ?? 0,
          device: map['device_name'] as String? ?? '',
          fsType: map['fs_type'] as String? ?? '',
        );
      }).toList();

      final RegExp uptimeRegex = RegExp(
        r'(?:(?<days>[0-9]+) days?, )?(?<hours>[0-9]+):(?<minutes>[0-9]+):(?<seconds>[0-9]+)',
      );
      int days = 0;
      int hours = 0;
      int minutes = 0;
      int seconds = 0;
      // Glances 5 sends {"seconds": N}; Glances 4 "59 days, 3:06:59".
      final Object? upSeconds = uptimeData is Map ? uptimeData['seconds'] : null;
      final RegExpMatch? match = upSeconds is num
          ? null
          : uptimeRegex.firstMatch(uptimeData.toString());
      if (upSeconds is num) {
        final int total = upSeconds.toInt();
        days = total ~/ 86400;
        hours = total % 86400 ~/ 3600;
        minutes = total % 3600 ~/ 60;
        seconds = total % 60;
      } else if (match != null) {
        days = int.tryParse(match.namedGroup('days') ?? '0') ?? 0;
        hours = int.tryParse(match.namedGroup('hours') ?? '0') ?? 0;
        minutes = int.tryParse(match.namedGroup('minutes') ?? '0') ?? 0;
        seconds = int.tryParse(match.namedGroup('seconds') ?? '0') ?? 0;
      }
      final int totalSeconds =
          (days * 86400) + (hours * 3600) + (minutes * 60) + seconds;

      final GlancesUptime uptime = GlancesUptime(
        days: days,
        hours: hours,
        minutes: minutes,
        seconds: seconds,
        totalSeconds: totalSeconds,
      );

      // GPU is optional: many servers have no GPU and the plugin may be
      // absent (a 404). Fetch it on its own so a missing endpoint can never
      // break the core stats above.
      final List<GlancesGpu> gpus = await _getGpus(api);

      return GlancesStats(
        cpu: GlancesCpu(
          physicalCores: physCores,
          logicalCores: logCores,
          totalUsage: cpuTotal,
          packageTemp: packageTemp,
          cores: cores,
        ),
        memory: memory,
        swap: swap,
        network: network,
        disks: disks,
        uptime: uptime,
        gpus: gpus,
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        _apiPrefix = null;
      }
      throw NetworkException.fromDio(e);
    }
  }

  /// Glances `/gpu` returns a list of GPUs with `proc` (utilisation %), `mem`
  /// (memory %), `temperature` and `name`. Returns an empty list on any error
  /// (no GPU, plugin disabled, older server) so the core stats never fail.
  Future<List<GlancesGpu>> _getGpus(String api) async {
    try {
      final Response<dynamic> resp = await _dio.get<dynamic>('$api/gpu');
      return _list(resp.data).map((dynamic g) {
        final Map<String, dynamic> map = g as Map<String, dynamic>;
        return GlancesGpu(
          name: map['name'] as String? ?? 'GPU',
          proc: (map['proc'] as num?)?.toDouble() ?? 0.0,
          mem: (map['mem'] as num?)?.toDouble() ?? 0.0,
          temp: (map['temperature'] as num?)?.toDouble() ?? 0.0,
        );
      }).toList();
    } catch (_) {
      return const <GlancesGpu>[];
    }
  }
}
