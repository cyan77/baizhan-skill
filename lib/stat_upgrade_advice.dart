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
      {this.weeklyFloors, this.weeklyCdCompleted = false});

  /// Null = map unavailable; empty = not seen on the current challenge route.
  final List<int>? weeklyFloors;
  final bool weeklyCdCompleted;
  bool get onDuty => !weeklyCdCompleted && weeklyFloors?.isNotEmpty == true;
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
  int? get trainingBooks => target >= 9 && target <= trainingBookTargetRank
      ? _trainingBookPart(skill.rank, target)
      : null;
  // Unavailable blue books can only be upgraded with owned training books.
  // An unknown map remains an unverified source, not a confirmed weekly drop.
  bool get requiresOwnedBooks =>
      !skill.tradable &&
      (boss.weeklyCdCompleted || boss.weeklyFloors?.isEmpty == true);
  int get sourceTier => skill.tradable
      ? 0
      : (boss.weeklyCdCompleted
          ? 2
          : (boss.weeklyFloors == null || boss.onDuty ? 1 : 2));
}

typedef CollectionMilestone = ({int rank, int count, int before, double bonus});

class UpgradeAdvice {
  UpgradeAdvice(this.goals, this.steps, this.spirit, this.stamina,
      {this.collectionMilestones = const []});
  final List<CollectionMilestone> collectionMilestones;
  double get collectionBonus =>
      collectionMilestones.fold<double>(0, (sum, m) => sum + m.bonus);
  bool get nearCollection =>
      collectionMilestones.any((m) => m.count - m.before <= 3);
  int get stockOnlyCount => steps.where((s) => s.requiresOwnedBooks).length;
  int? get requiredStockBooks => _requiredStock(steps);
  bool feasibleWithSources(int? available) {
    final required = requiredStockBooks;
    return required != null && required <= (available ?? 0);
  }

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

  // Count only the part that can be paid for with known training books.
  // A target below 9 or above 11 needs other materials as well.
  int get knownTrainingBooks => steps.fold<int>(
      0, (sum, s) => sum + _trainingBookPart(s.skill.rank, s.target));

  bool get requiresOtherMaterials =>
      steps.any((s) => s.target < 9 || s.target > trainingBookTargetRank);

  int? get trainingBooks => requiresOtherMaterials ? null : knownTrainingBooks;

  bool fitsTrainingBooks(int available) =>
      !requiresOtherMaterials && knownTrainingBooks <= available;
}

int? _requiredStock(Iterable<AdviceStep> steps) {
  var sum = 0;
  for (final step in steps) {
    if (!step.requiresOwnedBooks) continue;
    final books = step.trainingBooks;
    if (books == null) return null;
    sum += books;
  }
  return sum;
}

bool _feasible(Iterable<AdviceStep> steps, int? stock) {
  final required = _requiredStock(steps);
  return required != null && required <= (stock ?? 0);
}

