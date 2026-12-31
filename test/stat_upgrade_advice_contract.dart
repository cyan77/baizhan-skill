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
  check(
      collection.collectionBonus == 2160 &&
          collection.collectionMilestones.any((m) =>
              m.rank == 11 &&
              m.count == 20 &&
              m.before == 17 &&
              m.bonus == 2160),
      'explicit collection bonus is already included in total');

  final highPlan =
      plans.firstWhere((p) => p.goals.any((g) => g.startsWith('3 项 12 重')));
  check(highPlan.trainingBooks == null,
      'unknown high-rank book costs not estimated');
  for (var i = 1; i < plans.length; i++) {
    final a = plans[i - 1], b = plans[i];
    if ((!a.nearCollection && b.nearCollection) ||
        (a.nearCollection == b.nearCollection &&
            (a.steps.length > b.steps.length ||
                (a.steps.length == b.steps.length &&
                    a.rankSteps > b.rankSteps)))) {
      throw StateError('unsorted recommendations');
    }
  }
  check(true, 'near collection first, then missing skills and rank increments');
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
          sourcePlans.every((p) => p.steps.every((s) => !s.requiresOwnedBooks)),
      'tradable then weekly; unavailable blue books excluded without stock');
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

  // A single boss makes it possible to check each rank ceiling exactly.
  final capped = StatUpgradeOverview([
    const AdviceBoss('cap', '单技能首领', 40, 40, [
      AdviceSkill('cap-skill', '紫书', 10, tradable: true),
    ]),
  ], rules, 13);
  final base = capped.currentStat(true).ceil();
  for (final entry in [(100, 11), (901, 12), (1851, 13)]) {
    final p = capped.planToward(base + entry.$1)!;
    check(p.reached && p.upgrade.steps.single.target == entry.$2,
        'only unlock rank ${entry.$2} when necessary for ${entry.$1} gap');
  }

  final tight = StatUpgradeOverview([
    const AdviceBoss('expensive', '紫书首领', 56, 56, [
      AdviceSkill('expensive-skill', '紫书', 10, tradable: true),
    ], weeklyFloors: []),
    const AdviceBoss('small', '本周首领', 4, 8, [
      AdviceSkill('small-skill', '本周书', 10),
    ], weeklyFloors: [
      100
    ]),
  ], rules, 13);
  final tightTarget = (
    spirit: tight.currentStat(true).ceil() + 50,
    stamina: tight.currentStat(false).ceil() + 100
  );
  final tightPlan = tight.targetPlansFor(tightTarget).first;
  check(
      tightPlan.reached &&
          tightPlan.upgrade.steps.single.skill.id == 'small-skill',
      'tight weekly route beats excessive purple-book upgrade');
  check(tightPlan.upgrade.steps.single.target == 11,
      'do not jump to high ranks to close a small gap');

  final smallGapTarget = (
    spirit: sourceOverview.currentStat(true).ceil() + 500,
    stamina: sourceOverview.currentStat(false).ceil() + 500
  );
  for (final plan in sourceOverview.targetPlansFor(smallGapTarget)) {
    check(plan.reached && plan.upgrade.steps.every((s) => s.target <= 11),
        'small goal never unnecessarily uses 12 or 13');
    final ranks = {
      for (final step in plan.upgrade.steps) step.skill.id: step.target
    };
    for (final step in plan.upgrade.steps) {
      final stripped = StatUpgradeOverview([
        for (final boss in sourceOverview.bosses)
          AdviceBoss(
              boss.id,
              boss.name,
              boss.spirit,
              boss.stamina,
              [
                for (final skill in boss.skills)
                  AdviceSkill(
                      skill.id,
                      skill.name,
                      (ranks[skill.id] ?? skill.rank) -
                          (skill.id == step.skill.id ? 1 : 0),
                      tradable: skill.tradable),
              ],
              weeklyFloors: boss.weeklyFloors)
      ], rules, 13);
      check(
          stripped.currentStat(true) < smallGapTarget.spirit ||
              stripped.currentStat(false) < smallGapTarget.stamina,
          'no removable rank increment after target is reached');
    }
  }

  final cdDone = StatUpgradeOverview([
    const AdviceBoss(
        'p',
        '紫书首领',
        40,
        40,
        [
          AdviceSkill('p1', '紫书', 10, tradable: true),
        ],
        weeklyFloors: [91],
        weeklyCdCompleted: true),
    const AdviceBoss(
        'w',
        '上班首领',
        40,
        40,
        [
          AdviceSkill('w1', '非交易', 10),
        ],
        weeklyFloors: [92],
        weeklyCdCompleted: true),
    const AdviceBoss(
        'u',
        '未知首领',
        40,
        40,
        [
          AdviceSkill('u1', '未知', 10),
        ],
        weeklyCdCompleted: true),
  ], rules, 13);
  final cdSuggestions = cdDone.suggestions();
  check(
      cdDone.weeklyCdCompleted &&
          cdDone.bosses.every((b) => !b.onDuty) &&
          cdSuggestions.every((a) => a.weeklyCount == 0),
      'completed CD removes weekly availability');
  check(
      cdSuggestions.first.sourceTier == 0 &&
          cdSuggestions.every((a) => a.steps.every((s) => s.skill.tradable)),
      'completed CD excludes blue books including unknown schedule');
  check(
      cdDone
          .planToward(cdDone.currentStat(true).ceil() + 500)!
          .label
          .contains('CD 已完成'),
      'completed CD plan never claims weekly boss priority');
  StatUpgradeOverview inventoryOverview(List<int> ranks) =>
      StatUpgradeOverview([
        for (var i = 0; i < ranks.length; i++)
          AdviceBoss('stock$i', '库存首领$i', 40, 40,
              [AdviceSkill('stock-skill$i', '库存技能$i', ranks[i])])
      ], rules, 13);
  for (final entry in [(0, 1, 9), (8, 1, 9), (9, 2, 10), (10, 5, 11)]) {
    final o = inventoryOverview([entry.$1]);
    final plan = o.inventoryUpgrade(entry.$2)!;
    check(
        plan.trainingBooks == entry.$2 && plan.steps.single.target == entry.$3,
        'actual inventory breakpoint ${entry.$1} to ${entry.$3}');
    check(o.inventoryUpgrade(entry.$2 - 1) == null,
        'insufficient inventory cannot buy breakpoint ${entry.$3}');
  }
  final stockOverview = inventoryOverview([10, 10]);
  final stockTarget = (
    spirit: stockOverview.currentStat(true).ceil() + 1600,
    stamina: stockOverview.currentStat(false).ceil() + 1600
  );
  final stockPlans =
      stockOverview.targetPlansFor(stockTarget, availableBooks: 5);
  check(
      stockPlans.first.label == '现有通本提升' &&
          !stockPlans.first.reached &&
          stockPlans.first.upgrade.trainingBooks == 5 &&
          stockPlans.first.upgrade.steps.single.target == 11,
      'partial plan respects inventory');
  check(
      stockPlans
          .skip(1)
          .any((p) => p.reached && p.upgrade.knownTrainingBooks > 5),
      'full target plan separately reports required additional books');
  final fundedPlans =
      stockOverview.targetPlansFor(stockTarget, availableBooks: 10);
  check(
      fundedPlans.length == 1 &&
          fundedPlans.first.reached &&
          fundedPlans.first.upgrade.trainingBooks == 10,
      'fully funded target uses only owned books');
  final stockFree = stockOverview.inventoryUpgrade(100)!;
  check(
      stockFree.steps.every((s) => s.target <= 11) &&
          stockFree.trainingBooks == 10,
      'unlimited stock never used for ranks 12 or 13');
  final stockSuggestions = stockOverview.suggestions(availableBooks: 5);
  check(
      stockSuggestions.first.fitsTrainingBooks(5) &&
          stockSuggestions
              .skipWhile((s) => s.fitsTrainingBooks(5))
              .every((s) => !s.fitsTrainingBooks(5)),
      'affordable suggestions sorted first');
  final mixed = UpgradeAdvice([], [
    AdviceStep(
        stockOverview.bosses.first, stockOverview.bosses.first.skills.first, 12)
  ], 0, 0);
  check(
      mixed.knownTrainingBooks == 5 &&
          mixed.trainingBooks == null &&
          mixed.requiresOtherMaterials &&
          !mixed.fitsTrainingBooks(100),
      'mixed higher ranks require other materials');
  final cdTarget = (
    spirit: cdDone.currentStat(true).ceil() + 4500,
    stamina: cdDone.currentStat(false).ceil() + 4500,
  );
  for (final stock in [0, 4, 5, 10]) {
    final plans = cdDone.targetPlansFor(cdTarget, availableBooks: stock);
    check(
        plans.isNotEmpty &&
            plans.every((p) =>
                p.upgrade.feasibleWithSources(stock) &&
                p.upgrade.weeklyCount == 0 &&
                p.upgrade.steps
                    .where((s) => !s.skill.tradable)
                    .every((s) => s.target <= 11)),
        'CD finished: no inaccessible blue or overdraft at stock $stock');
    if (stock < 5) {
      check(plans.every((p) => p.upgrade.steps.every((s) => s.skill.tradable)),
          'CD finished: insufficient stock only recommends purple');
    }
  }
  final blockedMilestones = StatUpgradeOverview([
    AdviceBoss('existing', '已学习', 0, 0,
        [for (var i = 0; i < 19; i++) AdviceSkill('existing$i', '技能$i', 11)],
        weeklyCdCompleted: true),
    const AdviceBoss(
        'blocked', '无 CD', 40, 40, [AdviceSkill('blocked-skill', '蓝书', 10)],
        weeklyCdCompleted: true, weeklyFloors: [100]),
    const AdviceBoss('buy', '可购买', 0, 0,
        [AdviceSkill('buy-skill', '紫书', 10, tradable: true)],
        weeklyCdCompleted: true),
  ], rules, 13);
  final milestonePlans = blockedMilestones.suggestions(availableBooks: 0);
  final reachableMilestone = milestonePlans.firstWhere(
      (a) => a.collectionMilestones.any((m) => m.rank == 11 && m.count == 20));
  check(
      reachableMilestone.steps.single.skill.id == 'buy-skill' &&
          reachableMilestone.collectionBonus == 2160,
      'collection substitutes obtainable purple for unavailable blue');
  final goal = (
    spirit: blockedMilestones.currentStat(true).ceil() + 1000,
    stamina: blockedMilestones.currentStat(false).ceil() + 1000
  );
  final milestoneTarget =
      blockedMilestones.targetPlansFor(goal, availableBooks: 0).first;
  check(
      milestoneTarget.reached &&
          milestoneTarget.upgrade.steps.single.skill.id == 'buy-skill' &&
          milestoneTarget.upgrade.collectionBonus == 2160,
      'target planner includes 20-skill collection even with no personal boss reward');
  for (final threshold in [3, 10, 20]) {
    final o = StatUpgradeOverview([
      AdviceBoss('already', '已学', 0, 0, [
        for (var i = 0; i < threshold - 1; i++)
          AdviceSkill('already$i', '技能$i', 11),
      ]),
      const AdviceBoss('trade-one', '可交易', 0, 0, [
        AdviceSkill('trade-one-skill', '紫书', 10, tradable: true),
      ]),
    ], rules, 13);
    final plan = o.suggestions(availableBooks: 0).first;
    final bonus = plan.collectionMilestones
        .firstWhere((m) => m.rank == 11 && m.count == threshold);
    check(
        plan.nearCollection &&
            bonus.before == threshold - 1 &&
            plan.spirit == plan.collectionBonus &&
            plan.stamina == plan.collectionBonus,
        'prioritize and count $threshold-skill milestone exactly');
  }
}
