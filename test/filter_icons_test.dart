import 'package:baizhan_skill/jx3box_icons.dart';
import 'package:baizhan_skill/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_svg/flutter_svg.dart';

void main() {
  SkillStore fixture({required int page}) {
    final store = SkillStore()
      ..page = page
      ..jx3boxIcons = Jx3boxIconCatalog(bosses: {
        '哈桑': 'https://img.jx3box.com/pve/baizhan/fbcdpanel02_51.png',
      });
    store.bosses.add(Boss(
        id: 'boss',
        name: '哈桑',
        spirit: 24,
        stamina: 56,
        skills: [Skill(id: 'skill', name: '紫蔓安神', tradable: true)]));
    store.characters.add(CharacterData(
        id: 'character',
        name: '测试角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: {'skill': 0}));
    store.selectedCharacterId = 'character';
    return store;
  }

  Future<void> mount(WidgetTester tester, SkillStore store) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(BattleSkillsApp(store: store));
    await tester.pumpAndSettle();
  }

  testWidgets('monitor skill options and selected field show verified icon',
      (tester) async {
    final store = fixture(page: 1);
    await mount(tester, store);
    await tester.tap(find.text('添加技能'));
    await tester.pumpAndSettle();
    final field = find.descendant(
        of: find.byType(AlertDialog), matching: find.byType(TextField));
    await tester.enterText(field, '紫蔓');
    await tester.pumpAndSettle();
    const iconKey =
        ValueKey('catalog-icon-https://icon.jx3box.com/icon/29127.png');
    expect(find.byKey(iconKey), findsWidgets);
    await tester.tap(find.text('紫蔓安神'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: field, matching: find.byKey(iconKey)),
        findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '添加'));
    await tester.pumpAndSettle();
    expect(store.importantSkills, contains('紫蔓安神'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets('boss filter keeps portrait on selected search value',
      (tester) async {
    final store = fixture(page: 3);
    await mount(tester, store);
    final field = find.byWidgetPredicate((widget) =>
        widget is TextField && widget.decoration?.hintText == '全部首领');
    await tester.enterText(field, '哈');
    await tester.pumpAndSettle();
    // Select the autocomplete option, not the identically named boss row.
    final option = find.byKey(
        const ValueKey('name-autocomplete-option-boss-哈桑'));
    expect(option, findsOneWidget);
    await tester.tap(option);
    await tester.pumpAndSettle();
    const iconKey = ValueKey(
        'catalog-icon-https://img.jx3box.com/pve/baizhan/fbcdpanel02_51.png');
    expect(find.descendant(of: field, matching: find.byKey(iconKey)),
        findsOneWidget);
    expect(tester.widget<TextField>(field).controller!.text, '哈桑');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets('character editor shows both mind options and selected icon',
      (tester) async {
    final store = fixture(page: 5);
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showCharacterDialog(context, store,
                        character: store.characters.single),
                    child: const Text('打开编辑'))))));
    await tester.tap(find.text('打开编辑'));
    await tester.pumpAndSettle();
    const initialIcon = ValueKey('mind-filter-icon-花间游');
    const alternateIcon = ValueKey('mind-filter-icon-离经易道');
    expect(find.byKey(initialIcon), findsOneWidget);
    final school = find.byKey(const ValueKey('school-filter-icon-万花'));
    expect(school, findsOneWidget);
    final color = const ColorFilter.mode(Color(0xffba9be4), BlendMode.srcIn);
    SvgPicture svgInside(Finder parent) => tester.widget<SvgPicture>(
        find.descendant(of: parent, matching: find.byType(SvgPicture)));
    expect(svgInside(school).colorFilter, color);
    expect(tester.widget<Image>(find.byKey(initialIcon)).image,
        const AssetImage('assets/minds/huajian.jpg'));
    await tester.tap(find.text('万花'));
    await tester.pumpAndSettle();
    final qixiu = find.byKey(const ValueKey('school-filter-icon-七秀'));
    final wudu = find.byKey(const ValueKey('school-filter-icon-五毒'));
    expect(qixiu, findsOneWidget);
    expect(wudu, findsOneWidget);
    expect(tester.getTopLeft(qixiu).dx, tester.getTopLeft(wudu).dx);
    expect(tester.getTopLeft(qixiu).dy, lessThan(tester.getTopLeft(wudu).dy));
    await tester.tap(find.text('角色名称'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('花间游'));
    await tester.pumpAndSettle();
    expect(find.byKey(alternateIcon), findsOneWidget);
    await tester.tap(find.text('离经易道'));
    await tester.pumpAndSettle();
    expect(find.byKey(initialIcon), findsNothing);
    expect(find.byKey(alternateIcon), findsOneWidget);
    expect(tester.widget<Image>(find.byKey(alternateIcon)).image,
        const AssetImage('assets/minds/lijing.jpg'));
    expect(find.text('治疗'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
}
