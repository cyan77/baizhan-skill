import 'dart:convert';

import 'package:baizhan_skill/jx3box_icons.dart';

void check(bool condition, String name) {
  if (!condition) throw StateError(name);
  print('PASS: $name');
}

void main() {
  final skills = Jx3boxIconCatalog.parseSkills({
    'data': {
      'list': [
        {
          'szSkillName': '空穴来风',
          'InSkill': {'IconID': 16446},
          'Skill': {'IconID': 5},
        },
        {
          'szSkillName': '测试技能',
          'Skill': {'IconID': '200'},
        },
        {
          'szSkillName': '重复技能',
          'Skill': {'IconID': 201},
        },
        {
          'szSkillName': '重复技能',
          'Skill': {'IconID': 202},
        },
        {
          'szSkillName': '没有图标的技能',
          'Skill': {'IconID': 0},
        },
      ],
    },
  });
  check(skills['空穴来风'] == 16446, 'user example and InSkill priority');
  check(skills['测试技能'] == 200, 'fallback Skill.IconID');
  check(!skills.containsKey('重复技能'),
      'different icons for identical name excluded');
  check(!skills.containsKey('没有图标的技能'), 'invalid icon not displayed');

  final bosses = Jx3boxIconCatalog.parseBosses({
    'data': [
      {
        'szName': '测试首领',
        'dwNpcID': 1,
        'ImagePath': r'ui\Image\UICommon\TestPanel.UITex',
        'ImageFrame': 51,
      },
      {
        'szName': '测试首领',
        'dwNpcID': 2,
        'ImagePath': 'OtherPanel.UITex',
        'ImageFrame': 3,
      },
      {
        'szName': '无效首领',
        'ImagePath': '',
        'ImageFrame': -1,
      },
      {
        'szName': '缺少头像的首领',
        'dwNpcID': 3,
        'ImagePath': '',
      },
      {
        'szName': '谢云流·青年',
        'dwNpcID': 4,
        'ImagePath': 'YoungPanel.UITex',
        'ImageFrame': 1,
      },
      {
        'szName': '钱宗龙',
        'dwNpcID': 5,
        'ImagePath': 'MalePanel.UITex',
        'ImageFrame': 2,
      },
    ],
  });
  check(
    bosses['测试首领'] == 'https://img.jx3box.com/pve/baizhan/testpanel_51.png',
    'boss atlas filename and frame',
  );
  check(!bosses.containsKey('无效首领'), 'non-NPC category ignored');
  check(
    bosses['缺少头像的首领'] ==
        'https://img.jx3box.com/pve/baizhan/fbcdpanel02_51.png',
    'website default portrait for missing ImagePath',
  );

  final merged = Jx3boxIconCatalog.mergeBosses(
    {'旧首领': bosses['测试首领']!, '测试首领': bosses['测试首领']!},
    {'测试首领': Jx3boxIconCatalog.defaultBossPortrait, '新首领': bosses['钱宗龙']!},
  );
  check(merged['旧首领'] == bosses['测试首领'], 'retired boss portrait retained');
  check(merged['测试首领'] == bosses['测试首领'],
      'generic portrait does not overwrite a real cached image');
  check(merged['新首领'] == bosses['钱宗龙'], 'new boss portrait added');

  final catalog = Jx3boxIconCatalog(skills: skills, bosses: bosses);
  final restored =
      Jx3boxIconCatalog.fromJson(jsonDecode(jsonEncode(catalog.toJson())));
  check(restored.skillUrl('空穴来风') == 'https://icon.jx3box.com/icon/16446.png',
      'confirmed URL round trip');
  check(restored.skillUrl('不存在') == null, 'unknown skill falls back to text');
  check(restored.bossUrl('测试首领') == bosses['测试首领'], 'boss URL round trip');

  check(restored.bossUrl('青年谢云流') == bosses['谢云流·青年'], 'young boss name alias');
  check(restored.bossUrl('谢云流') == null, 'adult and young bosses distinct');
  check(restored.bossUrl('杜姬欣/钱宗龙') == bosses['钱宗龙'],
      'combined name uses available counterpart portrait');
  check(restored.bossUrl('杜姬欣') == null,
      'female-only entry never uses individual male portrait');

  check(restored.bossDisplayUrl('罗翼') == Jx3boxIconCatalog.defaultBossPortrait,
      'unmatched boss uses user-selected default portrait');
  check(restored.bossUrl('罗翼') == null,
      'display fallback does not become a matched portrait');
  check(restored.bossDisplayUrl('青年谢云流') == bosses['谢云流·青年'],
      'real portrait takes priority over display fallback');
  check(restored.bossDisplayUrl('无精耐提升技能') == null,
      'non-boss skill group remains text-only');

  final safe = Jx3boxIconCatalog.fromJson({
    'skills': {'空穴来风': 1},
    'bosses': {'测试首领': 'https://example.com/fake.png'},
  });
  check(safe.skills['空穴来风'] == 16446, 'confirmed example always retained');
  check(safe.bossUrl('测试首领') == null, 'untrusted cache URL rejected');

  var mismatchRejected = false;
  try {
    Jx3boxIconCatalog.parseSkills({
      'data': {
        'list': [
          {
            'szSkillName': '空穴来风',
            'Skill': {'IconID': 1}
          }
        ]
      },
    });
  } on FormatException {
    mismatchRejected = true;
  }
  check(mismatchRejected, 'mismatched verified example rejected');
}
