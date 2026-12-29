import 'dart:ui' show PointerDeviceKind;

import 'package:baizhan_skill/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('nav item hover preserves the selected and unselected colors',
      (tester) async {
    var selected = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 196,
            child: StatefulBuilder(
              builder: (context, setState) => NavItem(
                label: '首页',
                icon: Icons.dashboard_outlined,
                selected: selected,
                onTap: () => setState(() => selected = true),
              ),
            ),
          ),
        ),
      ),
    ));
    final nav = find.byType(NavItem);
    final background =
        find.descendant(of: nav, matching: find.byType(AnimatedContainer));
    Color? color() => (tester.widget<AnimatedContainer>(background).decoration
            as BoxDecoration)
        .color;

    expect(color(), Colors.transparent);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(nav));
    await tester.pumpAndSettle();
    expect(color(), Colors.transparent);

    await tester.tap(nav);
    await tester.pumpAndSettle();
    expect(color(), selectedSurface);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(color(), selectedSurface);
    await mouse.removePointer();
  });
}
