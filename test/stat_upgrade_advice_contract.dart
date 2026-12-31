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

  final sourceOverview = StatUpgradeOverview([
    const AdviceBoss('purple', '紫书首领', 56, 24, [
      AdviceSkill('p', '紫书', 10, tradable: true),
    ], weeklyFloors: []),
    const AdviceBoss('weekly', '本周首领', 40, 40, [
      AdviceSkill('w', '本周书', 10),
    ], weeklyFloors: [
      100
    ]),
    const AdviceBoss('off', '休息首领', 24, 56, [
      AdviceSkill('o', '休息书', 10),
    ], weeklyFloors: []),
  ], rules, 13);
  final sourcePlans = sourceOverview.suggestions();
  check(
      sourcePlans.first.sourceTier == 0 &&
          sourcePlans.any((p) => p.sourceTier == 1) &&
          sourcePlans.last.sourceTier == 2,
      'tradable then weekly then off-duty');
  for (var i = 1; i < sourcePlans.length; i++) {
    check(sourcePlans[i - 1].sourceTier <= sourcePlans[i].sourceTier,
        'source tier order $i');
  }
  final target = sourceOverview.currentStat(false).round() + 3000;
  final targetPlan = sourceOverview.planToward(target)!;
  final changes = {
    for (final s in targetPlan.upgrade.steps) s.skill.id: s.target
  };
  check(changes.length == targetPlan.upgrade.steps.length,
      'unique merged skills');
  final upgraded = StatUpgradeOverview([
    for (final boss in sourceOverview.bosses)
      AdviceBoss(
          boss.id,
          boss.name,
          boss.spirit,
          boss.stamina,
          [
            for (final skill in boss.skills)
              AdviceSkill(skill.id, skill.name, changes[skill.id] ?? skill.rank,
                  tradable: skill.tradable)
          ],
          weeklyFloors: boss.weeklyFloors)
  ], rules, 13);
  check(
      (upgraded.currentStat(true) - targetPlan.resultingSpirit).abs() <
              0.000001 &&
          (upgraded.currentStat(false) - targetPlan.resultingStamina).abs() <
              0.000001,
      'merged plan attributes exactly match recalculation');
  check(
      targetPlan.reached &&
          targetPlan.resultingSpirit >= target &&
          targetPlan.resultingStamina >= target,
      'target checks both attributes');
  check(
      sourceOverview.defaultGoalFloor() == 110 &&
          floorStatTargets[110] == 36000 &&
          floorStatTargets[120] == 49500 &&
          floorStatTargets[130] == 72000,
      'requested floor targets');
  check(sourceOverview.planToward(1000) == null, 'already reached target');
  check(
      !sourceOverview.planToward(72000)!.reached, 'unreachable target honest');

  final customTarget = (
    spirit: sourceOverview.currentStat(true).ceil() + 1000,
    stamina: sourceOverview.currentStat(false).ceil() + 4000,
  );
  final customPlans = sourceOverview.targetPlansFor(customTarget);
  check(
      customPlans.isNotEmpty &&
          customPlans.every((p) =>
              p.reached &&
              p.resultingSpirit >= customTarget.spirit &&
              p.resultingStamina >= customTarget.stamina),
      'custom unequal attribute targets');
  final spiritOnly = sourceOverview.planToward(
      sourceOverview.currentStat(true).ceil() + 1000,
      staminaTarget: 1000)!;
  check(spiritOnly.reached && spiritOnly.targetStamina == 1000,
      'custom goal can improve only the missing attribute');
  check(
      sourceOverview.targetPlans(freeUpgradeFloor).isEmpty &&
          sourceOverview.suggestions().isNotEmpty,
      'free mode retains single suggestions');

  StatUpgradeOverview thresholdOverview(double spirit, double stamina) =>
      StatUpgradeOverview([
        AdviceBoss('test', '首领', spirit, stamina, const [
          AdviceSkill('test-skill', '技能', 10),
        ]),
      ], rules, 13);
  final partial = thresholdOverview(2300, 1200);
  check(
      partial.availableGoalFloors().join(',') == '120,130' &&
          partial.defaultGoalFloor() == 120,
      'hide 110 only when both attributes reach it');
  final near = thresholdOverview(2300, 1600);
  check(
      near.availableGoalFloors().join(',') == '130' &&
          near.defaultGoalFloor() == 130,
      'hide 110 and 120, retain 130 if stamina is short');
  final full = thresholdOverview(2300, 2300);
  check(
      full.availableGoalFloors().isEmpty &&
          full.defaultGoalFloor() == freeUpgradeFloor,
      'all presets reached defaults to free upgrade');
}
