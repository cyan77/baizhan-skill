import 'package:baizhan_skill/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('desktop title remains in place while content scrolls',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: PageBody(
                title: '测试页面',
                child: Column(children: [
                  for (var index = 0; index < 30; index++)
                    SizedBox(height: 60, child: Text('数据 $index'))
                ])))));
    final title = find.text('测试页面');
    final before = tester.getTopLeft(title);
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(title), before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('metric cards keep their values readable and remain actionable',
      (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: MetricCard(
            width: 148,
            height: 120,
            label: '现有技能收集进度',
            value: '123456/123456',
            accent: teal,
            icon: Icons.menu_book_outlined,
            onTap: () => tapped = true,
          ),
        ),
      ),
    ));
    expect(find.text('现有技能收集进度'), findsOneWidget);
    expect(find.text('123456/123456'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('123456/123456'));
    expect(tapped, isTrue);
  });

  testWidgets('home metrics wrap into two columns at mobile width',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = SkillStore();
    final character = CharacterData(
      id: 'mobile',
      name: '测试角色',
      gender: '女性',
      school: '万花',
      mind: '花间游',
      position: '输出',
      levels: const {},
    );
    store.characters.add(character);
    store.selectedCharacterId = character.id;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: HomePage(store: store))));
    await tester.pumpAndSettle();

    final spirit = tester.getRect(find.widgetWithText(MetricCard, '精神值'));
    final stamina = tester.getRect(find.widgetWithText(MetricCard, '耐力值'));
    final books = tester.getRect(find.byType(HomeBookNeeds));
    expect(spirit.top, stamina.top);
    expect(books.top, greaterThan(spirit.bottom));
    expect(books.width, greaterThan(spirit.width));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
}
