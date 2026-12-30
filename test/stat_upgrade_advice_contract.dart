import 'package:baizhan_skill/boss_catalog_service.dart';
import 'package:baizhan_skill/stat_upgrade_advice.dart';

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
  print('PASS: $label');
}

void main() {
  final rules = BossStatRules.defaults();
  final bosses = [
    const AdviceBoss('a', '首领甲', 24, 56, [
      AdviceSkill('a1', '甲技能', 10),
      AdviceSkill('a2', '乙技能', 13),
    ]),
    const AdviceBoss('b', '首领乙', 40, 40, [
      AdviceSkill('b1', '丙技能', 10),
      AdviceSkill('b2', '丁技能', 10),
    ]),
    AdviceBoss('c', '无单独奖励', 0, 0, [
      for (var i = 0; i < 16; i++) AdviceSkill('c$i', '技能$i', i == 0 ? 12 : 11),
    ])
  ];
  final overview = StatUpgradeOverview(bosses, rules, 13);
  check(
      overview.exactCount(11) == 15 &&
          overview.exactCount(12) == 1 &&
          overview.exactCount(13) == 1,
      'exact high-rank counts');
  check(overview.atLeastCount(11) == 17 && overview.atLeastCount(12) == 2,
      'cumulative counts');
  final plans = overview.suggestions();
  final bossPlan =
      plans.firstWhere((p) => p.goals.contains('首领甲 · 全技能达到 11 重'));
  check(
      bossPlan.steps.length == 1 &&
          bossPlan.steps.single.skill.name == '甲技能' &&
          bossPlan.trainingBooks == 5,
      'one missing skill and actual known books');
  check(bossPlan.spirit == 540 && bossPlan.stamina == 1260,
      'boss attribute difference');
  final collection =
      plans.firstWhere((p) => p.goals.contains('20 项 11 重及以上（已有 17 项）'));
  check(collection.steps.length == 3 && collection.trainingBooks == 15,
      'three missing skills for 20 at rank 11');
  check(
      collection.spirit == 2160 + 540 + 900 &&
          collection.stamina == 2160 + 1260 + 900,
      'collection includes concurrent boss rewards');
  final highPlan =
      plans.firstWhere((p) => p.goals.any((g) => g.startsWith('3 项 12 重')));
  check(highPlan.trainingBooks == null,
      'unknown high-rank book costs not estimated');
  for (var i = 1; i < plans.length; i++) {
    final a = plans[i - 1], b = plans[i];
    if (a.steps.length > b.steps.length ||
        (a.steps.length == b.steps.length && a.rankSteps > b.rankSteps)) {
      throw StateError('unsorted recommendations');
    }
  }
  check(true, 'sorted by missing skills then rank increments');
  check(
      StatUpgradeOverview([
        const AdviceBoss('full', '满重', 24, 56, [AdviceSkill('s', '技能', 13)])
      ], rules, 13)
          .suggestions()
          .isEmpty,
      'fully leveled has no recommendations');
}
