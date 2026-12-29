import 'dart:convert';
import 'dart:io';

import 'season_bosses.dart';

/// Presentation-only icon references. Never modifies the user's skill records.
class Jx3boxIconCatalog {
  Jx3boxIconCatalog({
    Map<String, int> skills = const {},
    Map<String, String> bosses = const {},
  })  : skills = Map.unmodifiable(
            {...newSeasonSkillIconIds, ...skills, '空穴来风': 16446}),
        bosses = Map.unmodifiable(bosses);

  // Confirmed by the user against the live JX3BOX skill page.
  static const sampleName = '空穴来风';
  static const sampleIconId = 16446;
  static const defaultBossPortrait =
      'https://img.jx3box.com/pve/baizhan/fbcdpanel02_51.png';

  /// Keep historical portraits and prefer real images over the generic one.
  static Map<String, String> mergeBosses(
    Map<String, String> cached,
    Map<String, String> latest,
  ) {
    return {
      ...cached,
      for (final entry in latest.entries)
        if (entry.value != defaultBossPortrait ||
            !cached.containsKey(entry.key))
          entry.key: entry.value,
    };
  }

  final Map<String, int> skills;
  final Map<String, String> bosses;

  String? skillUrl(String name) {
    final id = skills[name];
    return id == null ? null : 'https://icon.jx3box.com/icon/$id.png';
  }

  // The project uses several historical display names. Resolve explicit
  // aliases only; do not conflate adult and young versions of a boss.
  static const _bossAliases = <String, List<String>>{
    '青年谢云流': ['谢云流·青年'],
    '谢云流·青年': ['青年谢云流'],
    '杜姬欣/钱宗龙': ['杜姬欣', '钱宗龙', '钱宗龙杜姬欣'],
    '钱宗龙/杜姬欣': ['钱宗龙', '杜姬欣', '钱宗龙杜姬欣'],
    '杜姬欣': ['钱宗龙杜姬欣'],
    '钱宗龙': ['钱宗龙杜姬欣'],
  };

  String? bossUrl(String name) {
    final normalized = name.trim();
    final exact = bosses[normalized];
    if (exact != null) return exact;
    for (final alias in _bossAliases[normalized] ?? const <String>[]) {
      final url = bosses[alias];
      if (url != null) return url;
    }
    return null;
  }

  /// The display fallback does not count as a matched portrait or get
  /// written into the remote catalog. The non-boss skill group stays text-only.
  String? bossDisplayUrl(String name) {
    final normalized = name.trim();
    if (normalized.isEmpty || normalized == '无精耐提升技能') return null;
    return bossUrl(normalized) ?? defaultBossPortrait;
  }

  static int? _iconId(dynamic value) {
    final id = value is int ? value : int.tryParse('$value');
    return id != null && id > 0 ? id : null;
  }

  static String? _bossImageUrl(dynamic value) {
    if (value is! String) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'img.jx3box.com' ||
        !RegExp(r'^/pve/baizhan/[a-zA-Z0-9_-]+\.png$').hasMatch(uri.path) ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return uri.toString();
  }

  factory Jx3boxIconCatalog.fromJson(Map<String, dynamic> json) {
    final skills = <String, int>{};
    final bosses = <String, String>{};
    if (json['skills'] case final Map raw) {
      for (final entry in raw.entries) {
        final id = _iconId(entry.value);
        if (entry.key is String && id != null) {
          skills[entry.key as String] = id;
        }
      }
    }
    if (json['bosses'] case final Map raw) {
      for (final entry in raw.entries) {
        final url = _bossImageUrl(entry.value);
        if (entry.key is String && url != null) {
          bosses[entry.key as String] = url;
        }
      }
    }
    return Jx3boxIconCatalog(skills: skills, bosses: bosses);
  }

  Map<String, dynamic> toJson() => {'skills': skills, 'bosses': bosses};

