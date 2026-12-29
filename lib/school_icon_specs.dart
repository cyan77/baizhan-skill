// Source: https://github.com/JX3BOX/jx3box-data/tree/master/data/xf
// Use colors_by_school_name for both school and mind icons (not mount colors).
// JX3BOX's own components use design/vector/school/<school_id>.svg and
// design/vector/mount/<mind_id>.svg on its CDN.
class SchoolIconSpec {
  const SchoolIconSpec(this.id, this.color);
  final int id;
  final int color;

  String get url => 'https://cdn.jx3box.com/design/vector/school/$id.svg';
}

class MindIconSpec {
  const MindIconSpec(this.id, this.school);
  final int id;
  final String school;

  String get url => 'https://cdn.jx3box.com/design/vector/mount/$id.svg';
  int get color => schoolIconSpecs[school]!.color;
}

const schoolIconSpecs = <String, SchoolIconSpec>{
  '天策': SchoolIconSpec(1, 0xffec4b2c),
  '万花': SchoolIconSpec(2, 0xffba9be4),
  '纯阳': SchoolIconSpec(3, 0xff37c0e2),
  '七秀': SchoolIconSpec(4, 0xffff7dad),
  '少林': SchoolIconSpec(5, 0xffe6bc31),
  '藏剑': SchoolIconSpec(6, 0xfffddd70),
  '丐帮': SchoolIconSpec(7, 0xffd6a16f),
  '明教': SchoolIconSpec(8, 0xfff16040),
  '五毒': SchoolIconSpec(9, 0xff4b9bfb),
  '唐门': SchoolIconSpec(10, 0xff90cc50),
  '苍云': SchoolIconSpec(18, 0xff6568ad),
  '长歌': SchoolIconSpec(19, 0xff6ddfe2),
  '霸刀': SchoolIconSpec(20, 0xff8d90d8),
  '蓬莱': SchoolIconSpec(21, 0xff94c7dc),
  '凌雪': SchoolIconSpec(22, 0xff872f37),
  '衍天': SchoolIconSpec(23, 0xffb9c1ff),
  '药宗': SchoolIconSpec(24, 0xff16708a),
  '刀宗': SchoolIconSpec(26, 0xff6bb7f2),
  '万灵': SchoolIconSpec(29, 0xffffde7b),
  '段氏': SchoolIconSpec(38, 0xff96b4cc),
  '无相': SchoolIconSpec(39, 0xffa18de3),
};

const mindIconSpecs = <String, MindIconSpec>{
  '冰心诀': MindIconSpec(10081, '七秀'),
  '云裳心经': MindIconSpec(10080, '七秀'),
  '花间游': MindIconSpec(10021, '万花'),
  '离经易道': MindIconSpec(10028, '万花'),
  '毒经': MindIconSpec(10175, '五毒'),
  '补天诀': MindIconSpec(10176, '五毒'),
  '莫问': MindIconSpec(10447, '长歌'),
  '相知': MindIconSpec(10448, '长歌'),
  '无方': MindIconSpec(10627, '药宗'),
  '灵素': MindIconSpec(10626, '药宗'),
  '傲血战意': MindIconSpec(10026, '天策'),
  '铁牢律': MindIconSpec(10062, '天策'),
  '易筋经': MindIconSpec(10003, '少林'),
  '洗髓经': MindIconSpec(10002, '少林'),
  '焚影圣诀': MindIconSpec(10242, '明教'),
  '明尊琉璃体': MindIconSpec(10243, '明教'),
  '分山劲': MindIconSpec(10390, '苍云'),
  '铁骨衣': MindIconSpec(10389, '苍云'),
  '紫霞功': MindIconSpec(10014, '纯阳'),
  '太虚剑意': MindIconSpec(10015, '纯阳'),
  '天罗诡道': MindIconSpec(10225, '唐门'),
  '惊羽诀': MindIconSpec(10224, '唐门'),
  '问水诀': MindIconSpec(10144, '藏剑'),
  '山居剑意': MindIconSpec(10145, '藏剑'),
  '笑尘诀': MindIconSpec(10268, '丐帮'),
  '北傲诀': MindIconSpec(10464, '霸刀'),
  '凌海诀': MindIconSpec(10533, '蓬莱'),
  '隐龙诀': MindIconSpec(10585, '凌雪'),
  '太玄经': MindIconSpec(10615, '衍天'),
  '孤峰诀': MindIconSpec(10698, '刀宗'),
  '山海心诀': MindIconSpec(10756, '万灵'),
  '周天功': MindIconSpec(10786, '段氏'),
  '幽罗引': MindIconSpec(10821, '无相'),
};

