import 'dart:convert';
import 'dart:io';

const currentMaxSkillRank = 13;
const baseCharacterStat = 1000.0;

const defaultBossRankMultipliers = <int, double>{
  1: 1,
  2: 2,
  3: 3,
  4: 4,
  5: 5,
  6: 7,
  7: 10,
  8: 15,
  9: 22.5,
  10: 33.75,
  11: 56.25,
  12: 80,
  13: 125,
};

// Collection rewards are per attribute, each tier is awarded independently.
// Some values are estimates based on player screenshots and the all-rank-10 total.
const collectionBonusRuleVersion = 1;
const defaultThreeSkillBonuses = <int, double>{
  1: 100,
  2: 150,
  3: 200,
  4: 250,
  5: 300,
  6: 350,
  7: 400,
  8: 500,
  9: 800,
  10: 1000,
  11: 1200,
  12: 1400,
  13: 1600,
};

const defaultTenSkillBonuses = <int, double>{
  1: 120,
  2: 180,
  3: 240,
  4: 300,
  5: 360,
  6: 420,
  7: 480,
  8: 600,
  9: 960,
  10: 1200,
  11: 1440,
  12: 1680,
  13: 1920,
};

const defaultTwentySkillBonuses = <int, double>{
  1: 180,
  2: 270,
  3: 360,
  4: 450,
  5: 540,
  6: 630,
  7: 720,
  8: 900,
  9: 1440,
  10: 1800,
  11: 2160,
  12: 2520,
  13: 2880,
};

/// The confirmed 1–13 rank multipliers are read-only.
int minimumEditableRankFor(int maxSkillRank) =>
    maxSkillRank < currentMaxSkillRank
        ? maxSkillRank + 1
        : currentMaxSkillRank + 1;

class BossStatRules {
  BossStatRules({
    required Map<int, double> rankMultipliers,
    required Map<int, double> threeSkillBonuses,
    Map<int, double> tenSkillBonuses = defaultTenSkillBonuses,
    Map<int, double> twentySkillBonuses = defaultTwentySkillBonuses,
    required this.editableFromRank,
  })  : rankMultipliers = {...rankMultipliers},
        threeSkillBonuses = {...threeSkillBonuses},
        tenSkillBonuses = {...tenSkillBonuses},
        twentySkillBonuses = {...twentySkillBonuses};

  factory BossStatRules.defaults({int maxSkillRank = currentMaxSkillRank}) {
    final rules = BossStatRules(
      rankMultipliers: defaultBossRankMultipliers,
      threeSkillBonuses: defaultThreeSkillBonuses,
      editableFromRank: maxSkillRank + 1,
    );
    rules.ensureThrough(maxSkillRank);
    return rules;
  }

  factory BossStatRules.fromJson(
    dynamic value, {
    required int maxSkillRank,
    int? defaultEditableFromRank,
  }) {
    final raw = value is Map ? Map<String, dynamic>.from(value) : const {};
    final hasCurrentCollectionRules =
        raw['collectionBonusRuleVersion'] == collectionBonusRuleVersion;
    final rules = BossStatRules(
      rankMultipliers:
          _readNumberMap(raw['rankMultipliers'], defaultBossRankMultipliers),
      threeSkillBonuses: hasCurrentCollectionRules
          ? _readNumberMap(raw['threeSkillBonuses'], defaultThreeSkillBonuses)
          : defaultThreeSkillBonuses,
      tenSkillBonuses: hasCurrentCollectionRules
          ? _readNumberMap(raw['tenSkillBonuses'], defaultTenSkillBonuses)
          : defaultTenSkillBonuses,
      twentySkillBonuses: hasCurrentCollectionRules
          ? _readNumberMap(raw['twentySkillBonuses'], defaultTwentySkillBonuses)
          : defaultTwentySkillBonuses,
      editableFromRank: (raw['editableFromRank'] as num?)?.toInt() ??
          defaultEditableFromRank ??
          maxSkillRank + 1,
    );
    rules.ensureThrough(maxSkillRank);
    return rules;
  }

  final Map<int, double> rankMultipliers;
  final Map<int, double> threeSkillBonuses;
  final Map<int, double> tenSkillBonuses;
  final Map<int, double> twentySkillBonuses;
  int editableFromRank;

