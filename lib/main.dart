import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:image/image.dart' as img;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pp_ocr/pp_ocr.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'filter_snapshot.dart';
import 'jx3box_icons.dart';
import 'boss_catalog_service.dart';
import 'character_excel_import.dart';
import 'seed_data.dart';
import 'season_bosses.dart';
import 'school_icon_specs.dart';
import 'sync_service.dart';
import 'theme_settings.dart';
import 'training_book.dart';
import 'stat_upgrade_advice.dart';
import 'weekly_boss_schedule.dart';
import 'update_service.dart';

const navy = Color(0xffffffff);
// Neutral surfaces for dense data views; accent colors are reserved for
// interaction, selected states and the game's existing skill categories.
const ink = Color(0xff222831);
const muted = Color(0xff626e7c);
const canvas = Color(0xfffcfcfc);
const sidebarSurface = Color(0xfff4f5f5);
const line = Color(0xffe5e7e8);
const gridLine = Color(0xffedf0ef);
const softSurface = Color(0xfff5f6f6);
const selectedSurface = Color(0xffeaf3ef);
const teal = Color(0xff307866);
const staminaAccent = Color(0xff517e78);
const purple = Color(0xff7856a5);
const gold = Color(0xffa06a2b);
const formLabelStyle = TextStyle(
    color: muted, fontSize: 12, fontWeight: FontWeight.w400, height: 1.1);

final _missingJsonValue = Object();
const _localStorageChannel = MethodChannel('baizhan_skill/local_storage');

class _JsonMergeState {
  final conflicts = <String>[];

  void addConflict(String path) {
    if (!conflicts.contains(path)) conflicts.add(path);
  }
}

bool _sameJson(dynamic left, dynamic right) {
  if (identical(left, right)) return true;
  if (left is Map && right is Map) {
    if (left.length != right.length ||
        !left.keys.every((key) => right.containsKey(key))) return false;
    return left.keys.every((key) => _sameJson(left[key], right[key]));
  }
  if (left is List && right is List) {
    return left.length == right.length &&
        List.generate(
                left.length, (index) => _sameJson(left[index], right[index]))
            .every((value) => value);
  }
  return left == right;
}

bool _sameStringList(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

String? _mergeItemKey(dynamic value) {
  if (value is! Map) return null;
  final key = value['id'] ?? value['name'];
  return key is String && key.isNotEmpty ? key : null;
}

dynamic _mergeJsonValue(dynamic base, dynamic local, dynamic remote,
    String path, _JsonMergeState state) {
  if (_sameJson(local, remote)) return local;
  if (_sameJson(local, base)) return remote;
  if (_sameJson(remote, base)) return local;

  if (local is Map && remote is Map) {
    final baseMap = base is Map ? base : const <dynamic, dynamic>{};
    final keys = <dynamic>{...baseMap.keys, ...local.keys, ...remote.keys};
    final merged = <dynamic, dynamic>{};
    for (final key in keys) {
      final value = _mergeJsonValue(
          baseMap.containsKey(key) ? baseMap[key] : _missingJsonValue,
          local.containsKey(key) ? local[key] : _missingJsonValue,
          remote.containsKey(key) ? remote[key] : _missingJsonValue,
          '$path.$key',
          state);
      if (!identical(value, _missingJsonValue)) merged[key] = value;
    }
    return merged;
  }

  if (local is List && remote is List) {
    final keyed = local.every((item) => _mergeItemKey(item) != null) &&
        remote.every((item) => _mergeItemKey(item) != null);
    if (keyed) {
      final baseItems = <String, dynamic>{
        for (final item in base is List ? base : const [])
          if (_mergeItemKey(item) != null) _mergeItemKey(item)!: item
      };
      final localItems = <String, dynamic>{
        for (final item in local) _mergeItemKey(item)!: item
      };
      final remoteItems = <String, dynamic>{
        for (final item in remote) _mergeItemKey(item)!: item
      };
      final keys = <String>{
        ...baseItems.keys,
        ...localItems.keys,
        ...remoteItems.keys
      };
      final mergedByKey = <String, dynamic>{};
      for (final key in keys) {
        final value = _mergeJsonValue(
            baseItems[key] ?? _missingJsonValue,
            localItems[key] ?? _missingJsonValue,
            remoteItems[key] ?? _missingJsonValue,
            '$path[$key]',
            state);
        if (!identical(value, _missingJsonValue)) mergedByKey[key] = value;
      }
      final sharedKeys = baseItems.keys
          .where((key) =>
              localItems.containsKey(key) && remoteItems.containsKey(key))
          .toSet();
      final baseSharedOrder =
          baseItems.keys.where(sharedKeys.contains).toList();
      final localSharedOrder =
          localItems.keys.where(sharedKeys.contains).toList();
      final remoteSharedOrder =
          remoteItems.keys.where(sharedKeys.contains).toList();
      final localReordered =
          !_sameStringList(localSharedOrder, baseSharedOrder);
      final remoteReordered =
          !_sameStringList(remoteSharedOrder, baseSharedOrder);
      if (localReordered &&
          remoteReordered &&
          !_sameStringList(localSharedOrder, remoteSharedOrder)) {
        state.addConflict('$path顺序');
      }
      final preferredOrder = remoteReordered && !localReordered
          ? remoteItems.keys.toList()
          : localItems.keys.toList();
      final orderedKeys = <String>[];
      void appendKeys(Iterable<String> values) {
        for (final key in values) {
          if (!orderedKeys.contains(key)) orderedKeys.add(key);
        }
      }

      appendKeys(preferredOrder);
      appendKeys(localItems.keys);
      appendKeys(remoteItems.keys);
      appendKeys(baseItems.keys);
      return orderedKeys
          .where(mergedByKey.containsKey)
          .map((key) => mergedByKey[key])
          .toList();
    }

    if (local.every((item) => item is String) &&
        remote.every((item) => item is String)) {
      final baseSet =
          (base is List ? base : const []).whereType<String>().toSet();
      final localSet = local.cast<String>().toSet();
      final remoteSet = remote.cast<String>().toSet();
      final localAdded = localSet.difference(baseSet);
      final remoteAdded = remoteSet.difference(baseSet);
      final localRemoved = baseSet.difference(localSet);
      final remoteRemoved = baseSet.difference(remoteSet);
      if (localAdded.intersection(remoteRemoved).isNotEmpty ||
          remoteAdded.intersection(localRemoved).isNotEmpty) {
        state.addConflict(path);
      }
      final mergedSet = <String>{...baseSet, ...localAdded, ...remoteAdded}
        ..removeAll(localRemoved)
        ..removeAll(remoteRemoved);
      return <String>[
        ...local.where(mergedSet.contains),
        ...remote.where(
            (item) => mergedSet.contains(item) && !localSet.contains(item)),
        ...mergedSet.where(
            (item) => !localSet.contains(item) && !remoteSet.contains(item))
      ];
    }
  }

  state.addConflict(path);
  return local;
}

class SyncMergeResult {
  const SyncMergeResult(
      {required this.merged, this.conflicts = const [], this.message});

  final bool merged;
  final List<String> conflicts;
  final String? message;
}

class NavigationPageOption {
  const NavigationPageOption(
      {required this.id,
      required this.label,
      required this.icon,
      required this.page});
  final String id;
  final String label;
  final IconData icon;
  final int page;
}

const navigationPageOptions = <NavigationPageOption>[
  NavigationPageOption(
      id: 'featured',
      label: '关注技能',
      icon: Icons.auto_awesome_outlined,
      page: 1),
  NavigationPageOption(
      id: 'all', label: '首领技能', icon: Icons.account_tree_outlined, page: 3),
  NavigationPageOption(
      id: 'characters', label: '角色管理', icon: Icons.groups_outlined, page: 5),
  NavigationPageOption(
      id: 'bosses', label: '首领管理', icon: Icons.edit_note_outlined, page: 6),
];

const defaultNavigationOrder = ['featured', 'all', 'characters', 'bosses'];
const defaultNavigationVisible = ['featured', 'all'];

const schoolOptions = [
  '未设置',
  '七秀',
  '万花',
  '五毒',
  '长歌',
  '药宗',
  '天策',
  '少林',
  '明教',
  '苍云',
  '纯阳',
  '唐门',
  '藏剑',
  '丐帮',
  '霸刀',
  '蓬莱',
  '凌雪',
  '衍天',
  '刀宗',
  '万灵',
  '段氏',
  '无相'
];

const schoolMindPositions = <String, Map<String, String>>{
  '七秀': {'冰心诀': '输出', '云裳心经': '治疗'},
  '万花': {'花间游': '输出', '离经易道': '治疗'},
  '五毒': {'毒经': '输出', '补天诀': '治疗'},
  '长歌': {'莫问': '输出', '相知': '治疗'},
  '药宗': {'无方': '输出', '灵素': '治疗'},
  '天策': {'傲血战意': '输出', '铁牢律': '防御'},
  '少林': {'易筋经': '输出', '洗髓经': '防御'},
  '明教': {'焚影圣诀': '输出', '明尊琉璃体': '防御'},
  '苍云': {'分山劲': '输出', '铁骨衣': '防御'},
  '纯阳': {'紫霞功': '输出', '太虚剑意': '输出'},
  '唐门': {'天罗诡道': '输出', '惊羽诀': '输出'},
  '藏剑': {'问水诀': '输出', '山居剑意': '输出'},
  '丐帮': {'笑尘诀': '输出'},
  '霸刀': {'北傲诀': '输出'},
  '蓬莱': {'凌海诀': '输出'},
  '凌雪': {'隐龙诀': '输出'},
  '衍天': {'太玄经': '输出'},
  '刀宗': {'孤峰诀': '输出'},
  '万灵': {'山海心诀': '输出'},
  '段氏': {'周天功': '输出'},
  '无相': {'幽罗引': '输出'},
};

const positionOptions = ['输出', '治疗', '防御'];

const mindIconAssets = <String, String>{
  '冰心诀': 'assets/minds/bingxin.jpg',
  '云裳心经': 'assets/minds/yunshang.jpg',
  '花间游': 'assets/minds/huajian.jpg',
  '离经易道': 'assets/minds/lijing.jpg',
  '毒经': 'assets/minds/dujing.jpg',
  '补天诀': 'assets/minds/butian.jpg',
  '莫问': 'assets/minds/mowen.jpg',
  '相知': 'assets/minds/xiangzhi.jpg',
  '无方': 'assets/minds/wufang.jpg',
  '灵素': 'assets/minds/lingsu.jpg',
  '傲血战意': 'assets/minds/aoxue.jpg',
  '铁牢律': 'assets/minds/tielao.jpg',
  '易筋经': 'assets/minds/yijin.jpg',
  '洗髓经': 'assets/minds/xisui.jpg',
  '焚影圣诀': 'assets/minds/fenying.jpg',
  '明尊琉璃体': 'assets/minds/mingzun.jpg',
  '分山劲': 'assets/minds/fenshan.jpg',
  '铁骨衣': 'assets/minds/tiegu.jpg',
  '紫霞功': 'assets/minds/zixia.jpg',
  '太虚剑意': 'assets/minds/taixu.jpg',
  '天罗诡道': 'assets/minds/tianluo.jpg',
  '惊羽诀': 'assets/minds/jingyu.jpg',
  '问水诀': 'assets/minds/wenshui.jpg',
  '山居剑意': 'assets/minds/shanju.jpg',
  '笑尘诀': 'assets/minds/xiaochen.jpg',
  '北傲诀': 'assets/minds/beiao.jpg',
  '凌海诀': 'assets/minds/linghai.jpg',
  '隐龙诀': 'assets/minds/yinlong.jpg',
  '太玄经': 'assets/minds/taixuan.jpg',
  '孤峰诀': 'assets/minds/gufeng.jpg',
  '山海心诀': 'assets/minds/shanhai.jpg',
  '周天功': 'assets/minds/zhoutian.png',
  '幽罗引': 'assets/minds/youluo.png',
};

String normalizePosition(String value) =>
    const {
      'dps': '输出',
      '奶': '治疗',
      't': '防御',
    }[value] ??
    value;

String normalizeSchool(String value) =>
    const {
      '衍天宗': '衍天',
      '凌雪阁': '凌雪',
      '北天药宗': '药宗',
    }[value] ??
    value;

String normalizeMind(String value) =>
    const {
      '问水诀/山居剑意': '问水诀',
      '孤锋诀': '孤峰诀',
    }[value] ??
    value;

String currentWeekKey([DateTime? now]) {
  final date = (now ?? DateTime.now()).toLocal();
  final monday = DateTime(date.year, date.month, date.day)
      .subtract(Duration(days: date.weekday - DateTime.monday));
  String two(int value) => value.toString().padLeft(2, '0');
  return '${monday.year}-${two(monday.month)}-${two(monday.day)}';
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = SkillStore();
  await store.load();
  runApp(BattleSkillsApp(store: store));
  store.startWeeklyBossAutoRefresh();
  // Icon metadata loads independently of all local character and skill data.
  if (store.jx3boxIcons.skills.length <= newSeasonSkillIconIds.length + 1 ||
      store.jx3boxIcons.bosses.isEmpty) {
    unawaited(store.refreshJx3boxIcons());
  }
}

class Skill {
  Skill({required this.id, required this.name, this.tradable = false});
  final String id;
  String name;
  bool tradable;
  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'tradable': tradable};
  factory Skill.fromJson(Map<String, dynamic> json) => Skill(
      id: json['id'] as String,
      name: json['name'] as String,
      tradable: json['tradable'] as bool? ?? false);
}

const bossAttributeTotal = 80;
const collectionBonusEstimateMessage = '3/10/20本收集奖励含推算值，待实测校准';
const _legacyBossAttributeTotal = 800;

class Boss {
  Boss(
      {required this.id,
      required this.name,
      required this.spirit,
      required this.stamina,
      required this.skills,
      this.type = '普通'});
  final String id;
  String name;
  String type;
  double spirit;
  double stamina;
  final List<Skill> skills;
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type,
        'spirit': spirit,
        'stamina': stamina,
        'skills': skills.map((skill) => skill.toJson()).toList()
      };
  factory Boss.fromJson(Map<String, dynamic> json) {
    var spirit = (json['spirit'] as num).toDouble();
    var stamina = (json['stamina'] as num).toDouble();
    // Old backups and catalogs used a tenfold Boss attribute scale.
    // Leave new values and the zero-attribute skill group unchanged.
    if (spirit + stamina == _legacyBossAttributeTotal) {
      spirit /= 10;
      stamina /= 10;
    }
    return Boss(
        id: json['id'] as String,
        name: json['name'] as String,
        type: bossTypeOptions.contains(json['type'])
            ? json['type'] as String
            : '普通',
        spirit: spirit,
        stamina: stamina,
        skills: (json['skills'] as List)
            .map((item) => Skill.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList());
  }
}

const bossTypeOptions = ['普通', '精英', '异象'];

String bossNameForGender(Boss boss, String gender) {
  if (boss.name == '杜姬欣' || boss.name == '杜姬欣/钱宗龙') {
    return gender == '男性' ? '钱宗龙' : '杜姬欣';
  }
  return boss.name;
}

String skillNameForGender(Skill skill, String gender) {
  if (gender != '男性') return skill.name;
  return const {'剑心通明': '巨猿劈山', '帝骖龙翔': '顽抗'}[skill.name] ?? skill.name;
}

bool skillAppliesToGender(Skill skill, String gender) =>
    skill.name != '蛮熊碎颅击' || gender == '男性';

class BossCollectionProgress {
  const BossCollectionProgress(
      {required this.completedRank,
      required this.strategyRank,
      required this.collectedSkills,
      required this.totalSkills});

  final int completedRank;
  final int strategyRank;
  final int collectedSkills;
  final int totalSkills;

  double get collectionRatio =>
      totalSkills == 0 ? 0 : collectedSkills / totalSkills;
}

BossCollectionProgress bossCollectionProgress(
    SkillStore store, CharacterData character, Boss boss) {
  return bossCollectionProgressForLevels(boss, character.gender,
      (skill) => character.levels[skill.id] ?? 0, store.maxSkillRank);
}

BossCollectionProgress bossCollectionProgressForLevels(
    Boss boss, String gender, int Function(Skill skill) levelFor,
    [int maxSkillRank = currentMaxSkillRank]) {
  final skills = boss.skills
      .where((skill) => skillAppliesToGender(skill, gender))
      .toList();
  if (skills.isEmpty) {
    return const BossCollectionProgress(
        completedRank: 0, strategyRank: 0, collectedSkills: 0, totalSkills: 0);
  }
  final levels =
      skills.map((skill) => levelFor(skill).clamp(0, maxSkillRank)).toList();
  final completedRank = levels.reduce(math.min);
  final strategyRank = math.min(maxSkillRank, completedRank + 1);
  final collectedSkills = levels.where((level) => level >= strategyRank).length;
  return BossCollectionProgress(
      completedRank: completedRank,
      strategyRank: strategyRank,
      collectedSkills: collectedSkills,
      totalSkills: skills.length);
}

String chineseRankLabel(int rank) {
  if (rank > 10) return '$rank 重';
  return const [
    '未开始',
    '一重',
    '二重',
    '三重',
    '四重',
    '五重',
    '六重',
    '七重',
    '八重',
    '九重',
    '十重'
  ][rank.clamp(0, 10)];
}

String managementSkillName(Skill skill) =>
    const {'剑心通明': '剑心通明/巨猿劈山', '帝骖龙翔': '帝骖龙翔/顽抗'}[skill.name] ?? skill.name;

double bossStatForGender(Boss boss, String gender, bool spirit) {
  if (gender == '男性' && (boss.name == '杜姬欣' || boss.name == '杜姬欣/钱宗龙')) {
    return spirit ? 24 : 56;
  }
  return spirit ? boss.spirit : boss.stamina;
}

Map<String, int> normalizeGenderSkillLevels(
    SkillStore store, String gender, Map<String, int> imported) {
  final normalized = <String, int>{};
  for (final boss in store.bosses) {
    for (final skill in boss.skills) {
      final level =
          imported[skillNameForGender(skill, gender)] ?? imported[skill.name];
      if (level != null) normalized[skill.name] = level;
    }
  }
  return normalized;
}

Map<String, int> excelSkillLevelsForDraft(
    SkillStore store, CharacterExcelData data, {required bool isNewCharacter}) {
  final levels =
      normalizeGenderSkillLevels(store, data.gender, data.skillLevels);
  if (isNewCharacter) {
    for (final boss in store.bosses.where((boss) => isNewSeasonBoss(boss.name))) {
      for (final skill in boss.skills) {
        levels.putIfAbsent(skill.name, () => 0);
      }
    }
  }
  return levels;
}

/// A skill screenshot is a full snapshot, not an incremental import.
/// Populate all catalog entries explicitly so an older saved rank cannot
/// survive when the skill was not recognized in the current picture.
Map<String, int> imageSkillLevelsForDraft(
    SkillStore store, String gender, Map<String, int> recognized) {
  final levels = normalizeGenderSkillLevels(store, gender, recognized);
  return {
    for (final boss in store.bosses)
      for (final skill in boss.skills)
        skill.name: skillAppliesToGender(skill, gender)
            ? (levels[skill.name] ?? 0).clamp(0, store.maxSkillRank).toInt()
            : 0,
  };
}

class BossImportResult {
  const BossImportResult(
      {required this.bossesAdded, required this.skillsAdded});
  final int bossesAdded;
  final int skillsAdded;
}

class CharacterData {
  CharacterData(
      {required this.id,
      required this.name,
      required this.gender,
      required this.school,
      required this.mind,
      required this.position,
      required Map<String, int> levels,
      this.swapPoints = 0,
      this.weeklyCompletedWeek = '',
      this.trainingBookStock,
      this.archived = false})
      : levels = Map<String, int>.from(levels);
  final String id;
  String name;
  String gender;
  String school;
  String mind;
  String position;
  int swapPoints;
  String weeklyCompletedWeek;
  int? trainingBookStock;
  final Map<String, int> levels;
  bool archived;
  bool get weeklyCompleted => weeklyCompletedWeek == currentWeekKey();
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'gender': gender,
        'school': school,
        'mind': mind,
        'position': position,
        'swapPoints': swapPoints,
        'weeklyCompletedWeek': weeklyCompletedWeek,
        if (trainingBookStock != null) 'trainingBookStock': trainingBookStock,
        'levels': levels,
        'archived': archived
      };
  factory CharacterData.fromJson(Map<String, dynamic> json) {
    return CharacterData(
        id: json['id'] as String,
        name: json['name'] as String,
        gender: json['gender'] as String? ?? '女性',
        school: normalizeSchool(json['school'] as String? ?? '未设置'),
        mind: normalizeMind(json['mind'] as String? ?? '未设置'),
        position: normalizePosition(json['position'] as String? ?? '输出'),
        swapPoints:
            ((json['swapPoints'] as num?)?.toInt() ?? 0).clamp(0, 1 << 31),
        weeklyCompletedWeek: json['weeklyCompletedWeek'] as String? ?? '',
        trainingBookStock: json['trainingBookStock'] is int &&
                (json['trainingBookStock'] as int) >= 0
            ? json['trainingBookStock'] as int : null,
        levels: (json['levels'] as Map).map(
            (key, value) => MapEntry(key.toString(), (value as num).toInt())),
        archived: json['archived'] as bool? ?? false);
  }
}

class SkillStore extends ChangeNotifier {
  SkillStore({
    SyncSettingsStore? syncSettingsStore,
    WebDavSyncService? webDavSyncService,
    BossCatalogService? bossCatalogService,
    this.remoteCheckInterval = const Duration(minutes: 1),
  })  : syncSettingsStore = syncSettingsStore ?? SyncSettingsStore(),
        webDavSyncService = webDavSyncService ?? WebDavSyncService(),
        bossCatalogService = bossCatalogService ?? BossCatalogService();

  final List<CharacterData> characters = [];
  final List<Boss> bosses = [];
  final List<String> importantSkills = [];
  final List<String> purpleSkills = [];
  int maxSkillRank = currentMaxSkillRank;
  BossStatRules statRules = BossStatRules.defaults();
  String selectedCharacterId = '';
  int page = 0;
  List<String> navigationOrder = [...defaultNavigationOrder];
  Set<String> navigationVisible = {...defaultNavigationVisible};
  Map<String, String> navigationLabels = {};
  String? pendingSkillPageCharacterId;
  int? pendingSkillPageMaxRank;
  final Map<int, ({String characterId, int maxRank, String query})>
      skillPageFilters = {};
  final Set<int> manuallySelectedSkillPageCharacters = {};
  final Map<int, Set<String>> skillPageResults = {};
  int? temporarySkillPage;
  int? temporarySkillFilterPage;
  int featuredSkillsTab = 0;
  final Set<int> discardSkillFiltersOnDispose = {};
  String homeCdFilter = '全部';
  String homeSchoolFilter = '全部';
  String homePositionFilter = '全部';
  String characterSearch = '';
  String characterGenderFilter = '全部';
  String characterSchoolFilter = '全部';
  static const storageKey = 'battle_skill_data_v3';
  static const weeklyBossCacheKey = 'jx3box_weekly_bosses_v1';
  static const upgradeTargetCacheKey = 'upgrade_target_by_character_v1';
  WeeklyBossSchedule? _weeklyBossSchedule;
  String? _weeklyBossCompletedWeek;
  DateTime? _weeklyBossRetryAt;
  Timer? _weeklyBossRefreshTimer;
  AppLifecycleListener? _weeklyBossLifecycle;
  bool _weeklyBossAutoRefreshStarted = false;
  final WeeklyBossService _weeklyBossService = WeeklyBossService();
  final Map<String, int> _upgradeTargets = {};
  final Map<String, StatTarget> _customUpgradeTargets = {};
  bool weeklyBossesBusy = false;
  String? weeklyBossesError;

  WeeklyBossSchedule? get weeklyBossSchedule {
    final schedule = _weeklyBossSchedule;
    return schedule != null && schedule.isCurrent(DateTime.now()) ? schedule : null;
  }

  DateTime get weeklyBossNextRefreshAt => nextWeeklyBossRefreshAt(
      DateTime.now(), completedWeek: _weeklyBossCompletedWeek,
      retryAt: _weeklyBossRetryAt);

  void startWeeklyBossAutoRefresh() {
    if (_disposed || _weeklyBossAutoRefreshStarted) return;
    _weeklyBossAutoRefreshStarted = true;
    _weeklyBossLifecycle = AppLifecycleListener(onResume: _checkWeeklyBossRefresh);
    _checkWeeklyBossRefresh();
  }

  void _checkWeeklyBossRefresh() {
    _weeklyBossRefreshTimer?.cancel();
    _weeklyBossRefreshTimer = null;
    if (_disposed || !_weeklyBossAutoRefreshStarted || weeklyBossesBusy) return;
    final now = DateTime.now();
    final next = nextWeeklyBossRefreshAt(now,
        completedWeek: _weeklyBossCompletedWeek, retryAt: _weeklyBossRetryAt);
    if (!next.isAfter(now)) {
      unawaited(refreshWeeklyBosses());
      return;
    }
    final wake = nextWeeklyBossWakeAt(now, next);
    _weeklyBossRefreshTimer = Timer(wake.difference(now), _checkWeeklyBossRefresh);
    // At the Monday boundary the previous week's map becomes unavailable
    // even though the new fetch is deliberately deferred until 11:00.
    notifyListeners();
  }

  Future<void> refreshWeeklyBosses() async {
    if (_disposed || weeklyBossesBusy) return;
    _weeklyBossRefreshTimer?.cancel();
    _weeklyBossRefreshTimer = null;
    weeklyBossesBusy = true;
    weeklyBossesError = null;
    notifyListeners();
    try {
      final schedule = await _weeklyBossService.fetch();
      if (_disposed) return;
      final now = DateTime.now();
      if (!schedule.isCurrent(now)) {
        throw const FormatException('地图已跨周失效');
      }
      _weeklyBossSchedule = schedule;
      _weeklyBossCompletedWeek = completedWeeklyBossRefresh(now, schedule);
      _weeklyBossRetryAt = null;
      // An unavailable preference store must not discard a valid live schedule.
      try {
        final preferences = _prefs ?? await SharedPreferences.getInstance();
        await preferences.setString(weeklyBossCacheKey, jsonEncode({
          ...schedule.toJson(),
          'completedWeek': _weeklyBossCompletedWeek,
        }));
      } catch (_) {}
    } catch (_) {
      if (_disposed) return;
      weeklyBossesError = '本周地图暂未更新或连接失败';
      final now = DateTime.now();
      _weeklyBossRetryAt = now.isBefore(chinaWeeklyBossRefreshAt(now))
          ? null : now.add(weeklyBossRetryInterval);
    } finally {
      weeklyBossesBusy = false;
      if (!_disposed) {
        if (_weeklyBossAutoRefreshStarted) {
          _checkWeeklyBossRefresh();
        } else {
          notifyListeners();
        }
      }
    }
  }

  int upgradeTargetFloor(CharacterData character, StatUpgradeOverview overview) {
    final saved = _upgradeTargets[character.id];
    if (saved == freeUpgradeFloor ||
        (saved == customGoalFloor && _customUpgradeTargets.containsKey(character.id)) ||
        overview.availableGoalFloors().contains(saved)) {
      return saved!;
    }
    return overview.defaultGoalFloor();
  }

  StatTarget? customUpgradeTarget(CharacterData character) =>
      _customUpgradeTargets[character.id];

  void setUpgradeTarget(CharacterData character, int floor) {
    if (!floorStatTargets.containsKey(floor) && floor != freeUpgradeFloor &&
        (floor != customGoalFloor || !_customUpgradeTargets.containsKey(character.id))) {
      return;
    }
    _upgradeTargets[character.id] = floor;
    _saveUpgradeTargets();
  }

  void setCustomUpgradeTarget(CharacterData character, StatTarget target) {
    if (target.spirit <= 0 || target.stamina <= 0) return;
    _customUpgradeTargets[character.id] = target;
    _upgradeTargets[character.id] = customGoalFloor;
    _saveUpgradeTargets();
  }

  void _saveUpgradeTargets() {
    final prefs = _prefs;
    if (prefs != null) {
      final data = {
        for (final entry in _upgradeTargets.entries)
          entry.key: _customUpgradeTargets.containsKey(entry.key)
              ? {'floor': entry.value,
                  'spirit': _customUpgradeTargets[entry.key]!.spirit,
                  'stamina': _customUpgradeTargets[entry.key]!.stamina}
              : entry.value,
      };
      unawaited(prefs.setString(upgradeTargetCacheKey, jsonEncode(data)));
    }
    notifyListeners();
  }

  static const jx3boxIconCacheKey = 'jx3box_icon_catalog_v1';
  Jx3boxIconCatalog jx3boxIcons = Jx3boxIconCatalog();
  final Jx3boxIconService _jx3boxIconService = Jx3boxIconService();
  bool jx3boxIconsBusy = false;
  String? jx3boxIconMessage;
  bool _disposed = false;

  Future<void> refreshJx3boxIcons() async {
    if (jx3boxIconsBusy || _disposed) return;
    jx3boxIconsBusy = true;
    jx3boxIconMessage = '正在读取魔盒图标…';
    notifyListeners();
    var skills = jx3boxIcons.skills;
    var bossIcons = jx3boxIcons.bosses;
    final failures = <String>[];
    try {
      // The two feeds are independent. A failed feed never erases its cache.
      await Future.wait<void>([
        () async {
          try {
            skills = await _jx3boxIconService.fetchSkills();
          } catch (_) {
            failures.add('技能');
          }
        }(),
        () async {
          try {
            // Current-season records override existing entries, but retired
            // bosses keep any verified portrait already cached.
            bossIcons = Jx3boxIconCatalog.mergeBosses(
                bossIcons, await _jx3boxIconService.fetchBosses());
          } catch (_) {
            failures.add('首领');
          }
        }(),
      ]);
      if (_disposed) return;
      jx3boxIcons = Jx3boxIconCatalog(skills: skills, bosses: bossIcons);
      final preferences = _prefs ?? await SharedPreferences.getInstance();
      await preferences.setString(jx3boxIconCacheKey,
          jsonEncode(jx3boxIcons.toJson()));
      jx3boxIconMessage = failures.isEmpty
          ? '已更新图标'
          : '${failures.join('、')}图标未能更新，已保留可用缓存';
    } catch (_) {
      jx3boxIconMessage = '图标缓存保存失败，当前会话仍可使用';
    } finally {
      jx3boxIconsBusy = false;
      if (!_disposed) notifyListeners();
    }
  }

  int get matchedSkillIconCount => bosses.expand((boss) => boss.skills)
      .map((skill) => skill.name).toSet()
      .where((name) => jx3boxIcons.skillUrl(name) != null).length;

  int get matchedBossIconCount => bosses
      .where((boss) => jx3boxIcons.bossUrl(boss.name) != null).length;
  static const selectedCharacterIdKey = 'selected_character_id';
  static const pageKey = 'selected_page';
  static const localDataPathKey = 'local_data_path';
  static const pendingLocalDataPathKey = 'pending_local_data_path';
  static const bossCatalogVersionKey = 'boss_catalog_version';
  static const newSeasonBossesMigratedKey = 'new_season_skills_20261228_v2';
  static const bossCatalogSkippedVersionKey = 'boss_catalog_skipped_version';
  SharedPreferences? _prefs;
  final ThemeSettingsStore themeSettingsStore = ThemeSettingsStore();
  final SyncSettingsStore syncSettingsStore;
  final WebDavSyncService webDavSyncService;
  final BossCatalogService bossCatalogService;
  final Duration remoteCheckInterval;
  ThemeMode themeMode = ThemeMode.light;
  SyncConfig? syncConfig;
  DateTime? lastSyncAt;
  String? currentRemoteBackupPath;
  String? syncMessage;
  bool syncBusy = false;
  bool restoreBusy = false;
  bool backupCheckBusy = false;
  List<RemoteBackup> remoteBackups = [];
  RemoteBackup? newerRemoteBackup;
  RemoteBossCatalog? availableBossCatalog;
  AppRelease? availableAppUpdate;
  bool appUpdateCheckBusy = false;
  String? localDataPath;
  String? pendingLocalDataPath;
  bool localDataMigrationPending = false;
  bool _localStorageReady = false;
  Future<void> _localWriteQueue = Future<void>.value();
  int bossCatalogVersion = 1;
  int? skippedBossCatalogVersion;
  bool bossCatalogCheckBusy = false;
  String? bossCatalogCheckError;
  Timer? _autoSyncTimer;
  Timer? _remoteCheckTimer;
  Timer? _backupCheckRetryTimer;
  Timer? _changeSyncTimer;
  int _dataRevision = 0;
  int _syncedRevision = 0;
  String? _lastSyncedData;
  int _successfulSyncGeneration = 0;
  bool _syncInitialized = false;
  CharacterData? get selectedCharacter {
    final selected = _findCharacter(selectedCharacterId);
    if (selected != null && !selected.archived) return selected;
    return activeCharacters.firstOrNull;
  }

  List<CharacterData> get activeCharacters =>
      characters.where((item) => !item.archived).toList();

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      final cached = _prefs!.getString(weeklyBossCacheKey);
      if (cached != null) {
        final data = jsonDecode(cached) as Map<String, dynamic>;
        _weeklyBossSchedule = WeeklyBossSchedule.fromJson(data);
        if (data['completedWeek'] == _weeklyBossSchedule!.week) {
          _weeklyBossCompletedWeek = _weeklyBossSchedule!.week;
        }
      }
    } catch (_) {}
    try {
      final cached = _prefs!.getString(upgradeTargetCacheKey);
      if (cached != null) {
        final data = jsonDecode(cached);
        if (data is Map) {
          for (final entry in data.entries) {
            if (entry.key is! String) continue;
            final id = entry.key as String;
            final value = entry.value;
            final floor = value is Map ? value['floor'] : value;
            if (value is Map) {
              final spirit = value['spirit'], stamina = value['stamina'];
              if (spirit is int && spirit > 0 && stamina is int && stamina > 0) {
                _customUpgradeTargets[id] = (spirit: spirit, stamina: stamina);
              }
            }
            if (floor is int && (floorStatTargets.containsKey(floor) ||
                floor == freeUpgradeFloor ||
                (floor == customGoalFloor && _customUpgradeTargets.containsKey(id)))) {
              _upgradeTargets[id] = floor;
            }
          }
        }
      }
    } catch (_) {}
    try {
      final cachedIcons = _prefs!.getString(jx3boxIconCacheKey);
      if (cachedIcons != null) {
        jx3boxIcons = Jx3boxIconCatalog.fromJson(
            jsonDecode(cachedIcons) as Map<String, dynamic>);
      }
    } catch (_) {
      // Missing or damaged presentation cache must never prevent app startup.
    }
    themeMode = await themeSettingsStore.load();
    syncConfig = await syncSettingsStore.load();
    lastSyncAt = await syncSettingsStore.loadLastSyncAt();
    currentRemoteBackupPath = await syncSettingsStore.loadCurrentBackupPath();
    _lastSyncedData = await syncSettingsStore.loadLastSyncedData();
    bossCatalogVersion = _prefs!.getInt(bossCatalogVersionKey) ?? 1;
    skippedBossCatalogVersion = _prefs!.getInt(bossCatalogSkippedVersionKey);
    if (Platform.isMacOS) {
      await _localStorageChannel.invokeMethod<Object?>('restoreBookmark');
    }
    await _migratePendingLocalData();
    localDataPath = _prefs!.getString(localDataPathKey);
    final raw = await _readLocalData();
    _localStorageReady = true;
    if (raw == null) {
      _seed();
      await _prefs?.setBool(newSeasonBossesMigratedKey, true);
    } else {
      _restore(jsonDecode(raw) as Map<String, dynamic>);
      await _migrateNewSeasonBosses();
    }
    final savedSelectedCharacterId = _prefs!.getString(selectedCharacterIdKey);
    if (savedSelectedCharacterId != null) {
      selectedCharacterId = savedSelectedCharacterId;
      _ensureSelectedCharacterIsActive();
    }
    page = (_prefs!.getInt(pageKey) ?? page).clamp(0, 7);
    _syncInitialized = true;
    _scheduleAutoSync();
    _scheduleRemoteBackupChecks();
    notifyListeners();
    unawaited(_initializeRemoteSync());
    unawaited(checkForBossCatalogUpdate());
    unawaited(checkForAppUpdate());
  }

  Future<String?> _readLocalData() async {
    final path = localDataPath;
    if (path == null || path.trim().isEmpty) {
      return _prefs?.getString(storageKey);
    }
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      return raw.trim().isEmpty ? null : raw;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _readDataFromPath(String? path) async {
    if (path == null || path.trim().isEmpty) {
      return _prefs?.getString(storageKey);
    }
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      return raw.trim().isEmpty ? null : raw;
    } catch (_) {
      return null;
    }
  }

  Future<void> _migratePendingLocalData({
    bool throwOnFailure = false,
    String? sourceData,
  }) async {
    final pending = _prefs?.getString(pendingLocalDataPathKey);
    if (pending == null) return;

    localDataMigrationPending = true;
    pendingLocalDataPath = pending.trim().isEmpty ? null : pending.trim();
    final previousPath = _prefs?.getString(localDataPathKey);
    final raw = sourceData ?? await _readDataFromPath(previousPath);
    final targetPath = pending.trim().isEmpty ? null : pending.trim();
    try {
      if (targetPath == null) {
        if (raw != null) await _prefs?.setString(storageKey, raw);
        await _prefs?.remove(localDataPathKey);
      } else {
        final target = File(targetPath);
        await target.parent.create(recursive: true);
        if (raw != null) await target.writeAsString(raw);
        await _prefs?.setString(localDataPathKey, targetPath);
        await _prefs?.remove(storageKey);
      }
      await _prefs?.remove(pendingLocalDataPathKey);
      localDataPath = targetPath;
      localDataMigrationPending = false;
      pendingLocalDataPath = null;
    } catch (error) {
      // Keep the pending path so the next launch can retry the migration.
      if (throwOnFailure) rethrow;
    }
  }

  Future<void> _persistLocalData(String encoded) async {
    final path = localDataPath;
    if (path == null || path.trim().isEmpty) {
      await _prefs?.setString(storageKey, encoded);
      return;
    }
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsString(encoded);
  }

  String localDataLocationLabel() {
    if (localDataMigrationPending) {
      final target = pendingLocalDataPath;
      return target == null ? '迁移未完成，点击重试迁移到系统默认位置' : '迁移未完成，点击重试：$target';
    }
    return localDataPath ?? '系统默认位置（应用数据目录）';
  }

  Future<void> scheduleLocalDataMigration(String? path) async {
    final normalized = path?.trim();
    localDataMigrationPending = true;
    pendingLocalDataPath = normalized?.isEmpty == true ? null : normalized;
    await _prefs?.setString(pendingLocalDataPathKey, normalized ?? '');
    notifyListeners();
  }

  Future<void> migrateLocalData(String? path) async {
    await _localWriteQueue;
    final sourceData = jsonEncode(_json());
    if (Platform.isMacOS) {
      if (path == null || path.trim().isEmpty) {
        await _localStorageChannel.invokeMethod<void>('clearBookmark');
      } else {
        await _localStorageChannel
            .invokeMethod<void>('saveBookmark', {'path': path.trim()});
      }
    }
    await scheduleLocalDataMigration(path);
    await _migratePendingLocalData(
      throwOnFailure: true,
      sourceData: sourceData,
    );
    notifyListeners();
  }

  Future<void> _initializeRemoteSync() async {
    final checked = await checkForNewerBackupWithRetry();
    if (checked && newerRemoteBackup == null) _scheduleChangeSync();
  }

  Future<bool> checkForBossCatalogUpdate({bool manual = false}) async {
    if (bossCatalogCheckBusy) return false;
    bossCatalogCheckBusy = true;
    bossCatalogCheckError = null;
    notifyListeners();
    try {
      final catalog = await bossCatalogService.fetch();
      if (catalog.version > bossCatalogVersion &&
          (manual || catalog.version != skippedBossCatalogVersion)) {
        availableBossCatalog = catalog;
        notifyListeners();
        return true;
      }
      return false;
    } catch (_) {
      bossCatalogCheckError = '无法连接首领技能数据服务，请稍后重试';
      return false;
    } finally {
      bossCatalogCheckBusy = false;
      notifyListeners();
    }
  }

  Future<bool> checkForAppUpdate() async {
    if (appUpdateCheckBusy) return false;
    appUpdateCheckBusy = true;
    notifyListeners();
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final release = await UpdateService().fetchLatestRelease();
      if (isVersionNewer(release.version, packageInfo.version)) {
        availableAppUpdate = release;
        return true;
      }
      availableAppUpdate = null;
      return false;
    } catch (_) {
      // Startup update checks are best-effort and should not interrupt the app.
      return false;
    } finally {
      appUpdateCheckBusy = false;
      notifyListeners();
    }
  }

  void dismissAppUpdate() {
    availableAppUpdate = null;
    notifyListeners();
  }

  void dismissBossCatalogUpdate() {
    availableBossCatalog = null;
    notifyListeners();
  }

  Future<void> skipBossCatalogUpdate() async {
    final catalog = availableBossCatalog;
    if (catalog == null) return;
    skippedBossCatalogVersion = catalog.version;
    availableBossCatalog = null;
    await _prefs?.setInt(
        bossCatalogSkippedVersionKey, skippedBossCatalogVersion!);
    notifyListeners();
  }

  Future<void> applyBossCatalogUpdate() async {
    final catalog = availableBossCatalog;
    if (catalog == null) return;
    final importedBosses = catalog.bosses
        .map((item) => Boss.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
    for (final entry in newSeasonBosses) {
      final name = entry['name'] as String;
      final existing = bosses.where((boss) => boss.name == name).firstOrNull;
      if (existing == null) continue;
      final index = importedBosses.indexWhere((boss) => boss.name == name);
      if (index < 0 && catalog.version < newSeasonBossCatalogVersion) {
        final noBonusIndex =
            importedBosses.indexWhere((boss) => boss.name == '无精耐提升技能');
        importedBosses.insert(
            noBonusIndex < 0 ? importedBosses.length : noBonusIndex, existing);
      } else if (index >= 0) {
        final knownNames = importedBosses[index].skills
            .map((skill) => skill.name.trim())
            .toSet();
        // The source does not enumerate binding status. Preserve previously
        // confirmed trading flags for matching skill names.
        final existingTradableNames = existing.skills
            .where((skill) => skill.tradable)
            .map((skill) => skill.name.trim())
            .toSet();
        for (final skill in importedBosses[index].skills) {
          if (existingTradableNames.contains(skill.name.trim())) {
            skill.tradable = true;
          }
        }
        importedBosses[index].skills.addAll(existing.skills
            .where((skill) => knownNames.add(skill.name.trim())));
      }
    }
    final previousSkillsById = <String, Skill>{
      for (final boss in bosses)
        for (final skill in boss.skills) skill.id: skill,
    };
    final previousSkillsByName = <String, Skill>{
      for (final boss in bosses)
        for (final skill in boss.skills) skill.name.trim().toLowerCase(): skill,
    };

    for (final character in characters) {
      final nextLevels = <String, int>{};
      for (final boss in importedBosses) {
        for (final skill in boss.skills) {
          final previous = previousSkillsById[skill.id] ??
              previousSkillsByName[skill.name.trim().toLowerCase()];
          final initialRank = isNewSeasonBoss(boss.name) ? 0 : 1;
          nextLevels[skill.id] = previous == null
              ? initialRank
              : (character.levels[previous.id] ?? initialRank)
                  .clamp(0, catalog.maxSkillRank);
        }
      }
      character.levels
        ..clear()
        ..addAll(nextLevels);
    }

    bosses
      ..clear()
      ..addAll(importedBosses);
    maxSkillRank = catalog.maxSkillRank;
    statRules = catalog.rules.copy()..ensureThrough(maxSkillRank);
    purpleSkills
      ..clear()
      ..addAll(bosses
          .expand((boss) => boss.skills)
          .where((skill) => skill.tradable)
          .map((skill) => skill.name));
    bossCatalogVersion = catalog.version;
    skippedBossCatalogVersion = null;
    availableBossCatalog = null;
    await _prefs?.setInt(bossCatalogVersionKey, bossCatalogVersion);
    await _prefs?.remove(bossCatalogSkippedVersionKey);
    _save();
    notifyListeners();
  }

  void _seed() {
    final data = seedData;
    final purpleNames = (data['purple'] as List).cast<String>().toSet();
    final rawBosses = [...(data['bosses'] as List)];
    if (!rawBosses.any((item) => (item as Map)['name'] == '罗伊客')) {
      final noSpiritIndex =
          rawBosses.indexWhere((item) => (item as Map)['name'] == '无精耐提升技能');
      rawBosses.insert(
          noSpiritIndex < 0 ? rawBosses.length : noSpiritIndex,
          <String, dynamic>{
            'name': '罗伊客',
            'sp': 32,
            'st': 48,
            'skills': ['狂澜摧城', '横绝八荒', '凝锋斩', '截影推山']
          });
    }
    final seedBossIdsByIndex = <int, String>{};
    for (var i = 0; i < rawBosses.length; i++) {
      final raw = Map<String, dynamic>.from(rawBosses[i] as Map);
      // 保留无精耐提升技能原有的 ID；罗伊客使用新增的 boss-33，避免旧数据错位。
      final bossId = raw['name'] == '无精耐提升技能'
          ? 'boss-32'
          : raw['name'] == '罗伊客'
              ? 'boss-33'
              : 'boss-$i';
      seedBossIdsByIndex[i] = bossId;
      bosses.add(Boss(
          id: bossId,
          name: raw['name'] == '杜姬欣' ? '杜姬欣/钱宗龙' : raw['name'] as String,
          spirit: (raw['sp'] as num).toDouble(),
          stamina: (raw['st'] as num).toDouble(),
          skills: (raw['skills'] as List)
              .asMap()
              .entries
              .map((entry) => Skill(
                  id: '$bossId-skill-${entry.key}',
                  name: entry.value as String,
                  tradable: purpleNames.contains(entry.value)))
              .toList()));
    }
    addMissingNewSeasonBosses();
    final rawNine = Map<String, dynamic>.from(data['nine'] as Map);
    final rawCharacters = data['characters'] as List;
    for (var i = 0; i < rawCharacters.length; i++) {
      final raw = Map<String, dynamic>.from(rawCharacters[i] as Map);
      final levels = <String, int>{};
      for (final boss in bosses)
        for (final skill in boss.skills)
          levels[skill.id] = isNewSeasonBoss(boss.name) ? 0 : 10;
      final overrides =
          Map<String, dynamic>.from(rawNine[raw['name']] as Map? ?? {});
      overrides.forEach((key, value) {
        final pieces = key.split(':');
        if (pieces.length == 2)
          levels['${int.tryParse(pieces[0]) == 32 ? 'boss-32' : seedBossIdsByIndex[int.tryParse(pieces[0]) ?? -1] ?? 'boss-${pieces[0]}'}-skill-${pieces[1]}'] =
              (value as num).toInt();
      });
      final isFemale = i == 0;
      characters.add(CharacterData(
          id: 'character-$i',
          name: isFemale ? '示例女角色' : '示例男角色',
          gender: isFemale ? '女性' : '男性',
          school: isFemale ? '万花' : '天策',
          mind: isFemale ? '花间游' : '傲血战意',
          position: '输出',
          levels: levels));
      if (i == 1) break;
    }
    importantSkills.addAll((data['summary'] as List).cast<String>());
    purpleSkills.addAll((data['purple'] as List).cast<String>());
    _ensureGenderSpecificSkills();
    selectedCharacterId = characters.first.id;
    _save();
  }

  void _restore(Map<String, dynamic> data) {
    maxSkillRank = ((data['maxSkillRank'] as num?)?.toInt() ?? currentMaxSkillRank)
        .clamp(currentMaxSkillRank, 99);
    statRules = BossStatRules.fromJson(data['rules'],
        maxSkillRank: maxSkillRank, defaultEditableFromRank: maxSkillRank + 1);
    characters.addAll((data['characters'] as List).map((item) =>
        CharacterData.fromJson(Map<String, dynamic>.from(item as Map))));
    bosses.addAll((data['bosses'] as List)
        .map((item) => Boss.fromJson(Map<String, dynamic>.from(item as Map))));
    for (final boss in bosses) {
      if (boss.name == '杜姬欣') boss.name = '杜姬欣/钱宗龙';
    }
    _ensureGenderSpecificSkills();
    importantSkills.addAll((data['importantSkills'] as List).cast<String>());
    purpleSkills.addAll((data['purpleSkills'] as List).cast<String>());
    for (final boss in bosses)
      for (final skill in boss.skills)
        skill.tradable = skill.tradable || purpleSkills.contains(skill.name);
    selectedCharacterId =
        data['selectedCharacterId'] as String? ?? characters.first.id;
    _ensureSelectedCharacterIsActive();
    page = (data['page'] as int? ?? 0).clamp(0, 7);
    if (page == 2) {
      page = 1;
      featuredSkillsTab = 1;
    }
    final validNavigationIds =
        navigationPageOptions.map((item) => item.id).toSet();
    final rawOrder = (data['navigationOrder'] as List?)
            ?.map((item) => item.toString())
            .toList() ??
        const <String>[];
    final savedOrder = <String>[];
    for (final id in rawOrder) {
      final migrated = id == 'important' || id == 'tradable' ? 'featured' : id;
      if (validNavigationIds.contains(migrated) &&
          !savedOrder.contains(migrated)) {
        savedOrder.add(migrated);
      }
    }
    navigationOrder = [
      ...savedOrder.toSet(),
      ...defaultNavigationOrder.where((id) => !savedOrder.contains(id))
    ];
    final rawVisible = (data['navigationVisible'] as List?)
        ?.map((item) => item.toString())
        .toSet();
    navigationVisible = rawVisible == null
        ? defaultNavigationVisible.toSet()
        : rawVisible
            .map(
                (id) => id == 'important' || id == 'tradable' ? 'featured' : id)
            .where(validNavigationIds.contains)
            .toSet();
    navigationLabels = (data['navigationLabels'] as Map?)
            ?.map((key, value) => MapEntry(key.toString(), value.toString())) ??
        {};
    navigationLabels.removeWhere((key, value) =>
        !validNavigationIds.contains(key) || value.trim().isEmpty);
  }

  void _replaceData(Map<String, dynamic> data) {
    final previous = _json();
    try {
      characters.clear();
      bosses.clear();
      importantSkills.clear();
      purpleSkills.clear();
      _restore(data);
      _saveNavigationState();
    } catch (_) {
      characters.clear();
      bosses.clear();
      importantSkills.clear();
      purpleSkills.clear();
      _restore(previous);
      rethrow;
    }
  }

  /// Add only missing season bosses or skills without overwriting existing
  /// skill ranks, user edits, trade flags or manually created IDs.
  bool addMissingNewSeasonBosses() {
    var added = false;
    for (final entry in newSeasonBosses) {
      final bundled = Boss.fromJson(entry);
      var boss = bosses
          .where((boss) => boss.name.trim() == bundled.name)
          .firstOrNull;
      if (boss == null) {
        var id = bundled.id;
        if (bosses.any((boss) => boss.id == id)) {
          final prefix = '$id-season-20261228';
          id = prefix;
          var suffix = 1;
          while (bosses.any((boss) => boss.id == id)) {
            id = '$prefix-${suffix++}';
          }
        }
        boss = Boss.fromJson({...entry, 'id': id, 'skills': []});
        final noBonusIndex =
            bosses.indexWhere((item) => item.name == '无精耐提升技能');
        bosses.insert(noBonusIndex < 0 ? bosses.length : noBonusIndex, boss);
        added = true;
      }
      final existingNames = boss.skills.map((skill) => skill.name.trim()).toSet();
      for (final skill in bundled.skills) {
        if (!existingNames.add(skill.name)) {
          if (skill.tradable) {
            final existing = boss.skills.firstWhere(
                (item) => item.name.trim() == skill.name);
            if (!existing.tradable) {
              existing.tradable = true;
              added = true;
            }
            if (!purpleSkills.contains(skill.name)) {
              purpleSkills.add(skill.name);
              added = true;
            }
          }
          continue;
        }
        var id = skill.id;
        if (bosses.any((item) => item.skills.any((s) => s.id == id))) {
          final prefix = '${boss.id}-${id.split('-skill-').last}';
          id = prefix;
          var suffix = 1;
          while (bosses.any((item) => item.skills.any((s) => s.id == id))) {
            id = '$prefix-${suffix++}';
          }
        }
        boss.skills.add(
            Skill(id: id, name: skill.name, tradable: skill.tradable));
        for (final character in characters) {
          character.levels.putIfAbsent(id, () => 0);
        }
        if (skill.tradable && !purpleSkills.contains(skill.name)) {
          purpleSkills.add(skill.name);
        }
        added = true;
      }
    }
    return added;
  }

  Future<void> _migrateNewSeasonBosses() async {
    // Respect intentional removals after the one-time migration and do not
    // populate an intentionally empty catalog when restoring local data.
    if (bosses.isEmpty ||
        bossCatalogVersion >= newSeasonBossCatalogVersion ||
        (_prefs?.getBool(newSeasonBossesMigratedKey) ?? false)) return;
    final added = addMissingNewSeasonBosses();
    try {
      if (added) {
        _dataRevision++;
        await _persistLocalData(jsonEncode(_json()));
      }
      await _prefs?.setBool(newSeasonBossesMigratedKey, true);
    } catch (_) {
      // Continue using the in-memory additions; retry persistence next launch.
    }
  }

  void _ensureGenderSpecificSkills() {
    final boss = bosses.where((item) => item.name == '无精耐提升技能').firstOrNull;
    if (boss == null || boss.skills.any((skill) => skill.name == '蛮熊碎颅击')) {
      return;
    }
    final skill = Skill(id: '${boss.id}-skill-male-bear', name: '蛮熊碎颅击');
    boss.skills.add(skill);
    for (final character in characters) {
      character.levels[skill.id] = 1;
    }
  }

  Map<String, dynamic> _json() => {
        'characters': characters.map((item) => item.toJson()).toList(),
        'bosses': bosses.map((item) => item.toJson()).toList(),
        'importantSkills': importantSkills,
        'purpleSkills': purpleSkills,
        'maxSkillRank': maxSkillRank,
        'rules': statRules.toJson(),
        'selectedCharacterId': selectedCharacterId,
        'page': page,
        'navigationOrder': navigationOrder,
        'navigationVisible': navigationVisible.toList(),
        'navigationLabels': navigationLabels
      };

  Map<String, dynamic> _syncComparisonJson() => {
        'characters': characters.map((item) => item.toJson()).toList(),
        'bosses': bosses.map((item) => item.toJson()).toList(),
        'importantSkills': importantSkills,
        'purpleSkills': purpleSkills,
        'maxSkillRank': maxSkillRank,
        'rules': statRules.toJson()
      };

  String _syncComparisonData() => jsonEncode(_syncComparisonJson());

  bool _sameSyncComparison(String left, String right) {
    try {
      return _sameJson(jsonDecode(left), jsonDecode(right));
    } catch (_) {
      return left == right;
    }
  }

  String _syncComparisonDataFromRemote(Map<String, dynamic> data) =>
      jsonEncode({
        'characters':
            data['characters'] is List ? data['characters'] : const [],
        'bosses': data['bosses'] is List ? data['bosses'] : const [],
        'importantSkills': data['importantSkills'] is List
            ? data['importantSkills']
            : const [],
        'purpleSkills':
            data['purpleSkills'] is List ? data['purpleSkills'] : const [],
        'maxSkillRank': data['maxSkillRank'] ?? currentMaxSkillRank,
        'rules': data['rules'] is Map ? data['rules'] : const {}
      });

  Future<void> _loadMissingSyncBase(
      SyncConfig config, List<RemoteBackup> backups) async {
    if (_lastSyncedData != null || currentRemoteBackupPath == null) return;
    final current = backups
        .where((backup) => backup.path == currentRemoteBackupPath)
        .firstOrNull;
    if (current == null) return;
    try {
      final raw = await webDavSyncService.downloadBackup(config, current);
      final data = jsonDecode(raw);
      if (data is! Map) return;
      _lastSyncedData =
          _syncComparisonDataFromRemote(Map<String, dynamic>.from(data));
      await syncSettingsStore.saveLastSyncedData(_lastSyncedData!);
    } catch (_) {
      // A missing historical backup should not prevent the normal update check.
    }
  }

  bool get hasLocalUnsyncedChanges {
    final lastSynced = _lastSyncedData;
    return lastSynced == null
        ? _dataRevision > _syncedRevision
        : !_sameSyncComparison(_syncComparisonData(), lastSynced);
  }

  bool get hasSyncConflict =>
      newerRemoteBackup != null && hasLocalUnsyncedChanges;

  String describeSyncConflict(String path) {
    final characterId =
        RegExp(r'characters\[([^\]]+)\]').firstMatch(path)?.group(1);
    final skillId =
        RegExp(r'(?:levels|skills)\[([^\]]+)\]').firstMatch(path)?.group(1);
    final bossId = RegExp(r'bosses\[([^\]]+)\]').firstMatch(path)?.group(1);
    final character = characterId == null ? null : _findCharacter(characterId);
    final skill = skillId == null ? null : bossForSkill(skillId);
    final boss = bossId == null
        ? null
        : bosses.where((item) => item.id == bossId).firstOrNull;
    if (character != null && skill != null) {
      return '角色「${character.name}」的技能「${skill.name}」';
    }
    if (character != null) return '角色「${character.name}」';
    if (boss != null && skill != null) {
      return '首领「${boss.name}」的技能「${skill.name}」';
    }
    if (boss != null) return '首领「${boss.name}」';
    if (path.endsWith('顺序')) return '角色或首领排序';
    if (path.contains('importantSkills')) return '重要技能列表';
    if (path.contains('purpleSkills')) return '可交易技能列表';
    if (path.contains('maxSkillRank')) return '最高重数';
    if (path.contains('rules')) return '精耐规则';
    return path;
  }

  void _save() {
    final encoded = jsonEncode(_json());
    if (_localStorageReady) {
      _localWriteQueue = _localWriteQueue
          .then((_) => _persistLocalData(encoded))
          .catchError((_) {});
    } else {
      unawaited(_prefs?.setString(storageKey, encoded));
    }
    _dataRevision++;
    _scheduleChangeSync();
  }

  void _saveNavigationState() {
    final prefs = _prefs;
    if (prefs == null) return;
    unawaited(Future.wait([
      prefs.setString(selectedCharacterIdKey, selectedCharacterId),
      prefs.setInt(pageKey, page)
    ]));
  }

  void _scheduleAutoSync() {
    _autoSyncTimer?.cancel();
    final config = syncConfig;
    if (config == null || !config.isValid || config.autoSyncMinutes <= 0) {
      return;
    }
    _autoSyncTimer = Timer.periodic(
        Duration(minutes: config.autoSyncMinutes), (_) => checkAutoSync());
  }

  void _scheduleRemoteBackupChecks() {
    _remoteCheckTimer?.cancel();
    final config = syncConfig;
    if (config == null || !config.isValid) return;
    _remoteCheckTimer = Timer.periodic(remoteCheckInterval, (_) {
      if (newerRemoteBackup == null &&
          !backupCheckBusy &&
          !syncBusy &&
          !restoreBusy) {
        unawaited(checkForNewerBackup(silent: true).then((checked) {
          if (checked && newerRemoteBackup == null) _scheduleChangeSync();
        }));
      }
    });
  }

  void _scheduleChangeSync() {
    _changeSyncTimer?.cancel();
    final config = syncConfig;
    if (!_syncInitialized ||
        _dataRevision <= _syncedRevision ||
        config == null ||
        !config.isValid ||
        newerRemoteBackup != null) {
      return;
    }
    _changeSyncTimer = Timer(const Duration(seconds: 2), () async {
      if (_dataRevision <= _syncedRevision || newerRemoteBackup != null) return;
      final checked = await checkForNewerBackup(silent: true);
      if (checked &&
          _dataRevision > _syncedRevision &&
          newerRemoteBackup == null) {
        await syncNow(silent: true);
      }
    });
  }

  Future<bool> checkForNewerBackupWithRetry() async {
    final config = syncConfig;
    if (config == null || !config.isValid) return false;
    final succeeded = await checkForNewerBackup();
    if (succeeded) {
      _backupCheckRetryTimer?.cancel();
      return true;
    }
    _backupCheckRetryTimer?.cancel();
    _backupCheckRetryTimer = Timer(const Duration(seconds: 10), () async {
      final checked = await checkForNewerBackup();
      if (checked && newerRemoteBackup == null) _scheduleChangeSync();
    });
    return false;
  }

  Future<void> checkAutoSync() async {
    final config = syncConfig;
    if (config == null || !config.isValid) return;
    final checked = await checkForNewerBackup(silent: true);
    if (!checked || newerRemoteBackup != null) return;
    if (_dataRevision <= _syncedRevision || config.autoSyncMinutes <= 0) return;
    final due = lastSyncAt == null ||
        DateTime.now().difference(lastSyncAt!).inMinutes >=
            config.autoSyncMinutes;
    if (due) await syncNow(silent: true);
  }

  Future<bool> checkForNewerBackup({bool silent = false}) async {
    if (backupCheckBusy || syncBusy || restoreBusy) return false;
    final config = syncConfig;
    if (config == null || !config.isValid) {
      newerRemoteBackup = null;
      return false;
    }
    backupCheckBusy = true;
    final previousPath = newerRemoteBackup?.path;
    final syncGenerationAtStart = _successfulSyncGeneration;
    if (!silent) notifyListeners();
    try {
      final backups = await webDavSyncService.listBackups(config);
      remoteBackups = backups;
      await _loadMissingSyncBase(config, backups);
      final latest = backups.firstOrNull;
      final latestTime =
          latest == null ? null : webDavSyncService.backupTime(latest);
      if (syncGenerationAtStart == _successfulSyncGeneration) {
        final isOwnLatest =
            latest != null && latest.path == currentRemoteBackupPath;
        newerRemoteBackup = !isOwnLatest &&
                latest != null &&
                (lastSyncAt == null ||
                    (latestTime != null && latestTime.isAfter(lastSyncAt!)))
            ? latest
            : null;
      }
      return true;
    } catch (_) {
      return false;
    } finally {
      backupCheckBusy = false;
      if (!silent || previousPath != newerRemoteBackup?.path) {
        notifyListeners();
      }
    }
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (themeMode == mode) return;
    themeMode = mode;
    await themeSettingsStore.save(mode);
    notifyListeners();
  }

  Future<void> saveSyncConfig(SyncConfig config) async {
    final previous = syncConfig;
    final targetChanged = previous != null &&
        (previous.url.trim() != config.url.trim() ||
            previous.username.trim() != config.username.trim() ||
            previous.password != config.password ||
            previous.remotePath.trim() != config.remotePath.trim());
    if (targetChanged) {
      _changeSyncTimer?.cancel();
      _remoteCheckTimer?.cancel();
      _backupCheckRetryTimer?.cancel();
      remoteBackups = [];
      newerRemoteBackup = null;
      lastSyncAt = null;
      currentRemoteBackupPath = null;
      _lastSyncedData = null;
      await syncSettingsStore.clearSyncCursor();
    }
    await syncSettingsStore.save(config);
    syncConfig = config;
    _scheduleAutoSync();
    _scheduleRemoteBackupChecks();
    notifyListeners();
    final checked = await checkForNewerBackup();
    if (checked && newerRemoteBackup == null) _scheduleChangeSync();
  }

  Future<bool> testSyncConnection([SyncConfig? candidate]) async {
    final config = candidate ?? syncConfig;
    if (config == null || !config.isValid) {
      syncMessage = '尚未配置完整的 WebDAV';
      notifyListeners();
      return false;
    }
    try {
      await webDavSyncService.testConnection(config);
      syncMessage = '连接成功';
      notifyListeners();
      return true;
    } catch (error) {
      syncMessage = '连接失败：$error';
      notifyListeners();
      return false;
    }
  }

  Future<bool> syncNow(
      {bool silent = false, bool overwriteRemoteConflict = false}) async {
    if (syncBusy || restoreBusy) return false;
    if (newerRemoteBackup != null && !overwriteRemoteConflict) {
      syncMessage =
          hasSyncConflict ? '本地和云端都已修改，请先选择保留哪一份' : '发现较新的云端备份，请先恢复后再同步';
      if (!silent) notifyListeners();
      return false;
    }
    final config = syncConfig;
    if (config == null || !config.isValid) {
      if (!silent) {
        syncMessage = '尚未配置完整的 WebDAV';
        notifyListeners();
      }
      return false;
    }
    syncBusy = true;
    notifyListeners();
    final revisionAtStart = _dataRevision;
    final comparisonDataAtStart = _syncComparisonData();
    try {
      final backup =
          await webDavSyncService.upload(config, jsonEncode(_json()));
      lastSyncAt = DateTime.now();
      currentRemoteBackupPath = backup.path;
      _syncedRevision = revisionAtStart;
      _successfulSyncGeneration++;
      newerRemoteBackup = null;
      await syncSettingsStore.saveLastSyncAt(lastSyncAt!);
      await syncSettingsStore.saveCurrentBackupPath(backup.path);
      _lastSyncedData = comparisonDataAtStart;
      await syncSettingsStore.saveLastSyncedData(comparisonDataAtStart);
      syncMessage = '已同步 · ${backup.name}';
      return true;
    } catch (error) {
      syncMessage = '同步失败：$error';
      return false;
    } finally {
      syncBusy = false;
      notifyListeners();
      _scheduleChangeSync();
    }
  }

  Future<SyncMergeResult> mergeRemoteChanges(RemoteBackup backup) async {
    if (syncBusy || restoreBusy) {
      return const SyncMergeResult(merged: false, message: '当前正在同步');
    }
    final config = syncConfig;
    final baseData = _lastSyncedData;
    if (config == null || !config.isValid) {
      return const SyncMergeResult(merged: false, message: '尚未配置完整的 WebDAV');
    }
    if (baseData == null) {
      return const SyncMergeResult(merged: false, message: '缺少上次同步基准，暂时无法自动合并');
    }

    _changeSyncTimer?.cancel();
    restoreBusy = true;
    notifyListeners();
    try {
      final raw = await webDavSyncService.downloadBackup(config, backup);
      final remoteRaw = jsonDecode(raw);
      final baseRaw = jsonDecode(baseData);
      if (remoteRaw is! Map || baseRaw is! Map) {
        return const SyncMergeResult(merged: false, message: '同步数据格式不正确');
      }
      final state = _JsonMergeState();
      final merged = _mergeJsonValue(
          baseRaw,
          _syncComparisonJson(),
          jsonDecode(_syncComparisonDataFromRemote(
              Map<String, dynamic>.from(remoteRaw))),
          '数据',
          state);
      if (state.conflicts.isNotEmpty || merged is! Map) {
        syncMessage = '有 ${state.conflicts.length} 项同时修改，无法自动合并';
        return SyncMergeResult(
            merged: false,
            conflicts: List.unmodifiable(state.conflicts),
            message: syncMessage);
      }

      final mergedData = _json();
      for (final key in const [
        'characters',
        'bosses',
        'importantSkills',
        'purpleSkills',
        'maxSkillRank',
        'rules'
      ]) {
        if (merged.containsKey(key)) mergedData[key] = merged[key];
      }
      _replaceData(Map<String, dynamic>.from(mergedData));
      restoreBusy = false;
      notifyListeners();
      final uploaded = await syncNow(overwriteRemoteConflict: true);
      final message = uploaded ? '已合并本地和云端的非冲突修改并上传' : syncMessage;
      return SyncMergeResult(merged: uploaded, message: message);
    } catch (error) {
      syncMessage = '自动合并失败：$error';
      return SyncMergeResult(merged: false, message: syncMessage);
    } finally {
      if (restoreBusy) {
        restoreBusy = false;
        notifyListeners();
      }
    }
  }

  Future<bool> loadRemoteBackups() async {
    final config = syncConfig;
    if (config == null || !config.isValid) {
      syncMessage = '尚未配置完整的 WebDAV';
      notifyListeners();
      return false;
    }
    final loaded = await checkForNewerBackup();
    if (loaded) {
      syncMessage = '已读取 ${remoteBackups.length} 个远程备份';
      notifyListeners();
      return true;
    }
    syncMessage = '读取远程备份失败';
    notifyListeners();
    return false;
  }

  Future<bool> restoreRemoteBackup(RemoteBackup backup) async {
    final config = syncConfig;
    if (config == null || !config.isValid || syncBusy || restoreBusy) {
      return false;
    }
    _changeSyncTimer?.cancel();
    restoreBusy = true;
    notifyListeners();
    try {
      final raw = await webDavSyncService.downloadBackup(config, backup);
      final data = jsonDecode(raw) as Map<String, dynamic>;
      _replaceData(data);
      _dataRevision = 0;
      _syncedRevision = 0;
      currentRemoteBackupPath = backup.path;
      newerRemoteBackup = null;
      lastSyncAt = DateTime.now();
      await syncSettingsStore.saveLastSyncAt(lastSyncAt!);
      await syncSettingsStore.saveCurrentBackupPath(backup.path);
      await _persistLocalData(jsonEncode(_json()));
      _lastSyncedData = _syncComparisonData();
      await syncSettingsStore.saveLastSyncedData(_lastSyncedData!);
      _syncedRevision = _dataRevision;
      syncMessage = '已恢复 · ${backup.name}';
      return true;
    } catch (error) {
      syncMessage = '恢复失败：$error';
      return false;
    } finally {
      restoreBusy = false;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _weeklyBossRefreshTimer?.cancel();
    _weeklyBossLifecycle?.dispose();
    _autoSyncTimer?.cancel();
    _remoteCheckTimer?.cancel();
    _backupCheckRetryTimer?.cancel();
    _changeSyncTimer?.cancel();
    super.dispose();
  }

  CharacterData? _findCharacter(String id) {
    for (final character in characters)
      if (character.id == id) return character;
    return null;
  }

  Boss? bossForSkill(String skillId) {
    for (final boss in bosses)
      if (boss.skills.any((skill) => skill.id == skillId)) return boss;
    return null;
  }

  Skill? findSkill(String name) {
    for (final boss in bosses)
      for (final skill in boss.skills) if (skill.name == name) return skill;
    return null;
  }

  int level(String characterId, String skillId) =>
      _findCharacter(characterId)?.levels[skillId] ?? 0;
  void selectCharacter(String id) {
    final character = _findCharacter(id);
    if (character == null || character.archived) return;
    if (selectedCharacterId == id) return;
    selectedCharacterId = id;
    _saveNavigationState();
    notifyListeners();
  }

  void setCharacterArchived(CharacterData character, bool archived) {
    if (character.archived == archived) return;
    character.archived = archived;
    _ensureSelectedCharacterIsActive();
    _save();
    notifyListeners();
  }

  void _ensureSelectedCharacterIsActive() {
    final selected = _findCharacter(selectedCharacterId);
    if (selected != null && !selected.archived) return;
    selectedCharacterId = activeCharacters.firstOrNull?.id ?? '';
  }

  void setPage(int value, {bool fromHome = false}) {
    if (page == value) return;
    if (page == temporarySkillPage) {
      discardSkillFiltersOnDispose.add(temporarySkillFilterPage ?? page);
      temporarySkillPage = null;
      temporarySkillFilterPage = null;
    }
    if (!fromHome && value == temporarySkillPage) temporarySkillPage = null;
    page = value;
    _saveNavigationState();
    notifyListeners();
  }

  void setNavigationConfiguration(List<String> order, Set<String> visible,
      [Map<String, String> labels = const {}]) {
    final validIds = navigationPageOptions.map((item) => item.id).toSet();
    navigationOrder = [
      ...order.where(validIds.contains).toSet(),
      ...defaultNavigationOrder.where((id) => !order.contains(id))
    ];
    navigationVisible = visible.where(validIds.contains).toSet();
    navigationLabels = Map.fromEntries(labels.entries.where((entry) =>
        validIds.contains(entry.key) && entry.value.trim().isNotEmpty));
    _save();
    notifyListeners();
  }

  void openSkillPage(int targetPage, String characterId, {int? maxRank}) {
    skillPageFilters.remove(targetPage);
    manuallySelectedSkillPageCharacters.remove(targetPage);
    skillPageResults.remove(targetPage);
    final destinationPage = targetPage == 2 ? 1 : targetPage;
    if (targetPage == 1 || targetPage == 2) {
      featuredSkillsTab = targetPage - 1;
    }
    temporarySkillPage = destinationPage;
    temporarySkillFilterPage = targetPage;
    pendingSkillPageCharacterId = characterId;
    pendingSkillPageMaxRank = maxRank ?? math.max(1, maxSkillRank - 1);
    setPage(destinationPage, fromHome: true);
  }

  void setMaxSkillRank(int value) {
    final normalized = value.clamp(currentMaxSkillRank, 99).toInt();
    if (normalized == maxSkillRank) return;
    final previous = maxSkillRank;
    maxSkillRank = normalized;
    statRules.ensureThrough(maxSkillRank);
    if (normalized > previous) {
      statRules.editableFromRank = math.max(
          minimumEditableRankFor(normalized), previous + 1);
    }
    for (final character in characters) {
      character.levels
          .updateAll((_, level) => level.clamp(0, maxSkillRank).toInt());
    }
    _save();
    notifyListeners();
  }

  void applyMaxSkillRankSettings({
    required int value,
    required Map<int, double> rankMultipliers,
    required Map<int, double> threeSkillBonuses,
    Map<int, double> tenSkillBonuses = const {},
    Map<int, double> twentySkillBonuses = const {},
  }) {
    final normalized = value.clamp(currentMaxSkillRank, 99).toInt();
    final previous = maxSkillRank;
    maxSkillRank = normalized;
    statRules
      ..rankMultipliers.addAll(rankMultipliers)
      ..threeSkillBonuses.addAll(threeSkillBonuses)
      ..tenSkillBonuses.addAll(tenSkillBonuses)
      ..twentySkillBonuses.addAll(twentySkillBonuses)
      ..ensureThrough(normalized);
    if (normalized > previous) {
      statRules.editableFromRank = math.max(
          minimumEditableRankFor(normalized), previous + 1);
    }
    for (final character in characters) {
      character.levels
          .updateAll((_, level) => level.clamp(0, maxSkillRank).toInt());
    }
    _save();
    notifyListeners();
  }

  void setLevel(String skillId, int value) {
    final character = selectedCharacter;
    if (character == null) return;
    character.levels[skillId] = value.clamp(0, maxSkillRank).toInt();
    _save();
    notifyListeners();
  }

  void setLevelForCharacter(String characterId, String skillId, int value) {
    final character = _findCharacter(characterId);
    if (character == null) return;
    character.levels[skillId] = value.clamp(0, maxSkillRank).toInt();
    _save();
    notifyListeners();
  }

  void setLevelForSkillName(String characterId, String skillName, int value) {
    final character = _findCharacter(characterId);
    if (character == null) return;
    final normalized = value.clamp(0, maxSkillRank).toInt();
    var changed = false;
    for (final boss in bosses) {
      for (final skill in boss.skills) {
        if (skill.name != skillName) continue;
        character.levels[skill.id] = normalized;
        changed = true;
      }
    }
    if (!changed) return;
    _save();
    notifyListeners();
  }

  void setLevelForAllCharacters(String skillId, int value) {
    final normalized = value.clamp(0, maxSkillRank).toInt();
    for (final character in activeCharacters) {
      character.levels[skillId] = normalized;
    }
    _save();
    notifyListeners();
  }

  void setAllSkillLevels(int value, {String? characterId}) {
    final normalized = value.clamp(1, maxSkillRank).toInt();
    final targets = characterId == null
        ? activeCharacters
        : characters.where(
            (character) => character.id == characterId && !character.archived);
    for (final character in targets) {
      for (final boss in bosses) {
        for (final skill in boss.skills) {
          character.levels[skill.id] = normalized;
        }
      }
    }
    _save();
    notifyListeners();
  }

  int rankFor(String characterId, Boss boss) {
    final character = _findCharacter(characterId);
    if (character == null) return 0;
    return _rankForCharacter(character, boss);
  }

  int _rankForCharacter(CharacterData character, Boss boss) =>
      _rankForLevels(boss, character.gender,
          (skill) => character.levels[skill.id] ?? 0);

  int _rankForLevels(
      Boss boss, String gender, int Function(Skill) levelFor) {
    int? minimum;
    for (final skill in boss.skills) {
      if (!skillAppliesToGender(skill, gender)) continue;
      final rank = levelFor(skill);
      if (rank < 1) return 0;
      if (minimum == null || rank < minimum) minimum = rank;
    }
    return minimum ?? 0;
  }

  double _multiplier(int rank) {
    if (rank <= 0) return 0;
    if (!statRules.rankMultipliers.containsKey(rank)) {
      statRules.ensureThrough(rank);
    }
    return statRules.rankMultipliers[rank] ?? 0;
  }

  double stat(String characterId, bool spirit) {
    final character = _findCharacter(characterId);
    if (character == null) return 0;
    return statForLevels(character.gender,
        (skill) => character.levels[skill.id] ?? 0, spirit);
  }

  double statForLevels(
      String gender, int Function(Skill) levelFor, bool spirit) {
    var result = baseCharacterStat;
    for (final boss in bosses) {
      final current = _rankForLevels(boss, gender, levelFor);
      final base = bossStatForGender(boss, gender, spirit);
      result += base * _multiplier(current);
    }
    return result + thresholdBonusForLevels(gender, levelFor);
  }

  double computedBaseStat(String characterId, bool spirit) => baseCharacterStat;

  double thresholdBonus(String characterId) {
    final character = _findCharacter(characterId);
    if (character == null) return 0;
    return thresholdBonusForLevels(
        character.gender, (skill) => character.levels[skill.id] ?? 0);
  }

  double thresholdBonusForLevels(
      String gender, int Function(Skill) levelFor) {
    final levels = bosses
        .expand((boss) => boss.skills)
        .where((skill) => skillAppliesToGender(skill, gender))
        .map(levelFor);
    return statRules.collectionBonus(levels, maxSkillRank);
  }

  StatUpgradeOverview upgradeOverview(CharacterData character) =>
      StatUpgradeOverview([
        for (final boss in bosses)
          AdviceBoss(
            boss.id,
            bossNameForGender(boss, character.gender),
            bossStatForGender(boss, character.gender, true),
            bossStatForGender(boss, character.gender, false),
            [
              for (final skill in boss.skills)
                if (skillAppliesToGender(skill, character.gender))
                  AdviceSkill(skill.id, skillNameForGender(skill, character.gender),
                      character.levels[skill.id] ?? 0,
                      tradable: skill.tradable || purpleSkills.contains(skill.name)),
            ],
            weeklyFloors: weeklyBossSchedule?.floorsFor(boss.name),
            weeklyCdCompleted: character.weeklyCompleted,
          ),
      ], statRules, maxSkillRank);

  int skillLevelForName(String characterId, String name) {
    final matches = <int>[];
    for (final boss in bosses)
      for (final skill in boss.skills)
        if (skill.name == name) matches.add(level(characterId, skill.id));
    return matches.isEmpty ? 0 : matches.reduce((a, b) => a > b ? a : b);
  }

  int highestSkillLevelForName(String name) {
    var highest = 0;
    for (final character in activeCharacters) {
      final value = skillLevelForName(character.id, name);
      if (value > highest) highest = value;
    }
    return highest;
  }

  int bookNeeds(String characterId) {
    final character = _findCharacter(characterId);
    if (character == null) return 0;
    return totalTrainingBooks(bosses
        .expand((boss) => boss.skills)
        .where((skill) => skillAppliesToGender(skill, character.gender))
        .map((skill) => character.levels[skill.id] ?? 0));
  }

  void addImportantSkill(String name) {
    final normalized = name.trim();
    final isExistingSkill = bosses
        .expand((boss) => boss.skills)
        .any((skill) => skill.name == normalized);
    if (normalized.isEmpty ||
        !isExistingSkill ||
        importantSkills.contains(normalized)) return;
    importantSkills.add(normalized);
    _save();
    notifyListeners();
  }

  void removeImportantSkill(String name) {
    importantSkills.remove(name);
    _save();
    notifyListeners();
  }

  void addBoss(
      {required String name,
      String type = '普通',
      required double spirit,
      required double stamina,
      required List<SkillInputData> skillInputs}) {
    final bossId = 'boss-${DateTime.now().microsecondsSinceEpoch}';
    final boss = Boss(
        id: bossId,
        name: name.trim(),
        type: type,
        spirit: spirit,
        stamina: stamina,
        skills: skillInputs
            .where((item) => item.name.trim().isNotEmpty)
            .map((item) => item.name.trim())
            .toSet()
            .toList()
            .asMap()
            .entries
            .map((entry) => Skill(
                id: '$bossId-skill-${entry.key}',
                name: entry.value,
                tradable: skillInputs
                    .firstWhere((item) => item.name.trim() == entry.value)
                    .tradable))
            .toList());
    bosses.add(boss);
    for (final character in characters)
      for (final skill in boss.skills) character.levels[skill.id] = 1;
    _save();
    notifyListeners();
  }

  void addSkillToBoss(Boss boss, String name, {bool tradable = false}) {
    if (name.trim().isEmpty ||
        boss.skills.any((skill) => skill.name == name.trim())) return;
    final skill = Skill(
        id: '${boss.id}-skill-${boss.skills.length}',
        name: name.trim(),
        tradable: tradable);
    boss.skills.add(skill);
    if (tradable && !purpleSkills.contains(skill.name)) {
      purpleSkills.add(skill.name);
    }
    for (final character in characters) character.levels[skill.id] = 1;
    _save();
    notifyListeners();
  }

  void updateBoss(Boss boss,
      {required String name,
      required String type,
      required double spirit,
      required double stamina}) {
    boss.name = name.trim();
    boss.type = type;
    boss.spirit = spirit;
    boss.stamina = stamina;
    _save();
    notifyListeners();
  }

  void reorderBoss(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= bosses.length) return;
    if (newIndex > oldIndex) newIndex--;
    if (newIndex < 0 || newIndex >= bosses.length || oldIndex == newIndex) {
      return;
    }
    final boss = bosses.removeAt(oldIndex);
    bosses.insert(newIndex, boss);
    _save();
    notifyListeners();
  }

  void reorderCharacter(String characterId, String targetCharacterId) {
    if (characterId == targetCharacterId) return;
    final source = _findCharacter(characterId);
    final target = _findCharacter(targetCharacterId);
    if (source == null ||
        target == null ||
        source.archived != target.archived) {
      return;
    }

    // Reorder within the enabled/disabled group while keeping the other
    // group's slots fixed. Dropping on a card inserts before that card instead
    // of swapping the two cards.
    final groupIndexes = <int>[];
    for (var index = 0; index < characters.length; index++) {
      if (characters[index].archived == source.archived) {
        groupIndexes.add(index);
      }
    }
    final orderedIds =
        groupIndexes.map((index) => characters[index].id).toList();
    orderedIds.remove(characterId);
    final targetPosition = orderedIds.indexOf(targetCharacterId);
    if (targetPosition < 0) return;
    orderedIds.insert(targetPosition, characterId);
    final charactersById = {
      for (final item in characters) item.id: item,
    };
    for (var index = 0; index < groupIndexes.length; index++) {
      characters[groupIndexes[index]] = charactersById[orderedIds[index]]!;
    }
    _save();
    notifyListeners();
  }

  void removeBoss(Boss boss) {
    bosses.removeWhere((item) => item.id == boss.id);
    for (final character in characters) {
      for (final skill in boss.skills) {
        character.levels.remove(skill.id);
      }
    }
    for (final skill in boss.skills) {
      if (!bosses
          .expand((item) => item.skills)
          .any((other) => other.name == skill.name && other.tradable)) {
        purpleSkills.remove(skill.name);
      }
    }
    _save();
    notifyListeners();
  }

  void renameSkill(Skill skill, String name) {
    final nextName = name.trim();
    if (nextName.isEmpty || nextName == skill.name) return;
    final oldName = skill.name;
    skill.name = nextName;
    for (var index = 0; index < importantSkills.length; index++) {
      if (importantSkills[index] == oldName) importantSkills[index] = nextName;
    }
    for (var index = 0; index < purpleSkills.length; index++) {
      if (purpleSkills[index] == oldName) purpleSkills[index] = nextName;
    }
    _save();
    notifyListeners();
  }

  void removeSkillFromBoss(Boss boss, Skill skill) {
    boss.skills.removeWhere((item) => item.id == skill.id);
    for (final character in characters) {
      character.levels.remove(skill.id);
    }
    if (!bosses
        .expand((item) => item.skills)
        .any((other) => other.name == skill.name && other.tradable)) {
      purpleSkills.remove(skill.name);
    }
    _save();
    notifyListeners();
  }

  Future<bool> exportBackup() async {
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(_json())));
    final path = await FilePicker.saveFile(
        dialogTitle: '导出百战技能备份',
        fileName: 'baizhan-skill-backup.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: bytes);
    return path != null;
  }

  Future<bool> importBackup() async {
    final result = await FilePicker.pickFiles(
        type: FileType.custom, allowedExtensions: ['json'], withData: true);
    final bytes = result?.files.single.bytes;
    if (bytes == null) return false;
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    _replaceData(data);
    _ensureSelectedCharacterIsActive();
    _save();
    notifyListeners();
    return true;
  }

  Future<bool> exportBosses() async {
    final data = {
      'type': 'baizhan-bosses',
      'version': bossCatalogVersion + 1,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
      'notes': '首领技能数据更新',
      'maxSkillRank': maxSkillRank,
      'rules': statRules.toJson(),
      'bosses': bosses.map((boss) => boss.toJson()).toList()
    };
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(data)));
    final path = await FilePicker.saveFile(
        dialogTitle: '导出全部首领和技能',
        fileName: 'baizhan-bosses.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: bytes);
    return path != null;
  }

  Future<BossImportResult?> importBosses() async {
    final result = await FilePicker.pickFiles(
        type: FileType.custom, allowedExtensions: ['json'], withData: true);
    final bytes = result?.files.single.bytes;
    if (bytes == null) return null;
    final data = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final rawBosses = data['bosses'];
    if (rawBosses is! List) {
      throw const FormatException('文件中没有首领数据');
    }

    final previousMaxRank = maxSkillRank;
    final importedMaxRank = (data['maxSkillRank'] as num?)?.toInt();
    if (importedMaxRank != null) {
      maxSkillRank = importedMaxRank.clamp(currentMaxSkillRank, 99).toInt();
      statRules = BossStatRules.fromJson(data['rules'],
          maxSkillRank: maxSkillRank,
          defaultEditableFromRank: maxSkillRank + 1);
      for (final character in characters) {
        character.levels
            .updateAll((_, level) => level.clamp(0, maxSkillRank).toInt());
      }
    } else if (data['rules'] != null) {
      statRules = BossStatRules.fromJson(data['rules'],
          maxSkillRank: maxSkillRank,
          defaultEditableFromRank: maxSkillRank + 1);
    }
    var bossesAdded = 0;
    var skillsAdded = 0;
    final importStamp = DateTime.now().microsecondsSinceEpoch;
    for (var bossIndex = 0; bossIndex < rawBosses.length; bossIndex++) {
      final imported =
          Boss.fromJson(Map<String, dynamic>.from(rawBosses[bossIndex] as Map));
      final normalizedBossName = imported.name.trim().toLowerCase();
      if (normalizedBossName.isEmpty) continue;
      Boss? target;
      for (final boss in bosses) {
        if (boss.name.trim().toLowerCase() == normalizedBossName) {
          target = boss;
          break;
        }
      }

      if (target == null) {
        final bossId = 'boss-import-$importStamp-$bossIndex';
        final seenNames = <String>{};
        final newSkills = <Skill>[];
        for (final importedSkill in imported.skills) {
          final normalizedSkillName = importedSkill.name.trim().toLowerCase();
          if (normalizedSkillName.isEmpty ||
              !seenNames.add(normalizedSkillName)) continue;
          final skill = Skill(
              id: '$bossId-skill-${newSkills.length}',
              name: importedSkill.name.trim(),
              tradable: importedSkill.tradable);
          newSkills.add(skill);
          if (skill.tradable && !purpleSkills.contains(skill.name)) {
            purpleSkills.add(skill.name);
          }
        }
        final newBoss = Boss(
            id: bossId,
            name: imported.name.trim(),
            type: imported.type,
            spirit: imported.spirit,
            stamina: imported.stamina,
            skills: newSkills);
        bosses.add(newBoss);
        for (final character in characters) {
          for (final skill in newSkills) {
            character.levels[skill.id] = 1;
          }
        }
        bossesAdded++;
        skillsAdded += newSkills.length;
        continue;
      }

      final existingNames =
          target.skills.map((skill) => skill.name.trim().toLowerCase()).toSet();
      for (var skillIndex = 0;
          skillIndex < imported.skills.length;
          skillIndex++) {
        final importedSkill = imported.skills[skillIndex];
        final normalizedSkillName = importedSkill.name.trim().toLowerCase();
        if (normalizedSkillName.isEmpty ||
            !existingNames.add(normalizedSkillName)) continue;
        final skill = Skill(
            id: '${target.id}-skill-import-$importStamp-$skillIndex',
            name: importedSkill.name.trim(),
            tradable: importedSkill.tradable);
        target.skills.add(skill);
        for (final character in characters) {
          character.levels[skill.id] = 1;
        }
        if (skill.tradable && !purpleSkills.contains(skill.name)) {
          purpleSkills.add(skill.name);
        }
        skillsAdded++;
      }
    }

    if (bossesAdded > 0 ||
        skillsAdded > 0 ||
        previousMaxRank != maxSkillRank ||
        data['rules'] != null) {
      _save();
      notifyListeners();
    }
    return BossImportResult(bossesAdded: bossesAdded, skillsAdded: skillsAdded);
  }

  void addCharacter(
      {required String name,
      required String gender,
      required String school,
      required String mind,
      required String position,
      int swapPoints = 0,
      int? trainingBookStock,
      bool weeklyCompleted = false,
      int initialSkillLevel = 1,
      Map<String, int> skillLevelsByName = const {}}) {
    final character = CharacterData(
        id: 'character-${DateTime.now().microsecondsSinceEpoch}',
        name: name.trim(),
        gender: gender,
        school: normalizeSchool(school),
        mind: normalizeMind(mind),
        position: normalizePosition(position),
        swapPoints: swapPoints.clamp(0, 1 << 31),
        trainingBookStock: trainingBookStock != null && trainingBookStock >= 0
            ? trainingBookStock : null,
        weeklyCompletedWeek: weeklyCompleted ? currentWeekKey() : '',
        levels: {});
    for (final boss in bosses)
      for (final skill in boss.skills) {
        character.levels[skill.id] =
            (skillLevelsByName[skillNameForGender(skill, gender)] ??
                    skillLevelsByName[skill.name] ??
                    initialSkillLevel)
                .clamp(0, maxSkillRank)
                .toInt();
      }
    characters.add(character);
    selectedCharacterId = character.id;
    _save();
    notifyListeners();
  }

  int importCharacterExcel(CharacterExcelData data) {
    var character = characters
        .where((item) => item.name.trim() == data.name.trim())
        .firstOrNull;
    character ??= CharacterData(
        id: 'character-${DateTime.now().microsecondsSinceEpoch}',
        name: data.name.trim(),
        gender: data.gender,
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: {});
    character.name = data.name.trim();
    character.gender = data.gender;
    character.archived = false;
    var matched = 0;
    for (final boss in bosses) {
      for (final skill in boss.skills) {
        final importedLevel =
            data.skillLevels[skillNameForGender(skill, data.gender)] ??
                data.skillLevels[skill.name];
        character.levels[skill.id] = (importedLevel ??
                character.levels[skill.id] ??
                (isNewSeasonBoss(boss.name) ? 0 : 1))
            .clamp(0, maxSkillRank).toInt();
        if (importedLevel != null &&
            skillAppliesToGender(skill, data.gender)) matched++;
      }
    }
    if (!characters.contains(character)) characters.add(character);
    selectedCharacterId = character.id;
    _save();
    notifyListeners();
    return matched;
  }

  void updateCharacter(CharacterData character,
      {required String name,
      required String gender,
      required String school,
      required String mind,
      required String position,
      required int swapPoints,
      int? trainingBookStock,
      bool clearTrainingBookStock = false,
      required bool weeklyCompleted,
      Map<String, int> skillLevelsByName = const {}}) {
    character.name = name.trim();
    character.gender = gender;
    character.school = normalizeSchool(school);
    character.mind = normalizeMind(mind);
    character.position = normalizePosition(position);
    character.swapPoints = swapPoints.clamp(0, 1 << 31);
    if (clearTrainingBookStock) {
      character.trainingBookStock = null;
    } else if (trainingBookStock != null && trainingBookStock >= 0) {
      character.trainingBookStock = trainingBookStock;
    }
    character.weeklyCompletedWeek = weeklyCompleted ? currentWeekKey() : '';
    for (final boss in bosses) {
      for (final skill in boss.skills) {
        final level = skillLevelsByName[skill.name];
        if (level != null) {
          character.levels[skill.id] = level.clamp(0, maxSkillRank).toInt();
        }
      }
    }
    _save();
    notifyListeners();
  }

  void setTrainingBookStock(CharacterData character, int? quantity) {
    if (quantity != null && quantity < 0) return;
    if (character.trainingBookStock == quantity) return;
    character.trainingBookStock = quantity;
    _save();
    notifyListeners();
  }

  void setWeeklyCompleted(CharacterData character, bool completed) {
    character.weeklyCompletedWeek = completed ? currentWeekKey() : '';
    _save();
    notifyListeners();
  }

  void setSkillTradable(Skill skill, bool tradable) {
    skill.tradable = tradable;
    if (tradable) {
      if (!purpleSkills.contains(skill.name)) purpleSkills.add(skill.name);
    } else {
      final stillTradable = bosses
          .expand((boss) => boss.skills)
          .any((item) => item.name == skill.name && item.tradable);
      if (!stillTradable) purpleSkills.remove(skill.name);
    }
    _save();
    notifyListeners();
  }

  void removeCharacter(CharacterData character) {
    if (characters.length <= 1) return;
    characters.removeWhere((item) => item.id == character.id);
    _ensureSelectedCharacterIsActive();
    _save();
    notifyListeners();
  }
}

class SkillInputData {
  SkillInputData({required this.name, this.tradable = false});
  final String name;
  final bool tradable;
}

class SkillDraftController {
  SkillDraftController([String value = ''])
      : controller = TextEditingController(text: value);
  final TextEditingController controller;
  bool tradable = false;

  void dispose() => controller.dispose();
}

class BattleSkillsApp extends StatefulWidget {
  const BattleSkillsApp({required this.store, super.key});
  final SkillStore store;

  @override
  State<BattleSkillsApp> createState() => _BattleSkillsAppState();
}

class _BattleSkillsAppState extends State<BattleSkillsApp> {
  late ThemeMode _themeMode;

  @override
  void initState() {
    super.initState();
    _themeMode = widget.store.themeMode;
    widget.store.addListener(_handleStoreChanged);
  }

  void _handleStoreChanged() {
    if (!mounted || _themeMode == widget.store.themeMode) return;
    setState(() => _themeMode = widget.store.themeMode);
  }

  @override
  void dispose() {
    widget.store.removeListener(_handleStoreChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return MaterialApp(
        debugShowCheckedModeBanner: false,
        title: '百战异闻录助手',
        scrollBehavior: const _DesktopScrollBehavior(),
        themeMode: _themeMode,
        theme: ThemeData(
            useMaterial3: true,
            scaffoldBackgroundColor: canvas,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            colorScheme: ColorScheme.fromSeed(seedColor: teal, brightness: Brightness.light)
                .copyWith(
                    primary: teal,
                    onPrimary: Colors.white,
                    primaryContainer: selectedSurface,
                    onPrimaryContainer: const Color(0xff245f4c),
                    secondary: staminaAccent,
                    secondaryContainer: const Color(0xffe8f3ee),
                    tertiary: const Color(0xff8bb7a5),
                    outline: line,
                    outlineVariant: line,
                    surface: Colors.white),
            textTheme: const TextTheme(
                headlineSmall: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: ink,
                    height: 1.2),
                titleLarge: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w600, color: ink),
                titleMedium: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: ink),
                bodyLarge: TextStyle(fontSize: 14, color: ink),
                bodyMedium: TextStyle(fontSize: 13, color: ink, height: 1.4),
                bodySmall: TextStyle(fontSize: 12, color: muted),
                labelLarge:
                    TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            inputDecorationTheme: InputDecorationTheme(
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                labelStyle: const TextStyle(
                    color: muted, fontSize: 12, fontWeight: FontWeight.w400),
                floatingLabelStyle: const TextStyle(
                    color: teal, fontSize: 12, fontWeight: FontWeight.w400),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: line)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: line)),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: teal, width: 1.2)),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 11)),
            filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                    backgroundColor: selectedSurface,
                    foregroundColor: teal,
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    elevation: 0,
                    overlayColor: Colors.transparent,
                    animationDuration: Duration.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)))),
            outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                    foregroundColor: ink,
                    side: const BorderSide(color: line),
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    overlayColor: Colors.transparent,
                    animationDuration: Duration.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)))),
            textButtonTheme: TextButtonThemeData(
                style: TextButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    overlayColor: Colors.transparent,
                    animationDuration: Duration.zero,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)))),
            visualDensity: VisualDensity.compact,
            dividerTheme:
                const DividerThemeData(color: line, space: 1, thickness: 1),
            checkboxTheme:
                CheckboxThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)), side: const BorderSide(color: teal, width: 1.5), fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? teal : Colors.transparent), checkColor: const WidgetStatePropertyAll<Color>(Colors.white)),
            appBarTheme: const AppBarTheme(centerTitle: false, titleSpacing: 24, backgroundColor: Colors.white, surfaceTintColor: Colors.transparent),
            navigationBarTheme: const NavigationBarThemeData(height: 62, labelTextStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11, fontWeight: FontWeight.w600)), indicatorColor: Color(0xffe5f3ed)),
            chipTheme: ChipThemeData(backgroundColor: Colors.transparent,
                selectedColor: selectedSurface, side: const BorderSide(color: line),
                elevation: 0, pressElevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: ink)),
            popupMenuTheme: PopupMenuThemeData(color: Colors.white, elevation: 3, shadowColor: const Color(0x1a222831), surfaceTintColor: Colors.transparent, textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: ink), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: line))),
            dialogTheme: DialogThemeData(backgroundColor: Colors.white, elevation: 4, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: line)), titleTextStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: ink), contentTextStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: ink)),
            cardColor: Colors.white),
        darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark, scaffoldBackgroundColor: const Color(0xff121816), colorScheme: ColorScheme.fromSeed(seedColor: teal, brightness: Brightness.dark).copyWith(primary: const Color(0xff76c7a7)), fontFamily: 'Arial', visualDensity: VisualDensity.compact, inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: const Color(0xff1c2521), isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11)), popupMenuTheme: const PopupMenuThemeData(elevation: 0, shadowColor: Colors.transparent, surfaceTintColor: Colors.transparent), navigationBarTheme: const NavigationBarThemeData(height: 62)),
        builder: (context, child) => AnimatedBuilder(
            animation: store,
            child: child,
            builder: (context, child) => _Jx3boxIconScope(
                catalog: store.jx3boxIcons, child: child ?? const SizedBox.shrink())),
        home: AnimatedBuilder(animation: store, builder: (context, child) => Shell(store: store)));
  }
}

class _Jx3boxIconScope extends InheritedWidget {
  const _Jx3boxIconScope({required this.catalog, required super.child});

  final Jx3boxIconCatalog catalog;

  static Jx3boxIconCatalog? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_Jx3boxIconScope>()
      ?.catalog;

  @override
  bool updateShouldNotify(_Jx3boxIconScope oldWidget) =>
      !identical(catalog, oldWidget.catalog);
}

/// Keeps the name visible and unchanged. Unknown or unavailable icons cannot
/// block editing, sorting or navigation, and no guessed icons are displayed.
class _CatalogName extends StatelessWidget {
  const _CatalogName(this.name, {
    this.boss = false,
    this.enabled = true,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.size,
  });

  final String name;
  final bool boss, enabled;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final label = Text(name, style: style, maxLines: maxLines,
        overflow: overflow, textAlign: textAlign);
    if (!enabled || name.isEmpty) return label;
    final thumbnail = _catalogThumbnail(context, name, boss: boss, size: size);
    if (thumbnail == null) return label;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      thumbnail,
      const SizedBox(width: 7),
      Flexible(child: label)
    ]);
  }
}

/// Same verified image source and fallback for display names, search fields,
/// and selection menus. A missing skill icon never blocks selection.
Widget? _catalogThumbnail(BuildContext context, String name,
    {bool boss = false, double? size}) {
  final catalog = _Jx3boxIconScope.maybeOf(context);
  if (catalog == null || name.isEmpty) return null;
  final lookup = name.split('/').first.trim();
  final url = boss ? catalog.bossDisplayUrl(name) : catalog.skillUrl(lookup);
  if (url == null) return null;
  final side = size ?? (boss ? 26.0 : 22.0);
  Widget placeholder() => Tooltip(
      message: '首领头像加载失败',
      child: SizedBox(
          width: side,
          height: side,
          child: Icon(Icons.person_outline, size: side * .78, color: muted)));
  Widget image(String imageUrl) => Image.network(imageUrl,
      width: side,
      height: side,
      cacheWidth: (side * 2).round(),
      cacheHeight: (side * 2).round(),
      fit: BoxFit.cover,
      excludeFromSemantics: true,
      errorBuilder: (_, __, ___) {
        if (!boss) return SizedBox(width: side, height: side);
        if (imageUrl != Jx3boxIconCatalog.defaultBossPortrait) {
          return image(Jx3boxIconCatalog.defaultBossPortrait);
        }
        return placeholder();
      });
  return ClipRRect(
      key: ValueKey('catalog-icon-$url'),
      borderRadius: BorderRadius.circular(4),
      child: image(url));
}

class _DesktopScrollBehavior extends MaterialScrollBehavior {
  const _DesktopScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        ...super.dragDevices,
        PointerDeviceKind.mouse,
      };
}

class _AppUpdateBanner extends StatelessWidget {
  const _AppUpdateBanner({required this.store});

  final SkillStore store;

  @override
  Widget build(BuildContext context) {
    final release = store.availableAppUpdate;
    if (release == null) return const SizedBox.shrink();
    return Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        decoration: BoxDecoration(
            color: const Color(0xffe8f3ee),
            border: Border.all(color: line),
            borderRadius: BorderRadius.circular(12)),
        child: Row(children: [
          const Icon(Icons.system_update_outlined, color: teal, size: 20),
          const SizedBox(width: 9),
          Expanded(
              child: Text('发现新版本 v${release.version}',
                  style: const TextStyle(
                      color: ink, fontSize: 13, fontWeight: FontWeight.w600))),
          TextButton(
              onPressed: () async {
                final uri = release.platformDownloadUri;
                if (uri == null) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('当前 Release 没有对应平台的安装包')));
                  }
                  return;
                }
                final opened =
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                if (!opened && context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(const SnackBar(content: Text('无法打开下载地址')));
                }
              },
              child: Text(release.platformDownloadLabel)),
          IconButton(
              tooltip: '稍后提醒',
              onPressed: store.dismissAppUpdate,
              icon: const Icon(Icons.close, color: muted, size: 18))
        ]));
  }
}

class Shell extends StatelessWidget {
  const Shell({required this.store, super.key});
  final SkillStore store;
  static const pageTitles = ['首页', '关注技能', '关注技能', '首领技能', '设置'];
  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 800;
          final content = Column(children: [
            if (store.availableAppUpdate != null)
              _AppUpdateBanner(store: store),
            if (store.availableBossCatalog != null)
              _BossCatalogUpdateBanner(store: store),
            Expanded(child: _page(context))
          ]);
          return Scaffold(
            body: SafeArea(
                child: wide
                    ? Row(children: [
                        RepaintBoundary(child: SideNav(store: store)),
                        Expanded(child: RepaintBoundary(child: content))
                      ])
                    : content),
            bottomNavigationBar: wide
                ? null
                : NavigationBar(
                    labelBehavior:
                        NavigationDestinationLabelBehavior.onlyShowSelected,
                    selectedIndex: switch (store.page) {
                      1 || 2 => 1,
                      3 => 2,
                      4 || 5 || 6 || 7 => 3,
                      _ => 0
                    },
                    onDestinationSelected: (index) =>
                        store.setPage(const [0, 1, 3, 4][index]),
                    destinations: const [
                      NavigationDestination(
                          icon: Icon(Icons.dashboard_outlined),
                          selectedIcon: Icon(Icons.dashboard),
                          label: '首页'),
                      NavigationDestination(
                          icon: Icon(Icons.auto_awesome_outlined),
                          selectedIcon: Icon(Icons.auto_awesome),
                          label: '关注技能'),
                      NavigationDestination(
                          icon: Icon(Icons.account_tree_outlined),
                          selectedIcon: Icon(Icons.account_tree),
                          label: '首领技能'),
                      NavigationDestination(
                          icon: Icon(Icons.settings_outlined),
                          selectedIcon: Icon(Icons.settings),
                          label: '设置'),
                    ],
                  ),
          );
        },
      );
  Widget _page(BuildContext context) => switch (store.page) {
        1 || 2 => FeaturedSkillsPage(store: store),
        3 => AllSkillsPage(store: store),
        4 => SettingsPage(store: store),
        5 => CharacterManagementPage(store: store),
        6 => BossPage(store: store),
        7 => SyncBackupPage(store: store),
        _ => HomePage(store: store)
      };
}

class _BossCatalogUpdateBanner extends StatelessWidget {
  const _BossCatalogUpdateBanner({required this.store});
  final SkillStore store;

  @override
  Widget build(BuildContext context) {
    final catalog = store.availableBossCatalog!;
    return Material(
        color: const Color(0xffe8f3ee),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(children: [
              const Icon(Icons.system_update_alt, color: teal, size: 19),
              const SizedBox(width: 9),
              Expanded(
                  child: Text('发现首领技能数据更新（版本 ${catalog.version}）',
                      style: const TextStyle(
                          color: ink, fontWeight: FontWeight.w600))),
              TextButton(
                  onPressed: store.skipBossCatalogUpdate,
                  child: const Text('跳过此版本')),
              const SizedBox(width: 4),
              TextButton(
                  onPressed: store.dismissBossCatalogUpdate,
                  child: const Text('稍后')),
              const SizedBox(width: 4),
              FilledButton(
                  onPressed: () =>
                      _showBossCatalogUpdateDialog(context, store, catalog),
                  child: const Text('查看更新'))
            ])));
  }
}

Future<void> _showBossCatalogUpdateDialog(
    BuildContext context, SkillStore store, RemoteBossCatalog catalog) async {
  await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              title: const Text('首领技能数据更新'),
              content: SizedBox(
                  width: 420,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Text('数据版本 ${catalog.version} · '
                            '${catalog.bosses.length} 个首领')),
                    if (catalog.updatedAt.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: Text('更新时间：${catalog.updatedAt}',
                              style:
                                  const TextStyle(color: muted, fontSize: 12)))
                    ],
                    if (catalog.notes.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Align(
                          alignment: Alignment.centerLeft,
                          child: Text(catalog.notes))
                    ],
                    const SizedBox(height: 14),
                    const Text('更新会同步首领基础信息和技能列表，并按技能保留角色现有重数。',
                        style: TextStyle(color: muted, fontSize: 12))
                  ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('取消')),
                FilledButton(
                    onPressed: () async {
                      await store.applyBossCatalogUpdate();
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                            content: Text('首领技能数据已更新到版本 ${catalog.version}')));
                      }
                    },
                    child: const Text('立即更新'))
              ]));
}

class SideNav extends StatelessWidget {
  const SideNav({required this.store, super.key});
  final SkillStore store;
  @override
  Widget build(BuildContext context) {
    final configuredItems = store.navigationOrder
        .where(store.navigationVisible.contains)
        .map((id) => navigationPageOptions.firstWhere((item) => item.id == id));
    final items = [
      const NavigationPageOption(
          id: 'home', label: '首页', icon: Icons.dashboard_outlined, page: 0),
      ...configuredItems,
      const NavigationPageOption(
          id: 'settings', label: '设置', icon: Icons.settings_outlined, page: 4)
    ];
    return Container(
        width: 196,
        decoration: const BoxDecoration(
            color: sidebarSurface,
            border: Border(right: BorderSide(color: line))),
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(9, 0, 4, 24),
              child: Row(children: [
                Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                        color: selectedSurface,
                        borderRadius: BorderRadius.circular(8)),
                    child: const Icon(Icons.auto_awesome_outlined,
                        color: teal, size: 18)),
                const SizedBox(width: 9),
                const Expanded(
                    child: Text('百战异闻录',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: ink, fontSize: 15, fontWeight: FontWeight.w600)))
              ])),
          ...items.map((item) => NavItem(
              key: ValueKey(item.id),
              label: store.navigationLabels[item.id] ?? item.label,
              icon: item.icon,
              selected: store.page == item.page ||
                  (item.page == 1 && store.page == 2) ||
                  (item.page == 4 && (store.page == 4 || store.page == 7)),
              onTap: () => store.setPage(item.page))),
          const Spacer(),
          const Divider(),
          const SizedBox(height: 10),
          Text(
              '${store.activeCharacters.length} 个角色 · ${store.bosses.length} 个首领',
              style: const TextStyle(color: muted, fontSize: 12)),
          const SizedBox(height: 6),
          const AppVersionText(fontSize: 11)
        ]));
  }
}

class AppVersionText extends StatelessWidget {
  const AppVersionText({this.fontSize = 12, super.key});
  final double fontSize;

  @override
  Widget build(BuildContext context) => FutureBuilder<PackageInfo>(
      future: PackageInfo.fromPlatform(),
      builder: (context, snapshot) {
        final info = snapshot.data;
        return Text(
            info == null ? '版本读取中…' : '版本 ${info.version}+${info.buildNumber}',
            style: TextStyle(color: muted, fontSize: fontSize));
      });
}

class NavItem extends StatelessWidget {
  const NavItem(
      {required this.label,
      required this.icon,
      required this.selected,
      required this.onTap,
      super.key});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: InkWell(
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          splashFactory: NoSplash.splashFactory,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
              decoration: BoxDecoration(
                  color: selected ? selectedSurface : Colors.transparent,
                  borderRadius: BorderRadius.circular(8)),
              child: Row(children: [
                Icon(icon, size: 18, color: selected ? teal : muted),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: selected ? teal : ink,
                            fontSize: 13,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400))),
                const SizedBox(width: 3)
              ]))));
}

class TopBar extends StatelessWidget {
  const TopBar({required this.store, super.key});
  final SkillStore store;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 18),
      decoration: const BoxDecoration(
          color: Colors.white, border: Border(bottom: BorderSide(color: line))),
      child: LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 640;
        final title =
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(Shell.pageTitles[store.page],
              style: const TextStyle(
                  fontSize: 23, fontWeight: FontWeight.w700, color: ink)),
          const SizedBox(height: 4),
          Text(
              store.page == 0
                  ? '按角色查看精耐、技能重数和通本需求'
                  : '基于 season4 v4.1 初始数据，可继续维护',
              style: const TextStyle(color: muted, fontSize: 12))
        ]);
        final actions = Row(mainAxisSize: MainAxisSize.min, children: [
          CharacterPicker(store: store),
          const SizedBox(width: 6),
          IconButton(
              tooltip: '新增角色',
              onPressed: () => showCharacterDialog(context, store),
              icon: const Icon(Icons.person_add_alt_1, color: teal))
        ]);
        return compact
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const SizedBox(height: 14), actions])
            : Row(children: [Expanded(child: title), actions]);
      }));
}

class CharacterPicker extends StatelessWidget {
  const CharacterPicker({required this.store, super.key});
  final SkillStore store;
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
      initialValue: store.selectedCharacterId,
      onSelected: store.selectCharacter,
      itemBuilder: (context) => store.activeCharacters
          .map((character) =>
              PopupMenuItem(value: character.id, child: Text(character.name)))
          .toList(),
      child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
              color: softSurface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(
                radius: 13,
                backgroundColor: teal.withOpacity(.14),
                child: Text(
                    store.selectedCharacter == null ||
                            store.selectedCharacter!.name.isEmpty
                        ? '角'
                        : store.selectedCharacter!.name.substring(0, 1),
                    style: const TextStyle(fontSize: 12, color: teal))),
            const SizedBox(width: 8),
            Text(store.selectedCharacter?.name ?? '选择角色',
                style:
                    const TextStyle(fontWeight: FontWeight.w600, color: ink)),
            const SizedBox(width: 4),
            const Icon(Icons.keyboard_arrow_down, size: 18, color: muted)
          ])));
}

class _PageHorizontalScrollScope extends InheritedWidget {
  const _PageHorizontalScrollScope(
      {required this.controller,
      required this.viewportWidth,
      required super.child});
  final ScrollController controller;
  final double viewportWidth;

  @override
  bool updateShouldNotify(_PageHorizontalScrollScope oldWidget) =>
      controller != oldWidget.controller ||
      viewportWidth != oldWidget.viewportWidth;
}

class _PageVerticalScrollScope extends InheritedWidget {
  const _PageVerticalScrollScope(
      {required this.controller, required super.child});
  final ScrollController controller;

  static _PageVerticalScrollScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PageVerticalScrollScope>();

  @override
  bool updateShouldNotify(_PageVerticalScrollScope oldWidget) =>
      controller != oldWidget.controller;
}

class PageBody extends StatefulWidget {
  const PageBody(
      {required this.child,
      super.key,
      this.title,
      this.action,
      this.horizontalScroll = false});
  final Widget child;
  final String? title;
  final Widget? action;
  final bool horizontalScroll;

  @override
  State<PageBody> createState() => _PageBodyState();
}

class _PageBodyState extends State<PageBody> {
  final horizontalController = ScrollController();
  final verticalController = ScrollController();

  @override
  void dispose() {
    horizontalController.dispose();
    verticalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget pageHeader([double? width]) => SizedBox(
        width: width,
        child: LayoutBuilder(builder: (context, constraints) {
          final title = Text(widget.title!,
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                  color: ink,
                  height: 1.25));
          if (constraints.maxWidth < 440 && widget.action != null) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, const SizedBox(height: 8), widget.action!]);
          }
          return Row(children: [
            Expanded(child: title),
            if (widget.action != null) widget.action!
          ]);
        }));

    Widget pageContent([double? width]) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.title != null) pageHeader(width),
          if (widget.title != null) const SizedBox(height: 18),
          widget.child
        ]);

    if (!widget.horizontalScroll) {
      return LayoutBuilder(builder: (context, constraints) {
        final compact = constraints.maxWidth < 640;
        final horizontal = compact ? 16.0 : 26.0;
        if (compact || widget.title == null || !constraints.hasBoundedHeight) {
          return SingleChildScrollView(
              controller: verticalController,
              clipBehavior: Clip.hardEdge,
              padding: EdgeInsets.fromLTRB(horizontal, compact ? 16 : 24,
                  horizontal, 30),
              child: _PageVerticalScrollScope(
                  controller: verticalController, child: pageContent()));
        }
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                  constraints: const BoxConstraints(minHeight: 66),
                  padding: EdgeInsets.symmetric(
                      horizontal: horizontal, vertical: 12),
                  alignment: Alignment.centerLeft,
                  decoration: const BoxDecoration(
                      color: canvas,
                      border: Border(bottom: BorderSide(color: gridLine))),
                  child: pageHeader()),
              Expanded(
                  child: SingleChildScrollView(
                      controller: verticalController,
                      padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 30),
                      child: _PageVerticalScrollScope(
                          controller: verticalController, child: widget.child)))
            ]);
      });
    }

    return LayoutBuilder(builder: (context, constraints) {
      final viewportWidth = constraints.maxWidth - 56;
      return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 34),
          child: _PageHorizontalScrollScope(
              controller: horizontalController,
              viewportWidth: viewportWidth,
              child: Scrollbar(
                  controller: horizontalController,
                  thumbVisibility: true,
                  notificationPredicate: (notification) =>
                      notification.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                      controller: horizontalController,
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                          constraints: BoxConstraints(minWidth: viewportWidth),
                          child: pageContent(viewportWidth))))));
    });
  }
}

double _filterItemWidth(double maxWidth, int itemCount) {
  final columns = itemCount <= 3
      ? itemCount
      : maxWidth >= 900
          ? itemCount
          : maxWidth >= 640
              ? math.min(itemCount, 3)
              : maxWidth >= 360
                  ? math.min(itemCount, 2)
                  : 1;
  final width = (maxWidth - (columns - 1) * 10) / columns;
  return itemCount <= 3 ? width : math.min(width, 280.0);
}

double _singleLineTextWidth(
    BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1)
    ..layout();
  return painter.width;
}

double _filterMenuWidth(BuildContext context,
    {required double triggerWidth,
    required Iterable<String> labels,
    double fontSize = 12,
    bool searchable = false,
    bool hasIcons = false}) {
  const horizontalPadding = 24.0;
  const checkWidth = 18.0;
  const checkGap = 5.0;
  final textStyle = TextStyle(fontSize: fontSize, color: ink);
  final widestLabel = labels.fold<double>(0, (widest, label) {
    return math.max(widest, _singleLineTextWidth(context, label, textStyle));
  });
  final contentWidth = widestLabel + horizontalPadding + checkWidth + checkGap +
      (hasIcons ? 27 : 0);
  final minimumWidth = math.max(triggerWidth, searchable ? 180.0 : 140.0);
  final availableWidth = math.max(1.0, MediaQuery.sizeOf(context).width - 24.0);
  return math.min(
      math.min(280.0, availableWidth), math.max(minimumWidth, contentWidth));
}

InputDecoration _filterSearchDecoration({
  required String hintText,
  Widget? suffixIcon,
  Widget? prefixIcon,
}) =>
    InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        prefixIcon: prefixIcon == null
            ? const Icon(Icons.search, size: 17)
            : Center(widthFactor: 1, heightFactor: 1, child: prefixIcon),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
        suffixIcon: suffixIcon,
        suffixIconConstraints:
            suffixIcon == null ? null : const BoxConstraints(minWidth: 34),
        hintText: hintText,
        hintStyle: const TextStyle(color: muted, fontSize: 12));

Widget _equalCardRow(List<Widget> cards, double maxWidth) {
  if (cards.isEmpty) return const SizedBox.shrink();
  const gap = 12.0;
  final columns = maxWidth < 300 ? 1 : maxWidth < 560
      ? math.min(2, cards.length)
      : cards.length;
  final cellWidth = (maxWidth - (columns - 1) * gap) / columns;
  return SizedBox(
      width: maxWidth,
      child: Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < cards.length; i++)
              SizedBox(
                  width: columns > 1 && i == cards.length - 1 && i % columns == 0
                      ? maxWidth : cellWidth,
                  child: cards[i])
          ]));
}

class _FilterDropdown<T> extends StatefulWidget {
  const _FilterDropdown(
      {required this.value,
      required this.values,
      required this.itemLabel,
      required this.width,
      required this.onChanged,
      this.compactLabel,
      this.searchable = false,
      this.itemIcon,
      super.key});
  final T value;
  final List<T> values;
  final String Function(T value) itemLabel;
  final String Function(T value)? compactLabel;
  final double width;
  final ValueChanged<T?> onChanged;
  final bool searchable;
  final Widget? Function(T value)? itemIcon;

  @override
  State<_FilterDropdown<T>> createState() => _FilterDropdownState<T>();
}

class _FilterDropdownState<T> extends State<_FilterDropdown<T>> {
  final _layerLink = LayerLink();
  final _menuController = OverlayPortalController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  bool _hasActiveQuery = false;
  bool _ignoreSearchChange = false;
  double _menuHeight = 0;
  double _menuWidth = 0;
  double _menuOffsetX = 0;
  double _menuOffsetY = 49;

  @override
  void initState() {
    super.initState();
    _syncSelectedText();
  }

  @override
  void didUpdateWidget(covariant _FilterDropdown<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.searchable &&
        oldWidget.value != widget.value &&
        !_hasActiveQuery &&
        !_searchFocusNode.hasFocus) {
      _syncSelectedText();
    }
  }

  void _syncSelectedText() {
    if (!widget.searchable) return;
    _ignoreSearchChange = true;
    _searchController.clear();
    _ignoreSearchChange = false;
    _hasActiveQuery = false;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _closeMenu() {
    if (_menuController.isShowing) _menuController.hide();
  }

  void _toggleMenu() {
    if (_menuController.isShowing) {
      _closeMenu();
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final media = MediaQuery.of(context);
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final below = math.max(0.0, media.size.height -
        math.max(media.viewPadding.bottom, media.viewInsets.bottom) -
        bottom - 14);
    final above = math.max(0.0, top - media.viewPadding.top - 14);
    final desired = math.min(widget.values.length * 44.0 + 12, 300.0);
    final openAbove = below < desired && above > below;
    _menuHeight = math.min(desired, openAbove ? above : below);
    if (_menuHeight < 1) return;
    _menuOffsetY = openAbove ? -_menuHeight - 7 : box.size.height + 7;
    _menuWidth = _filterMenuWidth(context,
        triggerWidth: widget.width,
        labels: widget.values.map(widget.itemLabel),
        searchable: widget.searchable,
        hasIcons: widget.itemIcon != null);
    final left = box.localToGlobal(Offset.zero).dx;
    final preferredLeft = left + (widget.width - _menuWidth) / 2;
    final maxLeft =
        math.max(12.0, media.size.width - _menuWidth - 12.0);
    final clampedLeft = preferredLeft.clamp(12.0, maxLeft).toDouble();
    _menuOffsetX = clampedLeft - left;
    _menuController.show();
  }

  Widget _buildMenu(BuildContext context) {
    final query = widget.searchable && _hasActiveQuery
        ? _searchController.text.trim().toLowerCase()
        : '';
    final values = widget.values
        .where((item) =>
            query.isEmpty ||
            widget.itemLabel(item).toLowerCase().contains(query))
        .toList();
    return Stack(children: [
      Positioned.fill(
          child: GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: _closeMenu)),
      CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: Offset(_menuOffsetX, _menuOffsetY),
          child: SizedBox(
              width: _menuWidth,
              height: _menuHeight,
              child: Material(
                  color: Colors.white,
                  elevation: 0,
                  shadowColor: Colors.transparent,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xffd5e8df))),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    Expanded(
                        child: values.isEmpty
                            ? const Center(
                                child: Text('没有匹配项',
                                    style:
                                        TextStyle(color: muted, fontSize: 12)))
                            : ListView.builder(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 6),
                                itemCount: values.length,
                                itemBuilder: (context, index) {
                                  final item = values[index];
                                  final itemIcon = widget.itemIcon?.call(item);
                                  return InkWell(
                                      onTap: () {
                                        _closeMenu();
                                        if (widget.searchable) {
                                          _hasActiveQuery = false;
                                          _ignoreSearchChange = true;
                                          _searchController.clear();
                                          _ignoreSearchChange = false;
                                        }
                                        widget.onChanged(item);
                                      },
                                      child: SizedBox(
                                          height: 44,
                                          child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 12),
                                              child: Row(children: [
                                                SizedBox(
                                                    width: 18,
                                                    child: item == widget.value
                                                        ? const Icon(
                                                            Icons.check,
                                                            size: 15,
                                                            color: teal)
                                                        : null),
                                                const SizedBox(width: 5),
                                                if (itemIcon != null) ...[
                                                  itemIcon,
                                                  const SizedBox(width: 7),
                                                ],
                                                Expanded(
                                                    child: Text(
                                                        widget.itemLabel(item),
                                                        maxLines: 1,
                                                        softWrap: false,
                                                        style: const TextStyle(
                                                            color: ink,
                                                            fontSize: 12)))
                                              ]))));
                                }))
                  ]))))
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final selectedLabel = compact && widget.compactLabel != null
        ? widget.compactLabel!(widget.value)
        : widget.itemLabel(widget.value);
    final selectedIcon = widget.itemIcon?.call(widget.value);
    return OverlayPortal(
        controller: _menuController,
        overlayChildBuilder: _buildMenu,
        child: CompositedTransformTarget(
            link: _layerLink,
            child: SizedBox(
                width: widget.width,
                height: 42,
                child: widget.searchable
                    ? TextField(
                        controller: _searchController,
                        focusNode: _searchFocusNode,
                        style: const TextStyle(
                            color: ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w500),
                        onTap: () {
                          if (!_hasActiveQuery) {
                            _searchController.selection = TextSelection(
                                baseOffset: 0,
                                extentOffset: _searchController.text.length);
                          }
                          if (!_menuController.isShowing) _toggleMenu();
                        },
                        onChanged: (_) {
                          if (_ignoreSearchChange) return;
                          _hasActiveQuery = true;
                          if (!_menuController.isShowing) _toggleMenu();
                          setState(() {});
                        },
                        decoration: _filterSearchDecoration(
                            hintText: selectedLabel,
                            prefixIcon: _hasActiveQuery ? null : selectedIcon,
                            suffixIcon: _hasActiveQuery
                                ? IconButton(
                                    tooltip: '清除',
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(Icons.close, size: 15),
                                    onPressed: _searchController.clear)
                                : IconButton(
                                    tooltip: '展开列表',
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(Icons.keyboard_arrow_down,
                                        size: 17),
                                    onPressed: _toggleMenu)))
                    : InkWell(
                        onTap: _toggleMenu,
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11),
                            decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border:
                                    Border.all(color: line)),
                            child: Row(children: [
                              if (selectedIcon != null) ...[
                                selectedIcon,
                                const SizedBox(width: 7),
                              ],
                              Expanded(
                                  child: Text(selectedLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: ink,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500))),
                              const SizedBox(width: 5),
                              const Icon(Icons.keyboard_arrow_down,
                                  size: 17, color: muted)
                            ]))))));
  }
}

class _LabeledFilterDropdown<T> extends StatelessWidget {
  const _LabeledFilterDropdown(
      {required this.label,
      required this.value,
      required this.values,
      required this.itemLabel,
      required this.width,
      required this.onChanged,
      this.itemIcon});

  final String label;
  final T value;
  final List<T> values;
  final String Function(T value) itemLabel;
  final double width;
  final ValueChanged<T?> onChanged;
  final Widget? Function(T value)? itemIcon;

  @override
  Widget build(BuildContext context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: formLabelStyle),
            const SizedBox(height: 5),
            _FilterDropdown<T>(
                value: value,
                values: values,
                itemLabel: itemLabel,
                width: width,
                itemIcon: itemIcon,
                onChanged: onChanged)
          ]);
}

class _NameAutocomplete extends StatefulWidget {
  const _NameAutocomplete(
      {required this.controller,
      required this.names,
      required this.width,
      required this.hint,
      required this.compactHint,
      this.boss = false});
  final TextEditingController controller;
  final List<String> names;
  final double width;
  final String hint;
  final String compactHint;
  final bool boss;

  @override
  State<_NameAutocomplete> createState() => _NameAutocompleteState();
}

class _NameAutocompleteState extends State<_NameAutocomplete> {
  final focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant _NameAutocomplete oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_refresh);
      widget.controller.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_refresh);
    focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return SizedBox(
        width: widget.width,
        height: 42,
        child: RawAutocomplete<String>(
            textEditingController: widget.controller,
            focusNode: focusNode,
            optionsViewOpenDirection: OptionsViewOpenDirection.down,
            displayStringForOption: (option) => option,
            optionsBuilder: (value) {
              final query = value.text.trim().toLowerCase();
              return widget.names
                  .where((name) =>
                      query.isEmpty || name.toLowerCase().contains(query))
                  .toSet();
            },
            optionsViewBuilder: (context, onSelected, options) {
              final values = options.toList();
              final menuWidth = _filterMenuWidth(context,
                  triggerWidth: widget.width,
                  labels: values,
                  fontSize: 13,
                  searchable: true,
                  hasIcons: true);
              return Align(
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                      width: menuWidth,
                      child: Material(
                          color: Colors.white,
                          elevation: 0,
                          shadowColor: Colors.transparent,
                          surfaceTintColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: const BorderSide(color: Color(0xffd5e8df))),
                          child: ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 280),
                              child: ListView.builder(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 6),
                                  shrinkWrap: true,
                                  itemCount: values.length,
                                  itemBuilder: (context, index) => InkWell(
                                      key: ValueKey('name-autocomplete-option-${widget.boss ? 'boss' : 'skill'}-${values[index]}'),
                                      onTap: () => onSelected(values[index]),
                                      child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 13, vertical: 10),
                                          child: _CatalogName(values[index],
                                              boss: widget.boss,
                                              size: 22,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  color: ink,
                                                  fontSize: 13)))))))));
            },
            fieldViewBuilder: (context, textController, focusNode,
                    onFieldSubmitted) =>
                TextField(
                    controller: textController,
                    focusNode: focusNode,
                    style: const TextStyle(
                        color: ink, fontSize: 12, fontWeight: FontWeight.w500),
                    onSubmitted: (_) => onFieldSubmitted(),
                    decoration: _filterSearchDecoration(
                        hintText: compact ? widget.compactHint : widget.hint,
                        prefixIcon: widget.names.contains(textController.text.trim())
                            ? _catalogThumbnail(context, textController.text.trim(),
                                boss: widget.boss, size: 20)
                            : null,
                        suffixIcon: textController.text.isEmpty
                            ? IconButton(
                                tooltip: widget.boss ? '展开首领列表' : '展开技能列表',
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.keyboard_arrow_down,
                                    size: 17),
                                onPressed: focusNode.requestFocus)
                            : IconButton(
                                tooltip: '清除',
                                padding: EdgeInsets.zero,
                                icon: const Icon(Icons.close, size: 15),
                                onPressed: textController.clear)))));
  }
}

class _FilterActions extends StatelessWidget {
  const _FilterActions({required this.onApply, required this.onReset});
  final VoidCallback onApply;
  final VoidCallback onReset;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, children: [
        TextButton.icon(
            onPressed: onApply,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('重新筛选')),
        TextButton(onPressed: onReset, child: const Text('重置筛选')),
      ]);
}

class CharacterFilterPanel extends StatefulWidget {
  const CharacterFilterPanel({required this.store, super.key});
  final SkillStore store;

  @override
  State<CharacterFilterPanel> createState() => _CharacterFilterPanelState();
}

class _CharacterFilterPanelState extends State<CharacterFilterPanel> {
  final _results = FilterSnapshot<String>();
  final query = TextEditingController();
  String gender = '全部';
  String school = '全部';

  @override
  void initState() {
    super.initState();
    query.text = widget.store.characterSearch;
    gender = widget.store.characterGenderFilter;
    school = widget.store.characterSchoolFilter;
  }

  @override
  void dispose() {
    widget.store.characterSearch = query.text;
    widget.store.characterGenderFilter = gender;
    widget.store.characterSchoolFilter = school;
    query.dispose();
    super.dispose();
  }

  List<CharacterData> get matches {
    final ids = _results.resolve((query.text, gender, school), () {
      return widget.store.activeCharacters.where((character) {
        final text = query.text.trim().toLowerCase();
        return (text.isEmpty || character.name.toLowerCase().contains(text)) &&
            (gender == '全部' || character.gender == gender) &&
            (school == '全部' || character.school == school);
      }).map((character) => character.id);
    });
    return widget.store.activeCharacters
        .where((item) => ids.contains(item.id))
        .toList();
  }

  @override
  Widget build(BuildContext context) => CardShell(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.manage_search, color: teal),
          const SizedBox(width: 9),
          const Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text('角色筛选',
                    style: TextStyle(
                        color: ink, fontSize: 16, fontWeight: FontWeight.w800)),
                SizedBox(height: 3),
                Text('按角色名、性别和门派快速找到要查看的角色',
                    style: TextStyle(color: muted, fontSize: 12))
              ])),
          Text('${matches.length} 个匹配',
              style: const TextStyle(color: teal, fontWeight: FontWeight.w800))
        ]),
        const SizedBox(height: 15),
        LayoutBuilder(builder: (context, constraints) {
          final width = _filterItemWidth(constraints.maxWidth, 3);
          return Wrap(spacing: 10, runSpacing: 10, children: [
            SizedBox(
                width: width,
                height: 42,
                child: TextField(
                    controller: query,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10),
                        prefixIcon: Icon(Icons.search, size: 17),
                        prefixIconConstraints: BoxConstraints(minWidth: 34),
                        hintText: '角色名称',
                        hintStyle: TextStyle(color: muted, fontSize: 12)))),
            _filterSelect('性别', gender, ['全部', '女性', '男性'], (value) {
              setState(() => gender = value!);
            }, width),
            _filterSelect('门派', school, ['全部', ...schoolOptions], (value) {
              setState(() => school = value!);
            }, width, searchable: true)
          ]);
        }),
        _FilterActions(
          onApply: () => setState(_results.clear),
          onReset: () => setState(() {
            query.clear(); gender = '全部'; school = '全部'; _results.clear();
          })),
        const SizedBox(height: 15),
        if (matches.isEmpty)
          const Text('没有符合条件的角色', style: TextStyle(color: muted, fontSize: 12))
        else
          Wrap(
              spacing: 10,
              runSpacing: 10,
              children: matches
                  .map((character) => _CharacterResultTile(
                      character: character,
                      selected:
                          character.id == widget.store.selectedCharacterId,
                      onTap: () => widget.store.selectCharacter(character.id)))
                  .toList())
      ]));

  Widget _filterSelect(String label, String value, List<String> values,
          ValueChanged<String?> onChanged, double width,
          {bool searchable = false}) =>
      _FilterDropdown<String>(
          value: value,
          values: values,
          itemLabel: (item) => item,
          width: width,
          searchable: searchable,
          onChanged: onChanged);
}

class _CharacterResultTile extends StatelessWidget {
  const _CharacterResultTile(
      {required this.character, required this.selected, required this.onTap});
  final CharacterData character;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(11),
      child: Container(
          constraints: const BoxConstraints(minWidth: 180, maxWidth: 270),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
              color:
                  selected ? selectedSurface : softSurface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: selected ? teal : line)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            MindAvatar(character: character, radius: 17),
            const SizedBox(width: 9),
            Flexible(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(character.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: ink, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 3),
                  Text(
                      '${character.gender} · ${character.school} · ${character.position}',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 11)),
                  Text(character.mind,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: muted, fontSize: 11))
                ]))
          ])));
}

class HomePage extends StatefulWidget {
  const HomePage({required this.store, super.key});
  final SkillStore store;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _results = FilterSnapshot<String>();
  bool syncing = false;
  String cdFilter = '全部';
  String schoolFilter = '全部';
  String positionFilter = '全部';

  SkillStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    cdFilter = store.homeCdFilter;
    schoolFilter = store.homeSchoolFilter;
    positionFilter = store.homePositionFilter;
  }

  @override
  void dispose() {
    store.homeCdFilter = cdFilter;
    store.homeSchoolFilter = schoolFilter;
    store.homePositionFilter = positionFilter;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final character = store.selectedCharacter;
    final ids = _results.resolve((cdFilter, schoolFilter, positionFilter), () {
      return store.activeCharacters.where((item) {
      final matchesCd = cdFilter == '全部' ||
          (cdFilter == '已完成' && item.weeklyCompleted) ||
          (cdFilter == '未完成' && !item.weeklyCompleted);
      final matchesSchool = schoolFilter == '全部' || item.school == schoolFilter;
      final matchesPosition =
          positionFilter == '全部' || item.position == positionFilter;
      return matchesCd && matchesSchool && matchesPosition;
      }).map((item) => item.id);
    });
    final visibleCharacters = store.activeCharacters
        .where((item) => ids.contains(item.id))
        .toList();
    return PageBody(
        title: '首页',
        action: Text(
            '${store.activeCharacters.length} 个角色 · ${store.bosses.length} 个首领',
            style: const TextStyle(color: muted, fontSize: 12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _syncStatusBar(context),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, constraints) {
            final width = _filterItemWidth(constraints.maxWidth, 3);
            return Wrap(spacing: 10, runSpacing: 10, children: [
              _FilterDropdown<String>(
                  value: cdFilter,
                  values: const ['全部', '未完成', '已完成'],
                  itemLabel: (value) => value == '全部' ? '全部本周 CD' : value,
                  compactLabel: (value) => value == '全部' ? '本周 CD' : value,
                  width: width,
                  onChanged: (value) =>
                      setState(() => cdFilter = value ?? '全部')),
              _FilterDropdown<String>(
                  value: schoolFilter,
                  values: const ['全部', ...schoolOptions],
                  itemLabel: (value) => value == '全部' ? '全部门派' : value,
                  compactLabel: (value) => value == '全部' ? '门派' : value,
                  width: width,
                  searchable: true,
                  onChanged: (value) =>
                      setState(() => schoolFilter = value ?? '全部')),
              _FilterDropdown<String>(
                  value: positionFilter,
                  values: const ['全部', ...positionOptions],
                  itemLabel: (value) => value == '全部' ? '全部定位' : value,
                  compactLabel: (value) => value == '全部' ? '定位' : value,
                  width: width,
                  onChanged: (value) =>
                      setState(() => positionFilter = value ?? '全部'))
            ]);
          }),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _FilterActions(
                onApply: () => setState(_results.clear),
                onReset: () => setState(() {
                  cdFilter = schoolFilter = positionFilter = '全部';
                  _results.clear();
                }))),
              TextButton.icon(
                onPressed: () => showCharacterDialog(context, store),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('添加角色'),
                style: TextButton.styleFrom(
                    foregroundColor: teal,
                    padding: const EdgeInsets.symmetric(horizontal: 8)),
              ),
            ],
          ),
          CharacterSwitcher(store: store, characters: visibleCharacters),
          const SizedBox(height: 14),
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: Row(children: [
            if (character != null)
              MindAvatar(character: character, radius: 15, showCompletion: false)
            else
              const Icon(Icons.person_outline, color: muted, size: 28),
            const SizedBox(width: 8),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('角色概览',
                      style: TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                      character == null
                          ? '请先添加一个角色'
                          : '当前查看：${character.name} · ${character.school} · ${character.mind} · 换将点 ${character.swapPoints}',
                      style: const TextStyle(color: muted, fontSize: 12))
                ])),
            if (character != null)
              Row(mainAxisSize: MainAxisSize.min, children: [
                Transform.scale(
                    scale: .9,
                    child: Checkbox(
                        value: character.weeklyCompleted,
                        onChanged: (value) => store.setWeeklyCompleted(
                            character, value ?? false))),
                const Text('本周 CD',
                    style: TextStyle(
                        color: teal, fontWeight: FontWeight.w600, fontSize: 12))
              ])
          ])),
          const SizedBox(height: 8),
          if (character != null) ...[
            LayoutBuilder(builder: (context, constraints) {
              final allSkills = store.bosses
                  .expand((boss) => boss.skills)
                  .where(
                      (skill) => skillAppliesToGender(skill, character.gender))
                  .toList();
              int completed(Iterable<String> names) => names
                  .where((name) =>
                      store.skillLevelForName(character.id, name) >=
                      store.maxSkillRank)
                  .length;
              final firstRow = [
                MetricCard(
                    width: double.infinity,
                    height: 64,
                    flat: true,
                    label: '精神值',
                    value: formatNumber(store.stat(character.id, true)),
                    accent: teal,
                    icon: Icons.bolt),
                MetricCard(
                    width: double.infinity,
                    height: 64,
                    flat: true,
                    label: '耐力值',
                    value: formatNumber(store.stat(character.id, false)),
                    accent: staminaAccent,
                    icon: Icons.shield_outlined),
                HomeBookNeeds(store: store, character: character, height: 64, flat: true)
              ];
              final secondRow = [
                MetricCard(
                    width: double.infinity,
                    height: 56,
                    flat: true,
                    label: '重要技能收集进度',
                    value:
                        '${completed(store.importantSkills)}/${store.importantSkills.length}',
                    accent: teal,
                    icon: Icons.star_outline,
                    onTap: () => store.openSkillPage(1, character.id)),
                MetricCard(
                    width: double.infinity,
                    height: 56,
                    flat: true,
                    label: '可交易技能收集进度',
                    value:
                        '${completed(store.purpleSkills)}/${store.purpleSkills.length}',
                    accent: purple,
                    icon: Icons.auto_awesome_outlined,
                    onTap: () => store.openSkillPage(2, character.id)),
                MetricCard(
                    width: double.infinity,
                    height: 56,
                    flat: true,
                    label: '现有技能收集进度',
                    value:
                        '${allSkills.where((skill) => store.level(character.id, skill.id) >= store.maxSkillRank).length}/${allSkills.length}',
                    accent: staminaAccent,
                    icon: Icons.menu_book_outlined,
                    onTap: () => store.openSkillPage(3, character.id))
              ];
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Divider(height: 1),
                _homeMetricRow(firstRow, constraints.maxWidth),
                const Padding(
                    padding: EdgeInsets.only(left: 8, top: 2, bottom: 10),
                    child: Text(collectionBonusEstimateMessage,
                        style: TextStyle(color: muted, fontSize: 11))),
                const Divider(height: 1),
                const SizedBox(height: 10),
                const Text('技能收集进度', style: TextStyle(
                    color: ink, fontSize: 14, fontWeight: FontWeight.w600)),
                _homeMetricRow(secondRow, constraints.maxWidth),
              ]);
            }),
            const SizedBox(height: 14),
            Builder(builder: (context) {
              final overview = store.upgradeOverview(character);
              return StatUpgradePanel(
                  key: ValueKey(character.id),
                  overview: overview,
                  targetFloor: store.upgradeTargetFloor(character, overview),
                  onTargetChanged: (floor) => store.setUpgradeTarget(character, floor),
                  customTarget: store.customUpgradeTarget(character),
                  trainingBookStock: character.trainingBookStock,
                  onTrainingBookStockChanged: (quantity) =>
                      store.setTrainingBookStock(character, quantity),
                  onCustomTargetChanged: (target) =>
                      store.setCustomUpgradeTarget(character, target),
                  weeklySchedule: store.weeklyBossSchedule,
                  weeklyCdCompleted: character.weeklyCompleted,
                  weeklyBusy: store.weeklyBossesBusy,
                  weeklyError: store.weeklyBossesError,
                  weeklyNextRefreshAt: store.weeklyBossNextRefreshAt,
                  onRefreshWeekly: () => unawaited(store.refreshWeeklyBosses()));
            }),
            const SizedBox(height: 2),
          ]
        ]));
  }

  Widget _syncStatusBar(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: line))),
      child: Row(children: [
        const Icon(Icons.cloud_sync_outlined, color: teal, size: 18),
        const SizedBox(width: 10),
        const Text('同步状态',
            style: TextStyle(color: muted, fontWeight: FontWeight.w600)),
        const SizedBox(width: 10),
        Expanded(
            child: Text(
                store.hasSyncConflict
                    ? '本地和云端都有未同步修改，请处理冲突'
                    : store.newerRemoteBackup != null
                        ? '发现较新的云端备份，请先恢复后再同步'
                        : store.lastSyncAt == null
                            ? (store.syncConfig?.isValid == true
                                ? '尚未同步'
                                : '未配置 WebDAV')
                            : '上次成功 ${store.lastSyncAt!.toLocal().toString().substring(0, 16)}',
                style: const TextStyle(color: ink, fontSize: 12))),
        if (store.newerRemoteBackup != null)
          IconButton(
              tooltip: store.hasSyncConflict ? '处理同步冲突' : '恢复较新的云端备份',
              onPressed: store.restoreBusy
                  ? null
                  : () => store.hasSyncConflict
                      ? resolveSyncConflict(
                          context, store, store.newerRemoteBackup!)
                      : confirmRemoteBackupRestore(
                          context, store, store.newerRemoteBackup!),
              icon: const Icon(Icons.cloud_download_outlined, color: gold)),
        IconButton(
            tooltip: '立即同步',
            onPressed: syncing || store.restoreBusy
                ? null
                : () async {
                    setState(() => syncing = true);
                    await store.syncNow();
                    if (mounted) setState(() => syncing = false);
                  },
            icon: syncing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync, color: teal)),
        IconButton(
            tooltip: '同步设置',
            onPressed: () => store.setPage(7),
            icon: const Icon(Icons.settings_outlined, color: muted))
      ]));
}

Widget _homeMetricRow(List<Widget> cells, double width) {
  final columns = width < 300 ? 1 : width < 560 ? 2 : 3;
  return Column(children: [
    for (var start = 0; start < cells.length; start += columns) ...[
      if (start > 0) const SizedBox(height: 4),
      Row(children: [
        for (var i = start; i < math.min(start + columns, cells.length); i++) ...[
          if (i > start) Container(width: 1, height: 34, color: line),
          Expanded(child: cells[i]),
        ],
      ]),
    ],
  ]);
}

class _CustomStatTargetDialog extends StatefulWidget {
  const _CustomStatTargetDialog({required this.initial});
  final StatTarget initial;

  @override
  State<_CustomStatTargetDialog> createState() => _CustomStatTargetDialogState();
}

class _CustomStatTargetDialogState extends State<_CustomStatTargetDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _spirit = TextEditingController(text: '${widget.initial.spirit}');
  late final _stamina = TextEditingController(text: '${widget.initial.stamina}');

  @override
  void dispose() {
    _spirit.dispose();
    _stamina.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, (spirit: int.parse(_spirit.text),
        stamina: int.parse(_stamina.text)));
  }

  Widget _field(TextEditingController controller, String label) => TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      validator: (value) {
        final parsed = int.tryParse(value ?? '');
        return parsed == null || parsed <= 0 ? '请输入大于 0 的整数' : null;
      },
      onFieldSubmitted: (_) => _save());

  @override
  Widget build(BuildContext context) => AlertDialog(
      title: const Text('自定义精耐目标'),
      content: SizedBox(
        width: 280,
        child: Form(key: _formKey, child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _field(_spirit, '目标精神'),
            const SizedBox(height: 12),
            _field(_stamina, '目标耐力'),
          ],
        )),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('确定')),
      ]);
}

class _TrainingBookStockDialog extends StatefulWidget {
  const _TrainingBookStockDialog({this.initial});
  final int? initial;

  @override
  State<_TrainingBookStockDialog> createState() => _TrainingBookStockDialogState();
}

class _TrainingBookStockDialogState extends State<_TrainingBookStockDialog> {
  final _formKey = GlobalKey<FormState>();
  late String _quantity = widget.initial?.toString() ?? '';

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(context, (quantity: int.parse(_quantity)));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
      title: const Text('现有通本数量'),
      content: SizedBox(width: 280, child: Form(
        key: _formKey,
        child: TextFormField(
          initialValue: _quantity,
          autofocus: true,
          decoration: const InputDecoration(
              labelText: '百战招式要诀通本·详解', suffixText: '本'),
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          onChanged: (value) => _quantity = value,
          validator: (value) {
            final quantity = int.tryParse(value ?? '');
            return quantity == null || quantity < 0 ? '请输入大于等于 0 的整数' : null;
          },
          onFieldSubmitted: (_) => _save(),
        ),
      )),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, (quantity: null as int?)),
            child: const Text('不限制')),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _save, child: const Text('确定')),
      ]);
}

class StatUpgradePanel extends StatefulWidget {
  const StatUpgradePanel({required this.overview, required this.targetFloor,
      required this.onTargetChanged, this.customTarget,
      required this.onCustomTargetChanged, this.trainingBookStock,
      this.onTrainingBookStockChanged, this.weeklySchedule,
      this.weeklyCdCompleted = false, this.weeklyBusy = false,
      this.weeklyError, this.weeklyNextRefreshAt, this.onRefreshWeekly, super.key});
  final StatUpgradeOverview overview;
  final int targetFloor;
  final ValueChanged<int> onTargetChanged;
  final StatTarget? customTarget;
  final ValueChanged<StatTarget> onCustomTargetChanged;
  final int? trainingBookStock;
  final ValueChanged<int?>? onTrainingBookStockChanged;
  final WeeklyBossSchedule? weeklySchedule;
  final bool weeklyCdCompleted;
  final bool weeklyBusy;
  final String? weeklyError;
  final DateTime? weeklyNextRefreshAt;
  final VoidCallback? onRefreshWeekly;

  @override
  State<StatUpgradePanel> createState() => _StatUpgradePanelState();
}

class _StatUpgradePanelState extends State<StatUpgradePanel> {
  int visibleLimit = 6;
  final expanded = <String>{};
  StatUpgradeOverview? _computedOverview;
  int? _computedFloor;
  StatTarget? _computedTarget;
  int? _computedStock;
  UpgradeAdvice? _inventoryAdvice;
  List<UpgradeAdvice> _suggestions = [];
  List<TargetUpgradePlan> _plans = [];

  StatTarget? get _target {
    if (widget.targetFloor == customGoalFloor) return widget.customTarget;
    final value = floorStatTargets[widget.targetFloor];
    return value == null ? null : (spirit: value, stamina: value);
  }

  void _computeIfNeeded() {
    final target = _target;
    if (identical(_computedOverview, widget.overview) &&
        _computedFloor == widget.targetFloor &&
        _computedTarget == target &&
        _computedStock == widget.trainingBookStock) return;
    _computedOverview = widget.overview;
    _computedFloor = widget.targetFloor;
    _computedTarget = target;
    final stock = widget.trainingBookStock;
    _computedStock = stock;
    _suggestions = widget.overview.suggestions(availableBooks: stock);
    _inventoryAdvice = target == null && stock != null
        ? widget.overview.inventoryUpgrade(stock) : null;
    _plans = target == null ? [] :
        widget.overview.targetPlansFor(target, availableBooks: stock);
  }

  Future<void> _editTrainingBookStock() async {
    final result = await showDialog<({int? quantity})>(
      context: context,
      builder: (_) => _TrainingBookStockDialog(initial: widget.trainingBookStock),
    );
    if (!mounted || result == null) return;
    setState(() { expanded.clear(); visibleLimit = 6; });
    widget.onTrainingBookStockChanged?.call(result.quantity);
  }

  Future<void> _editCustomTarget() async {
    final initial = widget.customTarget ?? _target ??
        (spirit: widget.overview.currentStat(true).ceil(),
         stamina: widget.overview.currentStat(false).ceil());
    final result = await showDialog<StatTarget>(
      context: context,
      builder: (context) => _CustomStatTargetDialog(initial: initial),
    );
    if (!mounted || result == null) return;
    setState(() { expanded.clear(); visibleLimit = 6; });
    widget.onCustomTargetChanged(result);
  }

  String _weeklyStatus() {
    if (widget.weeklyBusy) return '正在更新本周首领…';
    if (widget.weeklyCdCompleted) return '本周 CD 已完成 · 蓝书仅可使用现有通本';
    final schedule = widget.weeklySchedule;
    if (schedule != null) {
      return '本周挑战路线 · ${schedule.week} 起'
          '${widget.weeklyError == null ? '' : ' · 使用本周缓存'}';
    }
    final next = widget.weeklyNextRefreshAt;
    if (next == null) return '本周首领未同步，暂不按上班状态区分';
    final now = DateTime.now();
    if (now.isBefore(chinaWeeklyBossRefreshAt(now))) {
      return '本周首领待更新 · 周一 11:00 自动刷新';
    }
    final china = next.toUtc().add(const Duration(hours: 8));
    final hour = china.hour.toString().padLeft(2, '0');
    final minute = china.minute.toString().padLeft(2, '0');
    return widget.weeklyError != null
        ? '本周首领未同步 · $hour:$minute（北京时间）重试'
        : '本周首领待更新，暂不按上班状态区分';
  }

  @override
  Widget build(BuildContext context) {
    final overview = widget.overview;
    _computeIfNeeded();
    final suggestions = _suggestions;
    final target = _target;
    final spirit = overview.currentStat(true);
    final stamina = overview.currentStat(false);
    final spiritGap = target == null ? 0.0 : math.max(0.0, target.spirit - spirit);
    final staminaGap = target == null ? 0.0 : math.max(0.0, target.stamina - stamina);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(height: 1),
      const SizedBox(height: 10),
      const Text('高重技能数量',
          style: TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 8),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var rank = 11; rank <= 13; rank++) ...[
          if (rank != 11) Container(width: 1, height: 50, color: line),
          Expanded(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$rank 重', style: const TextStyle(color: muted, fontSize: 12)),
              const SizedBox(height: 4),
              Text('${overview.exactCount(rank)} 项',
                  style: const TextStyle(color: ink, fontSize: 20,
                      fontWeight: FontWeight.w600)),
              if (rank < 13 || overview.maxRank > 13)
                Text('及以上 ${overview.atLeastCount(rank)} 项',
                    style: const TextStyle(color: muted, fontSize: 11)),
            ]),
          )),
        ],
      ]),
      const SizedBox(height: 12),
      const Divider(height: 1),
      const SizedBox(height: 10),
      const Text('精耐提升建议',
          style: TextStyle(color: ink, fontSize: 14, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      _ViewTabs<int>(
        segments: [
          for (final floor in overview.availableGoalFloors())
            ButtonSegment(value: floor,
                label: Text('$floor 层 · ${formatNumber(floorStatTargets[floor]!)}')),
          const ButtonSegment(value: customGoalFloor, label: Text('自定义')),
          const ButtonSegment(value: freeUpgradeFloor, label: Text('自由提升')),
        ],
        selected: {widget.targetFloor},
        onSelectionChanged: (selection) {
          final floor = selection.first;
          if (floor == customGoalFloor) {
            unawaited(_editCustomTarget());
            return;
          }
          setState(() { expanded.clear(); visibleLimit = 6; });
          widget.onTargetChanged(floor);
        },
      ),
      const SizedBox(height: 8),
      if (target != null)
      Wrap(spacing: 16, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(target.spirit == target.stamina
                ? '目标：精神、耐力各 ${formatNumber(target.spirit)}'
                : '目标：精神 ${formatNumber(target.spirit)} · 耐力 ${formatNumber(target.stamina)}',
            style: const TextStyle(color: ink, fontSize: 12,
                fontWeight: FontWeight.w600)),
        Text(spiritGap == 0 ? '精神已达标' : '精神还差 ${formatNumber(spiritGap.ceil())}',
            style: TextStyle(color: spiritGap == 0 ? teal : muted, fontSize: 12)),
        Text(staminaGap == 0 ? '耐力已达标' : '耐力还差 ${formatNumber(staminaGap.ceil())}',
            style: TextStyle(color: staminaGap == 0 ? teal : muted, fontSize: 12)),
        if (widget.targetFloor == customGoalFloor)
          TextButton(onPressed: _editCustomTarget, child: const Text('修改目标', style: TextStyle(fontSize: 11))),
      ]),
      Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center,
          children: [
        TextButton.icon(
            onPressed: widget.onTrainingBookStockChanged == null ? null : _editTrainingBookStock,
            icon: const Icon(Icons.edit_outlined, size: 14),
            label: Text(widget.trainingBookStock == null
                ? '现有通本：未填写'
                : '现有通本：${formatNumber(widget.trainingBookStock!)} 本',
                style: const TextStyle(fontSize: 12)),
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap)),
        Text(_weeklyStatus(),
            style: const TextStyle(color: muted, fontSize: 11)),
        TextButton(
            onPressed: widget.weeklyBusy ? null : widget.onRefreshWeekly,
            child: const Text('刷新首领', style: TextStyle(fontSize: 11))),
        TextButton(
            onPressed: () => launchUrl(Uri.parse('https://www.jx3box.com/fb/baizhan?tab=map'),
                mode: LaunchMode.externalApplication),
            child: const Text('魔盒地图', style: TextStyle(fontSize: 11))),
      ]),
      if (target != null && spiritGap == 0 && staminaGap == 0)
        const Padding(padding: EdgeInsets.symmetric(vertical: 6),
            child: Text('已满足精耐目标',
                style: TextStyle(color: teal, fontSize: 13, fontWeight: FontWeight.w600)))
      else if (target != null) ...[
        const Text('达标方案',
            style: TextStyle(color: ink, fontSize: 13, fontWeight: FontWeight.w600)),
        const Text('按目标缺口推算，优先低重达标并减少富余；紫书／本周首领优先与备选方案均为估算。',
            style: TextStyle(color: muted, fontSize: 11)),
        if (widget.trainingBookStock != null)
          const Text('优先库存内提升，再考虑可交易紫书及本周未完成 CD 的首领；通本最高升至 11 重。',
              style: TextStyle(color: muted, fontSize: 11)),
        if (widget.trainingBookStock != null &&
            !_plans.any((p) => p.label == '现有通本提升'))
          const Text('当前库存不足以直接触发精耐提升。',
              style: TextStyle(color: muted, fontSize: 11)),
        const SizedBox(height: 6),
        if (_plans.isEmpty)
          const Text('当前可获取的书和通本不足，暂无可执行的提升方案', style: TextStyle(color: muted, fontSize: 12)),
        for (final plan in _plans) ...[
          const Divider(height: 1, color: line),
          _adviceRow(plan.upgrade, targetPlan: plan),
        ],
      ],
      if (target == null && widget.trainingBookStock != null) ...[
        const Text('库存内提升方案',
            style: TextStyle(color: ink, fontSize: 13, fontWeight: FontWeight.w600)),
        if (_inventoryAdvice != null)
          _adviceRow(_inventoryAdvice!)
        else
          const Text('当前库存不足以直接触发精耐提升。',
              style: TextStyle(color: muted, fontSize: 12)),
      ],
      const Divider(height: 1),
      const SizedBox(height: 8),
      const Text('单项提升建议',
          style: TextStyle(color: ink, fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text((widget.trainingBookStock == null ? '' : '库存可完成的建议优先；') +
              (widget.weeklyCdCompleted
              ? '可交易紫书优先；本周 CD 已完成，蓝书仅在现有通本足够时推荐。'
              : '可交易紫书优先，其次本周上班；未确认排班不计为本周上班。优先计入 3／10／20 项收集奖励；单项收益不可直接相加。'),
          style: const TextStyle(color: muted, fontSize: 11)),
      const SizedBox(height: 6),
      if (suggestions.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: 10),
            child: Text('当前没有可计算的精耐提升目标',
                style: TextStyle(color: muted, fontSize: 13))),
      for (final advice in suggestions.take(visibleLimit)) ...[
        const Divider(height: 1, color: line),
        _adviceRow(advice),
      ],
      if (suggestions.length > visibleLimit)
        Align(alignment: Alignment.centerRight,
            child: TextButton(
                onPressed: () => setState(() => visibleLimit += 10),
                child: Text('显示更多（剩余 ${suggestions.length - visibleLimit} 项）'))),
      if (suggestions.isNotEmpty)
        const Text('技能数不等于实际通本数；12 重及以上的材料消耗暂不估算。',
            style: TextStyle(color: muted, fontSize: 11)),
    ]);
  }

  Widget _adviceRow(UpgradeAdvice advice, {TargetUpgradePlan? targetPlan}) {
    final key = '${targetPlan?.label ?? 'single'}|' +
        advice.steps.map((s) => '${s.skill.id}:${s.target}').join('|');
    final showAll = expanded.contains(key);
    final orderedSteps = [...advice.steps]..sort((a, b) {
      final source = a.sourceTier.compareTo(b.sourceTier);
      return source != 0 ? source :
          (a.target - a.skill.rank).compareTo(b.target - b.skill.rank);
    });
    final steps = showAll ? orderedSteps : orderedSteps.take(3);
    final books = advice.trainingBooks;
    final stock = widget.trainingBookStock;
    final knownBooks = advice.knownTrainingBooks;
    final shortage = stock == null ? 0 : math.max(0, knownBooks - stock);
    final requiredStock = advice.requiredStockBooks;
    final unknownSources = advice.steps.where((s) => !s.skill.tradable &&
        !s.requiresOwnedBooks && !s.boss.onDuty).length;
    final milestones = advice.collectionMilestones;
    final shownMilestones = showAll ? milestones : milestones.take(4).toList();
    final gains = Wrap(spacing: 14, runSpacing: 3, children: [
      Text('精神 +${formatNumber(advice.spirit)}',
          style: const TextStyle(color: teal, fontSize: 13,
              fontWeight: FontWeight.w600)),
      Text('耐力 +${formatNumber(advice.stamina)}',
          style: const TextStyle(color: staminaAccent, fontSize: 13,
              fontWeight: FontWeight.w600)),
    ]);
    final goals = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final goal in advice.goals)
        Text(goal, style: const TextStyle(color: ink, fontSize: 13,
            fontWeight: FontWeight.w600)),
      const SizedBox(height: 4),
      Text('差 ${advice.steps.length} 项技能 · 共升 ${advice.rankSteps} 重'
          '${books == null ? (stock != null && knownBooks > 0 ? ' · 通本 $knownBooks 本（其他材料另计）' : '') : ' · 通本·详解 $books 本'}',
          style: const TextStyle(color: muted, fontSize: 12)),
      if (stock != null)
        Text(advice.requiresOtherMaterials
            ? (shortage > 0 ? '若全用通本还差 $shortage 本 · 其他材料另计' : '其他材料另计，通本不能完成全部升级')
            : shortage > 0 ? '若全用通本还差 $shortage 本' : '库存可完成 · 剩余 ${formatNumber(stock - knownBooks)} 本',
            style: TextStyle(color: advice.requiresOtherMaterials || shortage > 0 ? muted : teal,
                fontSize: 11, fontWeight: FontWeight.w500)),
      if (requiredStock != null && requiredStock > 0)
        Text('必须使用现有通本 $requiredStock 本（无法通过本周蓝书获取）',
            style: const TextStyle(color: teal, fontSize: 11)),
      if (advice.collectionBonus > 0)
        Text('收集额外精耐各 +${formatNumber(advice.collectionBonus)}（已计入总收益）',
            style: const TextStyle(color: teal, fontSize: 12, fontWeight: FontWeight.w500)),
      if (shownMilestones.isNotEmpty)
        Text(shownMilestones.map((m) =>
            '${m.rank} 重及以上 ${m.before}→${m.count} 项 +${formatNumber(m.bonus)}').join('；') +
            (shownMilestones.length < milestones.length ? '；另有 ${milestones.length - shownMilestones.length} 项奖励' : ''),
            style: const TextStyle(color: muted, fontSize: 11)),
      Wrap(spacing: 10, runSpacing: 3, children: [
        if (advice.tradableCount > 0)
          Text('可交易紫书 ${advice.tradableCount} 项',
              style: const TextStyle(color: purple, fontSize: 11)),
        if (advice.weeklyCount > 0)
          Text('本周上班非交易 ${advice.weeklyCount} 项',
              style: const TextStyle(color: teal, fontSize: 11)),
        if (advice.stockOnlyCount > 0)
          Text('库存通本升蓝书 ${advice.stockOnlyCount} 项',
              style: const TextStyle(color: muted, fontSize: 11)),
        if (unknownSources > 0)
          Text('排班未确认 ${unknownSources} 项',
              style: const TextStyle(color: muted, fontSize: 11)),
      ]),
      if (targetPlan != null)
        Text('预计精神 ${formatNumber(targetPlan.resultingSpirit)} · 耐力 ${formatNumber(targetPlan.resultingStamina)}'
            ' · ${targetPlan.reached ? (unknownSources > 0 && (stock == null || !advice.fitsTrainingBooks(stock)) ? '预计达标（待确认排班）' : '双项达标') : '仍未达标'}',
            style: TextStyle(color: targetPlan.reached ? teal : muted, fontSize: 12,
                fontWeight: FontWeight.w500)),
      if (targetPlan != null && !targetPlan.reached)
        Text('目标还差精神 ${formatNumber(math.max(0, targetPlan.target - targetPlan.resultingSpirit).ceil())}'
             ' · 耐力 ${formatNumber(math.max(0, targetPlan.targetStamina - targetPlan.resultingStamina).ceil())}',
            style: const TextStyle(color: muted, fontSize: 11)),
    ]);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        LayoutBuilder(builder: (context, constraints) {
          if (constraints.maxWidth < 530) {
            return Column(crossAxisAlignment: CrossAxisAlignment.start,
                children: [goals, const SizedBox(height: 5), gains]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: goals), const SizedBox(width: 12), gains,
          ]);
        }),
        const SizedBox(height: 6),
        for (final step in steps)
          Padding(padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text.rich(TextSpan(
                style: const TextStyle(color: ink, fontSize: 12),
                children: [
                  TextSpan(text: '${step.boss.name} · '),
                  TextSpan(text: step.skill.name, style: TextStyle(
                      color: step.skill.tradable ? purple : ink,
                      fontWeight: step.skill.tradable ? FontWeight.w600 : FontWeight.w400)),
                  if (step.skill.tradable)
                    const TextSpan(text: ' · 可交易', style: TextStyle(color: purple, fontSize: 11)),
                  if (step.requiresOwnedBooks)
                    TextSpan(text: ' · 库存通本 ${step.trainingBooks} 本',
                        style: const TextStyle(color: teal, fontSize: 11))
                  else if (step.boss.onDuty && !step.skill.tradable)
                    TextSpan(text: ' · 本周 ${step.boss.weeklyFloors!.join('、')} 层',
                        style: const TextStyle(color: teal, fontSize: 11))
                  else if (!step.skill.tradable && step.boss.weeklyFloors == null)
                    const TextSpan(text: ' · 排班未确认', style: TextStyle(color: muted, fontSize: 11)),
                ],
              ))),
              const SizedBox(width: 8),
              Text('${step.skill.rank} → ${step.target} 重'
                  '${stock != null && step.trainingBooks != null ? ' · ${step.trainingBooks} 本' : ''}',
                  style: const TextStyle(color: muted, fontSize: 12)),
            ])),
        if (advice.steps.length > 3 || milestones.length > 4)
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero,
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            onPressed: () => setState(() {
              if (showAll) {
                expanded.remove(key);
              } else {
                expanded.add(key);
              }
            }),
            child: Text(showAll ? '收起详情' : '查看全部 ${advice.steps.length} 项技能及奖励',
                style: const TextStyle(fontSize: 12))),
      ]),
    );
  }
}

class ExistingSkillsPanel extends StatefulWidget {
  const ExistingSkillsPanel(
      {required this.store, required this.character, super.key});
  final SkillStore store;
  final CharacterData character;

  @override
  State<ExistingSkillsPanel> createState() => _ExistingSkillsPanelState();
}

class _ExistingSkillsPanelState extends State<ExistingSkillsPanel> {
  final bossQuery = TextEditingController();
  int maxRank = 0;
  Set<String>? visibleSkillIds;

  @override
  void initState() {
    super.initState();
    bossQuery.addListener(_onBossQueryChanged);
  }

  @override
  void didUpdateWidget(covariant ExistingSkillsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.character.id != widget.character.id) visibleSkillIds = null;
  }

  void _onBossQueryChanged() => setState(() => visibleSkillIds = null);

  @override
  void dispose() {
    bossQuery.removeListener(_onBossQueryChanged);
    bossQuery.dispose();
    super.dispose();
  }

  SkillStore get store => widget.store;
  CharacterData get character => widget.character;

  bool _matches(Skill skill) {
    if (visibleSkillIds case final ids?) return ids.contains(skill.id);
    if (!skillAppliesToGender(skill, character.gender)) return false;
    final level = store.level(character.id, skill.id);
    return maxRank == 0 ? level > 0 : level > 0 && level <= maxRank;
  }

  List<Boss> get visibleBosses {
    return store.bosses
        .where((boss) => boss.skills.any(_matches))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    visibleSkillIds ??= {
      for (final boss in store.bosses)
        if (bossQuery.text.trim().isEmpty ||
            boss.name
                .toLowerCase()
                .contains(bossQuery.text.trim().toLowerCase()))
          for (final skill in boss.skills)
            if (_matches(skill)) skill.id
    };
    final bosses = visibleBosses;
    final filteredSkillCount = bosses.fold<int>(
        0, (count, boss) => count + boss.skills.where(_matches).length);
    return CardShell(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Text('现有技能',
                style: TextStyle(
                    color: ink, fontSize: 15, fontWeight: FontWeight.w800)),
            const Spacer(),
            Text('$filteredSkillCount 个技能',
                style: const TextStyle(color: teal, fontSize: 12)),
          ]),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, constraints) {
            final width = _filterItemWidth(constraints.maxWidth, 2);
            return Wrap(spacing: 10, runSpacing: 10, children: [
              _NameAutocomplete(
                  controller: bossQuery,
                  boss: true,
                  names: store.bosses.map((boss) => boss.name).toList(),
                  width: width,
                  hint: '全部首领',
                  compactHint: '首领'),
              _FilterDropdown<int>(
                  value: maxRank,
                  values: [
                    0,
                    ...List.generate(store.maxSkillRank,
                        (index) => store.maxSkillRank - index)
                  ],
                  itemLabel: (value) => value == 0 ? '全部重数' : '$value 重及以下',
                  compactLabel: (value) => value == 0 ? '重数' : '$value 重以下',
                  width: width,
                  onChanged: (value) => setState(() {
                        maxRank = value ?? maxRank;
                        visibleSkillIds = null;
                      }))
            ]);
          }),
          const SizedBox(height: 6),
          _FilterActions(
            onApply: () => setState(() => visibleSkillIds = null),
            onReset: () => setState(() {
              maxRank = 0; bossQuery.clear(); visibleSkillIds = null;
            })),
          const Text('点击技能可修改当前角色的重数。',
              style: TextStyle(color: muted, fontSize: 11)),
          const SizedBox(height: 4),
          if (bosses.isEmpty)
            const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text('没有符合筛选条件的技能',
                    style: TextStyle(color: muted, fontSize: 12)))
          else ...[
            const SizedBox(height: 10),
            Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                color: softSurface,
                child: const Row(children: [
                  Expanded(
                      flex: 3,
                      child: Text('首领',
                          style: TextStyle(
                              color: muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700))),
                  Expanded(
                      flex: 5,
                      child: Text('技能',
                          style: TextStyle(
                              color: muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700))),
                  SizedBox(
                      width: 58,
                      child: Text('重数',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: muted,
                              fontSize: 11,
                              fontWeight: FontWeight.w700)))
                ])),
            for (final boss in bosses)
              for (final entry
                  in boss.skills.where(_matches).toList().asMap().entries)
                InkWell(
                    onTap: () async {
                      await showSkillDialog(context, store, entry.value);
                      if (mounted) setState(() {});
                    },
                    child: Container(
                        constraints: const BoxConstraints(minHeight: 40),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: const BoxDecoration(
                            border: Border(top: BorderSide(color: line))),
                        child: Row(children: [
                          Expanded(
                              flex: 3,
                              child: _CatalogName(
                                  entry.key == 0
                                      ? bossNameForGender(
                                          boss, character.gender)
                                      : '',
                                  boss: true,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: ink,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700))),
                          Expanded(
                              flex: 5,
                              child: _CatalogName(
                                  skillNameForGender(
                                      entry.value, character.gender),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      color:
                                          entry.value.tradable ? purple : ink,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500))),
                          SizedBox(
                              width: 58,
                              child: Text(
                                  '${store.level(character.id, entry.value.id)} 重',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      color: ink,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700)))
                        ])))
          ]
        ]));
  }
}

class HomeBookNeeds extends StatelessWidget {
  const HomeBookNeeds(
      {required this.store,
      required this.character,
      this.height = 120,
      this.flat = false,
      super.key});
  final SkillStore store;
  final CharacterData character;
  final double height;
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final needs = store.bookNeeds(character.id);
    if (flat) {
      return SizedBox(height: height, width: double.infinity,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Column(mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Tooltip(
                message: '0–8重直接升9重：1本；9升10重：2本；10升11重：5本。',
                child: Text('通本需求 · 至${trainingBookTargetRank}重',
                    style: TextStyle(color: muted, fontSize: 12))),
              const SizedBox(height: 3),
              Flexible(child: FittedBox(fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text('${formatNumber(needs)} 本',
                      style: const TextStyle(color: ink, fontSize: 20,
                          fontWeight: FontWeight.w600)))),
              const Text(trainingBookName, maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: muted, fontSize: 11)),
            ])));
    }
    return SizedBox(
        width: double.infinity,
        height: height,
        child: CardShell(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Tooltip(
                      message: '0–8重直接升9重：1本；9升10重：2本；10升11重：5本。'
                          '此处显示升至11重的剩余总量。',
                      child: Text('通本需求 · 至${trainingBookTargetRank}重',
                          style: TextStyle(
                              color: muted, fontSize: 12, height: 1.15))),
                  const SizedBox(height: 4),
                  const Text(trainingBookName,
                      style: TextStyle(
                          color: ink, fontSize: 12, height: 1.15)),
                  const SizedBox(height: 6),
                  Flexible(
                      child: FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: Text('${formatNumber(needs)} 本',
                              style: const TextStyle(
                                  color: ink,
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600))))
                ])));
  }
}

Widget? _characterFilterAvatar(Iterable<CharacterData> characters, String id) {
  final character = characters.where((item) => item.id == id).firstOrNull;
  return character == null
      ? null
      : MindAvatar(character: character, radius: 10, showCompletion: false);
}

/// Use the verified school color for monochrome school SVGs.
Widget _schoolColoredVector({
  required String url,
  required int color,
  required double size,
  required Widget fallback,
  Key? key,
}) => SizedBox(
    key: key,
    width: size,
    height: size,
    child: SvgPicture.network(url,
        width: size,
        height: size,
        fit: BoxFit.contain,
        colorFilter: ColorFilter.mode(Color(color), BlendMode.srcIn),
        placeholderBuilder: (_) => fallback,
        errorBuilder: (context, error, stackTrace) => fallback));

Widget? _mindFilterIcon(String mind) {
  final asset = mindIconAssets[normalizeMind(mind)];
  if (asset == null) return null;
  return ClipOval(
      child: Image.asset(asset,
          key: ValueKey('mind-filter-icon-$mind'),
          width: 22,
          height: 22,
          fit: BoxFit.cover));
}

Widget? _schoolIcon(String school, double size, {Key? key}) {
  final normalized = normalizeSchool(school);
  final spec = schoolIconSpecs[normalized];
  if (spec == null) return null;
  return _schoolColoredVector(
      key: key,
      url: spec.url,
      color: spec.color,
      size: size,
      fallback: Center(
          child: Text(normalized.characters.first,
              style: TextStyle(
                  color: Color(spec.color),
                  fontSize: size * .64,
                  fontWeight: FontWeight.w700))));
}

Widget? _schoolFilterIcon(String school) =>
    _schoolIcon(school, 22, key: ValueKey('school-filter-icon-$school'));

class MindAvatar extends StatelessWidget {
  const MindAvatar(
      {required this.character,
      this.radius = 19,
      this.showCompletion = true,
      super.key});
  final CharacterData character;
  final double radius;
  final bool showCompletion;

  @override
  Widget build(BuildContext context) {
    final asset = mindIconAssets[normalizeMind(character.mind)];
    final size = radius * 2;
    return SizedBox(
        width: size,
        height: size,
        child: Stack(clipBehavior: Clip.none, children: [
          ClipOval(
              child: Container(
                  width: size,
                  height: size,
                  color: const Color(0xffe5ece8),
                  child: asset == null
                      ? Center(
                          child: Text(
                              character.name.isEmpty
                                  ? '角'
                                  : character.name.characters.first,
                              style: const TextStyle(
                                  color: teal, fontWeight: FontWeight.w800)))
                      : Image.asset(asset,
                          width: size, height: size, fit: BoxFit.cover))),
          if (showCompletion && character.weeklyCompleted)
            Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                    width: radius * .9,
                    height: radius * .9,
                    decoration: BoxDecoration(
                        color: teal,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 1.5)),
                    child: Icon(Icons.check,
                        color: Colors.white, size: radius * .62)))
        ]));
  }
}

class CharacterSwitcher extends StatefulWidget {
  const CharacterSwitcher(
      {required this.store, this.onSelected, this.characters, super.key});
  final SkillStore store;
  final ValueChanged<String>? onSelected;
  final List<CharacterData>? characters;

  @override
  State<CharacterSwitcher> createState() => _CharacterSwitcherState();
}

class _CharacterSwitcherState extends State<CharacterSwitcher> {
  static const double _itemGap = 8;
  final ScrollController _controller = ScrollController();
  String? _lastScrollTarget;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final delta =
        event.scrollDelta.dx != 0 ? event.scrollDelta.dx : event.scrollDelta.dy;
    if (delta == 0) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final position = _controller.position;
      _controller.jumpTo((_controller.offset + delta)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble());
    });
  }

  double _characterWidth(BuildContext context, CharacterData character) {
    final minds = schoolMindPositions[character.school];
    final characterLabel =
        minds?.length == 1 ? character.school : character.mind;
    final subtitle = '$characterLabel · ${character.swapPoints}';
    return math.max(
        128.0,
        math.max(
                _singleLineTextWidth(context, character.name,
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                _singleLineTextWidth(
                    context, subtitle, const TextStyle(fontSize: 11))) +
            52);
  }

  void _ensureSelectedCharacterVisible(
      BuildContext context, List<CharacterData> characters) {
    final selectedId = widget.store.selectedCharacterId;
    final selectedIndex =
        characters.indexWhere((character) => character.id == selectedId);
    if (selectedId.isEmpty || selectedIndex < 0) {
      return;
    }
    final target = '$selectedId|${characters.map((item) => item.id).join(',')}';
    if (_lastScrollTarget == target) return;
    _lastScrollTarget = target;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients || _lastScrollTarget != target) {
        return;
      }
      var targetStart = 0.0;
      for (var index = 0; index < selectedIndex; index++) {
        targetStart += _characterWidth(context, characters[index]) + _itemGap;
      }
      final targetEnd =
          targetStart + _characterWidth(context, characters[selectedIndex]);
      final position = _controller.position;
      final viewportStart = position.pixels;
      final viewportEnd = viewportStart + position.viewportDimension;
      if (targetStart >= viewportStart && targetEnd <= viewportEnd) return;
      // Reveal an offscreen card with the smallest necessary movement.
      final offset = targetStart < viewportStart
          ? targetStart
          : targetEnd - position.viewportDimension;
      _controller.jumpTo(offset
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble());
    });
  }

  @override
  Widget build(BuildContext context) {
    final visibleCharacters =
        widget.characters ?? widget.store.activeCharacters;
    if (visibleCharacters.isEmpty) {
      _lastScrollTarget = null;
      return const SizedBox.shrink();
    }
    _ensureSelectedCharacterVisible(context, visibleCharacters);
    return Listener(
        onPointerSignal: _handlePointerSignal,
        child: DecoratedBox(
          decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: line))),
          child: SizedBox(
            height: 54,
            child: ListView.separated(
                controller: _controller,
                scrollDirection: Axis.horizontal,
                itemCount: visibleCharacters.length,
                separatorBuilder: (_, __) => const SizedBox(width: _itemGap),
                itemBuilder: (context, index) {
                  final character = visibleCharacters[index];
                  final active =
                      character.id == widget.store.selectedCharacterId;
                  final minds = schoolMindPositions[character.school];
                  final characterLabel =
                      minds?.length == 1 ? character.school : character.mind;
                  final subtitle = '$characterLabel · ${character.swapPoints}';
                  final characterWidth = _characterWidth(context, character);
                  return Semantics(
                    selected: active,
                    button: true,
                    child: InkWell(
                      splashFactory: NoSplash.splashFactory,
                      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                      onTap: () {
                        // A click inside this list must preserve its scroll position.
                        _lastScrollTarget =
                            '${character.id}|${visibleCharacters.map((item) => item.id).join(',')}';
                        widget.store.selectCharacter(character.id);
                        widget.onSelected?.call(character.id);
                      },
                      onDoubleTap: () => showCharacterDialog(
                          context, widget.store, character: character),
                      child: Container(
                          key: ValueKey('character-switcher-item-${character.id}'),
                          width: characterWidth,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                          decoration: BoxDecoration(
                              border: Border(bottom: BorderSide(
                                  color: active ? teal : Colors.transparent,
                                  width: 2))),
                          child: Row(children: [
                            MindAvatar(character: character, radius: 14),
                            const SizedBox(width: 8),
                            Expanded(
                                child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                  Text(character.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          color: active ? teal : ink,
                                          fontSize: 13,
                                          fontWeight: active
                                              ? FontWeight.w600
                                              : FontWeight.w500)),
                                  const SizedBox(height: 2),
                                  Text(subtitle,
                                      maxLines: 1,
                                      style: const TextStyle(
                                          color: muted, fontSize: 11))
                                ]))
                          ]))));
                }))));
  }
}

class CharacterManagementPage extends StatelessWidget {
  const CharacterManagementPage({required this.store, super.key});
  final SkillStore store;

  @override
  Widget build(BuildContext context) => PageBody(
      title: '角色列表',
      action: Row(mainAxisSize: MainAxisSize.min, children: [
        TextButton.icon(
            onPressed: () => store.setPage(4),
            icon: const Icon(Icons.arrow_back, size: 16),
            label: const Text('设置')),
        const SizedBox(width: 8),
        FilledButton.icon(
            onPressed: () => showCharacterDialog(context, store),
            icon: const Icon(Icons.add, size: 17),
            label: const Text('添加角色'))
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
              child: Text('拖动左侧把手调整显示顺序',
                  style: TextStyle(color: muted, fontSize: 12))),
          Text('${store.characters.length} 个角色',
              style: const TextStyle(color: teal, fontWeight: FontWeight.w700))
        ]),
        const SizedBox(height: 4),
        const Text(collectionBonusEstimateMessage,
            style: TextStyle(color: muted, fontSize: 11)),
        const SizedBox(height: 12),
        if (store.characters.isEmpty)
          const CardShell(
              child: Text('暂无角色，请先添加角色。',
                  style: TextStyle(color: muted)))
        else
          for (final character in store.characters)
            Padding(
                key: ValueKey('character-row-${character.id}'),
                padding: const EdgeInsets.only(bottom: 8),
                child: _CharacterManagementRow(
                    store: store, character: character))
      ]));
}

class _CharacterManagementRow extends StatelessWidget {
  const _CharacterManagementRow({required this.store, required this.character});
  final SkillStore store;
  final CharacterData character;

  Widget _dragFeedback() => Material(
      color: Colors.transparent,
      child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          constraints: const BoxConstraints(maxWidth: 260),
          decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: teal),
              borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.drag_indicator, color: teal, size: 18),
            const SizedBox(width: 6),
            Flexible(
                child: Text(character.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: ink, fontWeight: FontWeight.w700)))
          ])));

  Widget _handle() => Tooltip(
      message: '按住此处拖动调整顺序',
      child: Draggable<String>(
          data: character.id,
          rootOverlay: true,
          feedback: _dragFeedback(),
          childWhenDragging: const Icon(Icons.drag_indicator, color: teal),
          child: const Icon(Icons.drag_indicator, color: muted)));

  Widget _identity({required bool compact}) {
    final details =
        '${character.school} · ${character.mind} · ${character.position} · 换将点 ${character.swapPoints}';
    final compactDetails =
        '${character.mind} · ${character.position} · 换将点 ${character.swapPoints}';
    return Row(children: [
      SizedBox(width: 24, height: 36, child: Center(child: _handle())),
      const SizedBox(width: 7),
      MindAvatar(character: character, radius: compact ? 15 : 18),
      const SizedBox(width: 9),
      Expanded(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
            Text(character.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: character.archived ? muted : ink)),
            const SizedBox(height: 3),
            Tooltip(
                message: details,
                child: Text(compact ? compactDetails : details,
                    maxLines: compact ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: muted, fontSize: 11)))
          ]))
    ]);
  }

  Widget _metrics({required bool compact}) {
    final levels = character.levels.values;
    final progress = levels.isEmpty
        ? 0.0
        : (levels.fold<int>(0, (sum, value) => sum + value) /
                (levels.length * store.maxSkillRank))
            .clamp(0.0, 1.0)
            .toDouble();
    final spirit = StatPill(
        label: '精神 ${formatNumber(store.stat(character.id, true))}');
    final stamina = StatPill(
        label: '耐力 ${formatNumber(store.stat(character.id, false))}');
    final progressBar = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${(progress * 100).round()}% 技能重数进度',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: muted, fontSize: 11)),
          const SizedBox(height: 4),
          ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: line,
                  color: character.archived ? muted : teal))
        ]);
    if (compact) {
      Widget compactStat(String label, String value) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          decoration: BoxDecoration(
              color: softSurface, borderRadius: BorderRadius.circular(7)),
          child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('$label $value',
                  style: const TextStyle(
                      color: muted, fontSize: 11, fontWeight: FontWeight.w700))));
      return Row(children: [
        Expanded(child: compactStat('精神',
            formatNumber(store.stat(character.id, true)))),
        const SizedBox(width: 6),
        Expanded(child: compactStat('耐力',
            formatNumber(store.stat(character.id, false)))),
        const SizedBox(width: 6),
        Expanded(
            child: Tooltip(
                message: '技能重数进度',
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('进度 ${(progress * 100).round()}%',
                              style: const TextStyle(color: muted, fontSize: 11))),
                      const SizedBox(height: 4),
                      ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                              value: progress,
                              minHeight: 4,
                              backgroundColor: line,
                              color: character.archived ? muted : teal))
                    ])))
      ]);
    }
    return Wrap(
        spacing: 7,
        runSpacing: 5,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          spirit,
          stamina,
          SizedBox(width: 116, child: progressBar)
        ]);
  }

  Widget _actions(BuildContext context) {
    final style = IconButton.styleFrom(
        minimumSize: const Size.square(36),
        maximumSize: const Size.square(36),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
          tooltip: '首领技能',
          style: style,
          onPressed: character.archived
              ? null
              : () => store.openSkillPage(3, character.id, maxRank: 0),
          icon: const Icon(Icons.account_tree_outlined, size: 19),
          color: teal),
      IconButton(
          tooltip: '编辑角色',
          style: style,
          onPressed: () =>
              showCharacterDialog(context, store, character: character),
          icon: const Icon(Icons.edit_outlined, size: 19),
          color: teal),
      IconButton(
          tooltip: character.archived ? '已禁用，点击启用' : '已启用，点击禁用',
          style: style,
          onPressed: () =>
              store.setCharacterArchived(character, !character.archived),
          icon: Icon(character.archived
              ? Icons.toggle_off_rounded
              : Icons.toggle_on_rounded),
          color: character.archived ? muted : teal)
    ]);
  }

  @override
  Widget build(BuildContext context) => DragTarget<String>(
      onWillAcceptWithDetails: (details) {
        final dragged = store.characters
            .where((item) => item.id == details.data)
            .firstOrNull;
        return dragged != null &&
            dragged.id != character.id &&
            dragged.archived == character.archived;
      },
      onAcceptWithDetails: (details) =>
          store.reorderCharacter(details.data, character.id),
      builder: (context, candidates, rejected) => LongPressDraggable<String>(
          data: character.id,
          delay: const Duration(milliseconds: 300),
          rootOverlay: true,
          feedback: _dragFeedback(),
          child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                  color: candidates.isNotEmpty
                      ? selectedSurface
                      : character.archived
                          ? softSurface
                          : Colors.white,
                  border: Border.all(
                      color: candidates.isNotEmpty ? teal : line),
                  borderRadius: BorderRadius.circular(10)),
              child: LayoutBuilder(builder: (context, constraints) {
                final compact = constraints.maxWidth < 680;
                final actions = _actions(context);
                if (compact) {
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(children: [
                          Expanded(child: _identity(compact: true)),
                          const SizedBox(width: 4),
                          actions
                        ]),
                        const SizedBox(height: 6),
                        _metrics(compact: true)
                      ]);
                }
                return Row(children: [
                  Expanded(flex: 5, child: _identity(compact: false)),
                  const SizedBox(width: 10),
                  Expanded(flex: 6, child: _metrics(compact: false)),
                  const SizedBox(width: 10),
                  actions
                ]);
              }))));
}

class CharacterPage extends StatelessWidget {
  const CharacterPage({required this.store, super.key});
  final SkillStore store;

  @override
  Widget build(BuildContext context) {
    final characters = store.activeCharacters;
    if (characters.isEmpty) {
      return PageBody(
          title: '角色',
          child: const CardShell(
              child: Text('暂无角色，请前往设置中的角色管理新增角色。',
                  style: TextStyle(color: muted))));
    }
    final selectedIndex = characters
        .indexWhere((item) => item.id == store.selectedCharacterId)
        .clamp(0, characters.length - 1);
    final selected = characters[selectedIndex];
    return Column(children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(28, 22, 28, 12),
          child: Row(children: [
            const Expanded(
                child: Text('角色',
                    style: TextStyle(
                        color: ink,
                        fontSize: 23,
                        fontWeight: FontWeight.w700))),
            Text('${selectedIndex + 1} / ${characters.length}',
                style:
                    const TextStyle(color: teal, fontWeight: FontWeight.w600)),
            const SizedBox(width: 10),
            TextButton.icon(
                onPressed: () => store.setPage(5),
                icon: const Icon(Icons.arrow_back, size: 16),
                label: const Text('角色列表'))
          ])),
      SizedBox(
          height: 92,
          child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              scrollDirection: Axis.horizontal,
              itemCount: characters.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final character = characters[index];
                final active = character.id == selected.id;
                return InkWell(
                    onTap: () => store.selectCharacter(character.id),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                        width: 156,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                            color: active
                                ? selectedSurface
                                : Colors.white,
                            border: Border.all(color: active ? const Color(0xffb7d7cc) : line),
                            borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          MindAvatar(character: character),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                Text(character.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: active ? teal : ink,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 3),
                                Text(
                                    '${character.mind} · ${character.position}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: muted, fontSize: 10))
                              ]))
                        ])));
              })),
      Expanded(
          child: OverviewPage(
              store: store, character: selected, onlyBossSkills: true))
    ]);
  }
}

class OverviewPage extends StatelessWidget {
  const OverviewPage(
      {required this.store,
      this.character,
      this.onlyBossSkills = false,
      super.key});
  final SkillStore store;
  final CharacterData? character;
  final bool onlyBossSkills;
  @override
  Widget build(BuildContext context) {
    final current = character ?? store.selectedCharacter;
    if (current == null) return const SizedBox.shrink();
    final skillCount = current.levels.values.where((value) => value > 0).length;
    final maxed = current.levels.values
        .where((value) => value >= store.maxSkillRank).length;
    final compact = MediaQuery.sizeOf(context).width < 760;
    if (onlyBossSkills) {
      return PageBody(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardShell(
            child: Row(children: [
          MindAvatar(character: current, radius: 24),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(current.name,
                    style: const TextStyle(
                        color: ink, fontSize: 18, fontWeight: FontWeight.w800)),
                const SizedBox(height: 3),
                Text(
                    '${current.gender} · ${current.school} · ${current.mind} · ${current.position}',
                    style: const TextStyle(color: muted, fontSize: 12))
              ]))
        ])),
        const SizedBox(height: 18),
        const Text('首领技能重数',
            style: TextStyle(
                color: ink, fontSize: 16, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        _bossTable(current)
      ]));
    }
    return PageBody(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      LayoutBuilder(builder: (context, constraints) {
        final cards = [
          MetricCard(
              width: double.infinity,
              label: '精神值',
              value: formatNumber(store.stat(current.id, true)),
              accent: teal,
              icon: Icons.bolt),
          MetricCard(
              width: double.infinity,
              label: '耐力值',
              value: formatNumber(store.stat(current.id, false)),
              accent: staminaAccent,
              icon: Icons.shield_outlined),
          MetricCard(
              width: double.infinity,
              label: '已录入技能',
              value: '$skillCount / ${current.levels.length}',
              accent: gold,
              icon: Icons.menu_book_outlined),
          MetricCard(
              width: double.infinity,
              label: '满重技能',
              value: '$maxed',
              accent: purple,
              icon: Icons.workspace_premium_outlined)
        ];
        return _equalCardRow(cards, constraints.maxWidth);
      }),
      const Text(collectionBonusEstimateMessage,
          style: TextStyle(color: muted, fontSize: 11)),
      const SizedBox(height: 22),
      compact
          ? Column(children: [
              _characterCard(context, current),
              const SizedBox(height: 18),
              HomeBookNeeds(store: store, character: current)
            ])
          : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 5, child: _characterCard(context, current)),
              const SizedBox(width: 18),
              Expanded(
                  flex: 4,
                  child: HomeBookNeeds(store: store, character: current))
            ]),
      const SizedBox(height: 22),
      PageBody(title: '首领完成度', child: _bossTable(current))
    ]));
  }

  Widget _characterCard(BuildContext context, CharacterData character) =>
      CardShell(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          MindAvatar(character: character, radius: 24),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(character.name,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w800, color: ink)),
                Text(
                    '${character.gender} · ${character.school} · ${character.mind} · ${character.position}',
                    style: const TextStyle(color: muted, fontSize: 12))
              ])),
        ]),
        const SizedBox(height: 24),
        Wrap(spacing: 28, runSpacing: 14, children: [
          InfoItem(
              label: '公式基础精神',
              value: formatNumber(store.computedBaseStat(character.id, true))),
          InfoItem(
              label: '公式基础耐力',
              value: formatNumber(store.computedBaseStat(character.id, false))),
          InfoItem(
              label: '未学技能',
              value: '${character.levels.values.where((v) => v == 0).length}')
        ])
      ]));
  Widget _bossTable(CharacterData character) => CardShell(
      padding: EdgeInsets.zero,
      child: Column(children: [
        Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            color: softSurface,
            child: const Row(children: [
              Expanded(
                  flex: 3,
                  child: Text('首领',
                      style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700))),
              Expanded(
                  child: Text('完成重数',
                      style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700))),
              Expanded(
                  child: Text('精神提升',
                      style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700))),
              Expanded(
                  child: Text('耐力提升',
                      style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)))
            ])),
        ...store.bosses.map((boss) {
          final rank = store.rankFor(character.id, boss);
          final multiplier = store._multiplier(rank);
          return Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
              decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: line))),
              child: Row(children: [
                Expanded(
                    flex: 3,
                    child: _CatalogName(bossNameForGender(boss, character.gender),
                        boss: true,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, color: ink))),
                Expanded(child: RankBadge(rank: rank)),
                Expanded(
                    child: Text(
                        '+${formatNumber(bossStatForGender(boss, character.gender, true) * multiplier)}',
                        style: const TextStyle(
                            color: teal, fontWeight: FontWeight.w700))),
                Expanded(
                    child: Text(
                        '+${formatNumber(bossStatForGender(boss, character.gender, false) * multiplier)}',
                        style: const TextStyle(
                            color: Color(0xff69a991),
                            fontWeight: FontWeight.w700)))
              ]));
        })
      ]));
}

class SkillMatrix extends StatefulWidget {
  const SkillMatrix(
      {required this.store,
      required this.skillNames,
      this.accent = ink,
      this.characters,
      this.onDeleteSkill,
      this.horizontalController,
      this.viewportWidth,
      this.contentWidth,
      super.key});
  final SkillStore store;
  final List<String> skillNames;
  final Color accent;
  final List<CharacterData>? characters;
  final ValueChanged<String>? onDeleteSkill;
  final ScrollController? horizontalController;
  final double? viewportWidth;
  final double? contentWidth;

  @override
  State<SkillMatrix> createState() => _SkillMatrixState();
}

class _SkillMatrixState extends State<SkillMatrix> {
  final _internalHorizontalController = ScrollController();

  ScrollController get horizontalController =>
      widget.horizontalController ?? _internalHorizontalController;

  @override
  void dispose() {
    if (widget.horizontalController == null) {
      _internalHorizontalController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final characters = widget.characters ?? store.activeCharacters;
    if (widget.skillNames.isEmpty) {
      return CardShell(
          child: const Text('暂无技能记录', style: TextStyle(color: muted)));
    }
    return LayoutBuilder(builder: (context, constraints) {
      final layoutWidth = widget.viewportWidth ?? constraints.maxWidth;
      final skillColumnWidth = layoutWidth < 600 ? 142.0 : 184.0;
      final characterColumnWidth = layoutWidth < 600 ? 88.0 : 104.0;
      final visibleCharacterWidth =
          math.max(0.0, layoutWidth - skillColumnWidth);
      final characterTableWidth = math.max(
          visibleCharacterWidth, characters.length * characterColumnWidth);
      final tableWidth = math.max(
          widget.contentWidth ?? 0.0, skillColumnWidth + characterTableWidth);
      final headerHeight = layoutWidth < 600 ? 42.0 : 46.0;
      final rowHeight = layoutWidth < 600 ? 46.0 : 50.0;
      final skillContentHeight = widget.skillNames.length * rowHeight;
      final matrixHeight = headerHeight + skillContentHeight;

      String displaySkillLabel(String name) {
        final skill = store.findSkill(name);
        if (skill == null) return name;
        return characters.length == 1
            ? skillNameForGender(skill, characters.single.gender)
            : managementSkillName(skill);
      }

      Widget skillCell(String label,
              {bool header = false, String? skillName}) =>
          _SkillMatrixCell(
              width: skillColumnWidth,
              height: header ? headerHeight : rowHeight,
              header: header,
              alignment: Alignment.centerLeft,
              child: Row(children: [
                Expanded(
                    child: _CatalogName(label,
                        enabled: !header,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: header ? muted : widget.accent,
                            fontSize: header ? 12 : 13,
                            fontWeight:
                                header ? FontWeight.w700 : FontWeight.w600))),
                if (!header &&
                    skillName != null &&
                    widget.onDeleteSkill != null)
                  Tooltip(
                      message: '移除重要技能',
                      child: Material(
                          color: const Color(0xfffff3f1),
                          borderRadius: BorderRadius.circular(7),
                          child: InkWell(
                              onTap: () => widget.onDeleteSkill!(skillName),
                              borderRadius: BorderRadius.circular(7),
                              child: Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(7),
                                      border: Border.all(
                                          color: const Color(0xffedc9c3))),
                                  child: const Icon(Icons.remove_circle_outline,
                                      size: 17, color: Colors.redAccent)))))
              ]));

      Widget characterHeader(CharacterData character) => _SkillMatrixCell(
          width: characterColumnWidth,
          height: headerHeight,
          header: true,
          alignment: Alignment.center,
          child: Text(character.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: muted, fontSize: 12, fontWeight: FontWeight.w700)));

      final headerCharacters =
          Row(children: characters.map(characterHeader).toList());
      final skillRows = Column(
          children: widget.skillNames
              .map(
                  (name) => skillCell(displaySkillLabel(name), skillName: name))
              .toList());
      final characterRows = Column(
          children: widget.skillNames
              .map((skillName) => Row(
                  children: characters
                      .map((character) => _SkillMatrixCell(
                          width: characterColumnWidth,
                          height: rowHeight,
                          alignment: Alignment.center,
                          child: SizedBox.expand(
                              child: Tooltip(
                                  message: '点击重数修改，或用右侧箭头调整',
                                  child: InkWell(
                                      onTap: () => showSkillRankDialog(
                                          context, store, character, skillName,
                                          displayName:
                                              displaySkillLabel(skillName)),
                                      child: Row(children: [
                                        Expanded(
                                            child: Center(
                                                child: RankBadge(
                                                    rank:
                                                        store.skillLevelForName(
                                                            character.id,
                                                            skillName),
                                                    plain: true))),
                                        Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              _RankStepButton(
                                                  icon: Icons.keyboard_arrow_up,
                                                  tooltip: '增加一重',
                                                  onPressed: store
                                                              .skillLevelForName(
                                                                  character.id,
                                                                  skillName) <
                                                          store.maxSkillRank
                                                      ? () => store
                                                          .setLevelForSkillName(
                                                              character.id,
                                                              skillName,
                                                              store.skillLevelForName(
                                                                      character
                                                                          .id,
                                                                      skillName) +
                                                                  1)
                                                      : null),
                                              _RankStepButton(
                                                  icon:
                                                      Icons.keyboard_arrow_down,
                                                  tooltip: '减少一重',
                                                  onPressed: store
                                                              .skillLevelForName(
                                                                  character.id,
                                                                  skillName) >
                                                          0
                                                      ? () => store
                                                          .setLevelForSkillName(
                                                              character.id,
                                                              skillName,
                                                              store.skillLevelForName(
                                                                      character
                                                                          .id,
                                                                      skillName) -
                                                                  1)
                                                      : null)
                                            ])
                                      ]))))))
                      .toList()))
              .toList());

      return SizedBox(
          width: tableWidth,
          child: CardShell(
              padding: EdgeInsets.zero,
              child: SizedBox(
                  width: tableWidth,
                  height: matrixHeight,
                  child: AnimatedBuilder(
                      animation: horizontalController,
                      builder: (context, child) {
                        final horizontalOffset = horizontalController.hasClients
                            ? horizontalController.offset
                            : 0.0;
                        return Stack(clipBehavior: Clip.hardEdge, children: [
                          // The right side is the actual horizontally
                          // moving table content.
                          Positioned(
                              left: skillColumnWidth,
                              top: 0,
                              width: characterTableWidth,
                              height: headerHeight,
                              child: SizedBox(
                                  width: characterTableWidth,
                                  child: headerCharacters)),
                          Positioned(
                              left: skillColumnWidth,
                              top: headerHeight,
                              width: characterTableWidth,
                              height: skillContentHeight,
                              child: SizedBox(
                                  width: characterTableWidth,
                                  child: characterRows)),
                          // Translate the left column back by the
                          // outer horizontal offset so it stays pinned
                          // while the right side scrolls underneath it.
                          Positioned(
                              left: horizontalOffset,
                              top: 0,
                              width: skillColumnWidth,
                              height: headerHeight,
                              child: skillCell('技能名称', header: true)),
                          Positioned(
                              left: horizontalOffset,
                              top: headerHeight,
                              width: skillColumnWidth,
                              height: skillContentHeight,
                              child: SizedBox(
                                  width: skillColumnWidth,
                                  height: skillContentHeight,
                                  child: skillRows))
                        ]);
                      }))));
    });
  }
}

class _SkillMatrixCell extends StatelessWidget {
  const _SkillMatrixCell(
      {required this.width,
      required this.height,
      required this.child,
      required this.alignment,
      this.header = false});
  final double width;
  final double height;
  final Widget child;
  final Alignment alignment;
  final bool header;

  @override
  Widget build(BuildContext context) => Container(
      width: width,
      height: height,
      alignment: alignment,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
          color: header ? softSurface : Colors.white,
          border: const Border(
              right: BorderSide(color: gridLine), bottom: BorderSide(color: line))),
      child: child);
}

class SkillSummaryFilters extends StatefulWidget {
  const SkillSummaryFilters(
      {required this.store,
      required this.pageId,
      required this.skillNames,
      required this.accent,
      this.onDeleteSkill,
      this.onAddSkill,
      super.key});
  final SkillStore store;
  final int pageId;
  final List<String> skillNames;
  final Color accent;
  final ValueChanged<String>? onDeleteSkill;
  final VoidCallback? onAddSkill;

  @override
  State<SkillSummaryFilters> createState() => _SkillSummaryFiltersState();
}

class _SkillSummaryFiltersState extends State<SkillSummaryFilters> {
  final _entries = FilterSnapshot<(String, String)>();
  final skillQuery = TextEditingController();
  final horizontalController = ScrollController();
  final _rootKey = GlobalKey();
  final _matrixKey = GlobalKey();
  String characterId = 'all';
  int maxRank = 0;
  bool onlyIncomplete = false;
  ScrollController? _verticalController;
  double _rootInitialTop = 0;
  double _matrixStart = double.infinity;
  double _matrixHeight = 0;

  @override
  void initState() {
    super.initState();
    final saved = widget.store.skillPageFilters[widget.pageId];
    characterId =
        widget.store.pendingSkillPageCharacterId ?? saved?.characterId ?? 'all';
    maxRank = widget.store.pendingSkillPageMaxRank ?? saved?.maxRank ?? 0;
    skillQuery.text = saved?.query ?? '';
    skillQuery.addListener(_onSkillQueryChanged);
    widget.store.pendingSkillPageCharacterId = null;
    widget.store.pendingSkillPageMaxRank = null;
  }

  void _onSkillQueryChanged() => setState(() {
        widget.store.skillPageResults.remove(widget.pageId);
      });

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = _PageVerticalScrollScope.maybeOf(context)?.controller;
    if (controller == _verticalController) return;
    _verticalController?.removeListener(_scheduleMatrixMeasurement);
    _verticalController = controller;
    _verticalController?.addListener(_scheduleMatrixMeasurement);
    _scheduleMatrixMeasurement();
  }

  void _scheduleMatrixMeasurement() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final root = _rootKey.currentContext?.findRenderObject() as RenderBox?;
      final matrix =
          _matrixKey.currentContext?.findRenderObject() as RenderBox?;
      if (root == null || matrix == null || !root.hasSize || !matrix.hasSize) {
        return;
      }
      final rootTop = root.localToGlobal(Offset.zero).dy;
      final matrixTop = matrix.localToGlobal(Offset.zero).dy;
      final nextStart = matrixTop - rootTop;
      final nextHeight = matrix.size.height;
      final scrollOffset = _verticalController?.hasClients == true
          ? _verticalController!.offset
          : 0.0;
      final nextRootInitialTop = rootTop + scrollOffset;
      if ((_rootInitialTop - nextRootInitialTop).abs() > .5 ||
          (_matrixStart - nextStart).abs() > .5 ||
          (_matrixHeight - nextHeight).abs() > .5) {
        setState(() {
          _rootInitialTop = nextRootInitialTop;
          _matrixStart = nextStart;
          _matrixHeight = nextHeight;
        });
      }
    });
  }

  @override
  void dispose() {
    if (!widget.store.discardSkillFiltersOnDispose.remove(widget.pageId)) {
      widget.store.skillPageFilters[widget.pageId] =
          (characterId: characterId, maxRank: maxRank, query: skillQuery.text);
    }
    skillQuery.removeListener(_onSkillQueryChanged);
    skillQuery.dispose();
    _verticalController?.removeListener(_scheduleMatrixMeasurement);
    horizontalController.dispose();
    super.dispose();
  }

  String get effectiveCharacterId => widget.store.activeCharacters
          .any((character) => character.id == characterId)
      ? characterId
      : 'all';

  List<CharacterData> get filteredCharacters => widget.store.activeCharacters
      .where((character) =>
          effectiveCharacterId == 'all' || character.id == effectiveCharacterId)
      .toList();

  List<String> get filteredSkills {
    final cached = widget.store.skillPageResults[widget.pageId];
    if (cached != null) {
      return widget.skillNames.where(cached.contains).toList();
    }
    final query = skillQuery.text.trim().toLowerCase();
    final characters = filteredCharacters;
    final result = widget.skillNames.where((name) {
      final matchesRank = maxRank == 0 ||
          characters.any((character) {
            final rank = widget.store.skillLevelForName(character.id, name);
            return rank > 0 && rank <= maxRank;
          });
      return (query.isEmpty || name.toLowerCase().contains(query)) &&
          matchesRank;
    }).toList();
    widget.store.skillPageResults[widget.pageId] = result.toSet();
    return result;
  }

  Widget _stickyHeader({
    required List<CharacterData> characters,
    required double viewportWidth,
    required double skillColumnWidth,
    required double characterColumnWidth,
    required double headerHeight,
  }) {
    final characterTableWidth = math.max(
        math.max(0.0, viewportWidth - skillColumnWidth),
        characters.length * characterColumnWidth);
    final characterHeaders = characters
        .map((character) => _SkillMatrixCell(
            width: characterColumnWidth,
            height: headerHeight,
            header: true,
            alignment: Alignment.center,
            child: Text(character.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: muted, fontSize: 12, fontWeight: FontWeight.w700))))
        .toList();
    final leftHeader = _SkillMatrixCell(
        width: skillColumnWidth,
        height: headerHeight,
        header: true,
        alignment: Alignment.centerLeft,
        child: const Text('技能名称',
            style: TextStyle(
                color: muted, fontSize: 12, fontWeight: FontWeight.w700)));
    return Material(
        color: Colors.white,
        elevation: 3,
        shadowColor: const Color(0x22000000),
        child: SizedBox(
            width: viewportWidth,
            height: headerHeight,
            child: AnimatedBuilder(
                animation: horizontalController,
                builder: (context, child) {
                  final offset = horizontalController.hasClients
                      ? horizontalController.offset
                      : 0.0;
                  return Stack(clipBehavior: Clip.hardEdge, children: [
                    Positioned(
                        left: skillColumnWidth - offset,
                        top: 0,
                        width: characterTableWidth,
                        height: headerHeight,
                        child: Row(children: characterHeaders)),
                    Positioned(
                        left: 0,
                        top: 0,
                        width: skillColumnWidth,
                        height: headerHeight,
                        child: leftHeader)
                  ]);
                })));
  }

  @override
  Widget build(BuildContext context) {
    final characters = filteredCharacters;
    final entries = _entries.resolve(
        // Result membership stays fixed while displayed attributes update.
        (characterId, maxRank, skillQuery.text, onlyIncomplete), () {
      // Recompute the full intersection when any filter changes.
      widget.store.skillPageResults.remove(widget.pageId);
      return [
        for (final name in filteredSkills)
          for (final character in characters)
            if (!onlyIncomplete ||
                widget.store.skillLevelForName(character.id, name) <
                    widget.store.maxSkillRank)
              (name, character.id)
      ];
    });
    final skills = widget.skillNames
        .where((name) => characters
            .any((character) => entries.contains((name, character.id))))
        .toList();
    return LayoutBuilder(builder: (context, constraints) {
      final summaryCharacter = effectiveCharacterId == 'all'
          ? null
          : characters.firstOrNull;
      final width = _filterItemWidth(constraints.maxWidth, 3);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 10, runSpacing: 10, children: [
          _FilterDropdown<String>(
              value: effectiveCharacterId,
              values: [
                'all',
                ...widget.store.activeCharacters.map((item) => item.id)
              ],
              itemLabel: (value) => value == 'all'
                  ? '全部角色'
                  : widget.store.activeCharacters
                      .firstWhere((item) => item.id == value)
                      .name,
              compactLabel: (value) => value == 'all'
                  ? '角色'
                  : widget.store.activeCharacters
                      .firstWhere((item) => item.id == value)
                      .name,
              width: width,
              searchable: true,
              itemIcon: (value) => _characterFilterAvatar(
                  widget.store.activeCharacters, value),
              onChanged: (value) => setState(() {
                    characterId = value ?? 'all';
                    widget.store.skillPageResults.remove(widget.pageId);
                  })),
          _NameAutocomplete(
              controller: skillQuery,
              names: widget.skillNames,
              width: width,
              hint: '技能名称',
              compactHint: '技能'),
          _FilterDropdown<int>(
              value: maxRank,
              values: [
                0,
                ...List.generate(widget.store.maxSkillRank,
                    (index) => widget.store.maxSkillRank - index)
              ],
              itemLabel: (value) => value == 0 ? '全部重数' : '$value 重及以下',
              compactLabel: (value) => value == 0 ? '重数' : '$value 重以下',
              width: width,
              onChanged: (value) => setState(() {
                    maxRank = value ?? maxRank;
                    widget.store.skillPageResults.remove(widget.pageId);
                  }))
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: Text(summaryCharacter == null
                  ? '技能 ${skills.length} 个 · 角色 ${characters.length} 个'
                  : '当前角色：${summaryCharacter.name} · 精神 ${formatNumber(widget.store.stat(summaryCharacter.id, true))} · 耐力 ${formatNumber(widget.store.stat(summaryCharacter.id, false))} · 技能 ${skills.length} 个',
                  style: TextStyle(
                      color: widget.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600))),
          if (widget.onAddSkill != null) ...[
            FilledButton.icon(
                onPressed: widget.onAddSkill,
                icon: const Icon(Icons.add, size: 17),
                label: const Text('添加技能')),
            const SizedBox(width: 12)
          ],
          FilterChip(
              selected: onlyIncomplete,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              showCheckmark: false,
              backgroundColor: Colors.transparent,
              selectedColor: selectedSurface,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
              side: BorderSide(color: onlyIncomplete ? teal : line),
              labelStyle: TextStyle(color: onlyIncomplete ? teal : ink, fontSize: 12),
              avatar: const Icon(Icons.pending_actions_outlined, size: 16),
              label: const Text('只看未完成'),
              onSelected: (value) => setState(() => onlyIncomplete = value))
        ]),
        _FilterActions(
          onApply: () => setState(() {
            _entries.clear(); widget.store.skillPageResults.remove(widget.pageId);
          }),
          onReset: () => setState(() {
            characterId = 'all'; maxRank = 0; onlyIncomplete = false;
            skillQuery.clear(); _entries.clear();
            widget.store.skillPageResults.remove(widget.pageId);
          })),
        const SizedBox(height: 12),
        if (characters.isEmpty)
          const CardShell(
              child: Text('没有符合条件的角色', style: TextStyle(color: muted)))
        else if (skills.isEmpty)
          const CardShell(
              child: Text('没有符合条件的技能', style: TextStyle(color: muted)))
        else
          ...skills.map((name) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _FeaturedSkillProgressCard(
                  store: widget.store,
                  skillName: name,
                  characters: characters
                      .where((character) => entries.contains((name, character.id)))
                      .toList(),
                  accent: widget.accent,
                  onProgressChanged: () => setState(() {}),
                  onDelete: widget.onDeleteSkill == null
                      ? null
                      : () => widget.onDeleteSkill!(name))))
      ]);
    });
  }

  // Kept temporarily as a fallback while the progress-card view settles.
  // ignore: unused_element
  Widget _buildLegacyMatrix(BuildContext context) {
    final characters = filteredCharacters;
    final skills = filteredSkills;
    return LayoutBuilder(builder: (context, constraints) {
      final viewportWidth = constraints.maxWidth;
      final skillColumnWidth = viewportWidth < 600 ? 142.0 : 184.0;
      final characterColumnWidth = viewportWidth < 600 ? 88.0 : 104.0;
      final characterTableWidth = math.max(
          math.max(0.0, viewportWidth - skillColumnWidth),
          characters.length * characterColumnWidth);
      final matrixWidth = skillColumnWidth + characterTableWidth;
      final filterControls = SizedBox(
          width: viewportWidth,
          child: LayoutBuilder(builder: (context, constraints) {
            final width = _filterItemWidth(constraints.maxWidth, 3);
            return Wrap(spacing: 10, runSpacing: 10, children: [
              _FilterDropdown<String>(
                  value: effectiveCharacterId,
                  values: [
                    'all',
                    ...widget.store.activeCharacters.map((item) => item.id)
                  ],
                  itemLabel: (value) => value == 'all'
                      ? '全部角色'
                      : widget.store.activeCharacters
                          .firstWhere((item) => item.id == value)
                          .name,
                  compactLabel: (value) => value == 'all'
                      ? '角色'
                      : widget.store.activeCharacters
                          .firstWhere((item) => item.id == value)
                          .name,
                  width: width,
                  searchable: true,
                  itemIcon: (value) => _characterFilterAvatar(
                      widget.store.activeCharacters, value),
                  onChanged: (value) => setState(() {
                        characterId = value ?? 'all';
                        widget.store.skillPageResults.remove(widget.pageId);
                      })),
              _NameAutocomplete(
                  controller: skillQuery,
                  names: widget.skillNames,
                  width: width,
                  hint: '技能名称',
                  compactHint: '技能'),
              _FilterDropdown<int>(
                  value: maxRank,
                  values: [
                    0,
                    ...List.generate(widget.store.maxSkillRank,
                        (index) => widget.store.maxSkillRank - index)
                  ],
                  itemLabel: (value) => value == 0 ? '全部重数' : '$value 重及以下',
                  compactLabel: (value) => value == 0 ? '重数' : '$value 重以下',
                  width: width,
                  onChanged: (value) => setState(() {
                        maxRank = value ?? maxRank;
                        widget.store.skillPageResults.remove(widget.pageId);
                      }))
            ]);
          }));

      Widget matrix = characters.isEmpty
          ? SizedBox(
              width: viewportWidth,
              child: const CardShell(
                  child: Text('没有符合条件的角色', style: TextStyle(color: muted))))
          : skills.isEmpty
              ? SizedBox(
                  width: viewportWidth,
                  child: const CardShell(
                      child: Text('没有符合条件的技能', style: TextStyle(color: muted))))
              : Scrollbar(
                  controller: horizontalController,
                  thumbVisibility: true,
                  notificationPredicate: (notification) =>
                      notification.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                      controller: horizontalController,
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                          width: matrixWidth,
                          child: SkillMatrix(
                              store: widget.store,
                              skillNames: skills,
                              accent: widget.accent,
                              characters: characters,
                              onDeleteSkill: widget.onDeleteSkill,
                              horizontalController: horizontalController,
                              viewportWidth: viewportWidth,
                              contentWidth: matrixWidth))));

      _scheduleMatrixMeasurement();
      final verticalController = _verticalController;
      final headerHeight = viewportWidth < 600 ? 42.0 : 46.0;
      return Stack(key: _rootKey, clipBehavior: Clip.none, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          filterControls,
          const SizedBox(height: 10),
          SizedBox(
              width: viewportWidth,
              child: Text('技能 ${skills.length} 个 · 角色 ${characters.length} 个',
                  style: TextStyle(
                      color: widget.accent,
                      fontSize: 12,
                      fontWeight: FontWeight.w600))),
          const SizedBox(height: 12),
          KeyedSubtree(key: _matrixKey, child: matrix)
        ]),
        if (verticalController != null &&
            characters.isNotEmpty &&
            skills.isNotEmpty)
          Positioned.fill(
              child: IgnorePointer(
                  child: AnimatedBuilder(
                      animation: verticalController,
                      builder: (context, child) {
                        final offset = verticalController.hasClients
                            ? verticalController.offset
                            : 0.0;
                        final stickyStart = _rootInitialTop + _matrixStart;
                        final visible = _matrixStart.isFinite &&
                            offset >= stickyStart &&
                            offset < stickyStart + _matrixHeight - headerHeight;
                        return Stack(clipBehavior: Clip.none, children: [
                          if (visible)
                            Positioned(
                                left: 0,
                                top: offset - _rootInitialTop,
                                width: viewportWidth,
                                height: headerHeight,
                                child: _stickyHeader(
                                    characters: characters,
                                    viewportWidth: viewportWidth,
                                    skillColumnWidth: skillColumnWidth,
                                    characterColumnWidth: characterColumnWidth,
                                    headerHeight: headerHeight))
                        ]);
                      })))
      ]);
    });
  }
}

class _FeaturedSkillProgressCard extends StatefulWidget {
  const _FeaturedSkillProgressCard(
      {required this.store,
      required this.skillName,
      required this.characters,
      required this.accent,
      required this.onProgressChanged,
      this.onDelete});

  final SkillStore store;
  final String skillName;
  final List<CharacterData> characters;
  final Color accent;
  final VoidCallback onProgressChanged;
  final VoidCallback? onDelete;

  @override
  State<_FeaturedSkillProgressCard> createState() =>
      _FeaturedSkillProgressCardState();
}

class _FeaturedSkillProgressCardState
    extends State<_FeaturedSkillProgressCard> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final completed = widget.characters
        .where((character) =>
            widget.store.skillLevelForName(character.id, widget.skillName) >=
            widget.store.maxSkillRank)
        .length;
    final total = widget.characters.length;
    final ratio = total == 0 ? 0.0 : completed / total;
    return CardShell(
        padding: EdgeInsets.zero,
        child: Column(children: [
          InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => expanded = !expanded),
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(children: [
                    Icon(expanded
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_right),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          _CatalogName(widget.skillName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: widget.accent,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800)),
                          const SizedBox(height: 3),
                          Text('$completed/$total 个角色已全部收集',
                              style:
                                  const TextStyle(color: muted, fontSize: 12))
                        ])),
                    SizedBox(
                        width: 100,
                        child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 7,
                            borderRadius: BorderRadius.circular(8),
                            backgroundColor: const Color(0xffedf1ef),
                            color: widget.accent)),
                    const SizedBox(width: 10),
                    SizedBox(
                        width: 44,
                        child: Text('${(ratio * 100).round()}%',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                color: widget.accent,
                                fontWeight: FontWeight.w800))),
                    if (widget.onDelete != null) ...[
                      const SizedBox(width: 6),
                      IconButton(
                          tooltip: '移除重要技能',
                          icon: const Icon(Icons.delete_outline, size: 18),
                          color: muted,
                          onPressed: widget.onDelete)
                    ]
                  ]))),
          if (expanded) ...[
            const Divider(height: 1, color: line),
            ...widget.characters.map((character) {
              final rank = widget.store
                  .skillLevelForName(character.id, widget.skillName);
              return InkWell(
                  onTap: () async {
                    await showSkillRankDialog(
                        context, widget.store, character, widget.skillName,
                        displayName: widget.skillName);
                    if (mounted) widget.onProgressChanged();
                  },
                  child: Container(
                      height: 50,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: const BoxDecoration(
                          border: Border(bottom: BorderSide(color: line))),
                      child: LayoutBuilder(
                          builder: (context, constraints) => Align(
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                  width: math.min(constraints.maxWidth, 420.0),
                                  child: Row(children: [
                                    MindAvatar(
                                        character: character, radius: 14),
                                    const SizedBox(width: 8),
                                    Expanded(
                                        flex: 3,
                                        child: Text(character.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                color: ink,
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700))),
                                    Expanded(
                                        flex: 2,
                                        child: Center(
                                            child: RankBadge(
                                                rank: rank, plain: true))),
                                    Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          _RankStepButton(
                                              icon: Icons.keyboard_arrow_up,
                                              tooltip: '增加一重',
                                              onPressed: rank <
                                                      widget.store.maxSkillRank
                                                  ? () {
                                                      widget.store
                                                          .setLevelForSkillName(
                                                              character.id,
                                                              widget.skillName,
                                                              rank + 1);
                                                      widget
                                                          .onProgressChanged();
                                                    }
                                                  : null),
                                          _RankStepButton(
                                              icon: Icons.keyboard_arrow_down,
                                              tooltip: '减少一重',
                                              onPressed: rank > 0
                                                  ? () {
                                                      widget.store
                                                          .setLevelForSkillName(
                                                              character.id,
                                                              widget.skillName,
                                                              rank - 1);
                                                      widget
                                                          .onProgressChanged();
                                                    }
                                                  : null)
                                        ])
                                  ]))))));
            })
          ]
        ]));
  }
}

/// Quiet, stationary tabs for switching views within a page.
class _ViewTabs<T> extends StatelessWidget {
  const _ViewTabs({
    required this.segments,
    required this.selected,
    required this.onSelectionChanged,
  });

  final List<ButtonSegment<T>> segments;
  final Set<T> selected;
  final ValueChanged<Set<T>> onSelectionChanged;

  @override
  Widget build(BuildContext context) => Container(
      width: double.infinity,
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: line))),
      child: Wrap(
          children: [
            for (final segment in segments)
              Semantics(
                  selected: selected.contains(segment.value),
                  button: true,
                  child: InkWell(
                      mouseCursor: SystemMouseCursors.click,
                      splashFactory: NoSplash.splashFactory,
                      overlayColor: const WidgetStatePropertyAll(
                          Colors.transparent),
                      hoverColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      focusColor: Colors.transparent,
                      onTap: segment.enabled
                          ? () => onSelectionChanged({segment.value})
                          : null,
                      child: Container(
                          decoration: BoxDecoration(
                              border: Border(
                                  bottom: BorderSide(
                                      width: 2,
                                      color: selected.contains(segment.value)
                                          ? teal
                                          : Colors.transparent))),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 13, vertical: 10),
                          child: DefaultTextStyle(
                              style: TextStyle(
                                  color: selected.contains(segment.value)
                                      ? teal
                                      : muted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500),
                              child: IconTheme(
                                  data: IconThemeData(
                                      color: selected.contains(segment.value)
                                          ? teal
                                          : muted,
                                      size: 17),
                                  child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (segment.icon != null) ...[
                                          segment.icon!,
                                          const SizedBox(width: 7)
                                        ],
                                        if (segment.label != null)
                                          segment.label!
                                      ]))))))
          ]));
}

class FeaturedSkillsPage extends StatefulWidget {
  const FeaturedSkillsPage({required this.store, super.key});
  final SkillStore store;

  @override
  State<FeaturedSkillsPage> createState() => _FeaturedSkillsPageState();
}

class _FeaturedSkillsPageState extends State<FeaturedSkillsPage> {
  late int selectedTab;

  @override
  void initState() {
    super.initState();
    selectedTab = widget.store.featuredSkillsTab.clamp(0, 1);
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final important = selectedTab == 0;
    return PageBody(
        title: '关注技能',
        action: Text(
            important
                ? '${store.importantSkills.length} 个重要技能'
                : '${store.purpleSkills.length} 个可交易技能',
            style: TextStyle(
                color: important ? ink : purple, fontWeight: FontWeight.w700)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _ViewTabs<int>(
              segments: const [
                ButtonSegment(
                    value: 0,
                    icon: Icon(Icons.star_border, size: 17),
                    label: Text('重要技能')),
                ButtonSegment(
                    value: 1,
                    icon: Icon(Icons.auto_awesome_outlined, size: 17),
                    label: Text('可交易技能'))
              ],
              selected: {
                selectedTab
              },
              onSelectionChanged: (value) => setState(() {
                    selectedTab = value.first;
                    store.featuredSkillsTab = selectedTab;
                  })),
          const SizedBox(height: 14),
          if (important) ...[
            SkillSummaryFilters(
                key: const ValueKey('important-skills'),
                store: store,
                pageId: 1,
                skillNames: store.importantSkills,
                accent: ink,
                onAddSkill: () => showImportantDialog(context, store),
                onDeleteSkill: (name) =>
                    showRemoveImportantSkillDialog(context, store, name))
          ] else ...[
            SkillSummaryFilters(
                key: const ValueKey('tradable-skills'),
                store: store,
                pageId: 2,
                skillNames: store.purpleSkills,
                accent: purple)
          ]
        ]));
  }
}

class AllSkillsPage extends StatefulWidget {
  const AllSkillsPage({required this.store, super.key});
  final SkillStore store;

  @override
  State<AllSkillsPage> createState() => _AllSkillsPageState();
}

class _AllSkillsPageState extends State<AllSkillsPage> {
  final bossQuery = TextEditingController();
  String characterId = 'all';
  String progressCharacterId = 'all';
  int maxRank = 0;
  bool showBossProgress = false;
  bool onlyIncomplete = false;
  String progressBossType = 'all';
  final _progressEntries = FilterSnapshot<(String, String)>();

  @override
  void initState() {
    super.initState();
    final saved = widget.store.skillPageFilters[3];
    characterId = widget.store.pendingSkillPageCharacterId ??
        (widget.store.manuallySelectedSkillPageCharacters.contains(3)
            ? saved?.characterId
            : null) ??
        (widget.store.selectedCharacterId.isNotEmpty
            ? widget.store.selectedCharacterId
            : 'all');
    maxRank = widget.store.pendingSkillPageMaxRank ?? saved?.maxRank ?? 0;
    bossQuery.text = saved?.query ?? '';
    bossQuery.addListener(_onBossQueryChanged);
    widget.store.pendingSkillPageCharacterId = null;
    widget.store.pendingSkillPageMaxRank = null;
  }

  void _onBossQueryChanged() => setState(() {
        widget.store.skillPageResults.remove(3);
      });

  @override
  void dispose() {
    if (widget.store.discardSkillFiltersOnDispose.remove(3)) {
      widget.store.manuallySelectedSkillPageCharacters.remove(3);
    } else {
      widget.store.skillPageFilters[3] =
          (characterId: characterId, maxRank: maxRank, query: bossQuery.text);
    }
    bossQuery.removeListener(_onBossQueryChanged);
    bossQuery.dispose();
    super.dispose();
  }

  List<CharacterData> get characters => widget.store.activeCharacters;

  int _defaultBulkSkillRank() {
    final targets = effectiveCharacterId == 'all'
        ? characters
        : characters.where((character) => character.id == effectiveCharacterId);
    final levels = <int>[];
    for (final character in targets) {
      for (final boss in widget.store.bosses) {
        for (final skill in boss.skills) {
          if (skillAppliesToGender(skill, character.gender)) {
            final level = widget.store.level(character.id, skill.id);
            if (level > 0) levels.add(level);
          }
        }
      }
    }
    if (levels.isEmpty) return 1;
    return levels.reduce(math.min).clamp(1, widget.store.maxSkillRank).toInt();
  }

  String get effectiveCharacterId =>
      characters.any((character) => character.id == characterId)
          ? characterId
          : 'all';

  List<Boss> get filteredBosses {
    final cached = widget.store.skillPageResults[3];
    if (cached != null) {
      return widget.store.bosses
          .where((boss) => cached.contains(boss.id))
          .toList();
    }
    final query = bossQuery.text.trim().toLowerCase();
    final character = effectiveCharacterId == 'all' || characters.isEmpty
        ? null
        : characters.firstWhere((item) => item.id == effectiveCharacterId,
            orElse: () => characters.first);
    final result = widget.store.bosses.where((boss) {
      final rank =
          character == null ? 0 : widget.store.rankFor(character.id, boss);
      return (query.isEmpty || boss.name.toLowerCase().contains(query)) &&
          (maxRank == 0 || (rank > 0 && rank <= maxRank));
    }).toList();
    widget.store.skillPageResults[3] = result.map((boss) => boss.id).toSet();
    return result;
  }

  Future<void> _setAllRanks() async {
    var selectedRank = _defaultBulkSkillRank();
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
                    title: const Text('设置全部技能重数'),
                    content: SizedBox(
                        width: 260,
                        child: _LabeledFilterDropdown<int>(
                            label: effectiveCharacterId == 'all'
                                ? '全部角色的全部技能'
                                : '当前角色的全部技能',
                            value: selectedRank,
                            values: List.generate(widget.store.maxSkillRank,
                                (index) => widget.store.maxSkillRank - index),
                            itemLabel: (value) => '$value 重',
                            width: 260,
                            onChanged: (value) => setDialogState(
                                () => selectedRank = value ?? selectedRank))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('确认设置'))
                    ])));
    if (confirmed != true) return;
    widget.store.setAllSkillLevels(selectedRank,
        characterId:
            effectiveCharacterId == 'all' ? null : effectiveCharacterId);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final character = effectiveCharacterId == 'all' || characters.isEmpty
        ? null
        : characters.firstWhere((item) => item.id == effectiveCharacterId,
            orElse: () => characters.first);
    final visibleBosses = filteredBosses;
    final effectiveProgressCharacterId =
        characters.any((character) => character.id == progressCharacterId)
            ? progressCharacterId
            : 'all';
    final progressCharacters = effectiveProgressCharacterId == 'all'
        ? characters
        : characters
            .where((character) => character.id == effectiveProgressCharacterId)
            .toList();
    final progressEntries = showBossProgress
        ? _progressEntries.resolve(
            (progressCharacterId, progressBossType, bossQuery.text,
                onlyIncomplete), () {
            final query = bossQuery.text.trim().toLowerCase();
            return [
              for (final boss in widget.store.bosses)
                if ((progressBossType == 'all' || boss.type == progressBossType) &&
                    (query.isEmpty || boss.name.toLowerCase().contains(query)))
                  for (final item in progressCharacters)
                    if (!onlyIncomplete || (() {
                      final progress = _bossLearnedProgress(widget.store, item, boss);
                      return progress.collected < progress.total;
                    })())
                      (boss.id, item.id)
            ];
          })
        : <(String, String)>{};
    final progressBosses = widget.store.bosses
        .where((boss) => progressCharacters
            .any((item) => progressEntries.contains((boss.id, item.id))))
        .toList();
    final summaryCharacter = showBossProgress
        ? effectiveProgressCharacterId == 'all'
            ? null
            : progressCharacters.firstOrNull
        : character;
    final summaryText = summaryCharacter != null
        ? '当前角色：${summaryCharacter.name} · 精神 ${formatNumber(widget.store.stat(summaryCharacter.id, true))} · 耐力 ${formatNumber(widget.store.stat(summaryCharacter.id, false))} · 符合条件的首领：${showBossProgress ? progressBosses.length : visibleBosses.length} 个'
        : showBossProgress
            ? '按首领查看 ${progressCharacters.length} 个角色的技能收集情况，点击重数可以修改。'
            : '切换角色后可按首领和技能重数筛选。';
    return PageBody(
        title: '首领技能',
        action: Text(
            '${showBossProgress ? progressBosses.length : visibleBosses.length} 个首领',
            style: const TextStyle(color: teal, fontWeight: FontWeight.w600)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _ViewTabs<bool>(
              segments: const [
                ButtonSegment(
                    value: false,
                    icon: Icon(Icons.list_alt_outlined, size: 17),
                    label: Text('技能列表')),
                ButtonSegment(
                    value: true,
                    icon: Icon(Icons.grid_view_outlined, size: 17),
                    label: Text('首领进度'))
              ],
              selected: {
                showBossProgress
              },
              onSelectionChanged: (value) => setState(() {
                    showBossProgress = value.first;
                    _progressEntries.clear();
                    if (showBossProgress) {
                      maxRank = 0;
                      widget.store.skillPageResults.remove(3);
                    }
                  })),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, constraints) {
            final width = _filterItemWidth(constraints.maxWidth, 3);
            return Wrap(spacing: 10, runSpacing: 10, children: [
              _FilterDropdown<String>(
                  key: showBossProgress
                      ? const ValueKey('progress-character-filter')
                      : const ValueKey('skill-character-filter'),
                  value: showBossProgress
                      ? effectiveProgressCharacterId
                      : effectiveCharacterId,
                  values: [
                    'all',
                    ...characters.map((character) => character.id)
                  ],
                  itemLabel: (value) => value == 'all'
                      ? '全部角色'
                      : characters
                          .firstWhere((character) => character.id == value)
                          .name,
                  compactLabel: (value) => value == 'all'
                      ? '角色'
                      : characters
                          .firstWhere((character) => character.id == value)
                          .name,
                  width: width,
                  searchable: true,
                  itemIcon: (value) => _characterFilterAvatar(characters, value),
                  onChanged: (value) => setState(() {
                        if (showBossProgress) {
                          progressCharacterId = value ?? 'all';
                        } else {
                          characterId = value ?? 'all';
                          widget.store.manuallySelectedSkillPageCharacters
                              .add(3);
                          widget.store.skillPageResults.remove(3);
                        }
                      })),
              _NameAutocomplete(
                  controller: bossQuery,
                  boss: true,
                  names: widget.store.bosses.map((boss) => boss.name).toList(),
                  width: width,
                  hint: '全部首领',
                  compactHint: '首领'),
              if (showBossProgress)
                _FilterDropdown<String>(
                    value: progressBossType,
                    values: const ['all', ...bossTypeOptions],
                    itemLabel: (value) => value == 'all' ? '全部类型' : value,
                    compactLabel: (value) => value == 'all' ? '类型' : value,
                    width: width,
                    onChanged: (value) =>
                        setState(() => progressBossType = value ?? 'all')),
              if (!showBossProgress)
                _FilterDropdown<int>(
                    value: maxRank,
                    values: [
                      0,
                      ...List.generate(widget.store.maxSkillRank,
                          (index) => widget.store.maxSkillRank - index)
                    ],
                    itemLabel: (value) => value == 0 ? '全部重数' : '$value 重及以下',
                    compactLabel: (value) => value == 0 ? '重数' : '$value 重以下',
                    width: width,
                    onChanged: (value) => setState(() {
                          maxRank = value ?? 0;
                          widget.store.skillPageResults.remove(3);
                        }))
            ]);
          }),
          const SizedBox(height: 10),
          LayoutBuilder(builder: (context, constraints) {
            final compact = constraints.maxWidth < 700;
            return Row(children: [
              Expanded(
                  child: Text(summaryText,
                      style: const TextStyle(color: muted, fontSize: 12))),
              const SizedBox(width: 12),
              if (showBossProgress)
                FilterChip(
                    selected: onlyIncomplete,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                    showCheckmark: false,
                    backgroundColor: Colors.transparent,
                    selectedColor: selectedSurface,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
                    side: BorderSide(color: onlyIncomplete ? teal : line),
                    labelStyle: TextStyle(color: onlyIncomplete ? teal : ink, fontSize: 12),
                    avatar:
                        const Icon(Icons.pending_actions_outlined, size: 16),
                    label: const Text('只看未完成'),
                    onSelected: (value) =>
                        setState(() => onlyIncomplete = value))
              else
                OutlinedButton.icon(
                    onPressed: characters.isEmpty ? null : _setAllRanks,
                    icon: const Icon(Icons.layers_outlined, size: 17),
                    label: Text(compact
                        ? '设置技能重数'
                        : characterId == 'all'
                            ? '设置全部角色技能重数'
                            : '设置当前角色全部技能重数'))
            ]);
          }),
          const SizedBox(height: 14),
          _FilterActions(
            onApply: () => setState(() {
              widget.store.skillPageResults.remove(3); _progressEntries.clear();
            }),
            onReset: () => setState(() {
              characterId = progressCharacterId = progressBossType = 'all';
              maxRank = 0; onlyIncomplete = false; bossQuery.clear();
              widget.store.skillPageResults.remove(3); _progressEntries.clear();
            })),
          if ((showBossProgress ? progressBosses : visibleBosses).isEmpty)
            const CardShell(
                child: Text('没有符合条件的首领', style: TextStyle(color: muted)))
          else if (showBossProgress)
            _BossProgressView(
                store: widget.store,
                bosses: progressBosses,
                characters: progressCharacters,
                entries: progressEntries)
          else
            _AllSkillsTable(
                store: widget.store,
                bosses: visibleBosses,
                character: character,
                onChanged: () => setState(() {}))
        ]));
  }
}

class _BossProgressView extends StatelessWidget {
  const _BossProgressView(
      {required this.store,
      required this.bosses,
      required this.characters,
      required this.entries});

  final SkillStore store;
  final List<Boss> bosses;
  final List<CharacterData> characters;
  final Set<(String, String)> entries;

  @override
  Widget build(BuildContext context) {
    if (characters.isEmpty) {
      return const CardShell(
          child: Text('没有符合条件的角色', style: TextStyle(color: muted)));
    }
    return Column(
        children: bosses.map((boss) {
      final visibleCharacters = characters
          .where((character) => entries.contains((boss.id, character.id)))
          .toList();
      return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _BossProgressCard(
              store: store, boss: boss, characters: visibleCharacters));
    }).toList());
  }
}

({int collected, int total}) _bossLearnedProgress(
    SkillStore store, CharacterData character, Boss boss) {
  final skills = boss.skills
      .where((skill) => skillAppliesToGender(skill, character.gender))
      .toList();
  return (
    collected: skills
        .where((skill) =>
            (character.levels[skill.id] ?? 0) >= store.maxSkillRank)
        .length,
    total: skills.length
  );
}

class _BossProgressCard extends StatefulWidget {
  const _BossProgressCard(
      {required this.store, required this.boss, required this.characters});
  final SkillStore store;
  final Boss boss;
  final List<CharacterData> characters;

  @override
  State<_BossProgressCard> createState() => _BossProgressCardState();
}

class _BossProgressCardState extends State<_BossProgressCard> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final complete = widget.characters.where((character) {
      final progress =
          _bossLearnedProgress(widget.store, character, widget.boss);
      return progress.total > 0 && progress.collected == progress.total;
    }).length;
    final total = widget.characters.length;
    final ratio = total == 0 ? 0.0 : complete / total;
    return CardShell(
        padding: EdgeInsets.zero,
        child: Column(children: [
          InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => expanded = !expanded),
              child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(children: [
                    Icon(expanded
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_right),
                    const SizedBox(width: 6),
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          _CatalogName(widget.boss.name,
                              boss: true,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: ink,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800)),
                          const SizedBox(height: 3),
                          Text(
                              '${widget.boss.skills.length} 个技能 · $complete/$total 个角色已全部收集',
                              style:
                                  const TextStyle(color: muted, fontSize: 12))
                        ])),
                    SizedBox(
                        width: 100,
                        child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 7,
                            borderRadius: BorderRadius.circular(8),
                            backgroundColor: const Color(0xffedf1ef),
                            color: teal)),
                    const SizedBox(width: 10),
                    Text('${(ratio * 100).round()}%',
                        style: const TextStyle(
                            color: teal, fontWeight: FontWeight.w800))
                  ]))),
          if (expanded) ...[
            const Divider(height: 1, color: line),
            Padding(
                padding: const EdgeInsets.all(12),
                child: _BossProgressMatrix(
                    store: widget.store,
                    boss: widget.boss,
                    characters: widget.characters))
          ]
        ]));
  }
}

class _BossProgressMatrix extends StatefulWidget {
  const _BossProgressMatrix(
      {required this.store, required this.boss, required this.characters});
  final SkillStore store;
  final Boss boss;
  final List<CharacterData> characters;

  @override
  State<_BossProgressMatrix> createState() => _BossProgressMatrixState();
}

class _BossProgressMatrixState extends State<_BossProgressMatrix> {
  final horizontalController = ScrollController();

  @override
  void dispose() {
    horizontalController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const characterWidth = 176.0;
        const skillWidth = 104.0;
        const headerHeight = 46.0;
        const rowHeight = 50.0;
        final movingWidth = math.max(
            math.max(0.0, box.maxWidth - characterWidth),
            widget.boss.skills.length * skillWidth);
        final tableWidth = characterWidth + movingWidth;
        final bodyHeight = widget.characters.length * rowHeight;

        Widget cell(
                {required double width,
                required double height,
                required Widget child,
                bool header = false,
                Alignment alignment = Alignment.center}) =>
            Container(
                width: width,
                height: height,
                alignment: alignment,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                    color: header ? softSurface : Colors.white,
                    border: const Border(
                        right: BorderSide(color: line),
                        bottom: BorderSide(color: line))),
                child: child);

        final skillHeaders = Row(
            children: widget.boss.skills
                .map((skill) => cell(
                    width: skillWidth,
                    height: headerHeight,
                    header: true,
                    child: _CatalogName(managementSkillName(skill),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        size: 18,
                        style: TextStyle(
                            color: skill.tradable ? purple : muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w700))))
                .toList());
        final characterRows = Column(
            children: widget.characters.map((character) {
          final progress =
              _bossLearnedProgress(widget.store, character, widget.boss);
          return cell(
              width: characterWidth,
              height: rowHeight,
              alignment: Alignment.centerLeft,
              child: Row(children: [
                MindAvatar(character: character, radius: 14),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(character.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w700))),
                Text('${progress.collected}/${progress.total}',
                    style: const TextStyle(
                        color: teal, fontSize: 11, fontWeight: FontWeight.w700))
              ]));
        }).toList());
        final rankRows = Column(
            children: widget.characters.map((character) {
          return Row(
              children: widget.boss.skills.map((skill) {
            final applies = skillAppliesToGender(skill, character.gender);
            final rank =
                applies ? widget.store.level(character.id, skill.id) : null;
            return cell(
                width: skillWidth,
                height: rowHeight,
                child: applies
                    ? InkWell(
                        onTap: () async {
                          await showSkillRankDialog(
                              context, widget.store, character, skill.name,
                              displayName:
                                  skillNameForGender(skill, character.gender));
                          if (mounted) setState(() {});
                        },
                        child: SizedBox.expand(
                            child: Center(
                                child: RankBadge(rank: rank!, plain: true))))
                    : const Text('—', style: TextStyle(color: muted)));
          }).toList());
        }).toList());

        return Scrollbar(
            controller: horizontalController,
            thumbVisibility: true,
            notificationPredicate: (notification) =>
                notification.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
                controller: horizontalController,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                    width: tableWidth,
                    height: headerHeight + bodyHeight,
                    child: AnimatedBuilder(
                        animation: horizontalController,
                        builder: (context, child) {
                          final offset = horizontalController.hasClients
                              ? horizontalController.offset
                              : 0.0;
                          return Stack(clipBehavior: Clip.hardEdge, children: [
                            Positioned(
                                left: characterWidth,
                                top: 0,
                                width: movingWidth,
                                height: headerHeight,
                                child: skillHeaders),
                            Positioned(
                                left: characterWidth,
                                top: headerHeight,
                                width: movingWidth,
                                height: bodyHeight,
                                child: rankRows),
                            Positioned(
                                left: offset,
                                top: 0,
                                child: cell(
                                    width: characterWidth,
                                    height: headerHeight,
                                    header: true,
                                    alignment: Alignment.centerLeft,
                                    child: const Text('角色 · 收集进度',
                                        style: TextStyle(
                                            color: muted,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700)))),
                            Positioned(
                                left: offset,
                                top: headerHeight,
                                width: characterWidth,
                                height: bodyHeight,
                                child: characterRows)
                          ]);
                        }))));
      });
}

class _AllSkillsTable extends StatefulWidget {
  const _AllSkillsTable(
      {required this.store,
      required this.bosses,
      required this.character,
      required this.onChanged});
  final SkillStore store;
  final List<Boss> bosses;
  final CharacterData? character;
  final VoidCallback onChanged;

  @override
  State<_AllSkillsTable> createState() => _AllSkillsTableState();
}

class _AllSkillsTableState extends State<_AllSkillsTable> {
  final Set<String> _expandedBossIds = {};
  bool? _strategyDescending;

  List<Boss> get _sortedBosses {
    final bosses = [...widget.bosses];
    final character = widget.character;
    if (character == null || _strategyDescending == null) return bosses;
    final originalOrder = <String, int>{
      for (var index = 0; index < bosses.length; index++)
        bosses[index].id: index
    };
    final progressByBoss = {
      for (final boss in bosses)
        boss.id: bossCollectionProgress(widget.store, character, boss)
    };
    bosses.sort((left, right) {
      final leftProgress = progressByBoss[left.id]!;
      final rightProgress = progressByBoss[right.id]!;
      var comparison =
          leftProgress.strategyRank.compareTo(rightProgress.strategyRank);
      if (comparison == 0) {
        comparison = leftProgress.collectionRatio
            .compareTo(rightProgress.collectionRatio);
      }
      if (comparison == 0) {
        comparison = (originalOrder[left.id] ?? 0)
            .compareTo(originalOrder[right.id] ?? 0);
      }
      return _strategyDescending! ? -comparison : comparison;
    });
    return bosses;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
              width: math.max(560.0, constraints.maxWidth),
              child: Column(children: [
                Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    color: softSurface,
                    child: Row(children: [
                      const Expanded(
                          flex: 4,
                          child: Text('首领 / 技能',
                              style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700))),
                      Expanded(
                          flex: 2,
                          child: InkWell(
                              onTap: widget.character == null
                                  ? null
                                  : () => setState(() => _strategyDescending =
                                      !(_strategyDescending ?? false)),
                              child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Text('攻略进度',
                                        style: TextStyle(
                                            color: muted,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700)),
                                    const SizedBox(width: 2),
                                    Icon(
                                        _strategyDescending == null
                                            ? Icons.unfold_more
                                            : _strategyDescending!
                                                ? Icons.arrow_downward
                                                : Icons.arrow_upward,
                                        size: 13,
                                        color: muted)
                                  ]))),
                      const Expanded(
                          flex: 2,
                          child: Text('收集进度',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700))),
                      const Expanded(
                          flex: 2,
                          child: Text('精神',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700))),
                      const Expanded(
                          flex: 2,
                          child: Text('耐力',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)))
                    ])),
                for (final boss in _sortedBosses) ...[
                  Builder(builder: (context) {
                    final progress = widget.character == null
                        ? null
                        : bossCollectionProgress(
                            widget.store, widget.character!, boss);
                    final multiplier = progress == null
                        ? 0.0
                        : widget.store._multiplier(progress.completedRank);
                    return InkWell(
                        onTap: () => setState(() {
                              if (!_expandedBossIds.add(boss.id)) {
                                _expandedBossIds.remove(boss.id);
                              }
                            }),
                        child: _AllSkillsTableRow(
                            name: bossNameForGender(
                                boss, widget.character?.gender ?? '女性'),
                            rank: progress?.strategyRank,
                            rankText: progress == null
                                ? null
                                : chineseRankLabel(progress.strategyRank),
                            collection: progress == null
                                ? '—'
                                : '${progress.collectedSkills}/${progress.totalSkills}',
                            spirit: progress == null
                                ? '—'
                                : '+${formatNumber(bossStatForGender(boss, widget.character!.gender, true) * multiplier)}',
                            stamina: progress == null
                                ? '—'
                                : '+${formatNumber(bossStatForGender(boss, widget.character!.gender, false) * multiplier)}',
                            bossRow: true,
                            expanded: _expandedBossIds.contains(boss.id)));
                  }),
                  if (_expandedBossIds.contains(boss.id))
                    for (final skill in boss.skills.where((skill) =>
                        widget.character == null ||
                        skillAppliesToGender(skill, widget.character!.gender)))
                      InkWell(
                          onTap: () async {
                            await showSkillDialog(context, widget.store, skill);
                            widget.onChanged();
                          },
                          child: _AllSkillsTableRow(
                              name: skillNameForGender(
                                  skill, widget.character?.gender ?? '女性'),
                              nameColor: skill.tradable ? purple : ink,
                              rank: widget.character == null
                                  ? null
                                  : widget.store
                                      .level(widget.character!.id, skill.id),
                              onIncrease: widget.character == null ||
                                      widget.store.level(
                                              widget.character!.id, skill.id) >=
                                          widget.store.maxSkillRank
                                  ? null
                                  : () {
                                      widget.store.setLevelForCharacter(
                                          widget.character!.id,
                                          skill.id,
                                          widget.store.level(
                                                  widget.character!.id,
                                                  skill.id) +
                                              1);
                                      widget.onChanged();
                                    },
                              onDecrease: widget.character == null ||
                                      widget.store.level(
                                              widget.character!.id, skill.id) <=
                                          0
                                  ? null
                                  : () {
                                      widget.store.setLevelForCharacter(
                                          widget.character!.id,
                                          skill.id,
                                          widget.store.level(
                                                  widget.character!.id,
                                                  skill.id) -
                                              1);
                                      widget.onChanged();
                                    },
                              showRankControls: widget.character != null,
                              collection: ''))
                ]
              ]))));
}

class _AllSkillsTableRow extends StatelessWidget {
  const _AllSkillsTableRow(
      {required this.name,
      required this.rank,
      this.rankText,
      this.collection = '',
      this.spirit,
      this.stamina,
      this.bossRow = false,
      this.expanded = false,
      this.nameColor = ink,
      this.showRankControls = false,
      this.onIncrease,
      this.onDecrease});
  final String name;
  final int? rank;
  final String? rankText;
  final String collection;
  final String? spirit;
  final String? stamina;
  final bool bossRow;
  final bool expanded;
  final Color nameColor;
  final bool showRankControls;
  final VoidCallback? onIncrease;
  final VoidCallback? onDecrease;

  @override
  Widget build(BuildContext context) => Container(
      constraints: BoxConstraints(minHeight: bossRow ? 44 : 40),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
          color: bossRow ? softSurface : Colors.white,
          border: const Border(top: BorderSide(color: line))),
      child: Row(children: [
        Expanded(
            flex: 4,
            child: Padding(
                padding: EdgeInsets.only(left: bossRow ? 0 : 16),
                child: Row(children: [
                  if (bossRow) ...[
                    Icon(
                        expanded
                            ? Icons.keyboard_arrow_down
                            : Icons.keyboard_arrow_right,
                        size: 18,
                        color: muted),
                    const SizedBox(width: 4)
                  ],
                  Expanded(
                      child: _CatalogName(name,
                          boss: bossRow,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              color: nameColor,
                              fontSize: bossRow ? 13 : 12,
                              fontWeight:
                                  bossRow ? FontWeight.w800 : FontWeight.w500)))
                ]))),
        Expanded(
            flex: 2,
            child: Text(
                rankText ??
                    (rank == null
                        ? '—'
                        : rank == 0
                            ? (bossRow ? '未完成' : '未学')
                            : '$rank 重'),
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: bossRow ? teal : ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700))),
        Expanded(
            flex: 2,
            child: showRankControls
                ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _RankStepButton(
                        icon: Icons.keyboard_arrow_up,
                        tooltip: '增加一重',
                        onPressed: onIncrease),
                    const SizedBox(width: 12),
                    _RankStepButton(
                        icon: Icons.keyboard_arrow_down,
                        tooltip: '减少一重',
                        onPressed: onDecrease)
                  ])
                : Text(collection,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: bossRow ? ink : muted,
                        fontSize: 12,
                        fontWeight: FontWeight.w700))),
        Expanded(
            flex: 2,
            child: Text(spirit ?? '',
                textAlign: TextAlign.right,
                style: const TextStyle(
                    color: teal, fontSize: 12, fontWeight: FontWeight.w700))),
        Expanded(
            flex: 2,
            child: Text(stamina ?? '',
                textAlign: TextAlign.right,
                style: const TextStyle(
                    color: Color(0xff69a991),
                    fontSize: 12,
                    fontWeight: FontWeight.w700)))
      ]));
}

class BossPage extends StatelessWidget {
  const BossPage({required this.store, super.key});
  final SkillStore store;
  @override
  Widget build(BuildContext context) => PageBody(
      title: '首领技能管理',
      action: TextButton.icon(
          onPressed: () => store.setPage(4),
          icon: const Icon(Icons.arrow_back, size: 16),
          label: const Text('设置')),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
              child: Text('拖动左侧把手调整显示顺序',
                  style: TextStyle(color: muted, fontSize: 12))),
          Text('${store.bosses.length} 个首领',
              style: const TextStyle(color: teal, fontWeight: FontWeight.w700))
        ]),
        const SizedBox(height: 12),
        ReorderableListView.builder(
            shrinkWrap: true,
            primary: false,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: store.bosses.length,
            onReorder: store.reorderBoss,
            itemBuilder: (context, index) {
              final boss = store.bosses[index];
              return Padding(
                  key: ValueKey(boss.id),
                  padding: const EdgeInsets.only(bottom: 10),
                  child: CardShell(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Row(children: [
                          ReorderableDragStartListener(
                              index: index,
                              child: const Padding(
                                  padding: EdgeInsets.only(right: 8),
                                  child: Tooltip(
                                      message: '拖动调整显示顺序',
                                      child: Icon(Icons.drag_indicator,
                                          color: muted)))),
                          Expanded(
                              child: _CatalogName(
                                  boss.name == '杜姬欣' || boss.name == '杜姬欣/钱宗龙'
                                      ? '杜姬欣/钱宗龙'
                                      : boss.name,
                                  boss: true,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800,
                                      color: ink))),
                          StatPill(label: boss.type),
                          const SizedBox(width: 7),
                          StatPill(label: '精 +${formatNumber(boss.spirit)}'),
                          const SizedBox(width: 7),
                          StatPill(label: '耐 +${formatNumber(boss.stamina)}'),
                        ]),
                        const SizedBox(height: 12),
                        Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: boss.skills
                                .map((skill) => BossSkillTile(skill: skill))
                                .toList())
                      ])));
            })
      ]));
}

class BossSkillTile extends StatelessWidget {
  const BossSkillTile({required this.skill, super.key});
  final Skill skill;

  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
          color: skill.tradable ? const Color(0xfff4edfb) : softSurface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
              color: skill.tradable ? const Color(0xffdec9f2) : line)),
      child: _CatalogName(managementSkillName(skill),
          style: TextStyle(
              color: skill.tradable ? purpleColor : ink,
              fontSize: 12,
              fontWeight: FontWeight.w600)));
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({required this.store, super.key});
  final SkillStore store;

  @override
  Widget build(BuildContext context) => PageBody(
      title: '设置',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardShell(
            padding: EdgeInsets.zero,
            child: Column(children: [
              _SettingCard(
                  icon: store.themeMode == ThemeMode.dark
                      ? Icons.dark_mode_outlined
                      : Icons.light_mode_outlined,
                  title: '外观模式',
                  subtitle: '浅色、深色，或自动跟随系统设置',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(themeModeLabel(store.themeMode),
                        style: const TextStyle(color: muted, fontSize: 12)),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right, color: muted, size: 20)
                  ]),
                  onTap: () => _selectThemeMode(context)),
              const Divider(height: 1, color: gridLine),
              _SettingCard(
                  icon: Icons.image_outlined,
                  title: '魔盒图标',
                  subtitle: '已匹配 ${store.matchedBossIconCount} 个首领 · ${store.matchedSkillIconCount} 个技能'
                      '${store.jx3boxIconMessage == null ? '' : ' · ${store.jx3boxIconMessage}'}',
                  trailing: store.jx3boxIconsBusy
                      ? const SizedBox(width: 16, height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('更新', style: TextStyle(color: teal, fontSize: 12)),
                  onTap: () => unawaited(store.refreshJx3boxIcons())),
              const Divider(height: 1, color: gridLine),
              _SettingCard(
                  icon: Icons.folder_open_outlined,
                  title: '本地数据位置',
                  subtitle: store.localDataLocationLabel(),
                  trailing: Text(store.localDataMigrationPending ? '重试' : '修改',
                      style: const TextStyle(color: teal, fontSize: 12)),
                  onTap: () => _selectLocalDataPath(context)),
              const Divider(height: 1, color: gridLine),
              _SettingCard(
                  icon: Icons.view_sidebar_outlined,
                  title: '导航栏配置',
                  subtitle: '选择左侧显示的页面，并拖动调整顺序',
                  onTap: () => _configureNavigation(context)),
              const Divider(height: 1, color: gridLine),
              _SettingCard(
                  icon: Icons.cloud_sync_outlined,
                  title: '同步与备份',
                  subtitle: store.syncConfig?.isValid == true
                      ? store.syncMessage ?? 'WebDAV 已配置 · 点击进入管理'
                      : '本地备份、WebDAV 同步与远程恢复',
                  onTap: () => store.setPage(7)),
              const Divider(height: 1, color: gridLine),
              _SettingCard(
                  icon: Icons.groups_outlined,
                  title: '角色管理',
                  subtitle: '${store.activeCharacters.length} 个角色 · 添加、编辑或删除角色',
                  onTap: () => store.setPage(5)),
              const Divider(height: 1, color: gridLine),
              _SettingCard(
                  icon: Icons.edit_note_outlined,
                  title: '首领管理',
                  subtitle: '${store.bosses.length} 个首领 · 查看属性和所属技能',
                  onTap: () => store.setPage(6)),
              const Divider(height: 1, color: gridLine),
              const _UpdateSettingCard(),
            ])),
        const SizedBox(height: 16),
        const AppVersionText()
      ]));

  Future<void> _selectLocalDataPath(BuildContext context) async {
    try {
      final currentPath = store.localDataPath;
      final selected = await FilePicker.saveFile(
          dialogTitle: '选择本地数据文件位置',
          initialDirectory:
              currentPath == null ? null : File(currentPath).parent.path,
          fileName: 'baizhan-skill-data.json',
          type: FileType.custom,
          allowedExtensions: ['json']);
      if (selected == null || selected.trim().isEmpty || !context.mounted) {
        return;
      }
      if (selected == currentPath && !store.localDataMigrationPending) return;
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                  title: const Text('迁移本地数据'),
                  content: Text('确认后会立即把当前数据迁移到：\n$selected'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('立即迁移'))
                  ]));
      if (confirmed != true) return;
      await store.migrateLocalData(selected);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('本地数据位置已迁移')));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('选择位置失败：$error')));
      }
    }
  }

  Future<void> _configureNavigation(BuildContext context) async {
    final order = [...store.navigationOrder];
    final visible = {...store.navigationVisible};
    final labels = {...store.navigationLabels};
    final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setDialogState) => AlertDialog(
                    title: const Text('导航栏配置'),
                    content: SizedBox(
                        width: 420,
                        height: 340,
                        child: ReorderableListView.builder(
                            buildDefaultDragHandles: false,
                            itemCount: order.length,
                            onReorder: (oldIndex, newIndex) {
                              setDialogState(() {
                                if (newIndex > oldIndex) newIndex--;
                                final item = order.removeAt(oldIndex);
                                order.insert(newIndex, item);
                              });
                            },
                            itemBuilder: (context, index) {
                              final option = navigationPageOptions.firstWhere(
                                  (item) => item.id == order[index]);
                              return ListTile(
                                  key: ValueKey(option.id),
                                  contentPadding: EdgeInsets.zero,
                                  leading: Checkbox(
                                      value: visible.contains(option.id),
                                      onChanged: (value) => setDialogState(() {
                                            if (value == true) {
                                              visible.add(option.id);
                                            } else {
                                              visible.remove(option.id);
                                            }
                                          })),
                                  title:
                                      Text(labels[option.id] ?? option.label),
                                  subtitle: labels.containsKey(option.id)
                                      ? Text('原名称：${option.label}',
                                          style: const TextStyle(
                                              color: muted, fontSize: 11))
                                      : null,
                                  trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                            tooltip: '修改名称',
                                            onPressed: () async {
                                              final renamed =
                                                  await _renameNavigationItem(
                                                      context,
                                                      labels[option.id] ??
                                                          option.label);
                                              if (renamed != null) {
                                                setDialogState(() {
                                                  if (renamed == option.label) {
                                                    labels.remove(option.id);
                                                  } else {
                                                    labels[option.id] = renamed;
                                                  }
                                                });
                                              }
                                            },
                                            icon: const Icon(
                                                Icons.edit_outlined,
                                                size: 18)),
                                        ReorderableDragStartListener(
                                            index: index,
                                            child: const Padding(
                                                padding: EdgeInsets.all(10),
                                                child: Icon(
                                                    Icons.drag_indicator,
                                                    color: muted)))
                                      ]));
                            })),
                    actions: [
                      TextButton(
                          onPressed: () {
                            setDialogState(() {
                              order
                                ..clear()
                                ..addAll(defaultNavigationOrder);
                              visible
                                ..clear()
                                ..addAll(defaultNavigationVisible);
                              labels.clear();
                            });
                          },
                          child: const Text('恢复默认')),
                      TextButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialogContext, true),
                          child: const Text('保存'))
                    ])));
    if (saved == true) {
      store.setNavigationConfiguration(order, visible, labels);
    }
  }

  Future<String?> _renameNavigationItem(
      BuildContext context, String currentName) async {
    final controller = TextEditingController(text: currentName);
    final value = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
                title: const Text('修改导航名称'),
                content: TextField(
                    controller: controller,
                    autofocus: true,
                    maxLength: 8,
                    decoration: const InputDecoration(labelText: '显示名称')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () {
                        final name = controller.text.trim();
                        if (name.isNotEmpty) Navigator.pop(dialogContext, name);
                      },
                      child: const Text('确定'))
                ]));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    controller.dispose();
    return value;
  }

  Future<void> _selectThemeMode(BuildContext context) async {
    final selected = await showDialog<ThemeMode>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
            title: const Text('外观模式'),
            children: ThemeMode.values
                .map((mode) => RadioListTile<ThemeMode>(
                    value: mode,
                    groupValue: store.themeMode,
                    title: Text(themeModeLabel(mode)),
                    onChanged: (value) => Navigator.pop(dialogContext, value)))
                .toList()));
    if (selected != null) await store.setThemeMode(selected);
  }
}

class _SettingCard extends StatelessWidget {
  const _SettingCard(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.onTap,
      this.trailing});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => InkWell(
      onTap: onTap,
      mouseCursor: SystemMouseCursors.click,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(children: [
            Icon(icon, color: muted, size: 20),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      style: const TextStyle(
                          color: ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 3),
                  Text(subtitle,
                      style: const TextStyle(color: muted, fontSize: 12))
                ])),
            trailing ?? const Icon(Icons.chevron_right, color: muted, size: 20)
          ])));
}

class _UpdateSettingCard extends StatefulWidget {
  const _UpdateSettingCard();

  @override
  State<_UpdateSettingCard> createState() => _UpdateSettingCardState();
}

class _UpdateSettingCardState extends State<_UpdateSettingCard> {
  final UpdateService _updateService = UpdateService();
  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();
  bool _checking = false;

  @override
  Widget build(BuildContext context) => _SettingCard(
      icon: Icons.system_update_outlined,
      title: '检查更新',
      subtitle: _checking ? '正在查询 GitHub Release…' : '查询新版本并下载当前平台安装包',
      trailing: _checking
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2))
          : null,
      onTap: _checking ? () {} : _checkForUpdates);

  Future<void> _checkForUpdates() async {
    setState(() => _checking = true);
    try {
      final results = await Future.wait([
        _packageInfo,
        _updateService.fetchLatestRelease(),
      ]);
      final packageInfo = results[0] as PackageInfo;
      final release = results[1] as AppRelease;
      if (!mounted) return;
      setState(() => _checking = false);
      if (!isVersionNewer(release.version, packageInfo.version)) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('当前已是最新版本 v${packageInfo.version}')));
        return;
      }
      await _showUpdateDialog(release, packageInfo.version);
    } catch (error) {
      if (!mounted) return;
      setState(() => _checking = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('检查更新失败：$error')));
    }
  }

  Future<void> _showUpdateDialog(
      AppRelease release, String currentVersion) async {
    final download = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
                title: Text('发现新版本 v${release.version}'),
                content: SizedBox(
                    width: 500,
                    child: SingleChildScrollView(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                          Text(
                              '当前版本 v$currentVersion · 最新版本 v${release.version}',
                              style:
                                  const TextStyle(color: muted, fontSize: 12)),
                          if (Platform.isMacOS) ...[
                            const SizedBox(height: 10),
                            const Text('打开下载后当前应用会退出，安装完成后会自动打开新版本。',
                                style: TextStyle(
                                    color: teal,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600))
                          ],
                          if (release.notes.trim().isNotEmpty) ...[
                            const SizedBox(height: 14),
                            const Text('更新内容',
                                style: TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 7),
                            SelectableText(release.notes.trim(),
                                style:
                                    const TextStyle(fontSize: 12, height: 1.5))
                          ]
                        ]))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('稍后')),
                  FilledButton.icon(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: Text(release.platformDownloadLabel))
                ]));
    if (download != true) return;
    final uri = release.platformDownloadUri;
    if (uri == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('当前 Release 没有对应平台的安装包')));
      }
      return;
    }
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法打开下载地址')));
      return;
    }
    if (opened && Platform.isMacOS) {
      // Quit before the installer replaces the app bundle. The package also
      // stops an existing copy as a fallback when opened outside the app.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      exit(0);
    }
  }
}

class SyncBackupPage extends StatefulWidget {
  const SyncBackupPage({required this.store, super.key});
  final SkillStore store;

  @override
  State<SyncBackupPage> createState() => _SyncBackupPageState();
}

class _SyncBackupPageState extends State<SyncBackupPage> {
  SkillStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    if (store.syncConfig?.isValid == true && store.remoteBackups.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) store.loadRemoteBackups();
      });
    }
  }

  @override
  Widget build(BuildContext context) => PageBody(
      title: '同步与备份',
      action: TextButton.icon(
          onPressed: () => store.setPage(4),
          icon: const Icon(Icons.arrow_back, size: 16),
          label: const Text('设置')),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardShell(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.save_outlined, color: teal),
            SizedBox(width: 9),
            Text('本地备份',
                style: TextStyle(
                    color: ink, fontSize: 16, fontWeight: FontWeight.w600))
          ]),
          const SizedBox(height: 10),
          const ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('本地自动保存', style: TextStyle(color: ink, fontSize: 13)),
              subtitle: Text('每次修改会自动保存到本机，无需手动操作。',
                  style: TextStyle(color: muted, fontSize: 12)),
              trailing: Icon(Icons.check_circle, color: teal)),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
                onPressed: () => _export(context),
                icon: const Icon(Icons.file_upload_outlined, size: 17),
                label: const Text('导出本地备份')),
            OutlinedButton.icon(
                onPressed: () => _import(context),
                icon: const Icon(Icons.file_download_outlined, size: 17),
                label: const Text('导入本地备份'))
          ])
        ])),
        const SizedBox(height: 16),
        CardShell(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.cloud_outlined, color: teal),
            SizedBox(width: 9),
            Text('WebDAV 云同步',
                style: TextStyle(
                    color: ink, fontSize: 16, fontWeight: FontWeight.w600))
          ]),
          const SizedBox(height: 10),
          if (store.newerRemoteBackup != null) ...[
            Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: const Color(0xfffff4e5),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xffffd59a))),
                child: Row(children: [
                  const Icon(Icons.cloud_download_outlined,
                      color: gold, size: 20),
                  const SizedBox(width: 9),
                  Expanded(
                      child: Text(
                          store.hasSyncConflict
                              ? '本地和云端都有修改：${store.newerRemoteBackup!.name}'
                              : '发现较新的云端备份：${store.newerRemoteBackup!.name}',
                          style: const TextStyle(
                              color: ink, fontWeight: FontWeight.w600))),
                  if (store.hasSyncConflict) ...[
                    TextButton(
                        onPressed: store.syncBusy || store.restoreBusy
                            ? null
                            : () => resolveSyncConflict(
                                context, store, store.newerRemoteBackup!),
                        child: const Text('处理冲突'))
                  ] else
                    TextButton(
                        onPressed: store.restoreBusy
                            ? null
                            : () => confirmRemoteBackupRestore(
                                context, store, store.newerRemoteBackup!),
                        child: const Text('恢复'))
                ])),
            const SizedBox(height: 10)
          ],
          ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(store.syncConfig?.isValid == true ? '已配置' : '尚未配置',
                  style: const TextStyle(color: ink, fontSize: 13)),
              subtitle: Text(
                  store.syncConfig?.isValid == true
                      ? '${store.syncConfig!.url}\n${store.syncMessage ?? '可在多个设备间同步数据'}'
                      : '配置 WebDAV 地址、账号、远程路径和自动同步间隔',
                  style: const TextStyle(color: muted, fontSize: 12)),
              trailing: TextButton(
                  onPressed: () => _configureSync(context),
                  child: const Text('配置'))),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
                onPressed: store.syncBusy ? null : () => _syncNow(context),
                icon: const Icon(Icons.sync, size: 17),
                label: Text(store.syncBusy ? '同步中…' : '立即同步')),
            OutlinedButton.icon(
                onPressed:
                    store.backupCheckBusy ? null : () => _loadBackups(context),
                icon: const Icon(Icons.history, size: 17),
                label: Text(store.backupCheckBusy ? '读取中…' : '远程备份'))
          ]),
          const SizedBox(height: 14),
          const Divider(height: 1),
          Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Row(children: [
                const Expanded(
                    child: Text('远程备份列表',
                        style: TextStyle(
                            color: ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w600))),
                IconButton(
                    tooltip: '刷新远程备份',
                    onPressed: store.backupCheckBusy
                        ? null
                        : () => _loadBackups(context),
                    icon: store.backupCheckBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.refresh, size: 19))
              ])),
          if (store.remoteBackups.isEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Center(
                    child: Text(
                        store.syncConfig?.isValid == true
                            ? '暂无远程备份，点击刷新重新读取'
                            : '配置并测试 WebDAV 后，这里会显示远程备份',
                        style: const TextStyle(color: muted, fontSize: 12))))
          else
            ...store.remoteBackups.asMap().entries.map((entry) =>
                _RemoteBackupListTile(
                    backup: entry.value,
                    isLatest: entry.key == 0,
                    isCurrent:
                        entry.value.path == store.currentRemoteBackupPath,
                    onRestore: store.syncBusy || store.restoreBusy
                        ? null
                        : () => confirmRemoteBackupRestore(
                            context, store, entry.value)))
        ]))
      ]));

  Future<void> _export(BuildContext context) async {
    final ok = await store.exportBackup();
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(ok ? '备份已导出' : '已取消导出')));
    }
  }

  Future<void> _import(BuildContext context) async {
    try {
      final ok = await store.importBackup();
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(ok ? '备份已恢复' : '已取消恢复')));
      }
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('备份文件格式无法读取')));
      }
    }
  }

  Future<void> _syncNow(BuildContext context) async {
    await store.syncNow();
    if (context.mounted && store.syncMessage != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(store.syncMessage!)));
    }
  }

  Future<void> _loadBackups(BuildContext context) async {
    await store.loadRemoteBackups();
    if (context.mounted && store.syncMessage != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(store.syncMessage!)));
    }
  }

  Future<void> _configureSync(BuildContext context) async {
    final config = store.syncConfig;
    final url = TextEditingController(
        text: config?.url ?? 'https://dav.jianguoyun.com/dav/');
    final username = TextEditingController(text: config?.username ?? '');
    final password = TextEditingController(text: config?.password ?? '');
    final remotePath = TextEditingController(
        text: config?.remotePath ?? defaultWebDavBackupPath);
    var autoMinutes = config?.autoSyncMinutes ?? 0;
    var testing = false;
    String? testResult;
    SyncConfig draftConfig() => SyncConfig(
        url: url.text,
        username: username.text,
        password: password.text,
        remotePath: remotePath.text,
        autoSyncMinutes: autoMinutes);
    final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, setState) => AlertDialog(
                  title: const Text('WebDAV 同步配置'),
                  content: SizedBox(
                      width: 480,
                      child: SingleChildScrollView(
                          child: Column(children: [
                        TextField(
                            controller: url,
                            decoration:
                                const InputDecoration(labelText: 'WebDAV 地址')),
                        const SizedBox(height: 10),
                        TextField(
                            controller: username,
                            decoration: const InputDecoration(labelText: '账号')),
                        const SizedBox(height: 10),
                        TextField(
                            controller: password,
                            obscureText: true,
                            decoration:
                                const InputDecoration(labelText: '密码 / 应用密码')),
                        const SizedBox(height: 10),
                        TextField(
                            controller: remotePath,
                            decoration:
                                const InputDecoration(labelText: '远程备份路径')),
                        const SizedBox(height: 10),
                        _LabeledFilterDropdown<int>(
                            label: '自动同步间隔',
                            value: autoMinutes,
                            values: const [0, 5, 15, 30, 60],
                            width: 480,
                            itemLabel: (value) =>
                                value == 0 ? '关闭' : '每 $value 分钟',
                            onChanged: (value) =>
                                setState(() => autoMinutes = value ?? 0)),
                        if (testResult != null) ...[
                          const SizedBox(height: 10),
                          Align(
                              alignment: Alignment.centerLeft,
                              child: Text(testResult!,
                                  style: TextStyle(
                                      color: testResult == '连接成功'
                                          ? teal
                                          : Theme.of(context).colorScheme.error,
                                      fontSize: 12)))
                        ]
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('取消')),
                    OutlinedButton.icon(
                        onPressed: testing
                            ? null
                            : () async {
                                setState(() {
                                  testing = true;
                                  testResult = null;
                                });
                                final ok = await store
                                    .testSyncConnection(draftConfig());
                                if (!dialogContext.mounted) return;
                                setState(() {
                                  testing = false;
                                  testResult = store.syncMessage ??
                                      (ok ? '连接成功' : '连接失败');
                                });
                              },
                        icon: testing
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.wifi_tethering, size: 17),
                        label: Text(testing ? '测试中…' : '测试连接')),
                    FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('保存'))
                  ],
                )));
    if (saved == true) {
      await store.saveSyncConfig(draftConfig());
      if (store.syncConfig?.isValid == true) await store.loadRemoteBackups();
    }
    url.dispose();
    username.dispose();
    password.dispose();
    remotePath.dispose();
  }
}

class _RemoteBackupListTile extends StatelessWidget {
  const _RemoteBackupListTile({
    required this.backup,
    required this.isLatest,
    required this.isCurrent,
    required this.onRestore,
  });

  final RemoteBackup backup;
  final bool isLatest;
  final bool isCurrent;
  final VoidCallback? onRestore;

  @override
  Widget build(BuildContext context) => ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: const Icon(Icons.backup_outlined, size: 18, color: muted),
      title: Row(children: [
        Expanded(
            child: Text(backup.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12))),
        if (isCurrent) ...[
          const SizedBox(width: 6),
          const _BackupVersionBadge(label: '当前版本', emphasized: true)
        ],
        if (isLatest) ...[
          const SizedBox(width: 6),
          const _BackupVersionBadge(label: '最新版本')
        ]
      ]),
      subtitle: Text(backup.modifiedAt?.toLocal().toString() ?? '时间未知',
          style: const TextStyle(fontSize: 11, color: muted)),
      trailing: TextButton(onPressed: onRestore, child: const Text('恢复')));
}

class _BackupVersionBadge extends StatelessWidget {
  const _BackupVersionBadge({required this.label, this.emphasized = false});

  final String label;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
            color: emphasized
                ? scheme.primaryContainer
                : scheme.surfaceContainerLow,
            border: Border.all(
                color: emphasized ? scheme.primary : scheme.outlineVariant),
            borderRadius: BorderRadius.circular(5)),
        child: Text(label,
            style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: emphasized
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant)));
  }
}

Future<void> resolveSyncConflict(
    BuildContext context, SkillStore store, RemoteBackup backup) async {
  var choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
            title: const Text('同步冲突'),
            content: Text(
                '检测到本地和云端都在“${backup.name}”之前发生了修改。\n\n自动合并：合并双方互不冲突的修改；同一项同时修改时会列出冲突。\n保留本地：将当前本地数据上传为新版本，云端旧版本仍会保留在历史备份中。\n使用云端：用云端版本替换当前本地数据。'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消')),
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, 'merge'),
                  child: const Text('自动合并')),
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, 'remote'),
                  child: const Text('使用云端')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, 'local'),
                  child: const Text('保留本地并上传'))
            ],
          ));
  if (!context.mounted || choice == null) return;
  if (choice == 'merge') {
    final result = await store.mergeRemoteChanges(backup);
    if (result.merged) {
      if (context.mounted && store.syncMessage != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(store.syncMessage!)));
      }
      return;
    }
    if (!context.mounted) return;
    if (result.conflicts.isNotEmpty) {
      final conflictLabels = result.conflicts
          .map(store.describeSyncConflict)
          .toSet()
          .take(8)
          .join('\n');
      choice = await showDialog<String>(
          context: context,
          builder: (dialogContext) => AlertDialog(
                title: const Text('无法自动合并'),
                content: Text(
                    '以下 ${result.conflicts.length} 项在本地和云端都被修改：\n\n$conflictLabels${result.conflicts.length > 8 ? '\n……' : ''}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: const Text('取消')),
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, 'remote'),
                      child: const Text('使用云端')),
                  FilledButton(
                      onPressed: () => Navigator.pop(dialogContext, 'local'),
                      child: const Text('保留本地并上传'))
                ],
              ));
      if (!context.mounted || choice == null) return;
    } else {
      if (context.mounted && store.syncMessage != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(store.syncMessage!)));
      }
      return;
    }
  }
  if (choice == 'local') {
    await store.syncNow(overwriteRemoteConflict: true);
  } else if (choice == 'remote') {
    await store.restoreRemoteBackup(backup);
  }
  if (context.mounted && store.syncMessage != null) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(store.syncMessage!)));
  }
}

Future<void> confirmRemoteBackupRestore(
    BuildContext context, SkillStore store, RemoteBackup backup) async {
  final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
            title: const Text('恢复远程备份'),
            content: Text(
                '本地角色、首领、技能和重数将被“${backup.name}”替换。恢复不会自动上传；如需保留当前本地数据，请先手动同步或导出备份。'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialogContext, false),
                  child: const Text('取消')),
              FilledButton(
                  onPressed: () => Navigator.pop(dialogContext, true),
                  child: const Text('恢复'))
            ],
          ));
  if (confirmed != true) return;
  final restored = await store.restoreRemoteBackup(backup);
  if (context.mounted && store.syncMessage != null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(store.syncMessage ?? (restored ? '已恢复' : '恢复失败'))));
  }
}

class MetricCard extends StatelessWidget {
  const MetricCard(
      {required this.label,
      required this.value,
      required this.accent,
      required this.icon,
      this.width,
      this.height,
      this.onTap,
      this.flat = false,
      super.key});
  final String label, value;
  final Color accent;
  final IconData icon;
  final double? width;
  final double? height;
  final VoidCallback? onTap;
  final bool flat;
  @override
  Widget build(BuildContext context) => flat ? _flatMetric() : SizedBox(
      width: width ?? 180,
      height: height,
      child: Material(
          color: Colors.white,
          shape: RoundedRectangleBorder(
              side: const BorderSide(color: line),
              borderRadius: BorderRadius.circular(8)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
              onTap: onTap,
              mouseCursor: onTap == null
                  ? SystemMouseCursors.basic
                  : SystemMouseCursors.click,
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              splashColor: Colors.transparent,
              child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                              child: Text(label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: muted, fontSize: 12, height: 1.25))),
                          const SizedBox(width: 6),
                          Icon(icon, color: accent, size: 18),
                        ]),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(value,
                                  style: const TextStyle(
                                      color: ink,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w600)))),
                          if (onTap != null)
                            const Icon(Icons.chevron_right, color: muted, size: 16)
                        ])
                      ])))));
  Widget _flatMetric() => SizedBox(
      width: width ?? 180,
      // A flat metric always has a bounded height so both text lines
      // can scale within their allocated space at larger text scales.
      height: height ?? 56,
      child: InkWell(
        onTap: onTap,
        splashFactory: NoSplash.splashFactory,
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                flex: 4,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(label,
                      maxLines: 1,
                      style: const TextStyle(color: muted, fontSize: 12)),
                ),
              ),
              const SizedBox(height: 3),
              Expanded(
                flex: 6,
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(value,
                            maxLines: 1,
                            style: const TextStyle(
                                color: ink,
                                fontSize: 20,
                                fontWeight: FontWeight.w600)),
                      ),
                    ),
                    if (onTap != null)
                      const Icon(Icons.chevron_right, size: 15, color: muted),
                  ],
                ),
              ),
            ],
          ),
        ),
      ));

}

class CardShell extends StatelessWidget {
  const CardShell(
      {required this.child,
      super.key,
      this.padding = const EdgeInsets.all(18)});
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
      padding: padding,
      decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: line)),
      child: child);
}

class InfoItem extends StatelessWidget {
  const InfoItem({required this.label, required this.value, super.key});
  final String label, value;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: 116,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: muted, fontSize: 11)),
        const SizedBox(height: 5),
        Text(value,
            style: const TextStyle(color: ink, fontWeight: FontWeight.w800))
      ]));
}

class RankBadge extends StatelessWidget {
  const RankBadge({required this.rank, this.plain = false, super.key});
  final int rank;
  final bool plain;
  @override
  Widget build(BuildContext context) {
    final color = rank >= 10
        ? teal
        : rank >= 9
            ? purple
            : rank > 0
                ? gold
                : muted;
    if (plain) {
      return Text(rank == 0 ? '未学' : '$rank 重',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: color, fontWeight: FontWeight.w700, fontSize: 12));
    }
    return Container(
        width: 58,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
            color: softSurface,
            borderRadius: BorderRadius.circular(5)),
        child: Text(rank == 0 ? '未学' : '$rank重',
            style: TextStyle(
                color: color, fontWeight: FontWeight.w800, fontSize: 12)));
  }
}

class StatPill extends StatelessWidget {
  const StatPill({required this.label, super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
          color: softSurface,
          borderRadius: BorderRadius.circular(7)),
      child: Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
              color: muted, fontSize: 11, fontWeight: FontWeight.w700)));
}

class SkillChip extends StatelessWidget {
  const SkillChip(
      {required this.name,
      required this.onTap,
      this.purple = false,
      super.key});
  final String name;
  final VoidCallback onTap;
  final bool purple;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
              color: purple ? const Color(0xfff4edfb) : softSurface,
              borderRadius: BorderRadius.circular(8),
              border:
                  Border.all(color: purple ? const Color(0xffdec9f2) : line)),
          child: _CatalogName(name,
              style: TextStyle(
                  color: purple ? purpleColor : ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w600))));
}

const purpleColor = purple;
String formatNumber(num value) => value
    .round()
    .toString()
    .replaceAllMapped(RegExp(r'(?<=\d)(?=(\d{3})+$)'), (match) => ',');

class _RankPicker extends StatelessWidget {
  const _RankPicker(
      {required this.value,
      required this.maxRank,
      required this.onChanged,
      this.width = 112,
      this.allowZero = true});
  final int value;
  final int maxRank;
  final ValueChanged<int> onChanged;
  final double width;
  final bool allowZero;

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        _FilterDropdown<int>(
            value: value,
            values: [
              ...List.generate(maxRank, (index) => maxRank - index),
              if (allowZero) 0
            ],
            itemLabel: (rank) => rank == 0 ? '未学习' : '$rank 重',
            width: width,
            onChanged: (rank) {
              if (rank != null) onChanged(rank);
            }),
        const SizedBox(width: 4),
        Column(mainAxisSize: MainAxisSize.min, children: [
          _RankStepButton(
              icon: Icons.keyboard_arrow_up,
              tooltip: '增加一重',
              onPressed: value < maxRank ? () => onChanged(value + 1) : null),
          _RankStepButton(
              icon: Icons.keyboard_arrow_down,
              tooltip: '减少一重',
              onPressed: value > (allowZero ? 0 : 1)
                  ? () => onChanged(value - 1)
                  : null),
        ])
      ]);
}

class _RankStepButton extends StatelessWidget {
  const _RankStepButton(
      {required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => SizedBox(
      width: 25,
      height: 20,
      child: IconButton(
          tooltip: tooltip,
          onPressed: onPressed,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 25, height: 20),
          style: IconButton.styleFrom(
              foregroundColor: teal,
              disabledForegroundColor: muted.withValues(alpha: .35),
              backgroundColor: softSurface,
              disabledBackgroundColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(5))),
          iconSize: 17,
          icon: Icon(icon)));
}

Future<void> showSkillRankDialog(BuildContext context, SkillStore store,
    CharacterData character, String skillName,
    {required String displayName}) async {
  var selectedLevel = store.skillLevelForName(character.id, skillName);
  await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
                  title: Text(displayName),
                  content: Row(children: [
                    const Text('当前重数'),
                    const Spacer(),
                    _RankPicker(
                        value: selectedLevel,
                        maxRank: store.maxSkillRank,
                        onChanged: (value) =>
                            setState(() => selectedLevel = value))
                  ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () {
                          store.setLevelForSkillName(
                              character.id, skillName, selectedLevel);
                          Navigator.pop(context);
                        },
                        child: const Text('保存'))
                  ])));
}

Future<void> showSkillDialog(
    BuildContext context, SkillStore store, Skill skill) async {
  var selectedLevel = store.level(store.selectedCharacterId, skill.id);
  await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
                  title: Text(skill.name),
                  content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(store.bossForSkill(skill.id)?.name ?? '技能',
                            style: const TextStyle(color: muted, fontSize: 12)),
                        const SizedBox(height: 14),
                        Row(children: [
                          const Text('当前重数',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w400)),
                          const Spacer(),
                          _RankPicker(
                              value: selectedLevel,
                              maxRank: store.maxSkillRank,
                              onChanged: (value) =>
                                  setState(() => selectedLevel = value))
                        ])
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () {
                          store.setLevel(skill.id, selectedLevel);
                          Navigator.pop(context);
                        },
                        child: const Text('保存'))
                  ])));
}

Future<void> _showControllerDialog({
  required BuildContext context,
  required WidgetBuilder builder,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<void>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: builder);
  await navigator.push(route);
  await route.completed;
}

Future<void> showImportantDialog(BuildContext context, SkillStore store) async {
  final skillNames = store.bosses
      .expand((boss) => boss.skills)
      .map((skill) => skill.name)
      .toSet()
      .toList()
    ..sort();
  final controller = TextEditingController();
  String? errorText;
  await _showControllerDialog(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
                  title: const Text('添加重要技能'),
                  content: skillNames.isEmpty
                      ? const Text('暂无可关注的技能，请等待首领技能数据更新。')
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          _NameAutocomplete(
                              controller: controller,
                              names: skillNames,
                              width: math.min(
                                  300.0, MediaQuery.sizeOf(context).width - 96),
                              hint: '从已有技能中搜索技能',
                              compactHint: '搜索已有技能'),
                          if (errorText != null) ...[
                            const SizedBox(height: 8),
                            Align(
                                alignment: Alignment.centerLeft,
                                child: Text(errorText!,
                                    style: const TextStyle(
                                        color: Colors.redAccent, fontSize: 12)))
                          ]
                        ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: skillNames.isEmpty
                            ? null
                            : () {
                                final name = controller.text.trim();
                                if (!skillNames.contains(name)) {
                                  setState(() => errorText = '请选择已有技能');
                                  return;
                                }
                                if (store.importantSkills.contains(name)) {
                                  setState(() => errorText = '该技能已经添加');
                                  return;
                                }
                                store.addImportantSkill(name);
                                Navigator.pop(context);
                              },
                        child: const Text('添加'))
                  ])));
  controller.dispose();
}

Future<void> showRemoveImportantSkillDialog(
    BuildContext context, SkillStore store, String skillName) async {
  final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
              title: const Text('移除重要技能'),
              content: Text('确定将「$skillName」从重要技能中移除吗？\n不会删除首领技能或角色重数。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: const Text('取消')),
                FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: const Text('移除'))
              ]));
  if (confirmed == true) store.removeImportantSkill(skillName);
}

Future<void> showCharacterDialog(BuildContext context, SkillStore store,
    {CharacterData? character}) async {
  final name = TextEditingController(text: character?.name ?? '');
  final swapPoints =
      TextEditingController(text: '${character?.swapPoints ?? 0}');
  final trainingBookStock = TextEditingController(
      text: character?.trainingBookStock?.toString() ?? '');
  String? trainingBookStockError;
  var gender = character?.gender ?? '女性';
  var school = normalizeSchool(character?.school ?? '未设置');
  var mind = normalizeMind(character?.mind ?? '未设置');
  var position = normalizePosition(character?.position ?? '输出');
  var weeklyCompleted = character?.weeklyCompleted ?? false;
  String? swapPointsError;
  final initialMinds = schoolMindPositions[school];
  if (initialMinds != null) {
    if (!initialMinds.containsKey(mind)) mind = initialMinds.keys.first;
    position = initialMinds[mind]!;
  } else {
    school = '未设置';
    mind = '未设置';
  }
  var initialSkillLevel = 1;
  String? importing;
  final importedLevels = <String, int>{};
  if (character != null) {
    final recordedLevels =
        character.levels.values.where((level) => level > 0).toList();
    if (recordedLevels.isNotEmpty) {
      initialSkillLevel = recordedLevels
          .reduce((lowest, level) => level < lowest ? level : lowest);
      initialSkillLevel =
          initialSkillLevel.clamp(1, store.maxSkillRank).toInt();
    }
    for (final boss in store.bosses) {
      for (final skill in boss.skills) {
        importedLevels[skill.name] = store.level(character.id, skill.id);
      }
    }
  }
  await _showControllerDialog(
      context: context,
      builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
                  scrollable: true,
                  title: Text(character == null ? '新增角色' : '编辑角色'),
                  content: SizedBox(
                      width: 440,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Align(
                            alignment: Alignment.centerLeft,
                            child: Text('角色名称', style: formLabelStyle)),
                        const SizedBox(height: 5),
                        TextField(
                            controller: name,
                            decoration: const InputDecoration()),
                        const SizedBox(height: 12),
                        Wrap(spacing: 10, runSpacing: 12, children: [
                          _LabeledFilterDropdown<String>(
                              label: '角色性别',
                              value: gender,
                              values: const ['女性', '男性'],
                              width: 215,
                              itemLabel: (value) => value,
                              onChanged: (value) =>
                                  setState(() => gender = value ?? gender)),
                          _LabeledFilterDropdown<String>(
                              label: '门派',
                              value: school,
                              values: schoolOptions,
                              width: 215,
                              itemLabel: (value) => value,
                              itemIcon: _schoolFilterIcon,
                              onChanged: (value) => setState(() {
                                    school = value ?? school;
                                    final minds = schoolMindPositions[school];
                                    mind = minds?.keys.firstOrNull ?? '未设置';
                                    position = minds?[mind] ?? '输出';
                                  })),
                          _LabeledFilterDropdown<String>(
                              label: '心法',
                              value: mind,
                              values: school == '未设置'
                                  ? const ['未设置']
                                  : schoolMindPositions[school]!.keys.toList(),
                              width: 215,
                              itemLabel: (value) => value,
                              itemIcon: _mindFilterIcon,
                              onChanged: (value) => setState(() {
                                    mind = value ?? mind;
                                    position = schoolMindPositions[school]
                                            ?[mind] ??
                                        position;
                                  })),
                          _LabeledFilterDropdown<String>(
                              label: '定位',
                              value: position,
                              values: school == '未设置' || mind == '未设置'
                                  ? positionOptions
                                  : [schoolMindPositions[school]![mind]!],
                              width: 215,
                              itemLabel: (value) => value,
                              onChanged: (value) =>
                                  setState(() => position = value ?? position)),
                          SizedBox(
                              width: 215,
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text('换将点', style: formLabelStyle),
                                    const SizedBox(height: 5),
                                    TextField(
                                        controller: swapPoints,
                                        keyboardType: TextInputType.number,
                                        inputFormatters: [
                                          FilteringTextInputFormatter.digitsOnly
                                        ],
                                        onChanged: (_) => setState(
                                            () => swapPointsError = null),
                                        decoration: InputDecoration(
                                            errorText: swapPointsError))
                                  ])),
                          SizedBox(
                              width: 215,
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Text('现有通本（本）', style: formLabelStyle),
                                    const SizedBox(height: 5),
                                    TextField(
                                        controller: trainingBookStock,
                                        keyboardType: TextInputType.number,
                                        inputFormatters: [
                                          FilteringTextInputFormatter.digitsOnly
                                        ],
                                        onChanged: (_) => setState(
                                            () => trainingBookStockError = null),
                                        decoration: InputDecoration(
                                            hintText: '留空不限制',
                                            errorText: trainingBookStockError))
                                  ])),
                          SizedBox(
                              width: 215,
                              child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const SizedBox(height: 18),
                                    InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () => setState(() =>
                                            weeklyCompleted = !weeklyCompleted),
                                        child: Container(
                                            height: 42,
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8),
                                            decoration: BoxDecoration(
                                                color: softSurface,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                border:
                                                    Border.all(color: line)),
                                            child: Row(children: [
                                              Checkbox(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  value: weeklyCompleted,
                                                  onChanged: (value) =>
                                                      setState(() =>
                                                          weeklyCompleted =
                                                              value ?? false)),
                                              const SizedBox(width: 2),
                                              const Text('本周 CD',
                                                  style: TextStyle(
                                                      color: ink, fontSize: 13))
                                            ])))
                                  ])),
                          _LabeledFilterDropdown<int>(
                              label: '全部技能重数',
                              value: initialSkillLevel,
                              values: List.generate(store.maxSkillRank,
                                  (index) => store.maxSkillRank - index),
                              width: 215,
                              itemLabel: (value) => '$value 重',
                              onChanged: (value) => setState(() {
                                    initialSkillLevel =
                                        value ?? initialSkillLevel;
                                    if (character != null) {
                                      for (final boss in store.bosses) {
                                        for (final skill in boss.skills) {
                                          importedLevels[skill.name] =
                                              initialSkillLevel;
                                        }
                                      }
                                    }
                                  }))
                        ]),
                        const SizedBox(height: 14),
                        Row(children: [
                          Expanded(
                              child: OutlinedButton.icon(
                                  onPressed: importing == null
                                      ? () async {
                                          setState(() => importing = 'excel');
                                          try {
                                            final data =
                                                await pickCharacterExcelData(
                                                    store.maxSkillRank);
                                            if (data == null) return;
                                            final levels =
                                                excelSkillLevelsForDraft(store, data,
                                                    isNewCharacter: character == null);
                                            setState(() {
                                              if (name.text.trim().isEmpty) {
                                                name.text = data.name;
                                              }
                                              gender = data.gender;
                                              if (character == null) {
                                                importedLevels.clear();
                                              }
                                              importedLevels.addAll(levels);
                                              importing = null;
                                            });
                                            if (context.mounted) {
                                              await showCharacterDraftPreview(
                                                  context,
                                                  store,
                                                  importedLevels,
                                                  initialSkillLevel,
                                                  gender);
                                            }
                                          } on FormatException catch (error) {
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(SnackBar(
                                                      content:
                                                          Text(error.message)));
                                            }
                                          } catch (_) {
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(const SnackBar(
                                                      content: Text(
                                                          'Excel 导入失败，请确认文件格式')));
                                            }
                                          } finally {
                                            if (context.mounted &&
                                                importing != null) {
                                              setState(() => importing = null);
                                            }
                                          }
                                        }
                                      : null,
                                  icon: importing == 'excel'
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2))
                                      : const Icon(Icons.upload_file_outlined,
                                          size: 17),
                                  label: Text(importing == 'excel'
                                      ? '处理中'
                                      : '导入 Excel'))),
                          const SizedBox(width: 10),
                          Expanded(
                              child: OutlinedButton.icon(
                                  onPressed: importing == null
                                      ? () async {
                                          setState(() => importing = 'image');
                                          try {
                                            final levels =
                                                await pickCharacterImageLevels(
                                                    store, gender);
                                            if (levels == null ||
                                                !context.mounted) return;
                                            setState(() {
                                              importedLevels
                                                ..clear()
                                                ..addAll(imageSkillLevelsForDraft(
                                                    store, gender, levels));
                                              importing = null;
                                            });
                                            if (context.mounted) {
                                              await showCharacterDraftPreview(
                                                  context,
                                                  store,
                                                  importedLevels,
                                                  initialSkillLevel,
                                                  gender,
                                                  recognizedFromImage:
                                                      levels.length);
                                            }
                                          } catch (error) {
                                            if (context.mounted) {
                                              ScaffoldMessenger.of(context)
                                                  .showSnackBar(SnackBar(
                                                      content: Text(error
                                                          .toString()
                                                          .replaceFirst(
                                                              'FormatException: ',
                                                              ''))));
                                            }
                                          } finally {
                                            if (context.mounted &&
                                                importing != null) {
                                              setState(() => importing = null);
                                            }
                                          }
                                        }
                                      : null,
                                  icon: importing == 'image'
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2))
                                      : const Icon(Icons.image_outlined,
                                          size: 17),
                                  label: Text(
                                      importing == 'image' ? '处理中' : '导入图片')))
                        ]),
                        const SizedBox(height: 10),
                        SizedBox(
                            width: double.infinity,
                            child: TextButton.icon(
                                onPressed: importing == null
                                    ? () => showCharacterDraftPreview(
                                        context,
                                        store,
                                        importedLevels,
                                        initialSkillLevel,
                                        gender)
                                    : null,
                                icon: const Icon(Icons.preview_outlined,
                                    size: 17),
                                label: const Text('预览技能与属性'))),
                        const SizedBox(height: 12),
                        const Align(
                            alignment: Alignment.centerLeft,
                            child: Text('精神值和耐力值会根据技能重数自动计算，无需手动录入。',
                                style: TextStyle(color: muted, fontSize: 12))),
                        if (character != null) ...[
                          const SizedBox(height: 18),
                          SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.redAccent,
                                      side: const BorderSide(
                                          color: Colors.redAccent)),
                                  onPressed: store.characters.length <= 1
                                      ? null
                                      : () async {
                                          final removed =
                                              await showDeleteCharacterDialog(
                                                  context, store, character);
                                          if (removed && context.mounted) {
                                            Navigator.pop(context);
                                          }
                                        },
                                  icon: const Icon(Icons.delete_outline,
                                      size: 17),
                                  label: const Text('删除角色')))
                        ]
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: importing == null
                            ? () {
                                final parsedSwapPoints =
                                    int.tryParse(swapPoints.text);
                                if (parsedSwapPoints == null ||
                                    parsedSwapPoints < 0) {
                                  setState(
                                      () => swapPointsError = '请输入大于等于 0 的整数');
                                  return;
                                }
                                final stockText = trainingBookStock.text.trim();
                                final parsedStock = int.tryParse(stockText);
                                if (stockText.isNotEmpty &&
                                    (parsedStock == null || parsedStock < 0)) {
                                  setState(() => trainingBookStockError = '请输入大于等于 0 的整数');
                                  return;
                                }
                                if (character == null) {
                                  store.addCharacter(
                                      name: name.text,
                                      gender: gender,
                                      school: school,
                                      mind: mind,
                                      position: position,
                                      swapPoints: parsedSwapPoints,
                                      trainingBookStock: parsedStock,
                                      weeklyCompleted: weeklyCompleted,
                                      initialSkillLevel: initialSkillLevel,
                                      skillLevelsByName: importedLevels);
                                } else {
                                  store.updateCharacter(character,
                                      name: name.text,
                                      gender: gender,
                                      school: school,
                                      mind: mind,
                                      position: position,
                                      swapPoints: parsedSwapPoints,
                                      trainingBookStock: parsedStock,
                                      clearTrainingBookStock: stockText.isEmpty,
                                      weeklyCompleted: weeklyCompleted,
                                      skillLevelsByName: importedLevels);
                                }
                                Navigator.pop(context);
                              }
                            : null,
                        child: const Text('保存'))
                  ])));
  name.dispose();
  swapPoints.dispose();
  trainingBookStock.dispose();
}

Future<CharacterExcelData?> pickCharacterExcelData(int maxSkillRank) async {
  final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['xlsx'],
      withData: false);
  if (picked == null) return null;
  final file = picked.files.single;
  final path = file.path;
  if (path == null) throw const FormatException('无法读取 Excel 文件');
  final source = File(path);
  final size = await source.length();
  if (size > 20 * 1024 * 1024) {
    throw const FormatException('Excel 文件过大，请选择小于 20 MB 的角色技能表');
  }
  final bytes = await source.readAsBytes();
  return Isolate.run(
          () => CharacterExcelParser.parse(bytes, maxSkillRank: maxSkillRank))
      .timeout(const Duration(seconds: 20),
          onTimeout: () => throw const FormatException('Excel 解析超时，请检查文件是否损坏'));
}

Future<Map<String, int>?> pickCharacterImageLevels(
    SkillStore store, String gender) async {
  final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp']);
  if (picked == null) return null;
  final path = picked.files.single.path;
  if (path == null) throw const FormatException('无法读取图片');
  if (!Platform.isMacOS && !Platform.isWindows) {
    throw const FormatException('当前图片识别支持 macOS 和 Windows');
  }
  String ocrPath = path;
  Directory? temporaryDirectory;
  final imageSize = await File(path).length();
  if (imageSize > 25 * 1024 * 1024) {
    throw const FormatException('图片文件过大，请选择小于 25 MB 的截图');
  }
  String? paddleError;
  if (Platform.isWindows) {
    try {
      final paddleRaw = await recognizePaddleImageInIsolate(path);
      final paddle = parseCharacterImageOcr(paddleRaw, store, gender);
      if (paddle.isNotEmpty) return paddle;
    } catch (error) {
      paddleError = '$error';
    }
  }
  // Windows enlarges narrow screenshots during native decoding, avoiding a
  // temporary file that Windows OCR could not open on some installations.
  if (Platform.isMacOS) {
    try {
      final prepared = await Isolate.run(() => _prepareOcrImage(path));
      if (prepared != null) {
        ocrPath = prepared;
        temporaryDirectory = File(prepared).parent;
      }
    } catch (_) {
      // Native OCR can still try the original image when preprocessing fails.
    }
  }
  const channel = MethodChannel('baizhan_skill/ocr');
  Future<List<dynamic>> recognize(String imagePath) async {
    if (!await File(imagePath).exists()) {
      throw FormatException('识别图片不存在：$imagePath');
    }
    return await channel.invokeListMethod<dynamic>('recognizeText', {
          'path': File(imagePath).absolute.path
        }).timeout(const Duration(seconds: 45),
            onTimeout: () => throw const FormatException(
                '图片识别超时，请裁剪图片后重试，并确认系统已安装简体中文 OCR')) ??
        const [];
  }

  Future<List<dynamic>> recognizeWithFallback() async {
    if (ocrPath == path) return recognize(path);
    try {
      return await recognize(ocrPath);
    } on PlatformException {
      // Some Windows installations cannot open the generated temporary PNG.
      return recognize(path);
    } on FormatException {
      return recognize(path);
    }
  }

  try {
    final raw = await recognizeWithFallback();
    final system = parseCharacterImageOcr(raw, store, gender);
    if (system.isNotEmpty) return system;
    throw const FormatException('没有识别到首领管理中的技能');
  } catch (error) {
    if (paddleError == null) rethrow;
    throw FormatException('PaddleOCR 不可用：$paddleError；系统识别也未成功：$error');
  } finally {
    if (temporaryDirectory != null) {
      try {
        await temporaryDirectory.delete(recursive: true);
      } catch (_) {}
    }
  }
}

Future<List<Map<String, Object>>> recognizePaddleImageInIsolate(String path) =>
    Isolate.run(() => recognizePaddleImage(path));

Future<List<Map<String, Object>>> recognizePaddleImage(String path) async {
  final modelDir = Directory(Platform.environment['BAIZHAN_OCR_MODEL_DIR'] ??
      '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}model');
  final det = File('${modelDir.path}${Platform.pathSeparator}det.onnx');
  final rec = File('${modelDir.path}${Platform.pathSeparator}inference.onnx');
  final dict =
      File('${modelDir.path}${Platform.pathSeparator}ppocr_v6_dict.txt');
  if (![det, rec, dict].every((file) => file.existsSync())) {
    throw const FormatException('缺少 PaddleOCR 模型文件');
  }
  final ocr = PaddleOcr();
  Directory? temp;
  try {
    final initialized = await ocr.initialize(
        detModelPath: det.path, recModelPath: rec.path, dictPath: dict.path);
    if (!initialized) throw const FormatException('PaddleOCR 模型初始化失败');
    final segments = <({String file, int top, int height, double scale})>[];
    var sourceWidth = 0;
    var sourceHeight = 0;
    final sourceFile = File(path);
    if (sourceFile.lengthSync() <= 5 * 1024 * 1024) {
      final source = img.decodeImage(sourceFile.readAsBytesSync());
      sourceWidth = source?.width ?? 0;
      sourceHeight = source?.height ?? 0;
      if (source != null && source.width < 900 && source.height > 700) {
        temp = Directory.systemTemp.createTempSync('baizhan_paddle_');
        for (var top = 0; top < source.height;) {
          final height = math.min(480, source.height - top);
          final crop = img.copyCrop(source,
              x: 0, y: top, width: source.width, height: height);
          final resized = img.copyResize(crop,
              width: 900, interpolation: img.Interpolation.cubic);
          final file = '${temp.path}${Platform.pathSeparator}part_$top.png';
          File(file).writeAsBytesSync(img.encodePng(resized));
          segments.add((
            file: file,
            top: top,
            height: height,
            scale: resized.width / source.width
          ));
          if (top + height >= source.height) break;
          top += height - 48;
        }
      }
    }
    if (segments.isEmpty) {
      segments.add((file: path, top: 0, height: 0, scale: 1));
    }
    final result = <Map<String, Object>>[];
    for (final segment in segments) {
      final recognized = await ocr.recognizeImage(segment.file);
      for (final line in recognized) {
        if (line.box.isEmpty) continue;
        final x = line.box.map((point) => point.dx).reduce((a, b) => a + b) /
            line.box.length;
        final y = line.box.map((point) => point.dy).reduce((a, b) => a + b) /
            line.box.length;
        if (segment.height > 0) {
          final originalY = y / segment.scale;
          if ((segment.top > 0 && originalY < 24) ||
              (segment.top + segment.height <
                      segments.last.top + segments.last.height &&
                  originalY > segment.height - 24)) continue;
        }
        if (sourceWidth == 0 || sourceHeight == 0) {
          result.add({'text': line.text});
        } else {
          result.add({
            'text': line.text,
            'x': segment.height == 0 ? x / sourceWidth : x / 900,
            'y': segment.height == 0
                ? y / sourceHeight
                : (segment.top + y / segment.scale) / sourceHeight
          });
        }
      }
    }
    if (sourceHeight > 0) {
      result.sort((a, b) => (a['y'] as double).compareTo(b['y'] as double));
    }
    return result;
  } finally {
    ocr.dispose();
    try {
      temp?.deleteSync(recursive: true);
    } catch (_) {}
  }
}

String? _prepareOcrImage(String path) {
  final source = img.decodeImage(File(path).readAsBytesSync());
  if (source == null) return null;
  final minimumWidthScale = source.width < 900 ? 900 / source.width : 1.0;
  final maximumSizeScale = 2400 / math.max(source.width, source.height);
  final scale = math.min(minimumWidthScale, maximumSizeScale);
  var prepared = (scale - 1).abs() > 0.05
      ? img.copyResize(source,
          width: (source.width * scale).round(),
          height: (source.height * scale).round(),
          interpolation: img.Interpolation.cubic)
      : source;
  prepared = img.adjustColor(prepared, contrast: 1.35, saturation: 0.35);
  final directory = Directory.systemTemp.createTempSync('baizhan_skill_ocr_');
  final output = '${directory.path}/prepared.png';
  File(output).writeAsBytesSync(img.encodePng(prepared));
  return output;
}

Map<String, int> parseCharacterImageOcr(
    List<dynamic> raw, SkillStore store, String gender) {
  final rankHeaders = {
    '十三重': 13,
    '十二重': 12,
    '十一重': 11,
    '十重': 10,
    '九重': 9,
    '八重': 8,
    '七重': 7,
    '六重': 6,
    '五重': 5,
    '四重': 4,
    '三重': 3,
    '二重': 2,
    '一重': 1
  };
  final knownSkills = store.bosses
      .expand((boss) => boss.skills)
      .where((skill) => skillAppliesToGender(skill, gender))
      .toList();
  final levels = <String, int>{};
  // The highest-rank section is often clipped by the currency bar.
  var currentRank = store.maxSkillRank;
  String normalize(String value) =>
      value.replaceAll(RegExp(r'[^\u3400-\u9fffA-Za-z0-9]'), '');
  int editDistance(String left, String right) {
    var previous = List<int>.generate(right.length + 1, (index) => index);
    for (var i = 0; i < left.length; i++) {
      final current = <int>[i + 1];
      for (var j = 0; j < right.length; j++) {
        current.add(math.min(math.min(current[j] + 1, previous[j + 1] + 1),
            previous[j] + (left.codeUnitAt(i) == right.codeUnitAt(j) ? 0 : 1)));
      }
      previous = current;
    }
    return previous.last;
  }

  List<({Skill skill, int start, int end, int errors})> matchKnownSkills(
      String text) {
    final candidates = <({Skill skill, int start, int end, int errors})>[];
    for (final skill in knownSkills) {
      final name = normalize(skillNameForGender(skill, gender));
      if (name.isEmpty) continue;
      final allowedErrors = name.length >= 6
          ? 2
          : name.length >= 3
              ? 1
              : 0;
      if (text.length < name.length) {
        if (text.length >= 3 &&
            text.length == name.length - 1 &&
            editDistance(text, name) <= 1) {
          candidates.add((skill: skill, start: 0, end: text.length, errors: 1));
        }
        continue;
      }
      ({Skill skill, int start, int end, int errors})? best;
      for (var start = 0; start <= text.length - name.length; start++) {
        final errors =
            editDistance(text.substring(start, start + name.length), name);
        if (errors <= allowedErrors && (best == null || errors < best.errors)) {
          best = (
            skill: skill,
            start: start,
            end: start + name.length,
            errors: errors
          );
          if (errors == 0) break;
        }
      }
      if (best != null) candidates.add(best);
    }
    // A single OCR fragment can resemble several catalog entries. Prefer an
    // exact/longer name; do not guess between equally plausible names.
    candidates.sort((a, b) {
      final errors = a.errors.compareTo(b.errors);
      if (errors != 0) return errors;
      return (b.end - b.start).compareTo(a.end - a.start);
    });
    final matches = <({Skill skill, int start, int end, int errors})>[];
    for (final candidate in candidates) {
      bool overlaps(({Skill skill, int start, int end, int errors}) other) =>
          candidate.start < other.end && other.start < candidate.end;
      if (matches.any(overlaps)) continue;
      final tied = candidates.any((other) =>
          other.skill.name != candidate.skill.name &&
          other.errors == candidate.errors &&
          other.end - other.start == candidate.end - candidate.start &&
          overlaps(other));
      if (!tied) matches.add(candidate);
    }
    return matches;
  }

  // Windows OCR can return columns out of reading order. Rank headings span
  // all three columns, so place them by their vertical screenshot position.
  final positioned = raw
      .whereType<Map>()
      .where((item) => item['y'] is num && item['x'] is num)
      .toList()
    ..sort((left, right) => (left['y'] as num).compareTo(right['y'] as num));
  final rankPositions = <(double, int)>[];
  var lastHeader = store.maxSkillRank;
  var lastHeaderY = 0.0;
  for (final item in positioned) {
    final header = rankHeaders[normalize(item['text']?.toString() ?? '')];
    if (header == null || (item['x'] as num) > 0.18) continue;
    final y = (item['y'] as num).toDouble();
    final skippedRanks = lastHeader - header;
    // The screenshot may omit intermediate sections (for example 四重 to
    // 一重). Accept a larger downward jump when there is enough vertical space
    // between headings; a false 一重 immediately after 十重 stays rejected.
    if (skippedRanks >= 0 &&
        ((rankPositions.isEmpty && header >= 2) ||
            skippedRanks <= 2 || y - lastHeaderY >= skippedRanks * 0.025)) {
      rankPositions.add((y, header));
      lastHeader = header;
      lastHeaderY = y;
    }
  }
  final ordered =
      positioned.length == raw.whereType<Map>().length ? positioned : raw;
  // If the first visible heading follows a clipped section, infer that
  // section from the next rank rather than blindly using the current cap.
  // A lone 一重 OCR fragment is not reliable enough to infer the top rank.
  final int? firstHeader = rankPositions.isNotEmpty
      ? rankPositions.first.$2
      : ordered.whereType<Map>()
          .map((item) => rankHeaders[normalize(item['text']?.toString() ?? '')])
          .whereType<int>()
          .where((rank) => rank >= 2 && rank <= store.maxSkillRank)
          .firstOrNull;
  if (firstHeader != null && firstHeader >= 2) {
    currentRank = math.min(store.maxSkillRank, firstHeader + 1);
  }
  for (final item in ordered) {
    if (item is! Map) continue;
    final text = item['text']?.toString() ?? '';
    final normalizedText = normalize(text);
    // Rank headings occupy their own short line and run from ten downwards.
    // A misread "十重" as "一重" must not turn the entire first section into
    // one-rank skills. Text inside a skill name is not a section heading.
    final header = rankHeaders[normalizedText];
    if (header != null) {
      if (rankPositions.isNotEmpty) continue;
      if (header <= currentRank &&
          ((levels.isEmpty && header >= 10) || currentRank - header <= 2)) {
        currentRank = header;
      }
      continue;
    }
    var skillRank = currentRank;
    if (rankPositions.isNotEmpty && item['y'] is num) {
      final y = (item['y'] as num).toDouble();
      for (final (headerY, rank) in rankPositions) {
        if (headerY > y + 0.006) break;
        skillRank = rank;
      }
    }
    for (final match in matchKnownSkills(normalizedText)) {
      levels[match.skill.name] = skillRank;
    }
  }
  if (levels.isEmpty) {
    throw const FormatException('没有从图片中识别到现有技能，请确认图片清晰且包含重数标题');
  }
  return levels;
}

Future<void> showCharacterDraftPreview(BuildContext context, SkillStore store,
    Map<String, int> overrides, int defaultLevel, String gender,
    {int? recognizedFromImage}) async {
  bool? strategyDescending;
  final expandedBossIds = <String>{};
  await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setState) {
            int levelFor(Skill skill) => (overrides[skill.name] ?? defaultLevel)
                .clamp(0, store.maxSkillRank)
                .toInt();
            BossCollectionProgress progressFor(Boss boss) =>
                bossCollectionProgressForLevels(
                    boss, gender, levelFor, store.maxSkillRank);
            final bosses = [...store.bosses];
            if (strategyDescending != null) {
              final originalOrder = <String, int>{
                for (var index = 0; index < bosses.length; index++)
                  bosses[index].id: index
              };
              bosses.sort((left, right) {
                final leftProgress = progressFor(left);
                final rightProgress = progressFor(right);
                var comparison = leftProgress.strategyRank
                    .compareTo(rightProgress.strategyRank);
                if (comparison == 0) {
                  comparison = leftProgress.collectionRatio
                      .compareTo(rightProgress.collectionRatio);
                }
                if (comparison == 0) {
                  comparison = (originalOrder[left.id] ?? 0)
                      .compareTo(originalOrder[right.id] ?? 0);
                }
                return strategyDescending! ? -comparison : comparison;
              });
            }
            double stat(bool spirit) =>
                store.statForLevels(gender, levelFor, spirit);
            return AlertDialog(
                title: const Text('角色技能预览'),
                content: SizedBox(
                    width: 620,
                    height: 620,
                    child: Column(children: [
                      const Text(collectionBonusEstimateMessage,
                          style: TextStyle(color: muted, fontSize: 11)),
                      Row(children: [
                        Expanded(
                            child: MetricCard(
                                width: double.infinity,
                                label: '精神值',
                                value: formatNumber(stat(true)),
                                accent: teal,
                                icon: Icons.bolt)),
                        const SizedBox(width: 10),
                        Expanded(
                            child: MetricCard(
                                width: double.infinity,
                                label: '耐力值',
                                value: formatNumber(stat(false)),
                                accent: staminaAccent,
                                icon: Icons.shield_outlined))
                      ]),
                      const SizedBox(height: 12),
                      if (recognizedFromImage != null) ...[
                        Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                                '图片识别匹配 $recognizedFromImage 项技能；未识别到的技能均按未学习（0 重）处理，包括已有角色原先的技能，请在保存前核对。',
                                style: const TextStyle(
                                    color: muted, fontSize: 12))),
                        const SizedBox(height: 12),
                      ],
                      Expanded(
                          child: LayoutBuilder(
                              builder: (context, constraints) =>
                                  SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: SizedBox(
                                          width: math.max(
                                              560, constraints.maxWidth),
                                          height: constraints.maxHeight,
                                          child: ListView(children: [
                                            Container(
                                                height: 40,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 14),
                                                color: softSurface,
                                                child: Row(children: [
                                                  const Expanded(
                                                      flex: 4,
                                                      child: Text('首领 / 技能',
                                                          style: TextStyle(
                                                              color: muted,
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700))),
                                                  Expanded(
                                                      flex: 2,
                                                      child: InkWell(
                                                          onTap: () => setState(() =>
                                                              strategyDescending =
                                                                  !(strategyDescending ??
                                                                      false)),
                                                          child: Row(
                                                              mainAxisAlignment:
                                                                  MainAxisAlignment
                                                                      .center,
                                                              children: [
                                                                const Text(
                                                                    '攻略进度',
                                                                    style: TextStyle(
                                                                        color:
                                                                            muted,
                                                                        fontSize:
                                                                            11,
                                                                        fontWeight:
                                                                            FontWeight.w700)),
                                                                const SizedBox(
                                                                    width: 2),
                                                                Icon(
                                                                    strategyDescending ==
                                                                            null
                                                                        ? Icons
                                                                            .unfold_more
                                                                        : strategyDescending!
                                                                            ? Icons
                                                                                .arrow_downward
                                                                            : Icons
                                                                                .arrow_upward,
                                                                    size: 13,
                                                                    color:
                                                                        muted)
                                                              ]))),
                                                  const Expanded(
                                                      flex: 2,
                                                      child: Text('收集进度',
                                                          textAlign:
                                                              TextAlign.center,
                                                          style: TextStyle(
                                                              color: muted,
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700))),
                                                  const Expanded(
                                                      flex: 2,
                                                      child: Text('精神',
                                                          textAlign:
                                                              TextAlign.right,
                                                          style: TextStyle(
                                                              color: muted,
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700))),
                                                  const Expanded(
                                                      flex: 2,
                                                      child: Text('耐力',
                                                          textAlign:
                                                              TextAlign.right,
                                                          style: TextStyle(
                                                              color: muted,
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700)))
                                                ])),
                                            for (final boss in bosses) ...[
                                              Builder(builder: (context) {
                                                final progress =
                                                    progressFor(boss);
                                                final multiplier = store
                                                    ._multiplier(progress.completedRank);
                                                return InkWell(
                                                    onTap: () => setState(() {
                                                          if (!expandedBossIds
                                                              .add(boss.id)) {
                                                            expandedBossIds
                                                                .remove(
                                                                    boss.id);
                                                          }
                                                        }),
                                                    child: _AllSkillsTableRow(
                                                        name: bossNameForGender(
                                                            boss, gender),
                                                        rank: progress
                                                            .strategyRank,
                                                        rankText: chineseRankLabel(
                                                            progress
                                                                .strategyRank),
                                                        collection:
                                                            '${progress.collectedSkills}/${progress.totalSkills}',
                                                        spirit:
                                                            '+${formatNumber(bossStatForGender(boss, gender, true) * multiplier)}',
                                                        stamina:
                                                            '+${formatNumber(bossStatForGender(boss, gender, false) * multiplier)}',
                                                        bossRow: true,
                                                        expanded:
                                                            expandedBossIds
                                                                .contains(
                                                                    boss.id)));
                                              }),
                                              if (expandedBossIds
                                                  .contains(boss.id))
                                                for (final skill in boss.skills
                                                    .where((skill) =>
                                                        skillAppliesToGender(
                                                            skill, gender)))
                                                  _DraftPreviewSkillRow(
                                                      skill: skill,
                                                      gender: gender,
                                                      maxSkillRank:
                                                          store.maxSkillRank,
                                                      value: levelFor(skill),
                                                      onChanged: (value) =>
                                                          setState(() =>
                                                              overrides[skill
                                                                      .name] =
                                                                  value))
                                            ]
                                          ])))))
                    ])),
                actions: [
                  FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('关闭预览'))
                ]);
          }));
}

class _DraftPreviewSkillRow extends StatelessWidget {
  const _DraftPreviewSkillRow(
      {required this.skill,
      required this.gender,
      required this.maxSkillRank,
      required this.value,
      required this.onChanged});

  final Skill skill;
  final String gender;
  final int maxSkillRank;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
      constraints: const BoxConstraints(minHeight: 46),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration:
          const BoxDecoration(border: Border(top: BorderSide(color: line))),
      child: Row(children: [
        Expanded(
            flex: 4,
            child: Padding(
                padding: const EdgeInsets.only(left: 20),
                child: _CatalogName(skillNameForGender(skill, gender),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: skill.tradable ? purple : ink, fontSize: 12)))),
        Expanded(
            flex: 3,
            child: Center(
                child: _RankPicker(
                    value: value,
                    maxRank: maxSkillRank,
                    width: 82,
                    allowZero: true,
                    onChanged: onChanged))),
        const Expanded(flex: 5, child: SizedBox())
      ]));
}

Future<bool> showDeleteCharacterDialog(
    BuildContext context, SkillStore store, CharacterData character) async {
  return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
                  title: const Text('删除角色'),
                  content: Text('确定删除「${character.name}」吗？该角色的技能重数也会一并删除。'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('取消')),
                    FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
                        onPressed: () {
                          store.removeCharacter(character);
                          Navigator.pop(context, true);
                        },
                        child: const Text('删除'))
                  ])) ??
      false;
}
