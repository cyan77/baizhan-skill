import 'dart:ui' show PointerDeviceKind;

import 'package:baizhan_skill/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('nav item has a static selected color without interaction effects',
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
    final inkWell = find.descendant(of: nav, matching: find.byType(InkWell));
    final surface = tester.widget<InkWell>(inkWell);
    Color? color() =>
        ((tester.widget<InkWell>(inkWell).child as Container).decoration
                as BoxDecoration)
            .color;

    expect(
        find.descendant(of: nav, matching: find.byType(AnimatedContainer)),
        findsNothing);
    expect(surface.splashFactory, NoSplash.splashFactory);
    for (final state in [
      WidgetState.hovered,
      WidgetState.pressed,
      WidgetState.focused
    ]) {
      expect(surface.overlayColor!.resolve({state}), Colors.transparent);
    }
    expect(surface.highlightColor, Colors.transparent);
    expect(surface.focusColor, Colors.transparent);
    expect(color(), Colors.transparent);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(nav));
    await tester.pumpAndSettle();
    expect(color(), Colors.transparent);

    await mouse.down(tester.getCenter(nav));
    await tester.pump();
    expect(color(), Colors.transparent);
    await mouse.up();
    await tester.pump();
    expect(color(), selectedSurface);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(color(), selectedSurface);
    await mouse.removePointer();
  });
}
