import 'package:baizhan_skill/weekly_boss_schedule.dart';

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
  print('PASS: $label');
}

void main() {
  final now = DateTime.parse('2026-12-31T10:30:00+08:00');
  final bosses = {
    'data': [
      {'dwNpcID': 1, 'szName': '练习首领'},
      {'dwNpcID': '2', 'szName': '谢云流·青年'},
      {'dwNpcID': 3, 'szName': '杜姬欣'},
    ]
  };
  final rows = [
    for (var i = 1; i <= 80; i++) {'dwBossID': 1, 'level': i},
    {'dwBossID': '2', 'level': 81},
    {'dwBossID': 3, 'level': '82'},
    {'dwBossID': 2, 'level': 83},
  ];
  Map<String, dynamic> map(String stamp, {List? data, bool explicit = true}) =>
      {
        'code': 0,
        'data': {
          'updated_at': stamp,
          'data': data ?? rows,
          if (explicit) 'extra': {'nRouteStartLevel': 81},
        },
      };
  final schedule =
      WeeklyBossSchedule.parse(map('2026-12-28 01:00:00'), bosses, now: now);
  check(schedule.week == '2026-12-28', 'China week');
  check(schedule.floorsFor('练习首领').isEmpty, 'practice excluded');
  check(schedule.floorsFor('青年谢云流').join(',') == '81,83',
      'boss alias and multiple floors');
  check(schedule.floorsFor('杜姬欣/钱宗龙').single == 82, 'gender alias');
  check(
      WeeklyBossSchedule.parse(
              map('2026-12-28T01:00:00+08:00', explicit: false), bosses,
              now: now)
          .floorsFor('练习首领')
          .isEmpty,
      'fallback practice boundary');
  final cached = WeeklyBossSchedule.fromJson(schedule.toJson());
  check(
      cached.isCurrent(now) &&
          !cached.isCurrent(DateTime.parse('2027-01-03T16:00:00Z')),
      'cache expires at Monday China time');
  check(chinaWeekKey(DateTime.parse('2027-01-03T15:59:59Z')) == '2026-12-28',
      'Sunday UTC boundary');
  void reject(dynamic map, String label) {
    try {
      WeeklyBossSchedule.parse(map, bosses, now: now);
    } on FormatException {
      print('PASS: $label');
      return;
    }
    throw StateError(label);
  }

  reject(map('2026-12-21 01:00:00'), 'stale feed rejected');
  reject(
      map('2026-12-28 01:00:00', data: [
        ...rows,
        {'dwBossID': 999, 'level': 84}
      ]),
      'partial boss map rejected');

  final before = DateTime.parse('2027-01-04T10:59:59+08:00');
  final due = DateTime.parse('2027-01-04T11:00:00+08:00');
  final after = DateTime.parse('2027-01-04T11:02:00+08:00');
  final following = DateTime.parse('2027-01-11T11:00:00+08:00');
  final followingMidnight = DateTime.parse('2027-01-11T00:00:00+08:00');
  check(
      chinaWeeklyBossRefreshAt(before) == due &&
          chinaWeeklyBossRefreshAt(due.toUtc()) == due,
      'refresh is Monday 11 Beijing time independent of local zone');
  check(nextWeeklyBossRefreshAt(before, completedWeek: '2026-12-28') == due,
      'do not auto-fetch before Monday 11');
  check(
      nextWeeklyBossRefreshAt(due) == due &&
          nextWeeklyBossRefreshAt(after) == after,
      'fetch at deadline or immediately when application opens late');
  final retryAt = after.add(weeklyBossRetryInterval);
  check(
      nextWeeklyBossRefreshAt(after, retryAt: retryAt) == retryAt &&
          retryAt.difference(after) == const Duration(minutes: 10) &&
          nextWeeklyBossRefreshAt(retryAt, retryAt: retryAt) == retryAt,
      'failed attempt retries in ten minutes');
  final fresh = WeeklyBossSchedule('2027-01-04', {
    '首领': [100]
  });
  check(
      completedWeeklyBossRefresh(before, fresh) == null &&
          completedWeeklyBossRefresh(after, fresh) == fresh.week,
      'manual pre-deadline fetch is not a substitute for automatic refresh');
  check(
      nextWeeklyBossRefreshAt(after,
              completedWeek: fresh.week, retryAt: retryAt) ==
          following,
      'successful weekly retrieval stops retries');
  check(nextWeeklyBossWakeAt(after, following) == followingMidnight,
      'calendar boundary invalidates old schedule before 11');
  check(
      nextWeeklyBossRefreshAt(followingMidnight, completedWeek: fresh.week) ==
          following,
      'next week waits until scheduled refresh');
  check(completedWeeklyBossRefresh(after, schedule) == null,
      'stale map never marks automatic refresh complete');
}