  /// The public skill endpoint returns data.list. Prefer InSkill.IconID,
  /// exactly as the JX3BOX skill page does, and never guess fuzzy matches.
  static Map<String, int> parseSkills(dynamic response) {
    final data = response is Map ? response['data'] : null;
    final list = data is Map ? data['list'] : null;
    if (list is! List || list.isEmpty) throw const FormatException('技能图标数据为空');
    final result = <String, int>{};
    final conflicts = <String>{};
    for (final item in list.whereType<Map>()) {
      final rawName = item['szSkillName'];
      if (rawName is! String || rawName.trim().isEmpty) continue;
      final name = rawName.trim();
      final inner = item['InSkill'];
      final skill = item['Skill'];
      final id = _iconId(inner is Map ? inner['IconID'] : null) ??
          _iconId(skill is Map ? skill['IconID'] : null);
      if (id == null) continue;
      if (result.containsKey(name) && result[name] != id) {
        conflicts.add(name);
      } else {
        result[name] = id;
      }
    }
    for (final name in conflicts) {
      result.remove(name);
    }
    if (result.isEmpty) throw const FormatException('未识别到有效技能图标');
    // Detect an incompatible endpoint response using the verified live example.
    if (result.containsKey(sampleName) && result[sampleName] != sampleIconId) {
      throw const FormatException('魔盒技能图标与已核实的空穴来风图标不一致');
    }
    return result;
  }

  /// The boss endpoint returns data[]. ImagePath contains the atlas filename
  /// and ImageFrame is the frame number used by JX3BOX's public avatar URL.
  static Map<String, String> parseBosses(dynamic response) {
    final list = response is Map ? response['data'] : null;
    if (list is! List || list.isEmpty) throw const FormatException('首领图标数据为空');
    final result = <String, String>{};
    for (final item in list.whereType<Map>()) {
      final rawName = item['szName'];
      final npcId = _iconId(item['dwNpcID']);
      if (rawName is! String || rawName.trim().isEmpty || npcId == null) {
        continue;
      }
      final name = rawName.trim();
      // The website's selection list deduplicates by name and uses the first
      // matching NPC record when a boss is selected. Different encounter
      // records must not make the portrait disappear.
      if (result.containsKey(name)) continue;
      final path = item['ImagePath'];
      if (path == null || path == '') {
        // Same generic portrait the website uses when ImagePath is absent.
        result[name] = defaultBossPortrait;
        continue;
      }
      final frame = int.tryParse('${item['ImageFrame']}');
      if (path is! String || frame == null || frame < 0) continue;
      final filename = RegExp(r'([a-zA-Z0-9_-]+)\.[a-zA-Z0-9]+$')
          .firstMatch(path)
          ?.group(1)
          ?.toLowerCase();
      if (filename == null) continue;
      result[name] =
          'https://img.jx3box.com/pve/baizhan/${filename}_$frame.png';
    }
    if (result.isEmpty) throw const FormatException('未识别到有效首领图标');
    return result;
  }
}

class Jx3boxIconService {
  static final skillsEndpoint = Uri.https('node.jx3box.com', '/monster/skills');
  static final bossesEndpoint = Uri.https('node.jx3box.com', '/monster/boss');

  Future<Map<String, int>> fetchSkills() async =>
      Jx3boxIconCatalog.parseSkills(await _fetch(skillsEndpoint));

  Future<Map<String, String>> fetchBosses() async =>
      Jx3boxIconCatalog.parseBosses(await _fetch(bossesEndpoint));

  Future<dynamic> _fetch(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request =
          await client.getUrl(uri).timeout(const Duration(seconds: 10));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response =
          await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('魔盒返回 HTTP ${response.statusCode}');
      }
      // Metadata only, not image files. Limit response size and total duration.
      final bytes = await response.fold<List<int>>([], (bytes, chunk) {
        if (bytes.length + chunk.length > 16 * 1024 * 1024) {
          throw const FormatException('魔盒图标数据过大');
        }
        return bytes..addAll(chunk);
      }).timeout(const Duration(seconds: 15));
      return jsonDecode(utf8.decode(bytes));
    } finally {
      client.close(force: true);
    }
  }
}
