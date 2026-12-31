import 'package:baizhan_skill/main.dart';
import 'package:baizhan_skill/stat_upgrade_advice.dart';
import 'package:baizhan_skill/boss_catalog_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'stat_upgrade_advice_contract.dart' as contract;

void main() {
  test('upgrade advice calculations', contract.main);

  test('recommendations match character stat calculations for both genders',
      () {
    final store = SkillStore();
    store.bosses.addAll([
      Boss(
        id: 'gender-boss',
        name: '杜姬欣',
        spirit: 56,
        stamina: 24,
        skills: [
          Skill(id: 'one', name: '剑心通明'),
          Skill(id: 'two', name: '蛮熊碎颅击'),
          Skill(id: 'three', name: '技能三'),
        ],
      ),
      Boss(
        id: 'other',
        name: '普通首领',
        spirit: 40,
        stamina: 40,
        skills: [
          for (var i = 0; i < 20; i++) Skill(id: 's$i', name: '技能$i'),
        ],
      ),
    ]);
    for (final gender in ['女性', '男性']) {
      final character = CharacterData(
        id: gender,
        name: gender,
        gender: gender,
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: {
          'one': 10,
          'two': 9,
          'three': 11,
          for (var i = 0; i < 20; i++) 's$i': i < 16 ? 11 : 10,
        },
      );
      store.characters.add(character);
      final overview = store.upgradeOverview(character);
      expect(overview.exactCount(9), gender == '男性' ? 1 : 0);
      final beforeSpirit = store.stat(character.id, true);
      final beforeStamina = store.stat(character.id, false);
      final original = Map<String, int>.of(character.levels);
      for (final plan in overview.suggestions()) {
        if (gender == '女性') {
          expect(plan.steps.any((step) => step.skill.id == 'two'), isFalse);
        }
        for (final step in plan.steps) {
          character.levels[step.skill.id] = step.target;
        }
        expect(store.stat(character.id, true) - beforeSpirit,
            closeTo(plan.spirit, 0.000001));
        expect(store.stat(character.id, false) - beforeStamina,
            closeTo(plan.stamina, 0.000001));
        character.levels
          ..clear()
          ..addAll(original);
      }
    }
    store.dispose();
  });

  test('selected mode is per character and reached presets fall forward', () {
    final store = SkillStore();
    final character = CharacterData(
      id: 'target',
      name: '角色',
      gender: '女性',
      school: '万花',
      mind: '花间游',
      position: '输出',
      levels: {},
    );
    final other = CharacterData(
      id: 'other',
      name: '另一角色',
      gender: '女性',
      school: '万花',
      mind: '花间游',
      position: '输出',
      levels: {},
    );
    StatUpgradeOverview overview(double stat) => StatUpgradeOverview([
          AdviceBoss(
              'boss', '首领', stat, stat, const [AdviceSkill('id', '技能', 10)]),
        ], BossStatRules.defaults(), 13);
    store.setUpgradeTarget(character, 110);
    expect(store.upgradeTargetFloor(character, overview(1200)), 120);
    expect(
        store.upgradeTargetFloor(character, overview(2300)), freeUpgradeFloor);
    store.setCustomUpgradeTarget(character, (spirit: 75000, stamina: 80000));
    expect(
        store.upgradeTargetFloor(character, overview(2300)), customGoalFloor);
    expect(
        store.customUpgradeTarget(character), (spirit: 75000, stamina: 80000));
    store.setUpgradeTarget(character, freeUpgradeFloor);
    expect(store.upgradeTargetFloor(character, overview(0)), freeUpgradeFloor);
    expect(
        store.customUpgradeTarget(character), (spirit: 75000, stamina: 80000));
    expect(store.upgradeTargetFloor(other, overview(0)), 110);
    store.dispose();
  });

  test('character CD is applied to the recommendation snapshot', () {
    final store = SkillStore();
    store.bosses
        .add(Boss(id: 'boss', name: '测试首领', spirit: 40, stamina: 40, skills: [
      Skill(id: 'owned', name: '普通技能'),
      Skill(id: 'trade', name: '紫书', tradable: true),
    ]));
    final character = CharacterData(
        id: 'cd',
        name: '测试角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: {'owned': 10, 'trade': 10});
    store.characters.add(character);
    final initial = store.upgradeOverview(character);
    expect(initial.weeklyCdCompleted, isFalse);
    expect(
        AdviceStep(initial.bosses.first, initial.bosses.first.skills.first, 11)
            .sourceTier,
        1);
    character.weeklyCompletedWeek = currentWeekKey();
    final completed = store.upgradeOverview(character);
    expect(completed.weeklyCdCompleted, isTrue);
    expect(
        AdviceStep(
                completed.bosses.first, completed.bosses.first.skills.first, 11)
            .sourceTier,
        2);
    expect(
        AdviceStep(
                completed.bosses.first, completed.bosses.first.skills.last, 11)
            .sourceTier,
        0);
    store.dispose();
  });
  test(
      'training book stock persists per character and distinguishes zero from unset',
      () {
    final legacy = CharacterData(
        id: 'stock',
        name: '测试角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: {});
    expect(legacy.toJson().containsKey('trainingBookStock'), isFalse);
    final second = CharacterData.fromJson(legacy.toJson());
    legacy.trainingBookStock = 0;
    expect(CharacterData.fromJson(legacy.toJson()).trainingBookStock, 0);
    expect(second.trainingBookStock, isNull);
    legacy.trainingBookStock = 25;
    expect(CharacterData.fromJson(legacy.toJson()).trainingBookStock, 25);
    legacy.trainingBookStock = null;
    expect(CharacterData.fromJson(legacy.toJson()).trainingBookStock, isNull);
  });
  testWidgets(
      'stock editor accepts zero, clears limit, and updates recommendation',
      (tester) async {
    int? stock;
    final overview = StatUpgradeOverview([
      const AdviceBoss(
          'stock', '库存首领', 40, 40, [AdviceSkill('stock-skill', '库存技能', 10)]),
    ], BossStatRules.defaults(), 13);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: StatefulBuilder(builder: (context, setState) {
        return SingleChildScrollView(
            child: StatUpgradePanel(
          overview: overview,
          targetFloor: freeUpgradeFloor,
          onTargetChanged: (_) {},
          onCustomTargetChanged: (_) {},
          trainingBookStock: stock,
          onTrainingBookStockChanged: (value) => setState(() => stock = value),
        ));
      }),
    )));
    await tester.tap(find.text('现有通本：未填写'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '0');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(stock, 0);
    expect(find.text('现有通本：0 本'), findsOneWidget);
    await tester.tap(find.text('现有通本：0 本'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '5');
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(stock, 5);
    expect(find.text('库存内提升方案'), findsOneWidget);
    expect(find.text('现有通本提升'), findsOneWidget);
    await tester.tap(find.text('现有通本：5 本'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('不限制'));
    await tester.pumpAndSettle();
    expect(stock, isNull);
    expect(find.text('现有通本：未填写'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('character creation and editing share the same stock setting', () {
    final store = SkillStore();
    store.addCharacter(
      name: '库存测试',
      gender: '女性',
      school: '万花',
      mind: '花间游',
      position: '输出',
      trainingBookStock: 15,
    );
    final character = store.characters.single;
    expect(character.trainingBookStock, 15);
    void edit({int? stock, bool clear = false}) {
      store.updateCharacter(character,
          name: character.name,
          gender: character.gender,
          school: character.school,
          mind: character.mind,
          position: character.position,
          swapPoints: character.swapPoints,
          weeklyCompleted: character.weeklyCompleted,
          trainingBookStock: stock,
          clearTrainingBookStock: clear);
    }

    edit(stock: 0);
    expect(character.trainingBookStock, 0);
    edit();
    expect(character.trainingBookStock, 0);
    edit(stock: 22);
    expect(CharacterData.fromJson(character.toJson()).trainingBookStock, 22);
    edit(clear: true);
    expect(character.trainingBookStock, isNull);
    store.dispose();
  });
}
