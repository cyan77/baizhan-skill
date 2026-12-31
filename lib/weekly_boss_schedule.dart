import 'dart:convert';
import 'dart:io';

/// Weekly reset follows China server time, independent of the device timezone.
String chinaWeekKey(DateTime time) {
  final china = time.toUtc().add(const Duration(hours: 8));
  final monday = DateTime.utc(china.year, china.month, china.day)
      .subtract(Duration(days: china.weekday - DateTime.monday));
  return monday.toIso8601String().substring(0, 10);
}

const weeklyBossRetryInterval = Duration(minutes: 10);

/// Beijing Monday 11:00 expressed as an absolute UTC instant.
DateTime chinaWeeklyBossRefreshAt(DateTime time) {
  final china = time.toUtc().add(const Duration(hours: 8));
  final monday = DateTime.utc(china.year, china.month, china.day)
      .subtract(Duration(days: china.weekday - DateTime.monday));
  return monday.add(const Duration(hours: 3));
}

/// A cached schedule may be fetched manually before 11:00. It is still
/// necessary to perform the scheduled refresh at/after the weekly deadline.
String? completedWeeklyBossRefresh(DateTime now, WeeklyBossSchedule schedule) =>
    schedule.isCurrent(now) && !now.isBefore(chinaWeeklyBossRefreshAt(now))
        ? schedule.week
        : null;

/// Due immediately if the current week's automatic refresh was missed.
DateTime nextWeeklyBossRefreshAt(DateTime now,
    {String? completedWeek, DateTime? retryAt}) {
  final due = chinaWeeklyBossRefreshAt(now);
  if (now.isBefore(due)) return due;
  if (completedWeek == chinaWeekKey(now)) {
    return due.add(const Duration(days: 7));
  }
  // Ignore any retry carried over from a previous week or scheduled before
  // the current week's 11:00 deadline.
  if (retryAt != null && retryAt.isAfter(now) && !retryAt.isBefore(due)) {
    return retryAt;
  }
  return now.toUtc();
}

/// Repaint at the calendar-week boundary even before the next 11:00 fetch.
DateTime nextWeeklyBossWakeAt(DateTime now, DateTime nextRefresh) {
  final nextWeekStart = chinaWeeklyBossRefreshAt(now)
      .add(const Duration(days: 7))
      .subtract(const Duration(hours: 11));
  return nextWeekStart.isBefore(nextRefresh) ? nextWeekStart : nextRefresh;
}

class WeeklyBossSchedule {
  WeeklyBossSchedule(this.week, Map<String, List<int>> floors)
      : floors = Map.unmodifiable({
          for (final entry in floors.entries)
            entry.key: List<int>.unmodifiable(entry.value),
        });
  final String week;
  final Map<String, List<int>> floors;

  bool isCurrent(DateTime now) => week == chinaWeekKey(now);

  static const _aliases = <String, List<String>>{
    '青年谢云流': ['谢云流·青年'],
    '谢云流·青年': ['青年谢云流'],
    '杜姬欣/钱宗龙': ['杜姬欣', '钱宗龙', '钱宗龙杜姬欣', '钱宗龙/杜姬欣'],
    '钱宗龙/杜姬欣': ['杜姬欣', '钱宗龙', '钱宗龙杜姬欣', '杜姬欣/钱宗龙'],
    '杜姬欣': ['钱宗龙杜姬欣', '杜姬欣/钱宗龙'],
    '钱宗龙': ['钱宗龙杜姬欣', '杜姬欣/钱宗龙'],
  };

  List<int> floorsFor(String name) {
    final result = <int>{
      for (final alias in [name, ...?_aliases[name]]) ...?floors[alias],
    };
    return result.toList()..sort();
  }

  Map<String, dynamic> toJson() => {'week': week, 'floors': floors};

