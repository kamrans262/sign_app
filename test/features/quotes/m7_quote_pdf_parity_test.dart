import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/quotes/domain/quote_review_models.dart';
import 'package:sign2digital/features/quotes/services/quote_pdf_service.dart';

void main() {
  testWidgets('M7 quote PDF exports a complete deposit and item-details example',
      (tester) async {
    final quote = QuoteReviewDraft(
      id: 'm7-export-smoke',
      clientName: 'Flutter Db',
      quoteNumber: 'M6-TEST-003',
      billingAddress: 'Sample Street 47',
      clientEmail: 'customer@example.test',
      date: DateTime(2026, 11, 3),
      validUntil: DateTime(2026, 11, 28),
      currency: 'CHF',
      vatBasisPoints: 2000,
      depositBasisPoints: 3000,
      terms: 'Payment in 30 days.',
      items: [
        QuoteReviewWorkItem(
          id: 'bricks', title: 'Bricks',
          description: 'Exterior repair', dimensions: '3 m x 4 m',
          quantity: '4', unitPrice: '150.00',
        ),
      ],
    );
    quote.payment=QuotePaymentDetails(iban:'CH93 0076 2011 6238 5295 7',
      accountHolder:'Example Company',street:'Example Street',buildingNumber:'1',
      postalCode:'1200',city:'Geneva',debtor:{'name':'Example Customer','street':'Sample Street','buildingNumber':'47','postalCode':'1201','city':'Geneva','country':'CH'});
    expect(quote.depositMinor, 21600);
    expect(quote.payment!.swissQrBillPayload(currency:quote.currency,
      amountMinor:quote.depositMinor,documentNumber:quote.quoteNumber)!.split('\n')[18],'216.00');
    expect(quote.remainingAfterDepositMinor, 50400);
    final bytes = await const Sign2DigitalQuotePdfBuilder().build(quote);
    expect(bytes.length, greaterThan(1000));
    expect(bytes.take(5), equals([0x25, 0x50, 0x44, 0x46, 0x2d]));
    final dir=Platform.environment['QR_TEST_OUTPUT_DIR'];
    if (dir != null) {
      File('$dir/flutter-qr.pdf').writeAsBytesSync(bytes);
      File('$dir/flutter-qr.txt').writeAsStringSync(quote.payment!.swissQrBillPayload(
        currency:quote.currency,amountMinor:quote.depositMinor,documentNumber:quote.quoteNumber)!);
    }
  });
}
