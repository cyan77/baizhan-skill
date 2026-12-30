import 'boss_catalog_service.dart';
import 'training_book.dart';

class AdviceSkill {
  const AdviceSkill(this.id, this.name, this.rank);
  final String id;
  final String name;
  final int rank;
}

class AdviceBoss {
  const AdviceBoss(this.id, this.name, this.spirit, this.stamina, this.skills);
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
}

class UpgradeAdvice {
  UpgradeAdvice(this.goals, this.steps, this.spirit, this.stamina);
  final List<String> goals;
  final List<AdviceStep> steps;
  final double spirit, stamina;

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

  List<UpgradeAdvice> suggestions() {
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
          // Minimize the rank deficit; favor finishing bosses when equally close.
          var result = b.skill.rank.compareTo(a.skill.rank);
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
        var result = a.steps.length.compareTo(b.steps.length);
        if (result != 0) return result;
        result = a.rankSteps.compareTo(b.rankSteps);
        if (result != 0) return result;
        result = (b.spirit + b.stamina).compareTo(a.spirit + a.stamina);
        if (result != 0) return result;
        return a.goals.first.compareTo(b.goals.first);
      });
  }
}
