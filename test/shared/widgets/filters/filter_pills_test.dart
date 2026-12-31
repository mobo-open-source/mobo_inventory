import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hugeicons/hugeicons.dart';
import 'package:mobo_inv_app/shared/widgets/filters/active_filters_badge.dart';
import 'package:mobo_inv_app/shared/widgets/filters/group_by_pill.dart';

void main() {
  for (final (name, theme, fill, ink) in [
    ('black with white text', ThemeData.light(), Colors.black, Colors.white),
    ('white with black text', ThemeData.dark(), Colors.white, Colors.black),
  ]) {
    testWidgets('${theme.brightness.name}: the filter pills are $name', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Row(
              children: [
                ActiveFiltersBadge(count: 2, theme: theme, hasGroupBy: true),
                GroupByPill(label: 'Category', theme: theme),
              ],
            ),
          ),
        ),
      );

      for (final pill in [ActiveFiltersBadge, GroupByPill]) {
        final box = tester.widget<Container>(
          find.descendant(
            of: find.byType(pill),
            matching: find.byType(Container),
          ),
        );
        expect((box.decoration! as BoxDecoration).color, fill, reason: '$pill');
      }
      for (final text in ['2', 'Active', 'Category']) {
        expect(
          tester.widget<Text>(find.text(text)).style!.color,
          ink,
          reason: text,
        );
      }
      expect(tester.widget<HugeIcon>(find.byType(HugeIcon)).color, ink);
    });
  }
}
