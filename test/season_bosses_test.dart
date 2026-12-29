import 'package:baizhan_skill/boss_catalog_service.dart';
import 'package:baizhan_skill/main.dart';
import 'package:baizhan_skill/season_bosses.dart';
import 'package:flutter_test/flutter_test.dart';

import 'season_bosses_contract.dart' as contract;

void main() {
  test('catalog and bundled season bosses agree', contract.main);

  test(
      'season additions preserve old levels and stats and add unlearned skills',
      () {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'old',
        name: '旧首领',
        spirit: 24,
        stamina: 56,
        skills: [Skill(id: 'old-skill', name: '旧技能')]));
    final character = CharacterData(
        id: 'role',
        name: '角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: {'old-skill': 8});
    store.characters.add(character);
    final spirit = store.stat('role', true);
    final stamina = store.stat('role', false);
    final books = store.bookNeeds('role');
    expect(store.addMissingNewSeasonBosses(), isTrue);
    expect(store.addMissingNewSeasonBosses(), isFalse);
    expect(
        store.bosses.map((boss) => boss.name), ['旧首领', '哈桑', '雨卓承', '雨卓承·隐居']);
    expect(character.levels['old-skill'], 8);
    expect(character.levels.values.where((rank) => rank == 0), hasLength(11));
    expect(store.purpleSkills, containsAll(['紫蔓安神', '风雪狂袭', '凝霜寒珠']));
    expect(store.stat('role', true), spirit);
    expect(store.stat('role', false), stamina);
    expect(store.bookNeeds('role'), books + 11 * 8);
    store.dispose();
  });

  test(
      'season migration fills placeholder bosses without overwriting learned skills',
      () {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'boss-34',
        name: '哈桑',
        spirit: 24,
        stamina: 56,
        skills: [Skill(id: 'manual', name: '紫蔓安神')]));
    final character = CharacterData(
        id: 'role',
        name: '角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: {'manual': 9});
    store.characters.add(character);
    expect(store.addMissingNewSeasonBosses(), isTrue);
    expect(store.addMissingNewSeasonBosses(), isFalse);
    expect(store.bosses.first.skills, hasLength(4));
    expect(store.bosses.first.skills.first.tradable, isTrue);
    expect(character.levels['manual'], 9);
    expect(character.levels.values.where((rank) => rank == 0), hasLength(10));
    store.dispose();
  });

  test('catalog update preserves manually entered skills', () async {
    final store = SkillStore();
    store.addMissingNewSeasonBosses();
    final boss = store.bosses.first;
    boss.skills.add(Skill(id: 'local-skill', name: '已录入技能'));
    store.characters.add(CharacterData(
        id: 'role',
        name: '角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: {'local-skill': 0}));
    store.availableBossCatalog = RemoteBossCatalog(
        version: newSeasonBossCatalogVersion,
        updatedAt: '',
        notes: '',
        bosses: newSeasonBosses);
    await store.applyBossCatalogUpdate();
    expect(store.bosses.first.skills.map((skill) => skill.id),
        contains('local-skill'));
    expect(store.bosses.first.skills, hasLength(5));
    expect(store.characters.single.levels['local-skill'], 0);
    store.dispose();
  });
}
