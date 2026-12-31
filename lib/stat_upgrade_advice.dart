import 'dart:math' as math;
import 'boss_catalog_service.dart';
import 'training_book.dart';

class AdviceSkill {
  const AdviceSkill(this.id, this.name, this.rank, {this.tradable = false});
  final String id;
  final String name;
  final int rank;
  final bool tradable;
}

class AdviceBoss {
  const AdviceBoss(this.id, this.name, this.spirit, this.stamina, this.skills,
      {this.weeklyFloors});

  /// Null = map unavailable; empty = not seen on the current challenge route.
  final List<int>? weeklyFloors;
  bool get onDuty => weeklyFloors?.isNotEmpty == true;
  final String id;
  final String name;
  final double spirit, stamina;
  final List<AdviceSkill> skills;
}

class AdviceStep {
  const AdviceStep(this.boss, this.skill, this.target);
  final AdviceBoss boss;
  final AdviceSkill skill;
  final int target;
  int get sourceTier =>
      skill.tradable ? 0 : (boss.weeklyFloors == null || boss.onDuty ? 1 : 2);
}

class UpgradeAdvice {
  UpgradeAdvice(this.goals, this.steps, this.spirit, this.stamina);
  final List<String> goals;
  final List<AdviceStep> steps;
  final double spirit, stamina;

  int get tradableCount => steps.where((s) => s.skill.tradable).length;
  int get weeklyCount =>
      steps.where((s) => !s.skill.tradable && s.boss.onDuty).length;
  int get sourceTier =>
      steps.fold(0, (tier, s) => math.max(tier, s.sourceTier));

  int get rankSteps =>
      steps.fold(0, (sum, step) => sum + step.target - step.skill.rank);

  // The known training book can only raise skills to ranks 9–11.
  int? get trainingBooks {
    if (steps.any((s) => s.target < 9 || s.target > trainingBookTargetRank)) {
      return null;
    }
    return steps.fold<int>(
        0,
        (sum, s) =>
            sum + trainingBookCost(s.skill.rank) - trainingBookCost(s.target));
  }
}

const floorStatTargets = <int, int>{110: 36000, 120: 49500, 130: 72000};
const customGoalFloor = 0;
const freeUpgradeFloor = -1;
typedef StatTarget = ({int spirit, int stamina});

class TargetUpgradePlan {
  const TargetUpgradePlan(this.label, this.upgrade, this.target,
      this.currentSpirit, this.currentStamina,
      {int? staminaTarget})
      : targetStamina = staminaTarget ?? target;
  final String label;
  final UpgradeAdvice upgrade;
  final int target, targetStamina;
  final double currentSpirit, currentStamina;
  double get resultingSpirit => currentSpirit + upgrade.spirit;
  double get resultingStamina => currentStamina + upgrade.stamina;
  bool get reached =>
      resultingSpirit >= target && resultingStamina >= targetStamina;
}

class StatUpgradeOverview {
  StatUpgradeOverview(this.bosses, this.rules, this.maxRank);
  final List<AdviceBoss> bosses;
  final BossStatRules rules;
  final int maxRank;

  late final _skills = [
    for (final boss in bosses)
      for (final skill in boss.skills) (boss: boss, skill: skill)
  ];

  int exactCount(int rank) =>
      _skills.where((entry) => entry.skill.rank == rank).length;
  int atLeastCount(int rank) =>
      _skills.where((entry) => entry.skill.rank >= rank).length;

  int _bossRank(AdviceBoss boss, Map<String, int> changes) {
    if (boss.skills.isEmpty) return 0;
    return boss.skills
        .map((s) => changes[s.id] ?? s.rank)
        .reduce((a, b) => a < b ? a : b);
  }

  double _multiplier(int rank) =>
      rank <= 0 ? 0 : (rules.rankMultipliers[rank] ?? 0);

  late final _baseBonus =
      rules.collectionBonus(_skills.map((e) => e.skill.rank), maxRank);

  ({double spirit, double stamina}) _gain(List<AdviceStep> steps) {
    final changes = {for (final s in steps) s.skill.id: s.target};
    final newBonus = rules.collectionBonus(
        _skills.map((e) => changes[e.skill.id] ?? e.skill.rank), maxRank);
    var spirit = newBonus - _baseBonus;
    var stamina = spirit;
    for (final boss in steps.map((s) => s.boss).toSet()) {
      final delta = _multiplier(_bossRank(boss, changes)) -
          _multiplier(_bossRank(boss, const {}));
      spirit += boss.spirit * delta;
      stamina += boss.stamina * delta;
    }
    return (spirit: spirit, stamina: stamina);
  }

