import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/quotes/presentation/widgets/document_logo_control.dart';

void main() {
  testWidgets('logo control opens picker directly, replaces and removes', (tester) async {
    var mode = 'auto';
    String? logo;
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, setState) => DocumentLogoControl(
        mode: mode,
        logo: logo,
        logoPicker: () async {
          calls++;
          return 'custom-test-logo-$calls';
        },
        onChanged: (nextMode, nextLogo) => setState(() {
          mode = nextMode;
          logo = nextLogo;
        }),
      ),
    ))));
    expect(find.text('Add Logo'), findsOneWidget);
    await tester.tap(find.text('Add Logo'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(BottomSheet), findsNothing);
    expect(mode, 'custom');
    expect(find.text('Replace Logo'), findsOneWidget);
    await tester.tap(find.text('Replace Logo'));
    await tester.pumpAndSettle();
    expect(logo, 'custom-test-logo-2');
    await tester.tap(find.byKey(const Key('document-logo-remove')));
    await tester.pumpAndSettle();
    expect(mode, 'auto');
    expect(logo, isNull);
    expect(find.text('Add Logo'), findsOneWidget);
  });

  testWidgets('cancelled native picker preserves logo and ignores duplicate taps', (tester) async {
    final selection = Completer<String?>();
    var calls = 0;
    final busy = <bool>[];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocumentLogoControl(
      mode: 'custom',
      logo: 'old-logo',
      logoPicker: () { calls++; return selection.future; },
      onBusyChanged: busy.add,
      onChanged: (_, _) => fail('Cancellation must not change logo'),
    ))));
    final pick = find.byKey(const Key('document-logo-pick'));
    await tester.tap(pick);
    await tester.pump();
    await tester.tap(pick);
    expect(calls, 1);
    selection.complete(null);
    await tester.pumpAndSettle();
    expect(busy, [true, false]);
    expect(find.text('Replace Logo'), findsOneWidget);
  });
}
