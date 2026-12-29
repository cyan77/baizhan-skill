import 'package:baizhan_skill/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SkillStore testStore() {
    final store = SkillStore()..maxSkillRank = 10;
    store.bosses
        .add(Boss(id: 'boss', name: '测试', spirit: 400, stamina: 400, skills: [
      Skill(id: 'one', name: '万花金创药'),
      Skill(id: 'two', name: '阴阳术退散'),
      Skill(id: 'three', name: '火魅指'),
      Skill(id: 'four', name: '画影飞赴'),
    ]));
    return store;
  }

  test('reads thirteen, twelve and eleven rank headings', () {
    final store = testStore()..maxSkillRank = 13;
    final result = parseCharacterImageOcr([
      {'text': '十三重'},
      {'text': '万花金创药'},
      {'text': '十二重'},
      {'text': '阴阳术退散'},
      {'text': '十一重'},
      {'text': '火魅指'},
      {'text': '十重'},
      {'text': '画影飞赴'},
    ], store, '女性');
    expect(result, {'万花金创药': 13, '阴阳术退散': 12, '火魅指': 11, '画影飞赴': 10});
  });

  test('assumes the clipped first section is ten ranks', () {
    final result = parseCharacterImageOcr([
      {'text': '万花金创药'},
      {'text': '阴阳术退散'},
      {'text': '九重'},
      {'text': '火魅指'},
    ], testStore(), '女性');

    expect(result['万花金创药'], 10);
    expect(result['阴阳术退散'], 10);
    expect(result['火魅指'], 9);
  });

  test('matches small OCR errors and multiple columns in one line', () {
    final result = parseCharacterImageOcr([
      {'text': '万花金剑药 阴阳术退敞'},
      {'text': '九重'},
      {'text': '画影飞赴'},
    ], testStore(), '女性');

    expect(result['万花金创药'], 10);
    expect(result['阴阳术退散'], 10);
    expect(result['画影飞赴'], 9);
  });

  test('ignores an implausible one-rank heading in the ten-rank section', () {
    final result = parseCharacterImageOcr([
      {'text': '十重'},
      {'text': '万花金创药'},
      {'text': '一重'}, // Windows OCR can misread a small rank heading.
      {'text': '阴阳术退散'},
      {'text': '九重'},
      {'text': '火魅指'},
    ], testStore(), '女性');

    expect(result['万花金创药'], 10);
    expect(result['阴阳术退散'], 10);
    expect(result['火魅指'], 9);
  });

  test('assigns three-column skills by heading position, not OCR line order', () {
    final result = parseCharacterImageOcr([
      {'text': '火魅指', 'x': 0.75, 'y': 0.34},
      {'text': '画影飞赴', 'x': 0.35, 'y': 0.54},
      {'text': '万花金创药', 'x': 0.06, 'y': 0.09},
      {'text': '八重', 'x': 0.07, 'y': 0.50},
      {'text': '九重', 'x': 0.07, 'y': 0.30},
      {'text': '阴阳术退散', 'x': 0.73, 'y': 0.10},
    ], testStore(), '女性');

    expect(result['万花金创药'], 10);
    expect(result['阴阳术退散'], 10);
    expect(result['火魅指'], 9);
    expect(result['画影飞赴'], 8);
  });

  test('accepts a late one-rank heading when middle headings are missing', () {
    final result = parseCharacterImageOcr([
      {'text': '十重', 'x': 0.06, 'y': 0.02},
      {'text': '一重', 'x': 0.06, 'y': 0.05}, // Implausible misread.
      {'text': '万花金创药', 'x': 0.30, 'y': 0.08},
      {'text': '四重', 'x': 0.06, 'y': 0.30},
      {'text': '火魅指', 'x': 0.30, 'y': 0.35},
      {'text': '一重', 'x': 0.06, 'y': 0.95},
      {'text': '画影飞赴', 'x': 0.30, 'y': 0.98},
    ], testStore(), '女性');

    expect(result['万花金创药'], 10);
    expect(result['火魅指'], 4);
    expect(result['画影飞赴'], 1);
  });

  test('only returns catalog skills and skips ambiguous OCR guesses', () {
    final store = testStore();
    store.bosses.single.skills.addAll([
      Skill(id: 'five', name: '剑心通明'),
      Skill(id: 'six', name: '剑心通灵'),
    ]);
    final result = parseCharacterImageOcr([
      {'text': '万花金创药'},
      {'text': '剑心通晴'}, // Equally close to both catalog entries.
      {'text': '不存在的游戏技能'},
    ], store, '女性');

    expect(result, {'万花金创药': 10});
  });
}