  double currentStat(bool spirit) =>
      baseCharacterStat +
      _baseBonus +
      bosses.fold<double>(
          0,
          (sum, boss) =>
              sum +
              (spirit ? boss.spirit : boss.stamina) *
                  _multiplier(_bossRank(boss, const {})));

  List<int> availableGoalFloors() {
    final spirit = currentStat(true), stamina = currentStat(false);
    return floorStatTargets.keys
        .where((floor) =>
            spirit < floorStatTargets[floor]! ||
            stamina < floorStatTargets[floor]!)
        .toList();
  }

  int defaultGoalFloor() =>
      availableGoalFloors().firstOrNull ?? freeUpgradeFloor;

  final _suggestionCache = <bool, List<UpgradeAdvice>>{};

  List<UpgradeAdvice> suggestions({bool preferSources = true}) =>
      _suggestionCache.putIfAbsent(
          preferSources, () => _buildSuggestions(preferSources));

  List<UpgradeAdvice> _buildSuggestions(bool preferSources) {
    final plans = <String, UpgradeAdvice>{};
    void add(String goal, List<AdviceStep> steps) {
      if (steps.isEmpty) return;
      final keys = steps.map((s) => '${s.skill.id}:${s.target}').toList()
        ..sort();
      final key = keys.join('|');
      if (plans.containsKey(key)) {
        plans[key]!.goals.add(goal);
        return;
      }
      final gain = _gain(steps);
      if (gain.spirit <= 0 && gain.stamina <= 0) return;
      plans[key] = UpgradeAdvice([goal], steps, gain.spirit, gain.stamina);
    }

    for (final boss in bosses) {
      if (boss.skills.isEmpty || (boss.spirit == 0 && boss.stamina == 0)) {
        continue;
      }
      final current = _bossRank(boss, const {});
      // Show the next immediate milestone, plus the requested high ranks.
      for (final target in {
        current + 1,
        for (var r = 11; r <= maxRank; r++) r
      }) {
        if (target <= current || target > maxRank) continue;
        add('${boss.name} · 全技能达到 $target 重', [
          for (final s in boss.skills)
            if (s.rank < target) AdviceStep(boss, s, target)
        ]);
      }
    }

    for (var target = 1; target <= maxRank; target++) {
      final count = atLeastCount(target);
      final missingByBoss = {
        for (final boss in bosses)
          boss.id: boss.skills.where((s) => s.rank < target).length
      };
      final candidates = _skills.where((e) => e.skill.rank < target).toList()
        ..sort((a, b) {
          // Obtainable books first, then closest rank and simultaneous boss reward.
          var result = preferSources
              ? AdviceStep(a.boss, a.skill, target)
                  .sourceTier
                  .compareTo(AdviceStep(b.boss, b.skill, target).sourceTier)
              : 0;
          if (result != 0) return result;
          result = b.skill.rank.compareTo(a.skill.rank);
          if (result != 0) return result;
          result =
              missingByBoss[a.boss.id]!.compareTo(missingByBoss[b.boss.id]!);
          if (result != 0) return result;
          final aGain = (a.boss.spirit + a.boss.stamina) *
              (_multiplier(target) - _multiplier(_bossRank(a.boss, const {})));
          final bGain = (b.boss.spirit + b.boss.stamina) *
              (_multiplier(target) - _multiplier(_bossRank(b.boss, const {})));
          result = bGain.compareTo(aGain);
          if (result != 0) return result;
          result = a.boss.id.compareTo(b.boss.id);
          return result != 0 ? result : a.skill.id.compareTo(b.skill.id);
        });
      final thresholds = {
        3: rules.threeSkillBonuses[target] ?? 0,
        10: rules.tenSkillBonuses[target] ?? 0,
        20: rules.twentySkillBonuses[target] ?? 0,
      };
      for (final entry in thresholds.entries) {
        final needed = entry.key - count;
        if (entry.value <= 0 || needed <= 0 || needed > candidates.length) {
          continue;
        }
        add('${entry.key} 项 $target 重及以上（已有 $count 项）', [
          for (final p in candidates.take(needed))
            AdviceStep(p.boss, p.skill, target)
        ]);
      }
    }

    return plans.values.toList()
      ..sort((a, b) {
        var result = preferSources ? a.sourceTier.compareTo(b.sourceTier) : 0;
        if (result != 0) return result;
        result = a.steps.length.compareTo(b.steps.length);
        if (result != 0) return result;
        result = a.rankSteps.compareTo(b.rankSteps);
        if (result != 0) return result;
        if (preferSources) {
          result = b.tradableCount.compareTo(a.tradableCount);
          if (result != 0) return result;
          result = b.weeklyCount.compareTo(a.weeklyCount);
          if (result != 0) return result;
        }
        result = (b.spirit + b.stamina).compareTo(a.spirit + a.stamina);
        if (result != 0) return result;
        return a.goals.first.compareTo(b.goals.first);
      });
  }