  void ensureThrough(int maxSkillRank) {
    // Override old saved estimates for ranks that now have official values.
    rankMultipliers.addAll(defaultBossRankMultipliers);
    threeSkillBonuses.addAll(defaultThreeSkillBonuses);
    tenSkillBonuses.addAll(defaultTenSkillBonuses);
    twentySkillBonuses.addAll(defaultTwentySkillBonuses);
    for (var rank = 1; rank <= maxSkillRank; rank++) {
      if (!rankMultipliers.containsKey(rank)) {
        final previous = rankMultipliers[rank - 1] ?? 1;
        rankMultipliers[rank] = previous * 1.5;
      }
      threeSkillBonuses.putIfAbsent(rank, () => 0);
      tenSkillBonuses.putIfAbsent(rank, () => 0);
      twentySkillBonuses.putIfAbsent(rank, () => 0);
    }
    editableFromRank = editableFromRank
        .clamp(minimumEditableRankFor(maxSkillRank), maxSkillRank + 1)
        .toInt();
  }

  /// Counts a skill of rank N towards all collection goals at ranks <= N.
  /// Each of the 3/10/20 thresholds is independent and cumulative.
  double collectionBonus(Iterable<int> levels, int maxSkillRank) {
    final counts = List<int>.filled(maxSkillRank + 1, 0);
    for (final level in levels) {
      if (level > 0) counts[level.clamp(1, maxSkillRank).toInt()]++;
    }
    var eligible = 0;
    var bonus = 0.0;
    for (var rank = maxSkillRank; rank >= 1; rank--) {
      eligible += counts[rank];
      if (eligible >= 3) bonus += threeSkillBonuses[rank] ?? 0;
      if (eligible >= 10) bonus += tenSkillBonuses[rank] ?? 0;
      if (eligible >= 20) bonus += twentySkillBonuses[rank] ?? 0;
    }
    return bonus;
  }

  BossStatRules copy() => BossStatRules(
        rankMultipliers: rankMultipliers,
        threeSkillBonuses: threeSkillBonuses,
        tenSkillBonuses: tenSkillBonuses,
        twentySkillBonuses: twentySkillBonuses,
        editableFromRank: editableFromRank,
      );

  Map<String, dynamic> toJson() => {
        'rankMultipliers': _writeNumberMap(rankMultipliers),
        'collectionBonusRuleVersion': collectionBonusRuleVersion,
        'threeSkillBonuses': _writeNumberMap(threeSkillBonuses),
        'tenSkillBonuses': _writeNumberMap(tenSkillBonuses),
        'twentySkillBonuses': _writeNumberMap(twentySkillBonuses),
        'editableFromRank': editableFromRank,
      };

  static Map<int, double> _readNumberMap(
      dynamic value, Map<int, double> fallback) {
    final result = <int, double>{...fallback};
    if (value is Map) {
      value.forEach((key, item) {
        final rank = int.tryParse(key.toString());
        final number = item is num ? item.toDouble() : double.tryParse('$item');
        if (rank != null && rank > 0 && number != null) {
          result[rank] = number;
        }
      });
    }
    return result;
  }

  static Map<String, double> _writeNumberMap(Map<int, double> value) =>
      {for (final entry in value.entries) '${entry.key}': entry.value};
}

class RemoteBossCatalog {
  RemoteBossCatalog({
    required this.version,
    required this.updatedAt,
    required this.notes,
    required this.bosses,
    this.maxSkillRank = currentMaxSkillRank,
    BossStatRules? rules,
  }) : rules = rules ?? BossStatRules.defaults(maxSkillRank: maxSkillRank);

  final int version;
  final String updatedAt;
  final String notes;
  final List<dynamic> bosses;
  final int maxSkillRank;
  final BossStatRules rules;

  factory RemoteBossCatalog.fromJson(Map<String, dynamic> json) {
    if (json['type'] != 'baizhan-bosses' || json['bosses'] is! List) {
      throw const FormatException('首领技能数据格式不正确');
    }
    final maxSkillRank =
        ((json['maxSkillRank'] as num?)?.toInt() ?? currentMaxSkillRank)
            .clamp(currentMaxSkillRank, 99);
    return RemoteBossCatalog(
      version: (json['version'] as num?)?.toInt() ?? 0,
      updatedAt: json['updatedAt'] as String? ?? '',
      notes: json['notes'] as String? ?? '',
      bosses: json['bosses'] as List<dynamic>,
      maxSkillRank: maxSkillRank,
      rules: BossStatRules.fromJson(json['rules'],
          maxSkillRank: maxSkillRank,
          defaultEditableFromRank: maxSkillRank + 1),
    );
  }
}

class BossCatalogService {
  static const catalogUrl =
      'https://raw.githubusercontent.com/cyan77/baizhan-skill/main/data/baizhan-bosses.json';

  Future<RemoteBossCatalog> fetch() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(Uri.parse(catalogUrl));
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('获取首领技能数据失败：${response.statusCode}');
      }
      final text = await utf8.decoder.bind(response).join();
      return RemoteBossCatalog.fromJson(
          jsonDecode(text) as Map<String, dynamic>);
    } finally {
      client.close(force: true);
    }
  }
}
