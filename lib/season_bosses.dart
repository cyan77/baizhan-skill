/// December 28, 2026 season data verified against the JX3BOX skill feed.
/// The feed does not contain item binding/tradability. 紫蔓安神, 风雪狂袭 and 凝霜寒珠 are user-confirmed;
/// false for the other new skills is provisional.
const newSeasonBossCatalogVersion = 10;

const newSeasonBosses = <Map<String, dynamic>>[
  {
    'id': 'boss-34',
    'name': '哈桑',
    'type': '普通',
    'spirit': 24.0,
    'stamina': 56.0,
    'skills': <Map<String, dynamic>>[
      {
        'id': 'boss-34-skill-jx3-46089',
        'name': '毒刃重击',
        'tradable': false,
      },
      {
        'id': 'boss-34-skill-jx3-46154',
        'name': '巨刃碾压',
        'tradable': false,
      },
      {
        'id': 'boss-34-skill-jx3-46169',
        'name': '狂尸怒嚎',
        'tradable': false,
      },
      {
        'id': 'boss-34-skill-jx3-46598',
        'name': '紫蔓安神',
        'tradable': true,
      },
    ],
  },
  {
    'id': 'boss-35',
    'name': '雨卓承',
    'type': '普通',
    'spirit': 48.0,
    'stamina': 32.0,
    'skills': <Map<String, dynamic>>[
      {
        'id': 'boss-35-skill-jx3-46189',
        'name': '雪暴',
        'tradable': false,
      },
      {
        'id': 'boss-35-skill-jx3-46210',
        'name': '凝霜断脉',
        'tradable': false,
      },
      {
        'id': 'boss-35-skill-jx3-46305',
        'name': '凝雪剑气',
        'tradable': false,
      },
      {
        'id': 'boss-35-skill-jx3-46584',
        'name': '风雪狂袭',
        'tradable': true,
      },
    ],
  },
  {
    'id': 'boss-36',
    'name': '雨卓承·隐居',
    'type': '异象',
    'spirit': 48.0,
    'stamina': 32.0,
    'skills': <Map<String, dynamic>>[
      {
        'id': 'boss-36-skill-jx3-46589',
        'name': '两仪四象剑',
        'tradable': false,
      },
      {
        'id': 'boss-36-skill-jx3-46592',
        'name': '凝霜寒珠',
        'tradable': true,
      },
      {
        'id': 'boss-36-skill-jx3-46600',
        'name': '千幻破灭',
        'tradable': false,
      },
    ],
  },
];

const newSeasonSkillIconIds = <String, int>{
  '毒刃重击': 29119,
  '巨刃碾压': 29117,
  '狂尸怒嚎': 29120,
  '紫蔓安神': 29127,
  '雪暴': 29126,
  '凝霜断脉': 29122,
  '凝雪剑气': 29123,
  '风雪狂袭': 29118,
  '两仪四象剑': 29121,
  '凝霜寒珠': 29125,
  '千幻破灭': 29124,
};

bool isNewSeasonBoss(String name) =>
    newSeasonBosses.any((entry) => entry['name'] == name);
