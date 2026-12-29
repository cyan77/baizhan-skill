import '../lib/school_icon_specs.dart';

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
  print('PASS: $label');
}

void main() {
  check(schoolIconSpecs.length == 21, 'all 21 schools have vector IDs');
  check(mindIconSpecs.length == 33, 'all 33 minds have vector IDs');
  check(schoolIconSpecs.values.map((item) => item.id).toSet().length == 21,
      'school IDs are unique');
  check(mindIconSpecs.values.map((item) => item.id).toSet().length == 33,
      'mind IDs are unique');
  check(mindIconSpecs.values.every((item) => schoolIconSpecs.containsKey(item.school)),
      'every mind resolves its parent school');
  check(mindIconSpecs['花间游']!.color == 0xffba9be4 &&
      mindIconSpecs['离经易道']!.color == 0xffba9be4,
      'both Wanhua minds use school color');
  check(mindIconSpecs['无方']!.color == 0xff16708a &&
      mindIconSpecs['灵素']!.color == 0xff16708a,
      'both Yaozong minds use school color');
  check(schoolIconSpecs['无相']!.url ==
      'https://cdn.jx3box.com/design/vector/school/39.svg' &&
      mindIconSpecs['幽罗引']!.url ==
      'https://cdn.jx3box.com/design/vector/mount/10821.svg' &&
      mindIconSpecs['幽罗引']!.color == 0xffa18de3,
      'Wuxiang uses verified IDs and school color');
  check(mindIconSpecs['周天功']!.id == 10786 &&
      mindIconSpecs['周天功']!.color == 0xff96b4cc,
      'Duanshi uses verified ID and school color');
}
