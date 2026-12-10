import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/quotes/presentation/widgets/sign2digital_quote_shadow_panel.dart';

void main() {
  testWidgets('shadow panel exposes Material for ListTile without hiding ink', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      Sign2DigitalQuoteShadowPanel(child: ListTile(
        title: const Text('Option'),
        contentPadding: EdgeInsets.zero,
        onTap: () => tapped = true,
      )),
    )));
    final tile = find.byType(ListTile);
    expect(find.ancestor(of: tile, matching: find.byWidgetPredicate(
      (w) => w is Material && w.type == MaterialType.transparency)), findsWidgets);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });
}
