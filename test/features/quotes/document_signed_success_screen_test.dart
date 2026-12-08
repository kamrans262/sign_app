import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/quotes/data/quote_ui_demo_data.dart';
import 'package:sign2digital/features/quotes/presentation/screens/document_signed_success_screen.dart';
import 'package:sign2digital/features/quotes/presentation/screens/quote_ui_demo_screen.dart';

void main() {
  test('demo quote is complete and clearly marked fictional', () {
    final quote = QuoteUiDemoData.quote();
    expect(quote.isDemo, isTrue);
    expect(quote.quoteNumber, 'Q-2900');
    expect(quote.approvalIssues, isEmpty);
    expect(quote.approvedLocally, isTrue);
  });

  testWidgets('success screen shows demo details and protects signed PDF',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: DocumentSignedSuccessScreen(
        data: QuoteSignedDisplayData(
          documentId: 'demo-only',
          quoteNumber: 'Q-2900',
          projectName: 'Kitchen Renovation',
          signerName: 'Jean Dupont',
          signedAt: DateTime(2026, 8, 23, 22),
          demoOnly: true,
        ),
      ),
    ));
    expect(find.text('Document Signed!'), findsOneWidget);
    expect(find.text('Quote # Q-2900'), findsOneWidget);
    expect(find.byKey(const Key('signed-success-demo-notice')), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byKey(const Key('signed-success-animation')), findsOneWidget);
    final button = find.text('View Signed Document');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    expect(find.textContaining('no real signed PDF exists'), findsOneWidget);
    expect(find.text('Close'), findsOneWidget);
  });

  testWidgets('business confirmation reuses success UI and Close returns Home',
      (tester) async {
    var previews=0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Builder(builder: (context) => Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) =>
                DocumentSignedSuccessScreen(
              businessSignaturePending:true,
              data:QuoteSignedDisplayData(
                documentId:'verified-request-3',
                quoteNumber:'Q-12',
                projectName:'Job #9',
                signerName:'Business Owner',
                signedAt:DateTime.utc(2026,11,15,9),
              ),
              onPreviewQuote: (_) async {previews++;},
            )),
          ),
          child:const Text('Open signing result'),
        ),
      )),
    )));
    await tester.tap(find.text('Open signing result'));
    await tester.pumpAndSettle();
    expect(find.text('Quote Created!'),findsOneWidget);
    expect(find.text('Document Signed!'),findsNothing);
    expect(find.text('Business Signed By:'),findsOneWidget);
    expect(find.text('Your signature has been saved. '
        'The customer signature is still pending.'),findsOneWidget);
    await tester.ensureVisible(find.text('Preview'));
    await tester.tap(find.text('Preview'));
    expect(previews,1);
    await tester.ensureVisible(find.text('Close'));
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Open signing result'),findsOneWidget);
    expect(find.text('Quote Created!'),findsNothing);
  });

  testWidgets('quotation sent shows Preview and Done in the same row', (tester) async {
    var closed = 0;
    var previews = 0;
    await tester.pumpWidget(MaterialApp(home: DocumentSignedSuccessScreen(
      businessSignaturePending: true, quotationSent: true,
      data: QuoteSignedDisplayData(documentId: 'confirmed-email', quoteNumber: 'Q-12',
        projectName: 'Roof repair', signerName: 'Owner', signedAt: DateTime.utc(2026, 12, 7)),
      onClose: () => closed++,
      onPreviewQuote: (_) async { previews++; },
    )));
    await tester.pumpAndSettle();
    expect(find.text('Quote Created!'), findsOneWidget);
    expect(find.text('The quotation has been sent to the customer for signature.'), findsOneWidget);
    expect(find.text('Document Signed!'), findsNothing);
    final preview = find.text('Preview');
    expect(preview, findsOneWidget);
    expect(find.text('Close'), findsNothing);
    await tester.ensureVisible(preview);
    await tester.tap(preview);
    expect(previews, 1);
    final done = find.byKey(const Key('quotation-sent-done'));
    await tester.ensureVisible(done);
    expect((tester.getCenter(preview).dy - tester.getCenter(done).dy).abs(), lessThan(1));
    await tester.tap(done);
    expect(closed, 1);
    expect(tester.takeException(), isNull);
  });

  for (final label in ['Addendum', 'Invoice']) {
    testWidgets('$label creation success has no signature claims', (tester) async {
      await tester.pumpWidget(MaterialApp(home: DocumentSignedSuccessScreen.created(
        title: '$label Created!', documentLabel: label, number: '001', projectName: 'Roof repair',
      )));
      await tester.pumpAndSettle();
      expect(find.text('$label Created!'), findsOneWidget);
      expect(find.text('$label # 001'), findsOneWidget);
      expect(find.text('Business Signed By:'), findsNothing);
      expect(find.text('Signed By:'), findsNothing);
      expect(find.byKey(const Key('document-created-done')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('manual quote tour exposes the quote flow', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: QuoteUiDemoScreen()));
    expect(find.text('Northstar Renovations GmbH'), findsOneWidget);
    expect(find.byKey(const Key('quote-demo-step-0')), findsOneWidget);
    expect(find.text('Review Quote'), findsOneWidget);
  });
}
