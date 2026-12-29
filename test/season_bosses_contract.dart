import 'dart:convert';
import 'dart:io';

import 'package:baizhan_skill/season_bosses.dart';
import 'package:baizhan_skill/jx3box_icons.dart';

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
  print('PASS: $label');
}

void main() {
  final catalog =
      jsonDecode(File('data/baizhan-bosses.json').readAsStringSync())
          as Map<String, dynamic>;
  final bosses = (catalog['bosses'] as List).cast<Map<String, dynamic>>();
  check(catalog['version'] == newSeasonBossCatalogVersion, 'catalog version');
  check(bosses.map((boss) => boss['id']).toSet().length == bosses.length,
      'unique boss IDs');
  check(bosses.last['name'] == '无精耐提升技能', 'non-boss group remains last');
  const expected = {
    '哈桑': (24.0, 56.0, '普通'),
    '雨卓承': (48.0, 32.0, '普通'),
    '雨卓承·隐居': (48.0, 32.0, '异象'),
  };
  check(newSeasonSkillIconIds.length == 11, 'eleven verified icons');
  final allSkillIds = bosses
      .expand((boss) =>
          (boss['skills'] as List).map((skill) => (skill as Map)['id']))
      .toList();
  check(allSkillIds.toSet().length == allSkillIds.length, 'unique skill IDs');
  for (final entry in newSeasonBosses) {
    final name = entry['name'] as String;
    final matches = bosses.where((boss) => boss['name'] == name).toList();
    check(matches.length == 1, '$name appears exactly once');
    final boss = matches.single;
    check(jsonEncode(boss) == jsonEncode(entry), '$name matches bundled data');
    check((boss['spirit'], boss['stamina'], boss['type']) == expected[name],
        '$name attributes and type');
    final skills = (boss['skills'] as List).cast<Map<String, dynamic>>();
    check(skills.length == (name == '雨卓承·隐居' ? 3 : 4), '$name skill count');
    for (final skill in skills) {
      final skillName = skill['name'] as String;
      check(
          skill['tradable'] ==
              (const {'紫蔓安神', '风雪狂袭', '凝霜寒珠'}.contains(skillName)),
          '$skillName confirmed or provisional trade flag');
      check(
          Jx3boxIconCatalog().skillUrl(skillName) ==
              'https://icon.jx3box.com/icon/${newSeasonSkillIconIds[skillName]}.png',
          '$skillName direct icon fallback');
    }
  }
}