  /// Greedy comparison of independently achievable milestones. Always
  /// re-evaluate merged changes, so overlapping rank and collection rewards
  /// are never double-counted. It is a heuristic, not an exhaustive optimum.
  TargetUpgradePlan? planToward(int target,
      {int? staminaTarget, bool preferSources = true}) {
    final staminaGoal = staminaTarget ?? target;
    final spirit = currentStat(true), stamina = currentStat(false);
    if (spirit >= target && stamina >= staminaGoal) return null;
    final candidates = suggestions(preferSources: preferSources);
    final chosen = <String, AdviceStep>{};
    var gain = (spirit: 0.0, stamina: 0.0);
    while (
        spirit + gain.spirit < target || stamina + gain.stamina < staminaGoal) {
      final spiritGap = math.max(0.0, target - spirit - gain.spirit);
      final staminaGap = math.max(0.0, staminaGoal - stamina - gain.stamina);
      List<AdviceStep>? best;
      ({double spirit, double stamina})? bestGain;
      int bestTier = 3;
      var bestCost = double.infinity;
      var bestScore = -1.0;
      var bestReaches = false;
      for (final candidate in candidates) {
        final additions = candidate.steps
            .where(
                (s) => s.target > (chosen[s.skill.id]?.target ?? s.skill.rank))
            .toList();
        if (additions.isEmpty) continue;
        final tier =
            additions.fold<int>(0, (x, s) => math.max(x, s.sourceTier));
        if (preferSources && tier > bestTier) continue;
        final merged = <String, AdviceStep>{
          ...chosen,
          for (final s in additions) s.skill.id: s
        };
        final newGain = _gain(merged.values.toList());
        final useful = math.min(
                spiritGap, math.max(0.0, newGain.spirit - gain.spirit)) +
            math.min(staminaGap, math.max(0.0, newGain.stamina - gain.stamina));
        if (useful <= 0) continue;
        final cost = additions
            .fold<int>(
                0,
                (sum, s) =>
                    sum +
                    s.target -
                    (chosen[s.skill.id]?.target ?? s.skill.rank))
            .toDouble();
        final reaches = spirit + newGain.spirit >= target &&
            stamina + newGain.stamina >= staminaGoal;
        final score = useful / cost;
        final better = best == null ||
            (preferSources && tier < bestTier) ||
            ((!preferSources || tier == bestTier) &&
                ((reaches && !bestReaches) ||
                    (reaches == bestReaches &&
                        (reaches ? cost < bestCost : score > bestScore)) ||
                    (reaches == bestReaches &&
                        cost == bestCost &&
                        score > bestScore)));
        if (!better) continue;
        best = additions;
        bestGain = newGain;
        bestTier = tier;
        bestCost = cost;
        bestScore = score;
        bestReaches = reaches;
      }
      if (best == null || bestGain == null) break;
      for (final step in best) {
        chosen[step.skill.id] = step;
      }
      gain = bestGain;
    }
    if (chosen.isEmpty) return null;
    final steps = chosen.values.toList()
      ..sort((a, b) {
        var comparison = a.sourceTier.compareTo(b.sourceTier);
        if (comparison != 0) return comparison;
        comparison =
            (a.target - a.skill.rank).compareTo(b.target - b.skill.rank);
        return comparison != 0
            ? comparison
            : a.skill.name.compareTo(b.skill.name);
      });
    final label = preferSources ? '紫书／本周首领优先' : '少升重备选';
    return TargetUpgradePlan(
        label,
        UpgradeAdvice([label], steps, gain.spirit, gain.stamina),
        target,
        spirit,
        stamina,
        staminaTarget: staminaGoal);
  }

  List<TargetUpgradePlan> targetPlans(int floor) {
    final target = floorStatTargets[floor];
    if (target == null) return [];
    return targetPlansFor((spirit: target, stamina: target));
  }

  List<TargetUpgradePlan> targetPlansFor(StatTarget target) {
    final preferred = planToward(target.spirit, staminaTarget: target.stamina);
    final alternate = planToward(target.spirit,
        staminaTarget: target.stamina, preferSources: false);
    String signature(TargetUpgradePlan plan) {
      final keys = plan.upgrade.steps
          .map((s) => '${s.skill.id}:${s.target}')
          .toList()
        ..sort();
      return keys.join('|');
    }

    return [
      if (preferred != null) preferred,
      if (alternate != null &&
          (preferred == null || signature(preferred) != signature(alternate)))
        alternate,
    ];
  }
}
