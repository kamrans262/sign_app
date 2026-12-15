import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/quotes/domain/quote_review_models.dart';
import 'package:sign2digital/features/quotes/domain/quote_extraction_models.dart';

void main() {
  test('complete Swiss payer address can be reused for an unsaved preview', () {
    final payment = QuotePaymentDetails(iban:'CH9300762011623852957',
      accountHolder:'Example Company',street:'Example Street',postalCode:'1200',city:'Geneva');
    final p = payment.withSwissDebtor('Kamran S.R.L','Rue de Lausanne 25, 1201 Genève, CH','');
    expect(p.debtor,{'name':'Kamran S.R.L','street':'Rue de Lausanne','buildingNumber':'25',
      'postalCode':'1201','city':'Genève','country':'CH'});
    expect(p.swissQrBillPayload(currency:'CHF',amountMinor:129720)!.split('\n').sublist(20,27),
      ['S','Kamran S.R.L','Rue de Lausanne','25','1201','Genève','CH']);
    expect(payment.withSwissDebtor('Jean Dupont','Rue de Lausanne 25','CH').debtor,isNull);
  });
  test('Raast merchant QR is preserved and restricted to positive PKR amounts', () {
    const body = '0002010102112808TEST00015204599953035865802PK5912TESTMERCHANT6006MULTAN6304';
    final raw = body + QuotePaymentDetails.raastChecksum(body);
    final payment = QuotePaymentDetails(country:'PK',raastPayload:raw);
    expect(QuotePaymentDetails.raastChecksum('123456789'),'29B1');
    expect(QuotePaymentDetails.raastFields(raw)?['59'],'TESTMERCHANT');
    expect(payment.raastQrPayload(currency:'PKR',amountMinor:12345),raw);
    expect(payment.raastQrPayload(currency:'CHF',amountMinor:12345),isNull);
    expect(payment.raastQrPayload(currency:'PKR',amountMinor:0),isNull);
    expect(payment.copy().raastPayload,raw);
    expect(QuotePaymentDetails.raastFields(raw+'0'),isNull);
    final fixed = body.replaceFirst('6304','54031006304');
    expect(QuotePaymentDetails.raastFields(fixed+QuotePaymentDetails.raastChecksum(fixed)),isNull);
  });
  test('payment QR rejects unsupported text without changing the legal name', () {
    expect(isPrintableSwissPaymentText('Genève'),isTrue);
    expect(isPrintableSwissPaymentText('Example 😀'),isFalse);
    expect(isPrintableSwissPaymentText('Example\tName'),isFalse);
    final details = QuotePaymentDetails(iban:'CH93 0076 2011 6238 5295 7',
      accountHolder:'Example 😀',street:'Example Street',postalCode:'1200',city:'Geneva');
    expect(details.swissQrBillPayload(currency:'CHF',amountMinor:100),isNull);
  });
  test('Swiss payment QR uses exact deposit and frozen debtor details', () {
    final details = QuotePaymentDetails(iban:'CH93 0076 2011 6238 5295 7',
      accountHolder:'Example Company',street:'Example Street',buildingNumber:'1',
      postalCode:'1200',city:'Geneva',country:'CH',
      debtor:{'name':'Example Customer','street':'Example Street','buildingNumber':'2',
        'postalCode':'1200','city':'Geneva','country':'CH'});
    final rows = details.swissQrBillPayload(currency:'CHF',amountMinor:300000,
      documentNumber:'Q-001')!.split('\n');
    expect(rows[18],'3000.00');
    expect(rows[20],'S');
    expect(rows[21],'Example Customer');
    expect(rows[27],'NON');
    expect(rows[29],'Q-001');
    expect(details.swissQrBillPayload(currency:'CHF',amountMinor:0),isNull);
    expect(details.copy().debtor,details.debtor);
  });
  test('standard Swiss IBAN supports ISO 11649 SCOR', () {
    final details=QuotePaymentDetails(iban:'CH9300762011623852957',
      accountHolder:'Example Company',street:'Example Street',
      buildingNumber:'1',postalCode:'1200',city:'Geneva',
      paymentReference:'RF18539007547034');
    expect(QuotePaymentDetails.validCreditorReference(details.paymentReference),isTrue);
    for(final currency in ['CHF','EUR']){
      final rows=details.swissQrBillPayload(currency:currency,amountMinor:1405,
        documentNumber:'INV-123')!.split('\n');
      expect(rows[27],'SCOR');
      expect(rows[28],details.paymentReference);
      expect(rows[29],'INV-123');
    }
    details.paymentReference='RF00539007547034';
    expect(details.swissQrBillPayload(currency:'CHF',amountMinor:1405),isNull);
  });

  test('QR-IBAN supports QRR only with a valid reference in CHF', () {
    final details = QuotePaymentDetails(iban:'CH44 3199 9123 0008 8901 2',
      accountHolder:'Example Company',street:'Example Street',postalCode:'1200',
      city:'Geneva',paymentReference:'210000000003139471430009017');
    final rows=details.swissQrBillPayload(currency:'CHF',amountMinor:12345)!.split('\n');
    expect(rows[27],'QRR');
    expect(rows[28],details.paymentReference);
    expect(details.swissQrBillPayload(currency:'EUR',amountMinor:12345),isNull);
    details.paymentReference='123';
    expect(details.swissQrBillPayload(currency:'CHF',amountMinor:12345),isNull);
  });

  setUp(QuoteReviewSessionStore.clear);

  test('French fixed-price quotation maps explicit amount, deposit and validity', () {
    final draft = QuoteReviewDraft.fromExtraction(
      const QuotePreparationSnapshot(
        stage: QuotePreparationStage.completed,
        currency: 'CHF',
        depositBasisPoints: 3000,
        validityDays: 30,
        terms: 'Durée : 10 jours ouvrables.',
        items: [QuotePreparedWorkItem(title: 'Rénovation salle de bain',
          description: 'Travaux complets', quantity: 1, dimensions: '12 m²',
          unitPriceMinor: 850000)],
      ), null);
    expect(draft.items.single.priceMinor, 850000);
    expect(draft.subtotalMinor, 850000);
    expect(draft.depositMinor, 255000);
    expect(draft.vatConfirmed, isFalse);
    expect(draft.approvalIssues, isNot(contains('Confirm VAT before approval.')));
    expect(draft.vatMinor, 0);
    expect(draft.totalMinor, draft.subtotalMinor);
    final unconfirmedCharge = draft.copy()..vatBasisPoints = 810;
    expect(unconfirmedCharge.approvalIssues, contains('Confirm VAT before approval.'));
    expect(draft.terms, contains('10 jours ouvrables'));
    expect(draft.validUntil, isNotNull);
  });

  test('fixed deposit and per-item photos are preserved independently in copies', () {
    final draft = QuoteReviewDraft.fromExtraction(
      const QuotePreparationSnapshot(
        stage: QuotePreparationStage.completed,
        currency: 'CHF', vatBasisPoints: 0, depositFixedMinor: 1234,
        items: [QuotePreparedWorkItem(title: 'Work', description: '',
          quantity: 1, unitPriceMinor: 100000)],
      ), null);
    draft.items.single.photos.add('photo-data');
    final copied = draft.copy();
    draft.items.single.photos.clear();
    draft.items.single.quantity = '2';
    expect(copied.items.single.photos, ['photo-data']);
    expect(copied.depositMinor, 1234);
    expect(draft.depositMinor, 1234);
  });


  test('money parses exactly to integer minor units', () {
    expect(parseQuoteMinorUnits('765.00'), 76500);
    expect(parseQuoteMinorUnits('£1,234.50'), 123450);
    expect(parseQuoteMinorUnits('1.999'), isNull);
    expect(parseQuoteMinorUnits('-3'), isNull);
    expect(parseQuoteMinorUnits(''), isNull);
    expect(quoteMoney(123450, 'GBP'), '£1,234.50');
    expect(quoteMoney(76500, 'CHF'), 'CHF 765.00');
  });

  test('demo values calculate consistently and unresolved items block approval', () {
    final draft = QuoteReviewDraft.figmaDemo();
    expect(draft.items.first.totalMinor, 76500);
    expect(draft.validSubtotalMinor, 76500);
    expect(draft.subtotalMinor, isNull); // Second unit price is missing.
    expect(draft.totalMinor, isNull);
    expect(draft.approvalIssues, isNotEmpty);
    draft.items.last.unitPrice = '100.00';
    expect(draft.subtotalMinor, 86500);
    expect(draft.vatMinor, 17300);
    expect(draft.totalMinor, 103800);
    expect(draft.depositMinor, 31140);
    expect(draft.approvalIssues, isEmpty);
  });

  test('new work item with missing prices is not treated as zero', () {
    final draft = QuoteReviewDraft.figmaDemo();
    draft.items.add(QuoteReviewWorkItem(
      id: 'new', title: 'Painting', description: '', quantity: '2'));
    expect(draft.items.last.totalMinor, isNull);
    draft.items.last.unitPrice = '19.99';
    expect(draft.items.last.totalMinor, 3998);
  });

  test('local draft saves include incomplete data without aliasing mutations', () {
    final draft = QuoteReviewDraft.figmaDemo();
    QuoteReviewSessionStore.save(draft);
    draft.items.first.title = 'Modified';
    expect(QuoteReviewSessionStore.load(draft.id)!.items.first.title,
      'PVC Windows (Standard)');
  });

  test('genuine extraction maps actual values and never invents a unit price', () {
    final draft = QuoteReviewDraft.fromExtraction(
      const QuotePreparationSnapshot(stage: QuotePreparationStage.completed,
        fields: [QuoteExtractedField(id: 'i', label: 'Items', value: '4 doors',
          status: QuoteExtractionStatus.verified)]), null);
    expect(draft.items.single.title, '4 doors');
    expect(draft.items.single.priceMinor, isNull);
    expect(draft.quoteNumber, isEmpty);
    expect(draft.clientName, isEmpty);
  });

  test('real AI work items map separately with missing prices and review flags', () {
    final draft = QuoteReviewDraft.fromExtraction(
      const QuotePreparationSnapshot(
        stage: QuotePreparationStage.completed,
        currency: 'GBP',
        items: [
          QuotePreparedWorkItem(title: 'Window removal',
            description: 'Remove old frames', quantity: 3, dimensions: '1.2 m x 1.5 m'),
          QuotePreparedWorkItem(title: 'Painting', description: '', quantity: null),
        ],
        fields: [QuoteExtractedField(id: 'ai-location', label: 'Location',
          value: '12 Oak Road', status: QuoteExtractionStatus.needsReview)],
      ),
      null,
    );
    expect(draft.currency, 'GBP');
    expect(draft.items.length, 2);
    expect(draft.items.first.quantity, '3');
    expect(draft.items.first.dimensions, '1.2 m x 1.5 m');
    expect(draft.items.first.unitPrice, isEmpty);
    expect(draft.items.last.quantity, isEmpty);
    expect(draft.items.first.otherFields['Location'], '12 Oak Road');
    expect(draft.approvalIssues, isNotEmpty);
  });

}