  factory WeeklyBossSchedule.fromJson(Map<String, dynamic> json) {
    final week = json['week'];
    final raw = json['floors'];
    if (week is! String || raw is! Map) {
      throw const FormatException('首领地图缓存格式错误');
    }
    final floors = <String, List<int>>{
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is List)
          entry.key as String: (entry.value as List)
              .whereType<int>()
              .where((f) => f > 0)
              .toSet()
              .toList()
            ..sort(),
    };
    if (floors.isEmpty) throw const FormatException('首领地图缓存为空');
    return WeeklyBossSchedule(week, floors);
  }

  /// Uses the public map schema in JX3BOX's BaizhanDialog and BaizhanMap.
  static WeeklyBossSchedule parse(dynamic mapResponse, dynamic bossResponse,
      {required DateTime now}) {
    final meta = mapResponse is Map && mapResponse['code'] == 0
        ? mapResponse['data']
        : null;
    final rows = meta is Map ? meta['data'] : null;
    final list = bossResponse is Map ? bossResponse['data'] : null;
    if (rows is! List || rows.isEmpty || list is! List || list.isEmpty) {
      throw const FormatException('本周首领地图数据为空');
    }
    final updated = meta['updated_at'];
    if (updated is! String || updated.trim().isEmpty) {
      throw const FormatException('本周地图缺少更新时间');
    }
    // Naive timestamps in the China-server CMS refer to Beijing time.
    var stamp = updated.trim().replaceFirst(' ', 'T');
    if (!RegExp(r'(Z|[+-]\d{2}:?\d{2})$', caseSensitive: false)
        .hasMatch(stamp)) {
      stamp += '+08:00';
    }
    final date = DateTime.tryParse(stamp);
    if (date == null || chinaWeekKey(date) != chinaWeekKey(now)) {
      throw const FormatException('魔盒地图尚未更新至本周');
    }
    final names = <int, String>{};
    for (final b in list.whereType<Map>()) {
      final id = int.tryParse('${b['dwNpcID']}');
      final name = b['szName'];
      if (id != null && id > 0 && name is String && name.trim().isNotEmpty) {
        names[id] = name.trim();
      }
    }

    // Same rule as the public JX3BOX challenge-map section:
    // exclude the practice route, use the supplied start level if present.
    final extra = meta['extra'];
    final routeStart =
        extra is Map ? int.tryParse('${extra['nRouteStartLevel']}') : null;
    final practiceEnd =
        routeStart != null && routeStart > 1 && routeStart <= rows.length
            ? routeStart - 1
            : (rows.length > 80 ? 80 : 0);
    final result = <String, Set<int>>{};
    var unknown = 0;
    for (var i = practiceEnd; i < rows.length; i++) {
      final row = rows[i];
      if (row is! Map) continue;
      final id = int.tryParse('${row['dwBossID']}');
      if (id == null || id <= 0) continue;
      final name = names[id];
      if (name == null) {
        unknown++;
        continue;
      }
      final floor = int.tryParse('${row['level']}') ?? i + 1;
      if (floor > 0) result.putIfAbsent(name, () => {}).add(floor);
    }
    // Do not mark unmatched bosses as off-duty on a partial or changed feed.
    if (result.isEmpty || unknown > 0) {
      throw const FormatException('魔盒首领地图匹配不完整');
    }
    return WeeklyBossSchedule(chinaWeekKey(now), {
      for (final e in result.entries) e.key: e.value.toList()..sort(),
    });
  }
}

class WeeklyBossService {
  static final mapEndpoint =
      Uri.https('cms.jx3box.com', '/api/cms/app/monster/map');
  static final bossEndpoint = Uri.https('node.jx3box.com', '/monster/boss');

  Future<WeeklyBossSchedule> fetch() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      Future<dynamic> read(Uri uri) async {
        final request =
            await client.getUrl(uri).timeout(const Duration(seconds: 10));
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response =
            await request.close().timeout(const Duration(seconds: 12));
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('HTTP ${response.statusCode}', uri: uri);
        }
        final value = await utf8.decoder
            .bind(response)
            .join()
            .timeout(const Duration(seconds: 12));
        if (value.length > 8 * 1024 * 1024) {
          throw const FormatException('魔盒地图响应过大');
        }
        return jsonDecode(value);
      }

      final data = await Future.wait([read(mapEndpoint), read(bossEndpoint)]);
      return WeeklyBossSchedule.parse(data[0], data[1], now: DateTime.now());
    } finally {
      client.close(force: true);
    }
  }
}
