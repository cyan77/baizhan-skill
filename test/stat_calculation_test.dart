import 'dart:math';
import 'dart:convert';
import 'dart:io';
import 'package:baizhan_skill/boss_catalog_service.dart';
import 'package:baizhan_skill/main.dart';
import 'package:baizhan_skill/seed_data.dart';
import 'package:baizhan_skill/season_bosses.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('collection rewards count all three thresholds and lower ranks', () {
    final rules = BossStatRules.defaults();
    expect(rules.collectionBonus(List.filled(2, 1), 13), 0);
    expect(rules.collectionBonus(List.filled(3, 1), 13), 100);
    expect(rules.collectionBonus(List.filled(9, 1), 13), 100);
    expect(rules.collectionBonus(List.filled(10, 1), 13), 220);
    expect(rules.collectionBonus(List.filled(19, 1), 13), 220);
    expect(rules.collectionBonus(List.filled(20, 1), 13), 400);
    expect(rules.collectionBonus(List.filled(20, 10), 13), 16200);
    expect(rules.collectionBonus(List.filled(20, 13), 13), 33000);
    expect(rules.collectionBonus([2, 2, 2, ...List.filled(17, 1)], 13), 550);
  });

  test('all rank-10 female character matches measured spirit and stamina', () {
    final catalog = RemoteBossCatalog.fromJson(
        jsonDecode(File('data/baizhan-bosses.json').readAsStringSync())
            as Map<String, dynamic>);
    final store = SkillStore()..statRules = catalog.rules;
    store.bosses.addAll(catalog.bosses.map(
        (raw) => Boss.fromJson(Map<String, dynamic>.from(raw as Map))));
    final character = CharacterData(
        id: 'all-ten', name: '全十重', gender: '女性', school: '万花',
        mind: '花间游', position: '输出', levels: {
          for (final boss in store.bosses)
            for (final skill in boss.skills) skill.id: isNewSeasonBoss(boss.name) ? 0 : 10,
        });
    store.characters.add(character);
    expect(store.thresholdBonus(character.id), 16200);
    expect(store.stat(character.id, true), 62290);
    expect(store.stat(character.id, false), 61210);
    expect(store.thresholdBonusForLevels(character.gender,
        (skill) => character.levels[skill.id] ?? 0), 16200);
    for (final boss in store.bosses.where((boss) => isNewSeasonBoss(boss.name))) {
      for (final skill in boss.skills) {
        character.levels[skill.id] = 10;
      }
    }
    expect(store.stat(character.id, true), 62290 + 120 * 33.75);
    expect(store.stat(character.id, false), 61210 + 120 * 33.75);
    store.dispose();
  });


  test('old Boss attributes migrate once, preserving the ratio and skill IDs', () {
    final boss = Boss.fromJson({
      'id': 'legacy',
      'name': '旧首领',
      'spirit': 240,
      'stamina': 560,
      'skills': [
        {'id': 'skill-a', 'name': '技能 A'}
      ],
    });
    expect(boss.spirit, 24);
    expect(boss.stamina, 56);
    expect(boss.skills.single.id, 'skill-a');
    final roundTrip = Boss.fromJson(boss.toJson());
    expect(roundTrip.spirit, 24);
    expect(roundTrip.stamina, 56);
    final noBonus = Boss.fromJson({
      'id': 'none',
      'name': '无精耐提升技能',
      'spirit': 0,
      'stamina': 0,
      'skills': [],
    });
    expect(noBonus.spirit + noBonus.stamina, 0);
  });

  test('seed Boss attributes total 80, excluding the no-bonus group', () {
    for (final raw in seedData['bosses'] as List) {
      final total = (raw['sp'] as num) + (raw['st'] as num);
      expect(total, raw['name'] == '无精耐提升技能' ? 0 : bossAttributeTotal);
    }
  });

  test('Boss contribution uses the new scale without changing other bonuses', () {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'boss', name: '首领', spirit: 24, stamina: 56,
        skills: [Skill(id: 'skill', name: '技能')]));
    store.characters.add(CharacterData(
        id: 'character', name: '角色', gender: '女性', school: '万花',
        mind: '花间游', position: '输出', levels: {'skill': 2}));
    expect(store.stat('character', true), 1048);
    expect(store.stat('character', false), 1112);
    final increments = [80, 80, 80, 80, 80, 160, 240, 400, 600, 900, 1800, 1900, 3600];
    var total = 0;
    for (var rank = 1; rank <= increments.length; rank++) {
      total += increments[rank - 1];
      store.characters.single.levels['skill'] = rank;
      expect(store.stat('character', true) + store.stat('character', false),
          closeTo(2000 + total, 0.000001));
    }
    store.dispose();
  });


  test('optimized attributes match reference after rank and gender edits', () {
    final random = Random(77);
    final store = SkillStore();
    for (var b = 0; b < 34; b++) {
      store.bosses.add(Boss(id: '$b', name: b == 0 ? '杜姬欣' : '首领$b',
          type: '精英', spirit: 24, stamina: 56,
          skills: List.generate(5, (s) => Skill(id: '$b-$s',
              name: s == 0 ? '蛮熊碎颅击' : '技能$s'))));
    }
    final character = CharacterData(id: 'target', name: '角色', gender: '女性',
        school: '万花', mind: '花间游', position: '输出', levels: {});
    // Put the target last to exercise lookup costs on a large roster.
    for (var c = 0; c < 200; c++) {
      store.characters.add(CharacterData(id: 'other$c', name: '其他$c',
          gender: '女性', school: '万花', mind: '花间游', position: '输出', levels: {}));
    }
    store.characters.add(character);

    double reference(bool spirit) {
      var total = 1000.0;
      final levels = <int>[];
      for (final boss in store.bosses) {
        final ranks = boss.skills
            .where((s) => skillAppliesToGender(s, character.gender))
            .map((s) => store.level(character.id, s.id)).toList();
        levels.addAll(ranks);
        final rank = ranks.isEmpty || ranks.any((r) => r < 1)
            ? 0 : ranks.reduce(min);
        total += bossStatForGender(boss, character.gender, spirit) *
            (rank == 0 ? 0 : store.statRules.rankMultipliers[rank] ?? 0);
      }
      for (var rank = 1; rank <= store.maxSkillRank; rank++) {
        final count = levels.where((level) => level >= rank).length;
        if (count >= 3) total += store.statRules.threeSkillBonuses[rank] ?? 0;
        if (count >= 10) total += store.statRules.tenSkillBonuses[rank] ?? 0;
        if (count >= 20) total += store.statRules.twentySkillBonuses[rank] ?? 0;
      }
      return total;
    }

    for (var sample = 0; sample < 100; sample++) {
      store.maxSkillRank = sample.isEven ? 13 : 15;
      store.statRules.ensureThrough(store.maxSkillRank);
      character.gender = sample.isEven ? '女性' : '男性';
      for (final boss in store.bosses) {
        for (final skill in boss.skills) {
          character.levels[skill.id] = sample < 3
              ? 0 : random.nextInt(store.maxSkillRank + 1);
        }
      }
      if (sample == 1) {
        character.levels['0-1'] = 10;
        character.levels['0-2'] = 10;
      } else if (sample == 2) {
        character.levels['0-1'] = 10;
        character.levels['0-2'] = 10;
        character.levels['0-3'] = 10;
      }
      expect(store.stat(character.id, true), closeTo(reference(true), 0.000001));
      expect(store.stat(character.id, false), closeTo(reference(false), 0.000001));
    }
    for (var i = 0; i < 50; i++) {
      reference(true);
      store.stat(character.id, true);
    }
    final before = Stopwatch()..start();
    for (var i = 0; i < 1000; i++) { reference(true); }
    before.stop();
    final after = Stopwatch()..start();
    for (var i = 0; i < 1000; i++) { store.stat(character.id, true); }
    after.stop();
    print('Attribute benchmark: reference ${before.elapsedMicroseconds}us, optimized ${after.elapsedMicroseconds}us');
    store.dispose();
  });
}
