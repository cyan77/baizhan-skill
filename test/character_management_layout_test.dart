import 'package:baizhan_skill/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final size in [const Size(1200, 800), const Size(390, 844)]) {
    testWidgets('compact character list at ${size.width.toInt()} px',
        (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final store = SkillStore();
      for (var i = 0; i < 8; i++) {
        store.characters.add(CharacterData(
            id: 'row-$i',
            name: '测试角色${i + 1}',
            gender: '女性',
            school: '万花',
            mind: '花间游',
            position: '输出',
            levels: const {}));
      }
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: ListenableBuilder(
                  listenable: store,
                  builder: (context, _) =>
                      CharacterManagementPage(store: store)))));
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('character-row-row-0'));
      final second = find.byKey(const ValueKey('character-row-row-1'));
      final firstRect = tester.getRect(first);
      final secondRect = tester.getRect(second);
      expect(firstRect.left, secondRect.left);
      expect(secondRect.top, greaterThanOrEqualTo(firstRect.bottom));
      expect(firstRect.height, lessThan(size.width > 600 ? 85 : 130));
      final avatar =
          find.descendant(of: first, matching: find.byType(MindAvatar));
      expect(tester.widget<MindAvatar>(avatar).radius, lessThanOrEqualTo(18));
      final localImage =
          find.descendant(of: avatar, matching: find.byType(Image));
      expect(tester.widget<Image>(localImage).image,
          const AssetImage('assets/minds/huajian.jpg'));
      final name = find.descendant(of: first, matching: find.text('测试角色1'));
      Finder action(String tooltip) => find.descendant(
          of: first,
          matching: find.byWidgetPredicate((widget) =>
              widget is IconButton && widget.tooltip == tooltip));
      final edit = action('编辑角色');
      final skills = action('首领技能');
      final toggle = action('已启用，点击禁用');
      expect(
          tester.getRect(skills).left, greaterThan(tester.getRect(name).right));
      expect(tester.getRect(edit).left,
          greaterThanOrEqualTo(tester.getRect(skills).right));
      expect(tester.getRect(toggle).left,
          greaterThanOrEqualTo(tester.getRect(edit).right));
      expect(tester.takeException(), isNull);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(store.characters.first.archived, isTrue);
      expect(tester.widget<IconButton>(skills).onPressed, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      store.dispose();
    });
  }
}