int _trainingBookPart(int from, int to) {
  if (to <= from || to < 9 || from >= trainingBookTargetRank) return 0;
  return trainingBookCost(from) -
      trainingBookCost(math.min(to, trainingBookTargetRank));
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
  bool get weeklyCdCompleted => bosses.any((boss) => boss.weeklyCdCompleted);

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

  UpgradeAdvice _advice(List<String> goals, List<AdviceStep> steps,
      ({double spirit, double stamina}) gain) {
    final changes = {for (final step in steps) step.skill.id: step.target};
    final milestones = <CollectionMilestone>[];
    final previous = List<int>.filled(maxRank + 1, 0);
    final next = List<int>.filled(maxRank + 1, 0);
    for (final entry in _skills) {
      previous[entry.skill.rank.clamp(0, maxRank)]++;
      next[(changes[entry.skill.id] ?? entry.skill.rank).clamp(0, maxRank)]++;
    }
    var before = 0, after = 0;
    for (var rank = maxRank; rank >= 1; rank--) {
      before += previous[rank];
      after += next[rank];
      for (final entry in {
        3: rules.threeSkillBonuses[rank] ?? 0,
        10: rules.tenSkillBonuses[rank] ?? 0,
        20: rules.twentySkillBonuses[rank] ?? 0,
      }.entries) {
        if (entry.value > 0 && before < entry.key && after >= entry.key) {
          milestones.add((
            rank: rank,
            count: entry.key,
            before: before,
            bonus: entry.value
          ));
        }
      }
    }
    return UpgradeAdvice(goals, steps, gain.spirit, gain.stamina,
        collectionMilestones: milestones);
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

  List<UpgradeAdvice> suggestions(
      {bool preferSources = true, int? availableBooks}) {
    final base = _suggestionCache.putIfAbsent(
        preferSources, () => _buildSuggestions(preferSources));
    final feasible =
        base.where((a) => a.feasibleWithSources(availableBooks)).toList();
    if (availableBooks == null) return feasible;
    // Inventory-only options first, then obtainable alternatives. The same
    // stock cannot pay for multiple unavailable blue books in a single option.
    return [
      ...feasible.where((a) => a.fitsTrainingBooks(availableBooks)),
      ...feasible.where((a) => !a.fitsTrainingBooks(availableBooks)),
    ];
  }

  List<UpgradeAdvice> _buildSuggestions(bool preferSources,
      {int? rankLimit, bool allBossRanks = false}) {
    final limit = rankLimit ?? maxRank;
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
      plans[key] = _advice([goal], steps, gain);
    }

    for (final boss in bosses) {
      if (boss.skills.isEmpty || (boss.spirit == 0 && boss.stamina == 0)) {
        continue;
      }
      final current = _bossRank(boss, const {});
      // Show the next immediate milestone, plus the requested high ranks.
      for (final target in {
        current + 1,
        for (var r = allBossRanks ? current + 1 : 11; r <= limit; r++) r
      }) {
        if (target <= current || target > limit) continue;
        add('${boss.name} · 全技能达到 $target 重', [
          for (final s in boss.skills)
            if (s.rank < target) AdviceStep(boss, s, target)
        ]);
      }
    }

    for (var target = 1; target <= limit; target++) {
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
        final goal = '${entry.key} 项 $target 重及以上（已有 $count 项）';
        add(goal, [
          for (final p in candidates.take(needed))
            AdviceStep(p.boss, p.skill, target)
        ]);
        // A near collection milestone must not disappear just because the
        // closest-ranked blue skill is unavailable this week. Try a route
        // that uses independently obtainable books, too.
        final obtainable = candidates
            .where(
                (p) => !AdviceStep(p.boss, p.skill, target).requiresOwnedBooks)
            .toList()
          ..sort((a, b) {
            final tier = AdviceStep(a.boss, a.skill, target)
                .sourceTier
                .compareTo(AdviceStep(b.boss, b.skill, target).sourceTier);
            return tier != 0 ? tier : b.skill.rank.compareTo(a.skill.rank);
          });
        if (obtainable.length >= needed &&
            candidates.take(needed).any((p) =>
                AdviceStep(p.boss, p.skill, target).requiresOwnedBooks)) {
          add(goal, [
            for (final p in obtainable.take(needed))
              AdviceStep(p.boss, p.skill, target),
          ]);
        }
      }
    }

    return plans.values.toList()
      ..sort((a, b) {
        var result = preferSources ? a.sourceTier.compareTo(b.sourceTier) : 0;
        if (result != 0) return result;
        if (a.nearCollection != b.nearCollection) {
          return a.nearCollection ? -1 : 1;
        }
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

  final _targetCandidates = <(bool, int), List<UpgradeAdvice>>{};

  /// Prefer upgrades within the known training-book range. A higher rank
  /// becomes eligible only when the entire lower-rank range cannot meet
  /// both attribute targets, even if some skills are already higher.
  int _targetRankLimit(
      int target, int staminaTarget, double spirit, double stamina) {
    for (var limit = math.min(trainingBookTargetRank, maxRank);
        limit < maxRank;
        limit++) {
      final available = _gain([
        for (final entry in _skills)
          if (entry.skill.rank < limit)
            AdviceStep(entry.boss, entry.skill, limit),
      ]);
      if (spirit + available.spirit >= target &&
          stamina + available.stamina >= staminaTarget) {
        return limit;
      }
    }
    return maxRank;
  }

  /// Promote low milestones to rank 9: a single training book jumps a
  /// rank 0–8 skill directly to 9, rather than buying each intervening rank.
  List<UpgradeAdvice> _bookReadyCandidates(List<UpgradeAdvice> candidates) {
    final result = <String, UpgradeAdvice>{};
    for (final candidate in candidates) {
      final steps = [
        for (final s in candidate.steps)
          AdviceStep(s.boss, s.skill, math.max(9, s.target)),
      ];
      final signature = steps.map((s) => '${s.skill.id}:${s.target}').toList()
        ..sort();
      final key = signature.join('|');
      if (result.containsKey(key)) continue;
      final gain = _gain(steps);
      result[key] = _advice(candidate.goals, steps, gain);
    }
    return result.values.toList();
  }

  final _bookCandidateCache = <(bool, int), List<UpgradeAdvice>>{};

  List<UpgradeAdvice> _bookCandidates(bool preferSources, int limit) =>
      _bookCandidateCache.putIfAbsent(
          (preferSources, limit),
          () => _bookReadyCandidates(_targetCandidates.putIfAbsent(
              (preferSources, limit),
              () => _buildSuggestions(preferSources,
                  rankLimit: limit, allBossRanks: true))));

  /// A feasible, inventory-only route. No assumed drops or other materials.
  /// With no goal, spend books on useful attribute gains; with a goal, stop
  /// as soon as both thresholds are reached, or no affordable milestone
  /// remains. The budget refers to unique merged upgrades, not single rows.
  UpgradeAdvice? inventoryUpgrade(int available, {StatTarget? target}) {
    if (available <= 0 || maxRank < 9) return null;
    final spirit = currentStat(true), stamina = currentStat(false);
    final candidates =
        _bookCandidates(false, math.min(trainingBookTargetRank, maxRank));
    final chosen = <String, AdviceStep>{};
    var gain = (spirit: 0.0, stamina: 0.0);
    var spent = 0;
    bool reaches(({double spirit, double stamina}) increase) =>
        target != null &&
        spirit + increase.spirit >= target.spirit &&
        stamina + increase.stamina >= target.stamina;
    if (reaches(gain)) return null;
    while (spent < available && !reaches(gain)) {
      List<AdviceStep>? best;
      ({double spirit, double stamina})? bestGain;
      var bestCost = 0;
      var bestScore = -1.0;
      var bestFinish = double.infinity;
      var bestReaches = false;
      final gapSpirit = target == null
          ? double.infinity
          : math.max(0.0, target.spirit - spirit - gain.spirit);
      final gapStamina = target == null
          ? double.infinity
          : math.max(0.0, target.stamina - stamina - gain.stamina);
      for (final candidate in candidates) {
        final additions = candidate.steps
            .where(
                (s) => s.target > (chosen[s.skill.id]?.target ?? s.skill.rank))
            .toList();
        if (additions.isEmpty) continue;
        final cost = additions.fold<int>(
            0,
            (sum, s) =>
                sum +
                _trainingBookPart(
                    chosen[s.skill.id]?.target ?? s.skill.rank, s.target));
        if (cost <= 0 || cost > available - spent) continue;
        final merged = {...chosen, for (final s in additions) s.skill.id: s};
        final increase = _gain(merged.values.toList());
        final ds = math.max(0.0, increase.spirit - gain.spirit);
        final dt = math.max(0.0, increase.stamina - gain.stamina);
        final useful = math.min(gapSpirit, ds) + math.min(gapStamina, dt);
        if (useful <= 0) continue;
        final complete = reaches(increase);
        final score = useful / cost;
        final surplus =
            math.max(0.0, ds - gapSpirit) + math.max(0.0, dt - gapStamina);
        final finish = cost + surplus / math.max(1.0, gapSpirit + gapStamina);
        if (best == null ||
            (complete && !bestReaches) ||
            (complete == bestReaches &&
                (complete ? finish < bestFinish : score > bestScore))) {
          best = additions;
          bestGain = increase;
          bestCost = cost;
          bestScore = score;
          bestFinish = finish;
          bestReaches = complete;
        }
      }
      if (best == null || bestGain == null) break;
      for (final step in best) {
        chosen[step.skill.id] = step;
      }
      spent += bestCost;
      gain = bestGain;
    }
    if (chosen.isEmpty) return null;
    // Prune only at actual training-book breakpoints; rank 9 cannot be
    // reduced to rank 8 using this item.
    if (reaches(gain)) {
      var changed = true;
      while (changed) {
        changed = false;
        for (final step in chosen.values.toList()
          ..sort((a, b) => b.target.compareTo(a.target))) {
          final lowered = step.target - 1;
          if (lowered < 9 || lowered <= step.skill.rank) {
            chosen.remove(step.skill.id);
          } else {
            chosen[step.skill.id] = AdviceStep(step.boss, step.skill, lowered);
          }
          final reduced = _gain(chosen.values.toList());
          if (reaches(reduced)) {
            gain = reduced;
            changed = true;
          } else {
            chosen[step.skill.id] = step;
          }
        }
      }
    }
    final steps = chosen.values.toList()
      ..sort((a, b) => _trainingBookPart(a.skill.rank, a.target)
          .compareTo(_trainingBookPart(b.skill.rank, b.target)));
    return _advice(['现有通本提升'], steps, gain);
  }

  /// Target-aware greedy search followed by exact marginal pruning.
  /// Obtainable books remain preferred, but not at the cost of vastly more
  /// unnecessary upgrades. The result is a heuristic, not a global optimum.
  TargetUpgradePlan? planToward(int target,
      {int? staminaTarget, bool preferSources = true, int? availableBooks}) {
    final staminaGoal = staminaTarget ?? target;
    final spirit = currentStat(true), stamina = currentStat(false);
    if (spirit >= target && stamina >= staminaGoal) return null;
    final initialLimit = _targetRankLimit(target, staminaGoal, spirit, stamina);
    TargetUpgradePlan? best;
    for (var limit = initialLimit; limit <= maxRank; limit++) {
      final plan = _planAtLimit(target, staminaGoal, spirit, stamina, limit,
          preferSources, availableBooks);
      if (plan?.reached == true) return plan;
      if (plan != null &&
          (best == null ||
              math.min(plan.resultingSpirit, target) +
                      math.min(plan.resultingStamina, staminaGoal) >
                  math.min(best.resultingSpirit, target) +
                      math.min(best.resultingStamina, staminaGoal))) {
        best = plan;
      }
    }
    return best;
  }

  TargetUpgradePlan? _planAtLimit(int target, int staminaGoal, double spirit,
      double stamina, int limit, bool preferSources, int? availableBooks) {
    final candidates = availableBooks != null && limit >= 9
        ? _bookCandidates(preferSources, limit)
        : _targetCandidates.putIfAbsent(
            (preferSources, limit),
            () => _buildSuggestions(preferSources,
                rankLimit: limit, allBossRanks: true));
    final chosen = <String, AdviceStep>{};
    var gain = (spirit: 0.0, stamina: 0.0);
    bool reaches(({double spirit, double stamina}) increase) =>
        spirit + increase.spirit >= target &&
        stamina + increase.stamina >= staminaGoal;

    // Count only excess introduced by the plan, not attributes the
    // character already had above the chosen target.
    final initialSpiritGap = math.max(0.0, target - spirit);
    final initialStaminaGap = math.max(0.0, staminaGoal - stamina);
    double excess(({double spirit, double stamina}) increase) =>
        math.max(0.0, increase.spirit - initialSpiritGap) +
        math.max(0.0, increase.stamina - initialStaminaGap);

    while (!reaches(gain)) {
      final spiritGap = math.max(0.0, target - spirit - gain.spirit);
      final staminaGap = math.max(0.0, staminaGoal - stamina - gain.stamina);
      List<AdviceStep>? best;
      ({double spirit, double stamina})? bestGain;
      var bestEffort = double.infinity;
      var bestScore = -1.0;
      var bestExcess = double.infinity;
      var bestReaches = false;
      final existingBooks = availableBooks == null
          ? 0
          : chosen.values.fold<int>(
              0, (sum, s) => sum + _trainingBookPart(s.skill.rank, s.target));
      for (final candidate in candidates) {
        final additions = candidate.steps
            .where(
                (s) => s.target > (chosen[s.skill.id]?.target ?? s.skill.rank))
            .toList();
        if (additions.isEmpty) continue;
        final merged = <String, AdviceStep>{
          ...chosen,
          for (final s in additions) s.skill.id: s
        };
        if (!_feasible(merged.values, availableBooks)) continue;
        final newGain = _gain(merged.values.toList());
        final useful = math.min(
                spiritGap, math.max(0.0, newGain.spirit - gain.spirit)) +
            math.min(staminaGap, math.max(0.0, newGain.stamina - gain.stamina));
        if (useful <= 0) continue;
        // A modest source-dependent cost preserves the purple/week/on-duty
        // preference between comparable routes, without preferring a large
        // collection milestone over a much smaller direct solution.
        final effort = additions.fold<double>(0, (sum, s) {
          final from = chosen[s.skill.id]?.target ?? s.skill.rank;
          final sourceWeight =
              preferSources ? [1.0, 1.6, 1.65][s.sourceTier] : 1.0;
          // 12/13 rank increments have unknown material costs. Penalize
          // them as higher-rank choices, without claiming book quantities.
          var rankEffort = availableBooks != null && s.target >= 9
              ? _trainingBookPart(from, s.target).toDouble()
              : 0.0;
          for (var r = from + 1; r <= s.target; r++) {
            if (availableBooks != null &&
                s.target >= 9 &&
                r <= trainingBookTargetRank) {
              continue;
            }
            rankEffort += r <= trainingBookTargetRank
                ? 1.0
                : 1.0 + (r - trainingBookTargetRank);
          }
          return sum + rankEffort * sourceWeight;
        });
        final extraBooks = availableBooks == null
            ? 0
            : additions.fold<int>(
                0,
                (sum, s) =>
                    sum +
                    _trainingBookPart(
                        chosen[s.skill.id]?.target ?? s.skill.rank, s.target));
        final shortage = availableBooks == null
            ? 0
            : math.max(0, existingBooks + extraBooks - availableBooks) -
                math.max(0, existingBooks - availableBooks);
        final effectiveEffort = effort + shortage * 0.5;
        final completes = reaches(newGain);
        final overflow = excess(newGain);
        final score = useful / effectiveEffort;
        // When closing the remaining gap, explicitly charge for excess
        // relative to that gap. This lets a much tighter weekly-boss route
        // beat a disproportionately large purple-book milestone.
        final finishingEffort =
            effectiveEffort + overflow / math.max(1.0, spiritGap + staminaGap);
        final better = best == null ||
            (completes && !bestReaches) ||
            (completes == bestReaches &&
                (completes
                    ? (finishingEffort < bestEffort ||
                        (finishingEffort == bestEffort &&
                            overflow < bestExcess))
                    : (score > bestScore ||
                        (score == bestScore && overflow < bestExcess))));
        if (!better) continue;
        best = additions;
        bestGain = newGain;
        bestEffort = finishingEffort;
        bestScore = score;
        bestExcess = overflow;
        bestReaches = completes;
      }
      if (best == null || bestGain == null) break;
      for (final step in best) {
        chosen[step.skill.id] = step;
      }
      gain = bestGain;
    }
    if (chosen.isEmpty) return null;

    // Once the goal is reached, reduce the highest and least obtainable
    // rank increments wherever removing them still reaches both attributes.
    // Recalculate collection and boss rewards for every attempted reduction.
    if (reaches(gain)) {
      var changed = true;
      while (changed) {
        changed = false;
        final removable = chosen.values.toList()
          ..sort((a, b) {
            final rank = b.target.compareTo(a.target);
            return rank != 0 ? rank : b.sourceTier.compareTo(a.sourceTier);
          });
        for (final step in removable) {
          final lowered = step.target - 1;
          if (lowered <= step.skill.rank ||
              (availableBooks != null && lowered < 9)) {
            chosen.remove(step.skill.id);
          } else {
            chosen[step.skill.id] = AdviceStep(step.boss, step.skill, lowered);
          }
          final reduced = _gain(chosen.values.toList());
          if (_feasible(chosen.values, availableBooks) && reaches(reduced)) {
            gain = reduced;
            changed = true;
          } else {
            chosen[step.skill.id] = step;
          }
        }
      }
    }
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
    final label = preferSources
        ? (weeklyCdCompleted ? '紫书优先（本周 CD 已完成）' : '紫书／本周首领优先')
        : '少升重备选';
    return TargetUpgradePlan(
        label, _advice([label], steps, gain), target, spirit, stamina,
        staminaTarget: staminaGoal);
  }

  List<TargetUpgradePlan> targetPlans(int floor, {int? availableBooks}) {
    final target = floorStatTargets[floor];
    if (target == null) return [];
    return targetPlansFor((spirit: target, stamina: target),
        availableBooks: availableBooks);
  }

  List<TargetUpgradePlan> targetPlansFor(StatTarget target,
      {int? availableBooks}) {
    final inventory = availableBooks == null
        ? null
        : inventoryUpgrade(availableBooks, target: target);
    final inventoryPlan = inventory == null
        ? null
        : TargetUpgradePlan(inventory.goals.first, inventory, target.spirit,
            currentStat(true), currentStat(false),
            staminaTarget: target.stamina);
    if (inventoryPlan?.reached == true) return [inventoryPlan!];
    final preferred = planToward(target.spirit,
        staminaTarget: target.stamina, availableBooks: availableBooks);
    final alternate = planToward(target.spirit,
        staminaTarget: target.stamina,
        preferSources: false,
        availableBooks: availableBooks);
    String signature(TargetUpgradePlan plan) {
      final keys = plan.upgrade.steps
          .map((s) => '${s.skill.id}:${s.target}')
          .toList()
        ..sort();
      return keys.join('|');
    }

    final result = <TargetUpgradePlan>[
      if (inventoryPlan != null) inventoryPlan,
    ];
    for (final plan in [preferred, alternate]) {
      if (plan != null && !result.any((p) => signature(p) == signature(plan))) {
        result.add(plan);
      }
    }
    return result;
  }
}
