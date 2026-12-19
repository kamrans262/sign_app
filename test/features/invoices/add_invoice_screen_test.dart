import 'dart:async';
import 'dart:convert';
import 'package:sign2digital/features/jobs/data/local_job_photo_source.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sign2digital/features/deposits/domain/deposit_record.dart';
import 'package:sign2digital/features/invoices/domain/invoice_record.dart';
import 'package:sign2digital/features/quotes/domain/quote_review_models.dart';
import 'package:sign2digital/features/invoices/presentation/screens/add_invoice_screen.dart';
import 'package:sign2digital/features/invoices/services/invoice_voice_extraction_service.dart';
import 'package:sign2digital/features/labour/data/demo_labour_repository.dart';
import 'package:sign2digital/features/jobs/services/voice_recorder_service.dart';

const _quotePng = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aA1sAAAAASUVORK5CYII=';
const _extraPng = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC';

class _PhotoSource implements JobPhotoSource {
  @override
  Future<List<LocalJobPhotoSelection>> upload() async => [
    LocalJobPhotoSelection(name: 'extra.png', bytes: base64Decode(_extraPng), sourceKey: 'extra'),
  ];
  @override
  Future<LocalJobPhotoSelection?> camera() async => (await upload()).single;
}

class _Invoices extends InvoiceRepository {
  InvoiceRecord? saved;
  bool reject = false;
  @override
  Future<List<InvoiceRecord>> listInvoices() async =>
      saved == null ? [] : [saved!];
  @override
  Future<InvoiceRecord> markAsPaid(String id) =>
      Future<InvoiceRecord>.error(
        UnsupportedError('Mark as Paid is not supported by this test fake.'));
  @override
  Future<void> saveDraft(InvoiceRecord invoice) async {
    if (reject) { throw StateError('Not saved'); }
    saved = invoice;
  }
}

class _Deposits extends DepositRepository {
  @override
  Future<List<DepositRecord>> listDeposits() async => [
    DepositRecord(
      id: 'paid-matching', title: 'Riverside Villa', clientName: 'Jean Dupont',
      amount: 12.50, date: DateTime(2026, 8, 24),
      jobId: LabourDemoJobs.riverside.id,
      status: DepositStatus.received),
    DepositRecord(
      id: 'pending-matching', title: 'Riverside Villa', clientName: 'Jean Dupont',
      amount: 50, date: DateTime(2026, 8, 24),
      jobId: LabourDemoJobs.riverside.id,
      status: DepositStatus.pending),
    DepositRecord(
      id: 'paid-unrelated', title: 'Another job', clientName: 'Jean Dupont',
      amount: 100, date: DateTime(2026, 8, 24),
      jobId: 'another-job', status: DepositStatus.received),
  ];
}

class _Recorder implements VoiceRecorderService {
  bool started = false;
  @override
  Stream<double> get amplitude => const Stream<double>.empty();
  @override
  Future<void> start() async { started = true; }
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<String> save() async => 'fake-invoice.m4a';
  @override
  Future<void> cancel() async {}
  @override
  Future<void> dispose() async {}
}

class _Voice implements InvoiceVoiceExtractionService {
  final completer = Completer<InvoiceVoiceSuggestion>();
  @override
  Future<InvoiceVoiceSuggestion> extract(String path) {
    expect(path, 'fake-invoice.m4a');
    return completer.future;
  }
}

Future<void> _scroll(WidgetTester tester, String key) async {
  final finder = find.byKey(Key(key));
  await tester.scrollUntilVisible(
    finder, 140,
    scrollable: find.descendant(
      of: find.byKey(const Key('invoice-create-scroll')),
      matching: find.byType(Scrollable)).first);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> _launch(WidgetTester tester, AddInvoiceScreen screen) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(
    body: Builder(builder: (context) => TextButton(
      onPressed: () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => screen)),
      child: const Text('Open invoice'),
    )),
  )));
  await tester.tap(find.text('Open invoice'));
  await tester.pumpAndSettle();
}

void main() {
  // Date symbols are preloaded in lib/main.dart; widget tests skip app startup.
  setUpAll(() async => initializeDateFormatting());
  test('Invoice QR setup checks required fields without changing the payment reference', () {
    expect(AddInvoiceScreen.hasConfiguredQrBilling(null), isFalse);
    expect(AddInvoiceScreen.hasConfiguredQrBilling(QuotePaymentDetails()), isFalse);
    final payment = QuotePaymentDetails(
      iban: 'CH4431999123000889012', accountHolder: 'Example SA',
      street: 'Rue Exemple', buildingNumber: '12', postalCode: '1200',
      city: 'Geneva', country: 'CH');
    expect(AddInvoiceScreen.hasConfiguredQrBilling(payment), isTrue);
    expect(payment.paymentReference, isEmpty);
    final incomplete = payment.copy()..postalCode = '';
    expect(AddInvoiceScreen.hasConfiguredQrBilling(incomplete), isFalse);
    final pakistan = payment.copy()..country = 'PK';
    expect(AddInvoiceScreen.hasConfiguredQrBilling(pakistan), isFalse);
  });

  test('Line items use minor units, VAT rounds and deposits reduce due', () {
    final items = [
      const InvoiceLineItem(
        description: 'Electric Installation',
        quantity: 3, unitPriceMinor: 1999),
      const InvoiceLineItem(
        description: 'Labour',
        quantity: 1, unitPriceMinor: 1001),
    ];
    final invoice = InvoiceRecord(
      id: 'math', number: 'INV-MATH', project: 'Riverside Villa',
      clientName: 'John Smith', amount: 76.98,
      date: DateTime(2026, 8, 24), status: InvoiceStatus.draft,
      items: items, vatBasisPoints: 1000, depositPaidMinor: 2500);
    expect(invoice.subtotalMinor, 6998);
    expect(invoice.vatMinor, 700);
    expect(invoice.totalMinor, 7698);
    expect(invoice.amountDueMinor, 5198);
    expect(invoice.withStatus(InvoiceStatus.paid).items.length, 2);
    expect(invoice.withStatus(InvoiceStatus.paid).depositPaidMinor, 2500);
    final incomplete = InvoiceRecord(
      id: 'unknown', number: 'N', project: 'J', clientName: 'C',
      amount: 0, date: DateTime(2026),
      status: InvoiceStatus.draft,
      items: [const InvoiceLineItem(description: 'Material',
        quantity: 1)]);
    expect(incomplete.subtotalMinor, isNull);
    expect(incomplete.totalMinor, isNull);
    expect(incomplete.amountDueMinor, isNull);
  });

  test('IBAN checksum and AI missing-data validation', () {
    expect(isValidInvoiceIban('CH93 0076 2011 6238 5295 7'), isTrue);
    expect(isValidInvoiceIban('CH93 0076 2011 6238 5295 8'), isFalse);
    expect(isValidInvoiceIban(''), isFalse);
    final suggestions = InvoiceVoiceSuggestion.fromJson({
      'invoiceNumber': 'INV-2026-0001',
      'issueDate': '2026-08-25',
      'dueDate': '2026-08-30',
      'items': [
        {'description': 'Labour', 'quantity': 2, 'unitPrice': 85.20},
        {'description': 'Material', 'quantity': 1},
      ],
    });
    expect(suggestions.invoiceNumber, 'INV-2026-0001');
    expect(suggestions.items[0].unitPriceMinor, 8520);
    expect(suggestions.items[1].unitPriceMinor, isNull);
    expect(InvoiceVoiceSuggestion.fromJson({
      'issueDate': '2026-02-30',
      'items': [{'description': '', 'quantity': 0}],
    }).hasSuggestions, isFalse);
  });

  testWidgets('Figma fields, shared document table and summary are present',
      (tester) async {
    await _launch(tester, const AddInvoiceScreen());
    expect(find.text('Create Invoice'), findsOneWidget);
    expect(find.text('Create with AI Voice'), findsOneWidget);
    await _scroll(tester, 'invoice-create-due-date');
    expect(find.text('Due Date'), findsOneWidget);
    await _scroll(tester, 'invoice-items-table');
    expect(find.text('Description'), findsOneWidget);
    expect(find.text('Unit Price'), findsOneWidget);
    await _scroll(tester, 'invoice-financial-summary');
    expect(find.text('Deposit Paid'), findsOneWidget);
    expect(find.text('Amount Due'), findsOneWidget);
    await _scroll(tester, 'invoice-create-save');
    expect(find.text('Save Draft'), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    expect(find.text('Send to Customer'), findsOneWidget);
    expect(tester.getCenter(find.byKey(const Key('invoice-create-save'))).dy,
      tester.getCenter(find.byKey(const Key('invoice-create-preview'))).dy);
    expect(tester.takeException(), isNull);
  });

  testWidgets('document VAT override applies zero to a converted invoice only', (tester) async {
    final repository = _Invoices();
    final quote = QuoteReviewDraft(
      id: 'vat-override-invoice', serverId: 61, clientId: '7',
      clientName: 'Example Client', quoteNumber: 'Q-061',
      date: DateTime(2026, 12, 19), vatBasisPoints: 810,
      approvedLocally: true, serverStatus: 'approved',
      items: [QuoteReviewWorkItem(id: '1', title: 'Work',
        description: '', quantity: '1', unitPrice: '100')]);
    await _launch(tester, AddInvoiceScreen(repository: repository,
      depositRepository: _Deposits(), jobs: const [], sourceQuote: quote,
      initialIban: '',
      initialItems: const [InvoiceLineItem(description: 'Work',
        quantity: 1, unitPriceMinor: 10000)]));
    await _scroll(tester, 'invoice-edit-vat');
    await tester.tap(find.byKey(const Key('invoice-edit-vat')));
    await tester.pumpAndSettle();
    final noVat = find.text('No VAT — 0%');
    await tester.scrollUntilVisible(noVat, 80, scrollable: find.descendant(
      of: find.byKey(const Key('selection-sheet-options')),
      matching: find.byType(Scrollable)).first);
    await tester.ensureVisible(noVat);
    await tester.tap(noVat);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-create-save')));
    await tester.pumpAndSettle();
    expect(repository.saved?.vatBasisPoints, 0);
    expect(repository.saved?.totalMinor, 10000);
    expect(repository.saved?.sourceQuoteId, 61);
    expect(quote.vatBasisPoints, 810);
    expect(tester.takeException(), isNull);
  });

  testWidgets('standalone quote conversion imports items and allows extra work', (tester) async {
    final repository = _Invoices();
    final quote = QuoteReviewDraft(
      id: 'quote-31', serverId: 31, clientId: '7',
      clientName: 'Marie Dubois', quoteNumber: 'Q-031',
      date: DateTime(2026, 12, 8), vatBasisPoints: 810,
      approvedLocally: true, serverStatus: 'approved',
      items: [QuoteReviewWorkItem(id: '1', title: 'Original work', description: '',
        quantity: '1', unitPrice: '200.00', photos: [_quotePng])],
    );
    await _launch(tester, AddInvoiceScreen(repository: repository,
      depositRepository: _Deposits(), jobs: const [], sourceQuote: quote,
      photoSource: _PhotoSource(),
      initialIban: '',
      initialItems: const [InvoiceLineItem(description: 'Original work',
        quantity: 1, unitPriceMinor: 20000)],
    ));
    expect(find.byKey(const Key('invoice-create-job')), findsOneWidget);
    expect(find.byKey(const Key('create-with-ai-voice-button')), findsOneWidget);
    expect(find.text('Quote # Q-031'), findsOneWidget);
    await _scroll(tester, 'invoice-add-item');
    expect(find.text('Original work'), findsOneWidget);
    await _scroll(tester, 'invoice-create-photo-gallery');
    expect(find.byKey(const ValueKey('invoice-photo-quote-photo-1')), findsOneWidget);
    expect(find.byKey(const Key('invoice-create-notes')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('invoice-add-item')), -140,
      scrollable: find.descendant(of: find.byKey(const Key('invoice-create-scroll')), matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-add-item')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice-item-notes')), findsNothing);
    await tester.enterText(find.byKey(const Key('invoice-item-description')), 'Extra work');
    await tester.enterText(find.byKey(const Key('invoice-item-quantity')), '1');
    await tester.enterText(find.byKey(const Key('invoice-item-unit-price')), '50.00');
    await tester.ensureVisible(find.byKey(const Key('invoice-item-upload')));
    await tester.tap(find.byKey(const Key('invoice-item-upload')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('invoice-item-camera')));
    await tester.tap(find.byKey(const Key('invoice-item-camera')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('invoice-item-apply')));
    await tester.ensureVisible(find.byKey(const Key('invoice-item-apply')));
    await tester.tap(find.byKey(const Key('invoice-item-apply')));
    await tester.pumpAndSettle();
    await _scroll(tester, 'invoice-create-photo-gallery');
    expect(find.byKey(const ValueKey('invoice-photo-quote-photo-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('invoice-photo-extra')), findsOneWidget);
    expect(find.byKey(const Key('invoice-create-notes')), findsNothing);
    await tester.tap(find.byKey(const Key('invoice-create-preview')));
    await tester.pumpAndSettle();
    expect(find.text('Invoice Preview'), findsOneWidget);
    expect(repository.saved, isNull);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-create-save')));
    await tester.pumpAndSettle();
    expect(repository.saved?.jobId, isNull);
    expect(repository.saved?.sourceQuoteId, 31);
    expect(repository.saved?.iban, isEmpty);
    expect(repository.saved?.totalMinor, 27025);
    expect(repository.saved?.items.length, 2);
    expect(repository.saved?.photos.length, 2);
    expect(repository.saved?.photos.map((p) => p.name), ['quote-photo-1.png','extra.png']);
    expect(quote.items.single.photos.length, 1);
    expect(quote.items.length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('quote voice appends extra work without replacing the quotation', (tester) async {
    final repository = _Invoices();
    final voice = _Voice();
    final recorder = _Recorder();
    final quote = QuoteReviewDraft(id: 'quote-32', serverId: 32, clientId: '7',
      clientName: 'Marie Dubois', quoteNumber: 'Q-032', date: DateTime(2026, 12, 8),
      vatBasisPoints: 810, approvedLocally: true, serverStatus: 'approved',
      items: [QuoteReviewWorkItem(id: '1', title: 'Original work', description: '',
        quantity: '1', unitPrice: '200.00')]);
    await _launch(tester, AddInvoiceScreen(repository: repository,
      depositRepository: _Deposits(), jobs: const [], sourceQuote: quote,
      initialIban: 'CH93 0076 2011 6238 5295 7',
      initialItems: const [InvoiceLineItem(description: 'Original work',
        quantity: 1, unitPriceMinor: 20000)],
      voiceRecorderFactory: () => recorder, voiceExtractionService: voice));
    await tester.tap(find.byKey(const Key('create-with-ai-voice-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const Key('voice-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    voice.completer.complete(const InvoiceVoiceSuggestion(clientName: 'Another client',
      items: [InvoiceVoiceLine(description: 'Extra work', quantity: 1, unitPriceMinor: 5000)]));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-create-save')));
    await tester.pumpAndSettle();
    expect(repository.saved?.clientName, 'Marie Dubois');
    expect(repository.saved?.sourceQuoteId, 32);
    expect(repository.saved?.totalMinor, 27025);
    expect(repository.saved?.items.map((i) => i.description), ['Original work','Extra work']);
    expect(quote.items.length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new invoice has no sample rows and Add item saves real values',
      (tester) async {
    await _launch(tester, AddInvoiceScreen(repository: _Invoices()));
    await _scroll(tester, 'invoice-items-table');
    expect(find.byKey(const Key('invoice-no-items')), findsOneWidget);
    expect(find.text('Electric Installation'), findsNothing);
    expect(find.text('Material'), findsNothing);
    expect(find.text('Labour'), findsNothing);
    expect(find.byKey(const Key('invoice-example-items-notice')), findsNothing);
    expect(find.text('CHF 98.00'), findsNothing);
    final addButton = find.byKey(const Key('invoice-add-item'));
    expect(addButton, findsOneWidget);
    final addIcon = find.descendant(
      of: addButton, matching: find.byIcon(Icons.add));
    expect(tester.widget<Icon>(addIcon).color,
        const Color(0xFF166282));
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice-item-editor-title')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('invoice-item-editor-title')), matching: find.text('Add Additional Item'), matchRoot: true), findsOneWidget);
    expect(find.byKey(const Key('invoice-item-description')), findsOneWidget);
    await tester.enterText(
        find.byKey(const Key('invoice-item-description')),
        'Repair kitchen tap');
    await tester.enterText(
        find.byKey(const Key('invoice-item-quantity')), '2');
    await tester.enterText(
        find.byKey(const Key('invoice-item-unit-price')), '65.50');
    await tester.ensureVisible(find.byKey(const Key('invoice-item-apply')));
    await tester.tap(find.byKey(const Key('invoice-item-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Repair kitchen tap'), findsOneWidget);
    expect(find.text('CHF 131.00'), findsWidgets);
    expect(find.byKey(const Key('invoice-no-items')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Add item validates inputs, stays open and accepts correction',
      (tester) async {
    await _launch(tester, AddInvoiceScreen(repository: _Invoices()));
    await _scroll(tester, 'invoice-add-item');
    await tester.tap(find.byKey(const Key('invoice-add-item')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('invoice-item-apply')));
    await tester.tap(find.byKey(const Key('invoice-item-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Enter a title, valid quantity and price.'),
        findsOneWidget);
    expect(find.byKey(const Key('invoice-item-editor-title')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('invoice-item-editor-title')), matching: find.text('Add Additional Item'), matchRoot: true), findsOneWidget);
    await tester.enterText(
        find.byKey(const Key('invoice-item-description')), 'Materials');
    await tester.enterText(
        find.byKey(const Key('invoice-item-quantity')), '1');
    await tester.enterText(
        find.byKey(const Key('invoice-item-unit-price')), '20.00');
    await tester.ensureVisible(find.byKey(const Key('invoice-item-apply')));
    await tester.tap(find.byKey(const Key('invoice-item-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Materials'), findsOneWidget);
    expect(find.text('CHF 20.00'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invoice item editor remains readable on dark iPhone',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      home: AddInvoiceScreen(repository: _Invoices()),
    ));
    await tester.pumpAndSettle();
    await _scroll(tester, 'invoice-add-item');
    await tester.tap(find.byKey(const Key('invoice-add-item')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice-item-editor-title')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('invoice-item-editor-title')), matching: find.text('Add Additional Item'), matchRoot: true), findsOneWidget);
    final surface = find.byKey(const Key('sign2digital-bottom-sheet-surface'));
    final apply = find.byKey(const Key('invoice-item-apply'));
    expect(tester.getSize(surface).height, greaterThan(844 * 0.45));
    expect(tester.getSize(surface).height, lessThan(844 * 0.85));
    final bottomGap = tester.getBottomLeft(surface).dy - tester.getBottomLeft(apply).dy;
    expect(bottomGap, inInclusiveRange(0.0, 60.0),
        reason: 'The sheet should end just below the action button.');
    expect(Theme.of(tester.element(
        find.byKey(const Key('invoice-item-description')))).brightness,
        Brightness.light);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Selected job client, received deposit and completed lines save',
      (tester) async {
    final repo = _Invoices();
    var dateIndex = 0;
    InvoiceRecord? returned;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          returned = await Navigator.of(context).push<InvoiceRecord>(
            MaterialPageRoute<InvoiceRecord>(
              builder: (_) => AddInvoiceScreen(
                repository: repo, depositRepository: _Deposits(),
                jobs: [LabourDemoJobs.riverside],
                initialIban: 'CH93 0076 2011 6238 5295 7',
                vatBasisPoints: 1000,
                initialItems: const [
                  InvoiceLineItem(
                    description: 'Labour', quantity: 1, unitPriceMinor: 10000),
                ],
                datePicker: (_, _) async =>
                    DateTime(2026, 8, 25 + dateIndex++),
              ),
            ),
          );
        },
        child: const Text('Open invoice'),
      )),
    )));
    await tester.tap(find.text('Open invoice'));
    await tester.pumpAndSettle();
    await _scroll(tester, 'invoice-create-job');
    await tester.tap(find.byKey(const Key('invoice-create-job')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(
      Key('invoice-pick-job-${LabourDemoJobs.riverside.id}')));
    await tester.pumpAndSettle();
    await _scroll(tester, 'invoice-create-date');
    await tester.tap(find.byKey(const Key('invoice-create-date')));
    await tester.pumpAndSettle();
    await _scroll(tester, 'invoice-create-due-date');
    await tester.tap(find.byKey(const Key('invoice-create-due-date')));
    await tester.pumpAndSettle();
    await _scroll(tester, 'invoice-financial-summary');
    expect(find.text('CHF 12.50'), findsOneWidget);
    expect(find.text('CHF 97.50'), findsOneWidget);
    await _scroll(tester, 'invoice-create-save');
    await tester.tap(find.byKey(const Key('invoice-create-save')));
    await tester.pumpAndSettle();
    expect(repo.saved?.status, InvoiceStatus.draft);
    expect(returned?.jobId, LabourDemoJobs.riverside.id);
    expect(returned?.amount, 110);
    expect(returned?.depositPaidMinor, 1250);
    expect(returned?.amountDueMinor, 9750);
    expect(returned?.dueDate, DateTime(2026, 8, 26));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Create from a Job prefills its title and linked client',
      (tester) async {
    await _launch(tester, AddInvoiceScreen(
      repository: _Invoices(),
      depositRepository: _Deposits(),
      jobs: [LabourDemoJobs.riverside],
      initialJob: LabourDemoJobs.riverside,
    ));
    await _scroll(tester, 'invoice-create-job');
    expect(find.text('Riverside Villa'), findsWidgets);
    await _scroll(tester, 'invoice-create-client');
    final client = tester.widget<TextFormField>(
      find.descendant(
        of: find.byKey(const Key('invoice-create-client')),
        matching: find.byType(TextFormField)));
    expect(client.controller?.text, LabourDemoJobs.riverside.clientName);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Incomplete prices cannot create a draft',
      (tester) async {
    final repo = _Invoices();
    await _launch(tester, AddInvoiceScreen(repository: repo,
      initialItems: const [
        InvoiceLineItem(description: 'Material', quantity: 1),
      ]));
    await _scroll(tester, 'invoice-unpriced-notice');
    expect(find.textContaining('Unpriced items'), findsOneWidget);
    await _scroll(tester, 'invoice-create-save');
    await tester.tap(find.byKey(const Key('invoice-create-save')));
    await tester.pump();
    expect(find.byKey(const Key('invoice-create-error')), findsOneWidget);
    expect(repo.saved, isNull);
  });

  testWidgets('Invoice voice uses shared dialog and preserves typed values',
      (tester) async {
    final voice = _Voice();
    final recorder = _Recorder();
    await _launch(tester, AddInvoiceScreen(
      voiceRecorderFactory: () => recorder,
      voiceExtractionService: voice,
    ));
    await tester.tap(find.byKey(const Key('create-with-ai-voice-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Record Invoice Details'), findsOneWidget);
    expect(find.byKey(const Key('invoice-ai-key')), findsNothing);
    expect(recorder.started, isTrue);
    await tester.tap(find.byKey(const Key('voice-save')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('AI is Processing your Voice'), findsOneWidget);
    voice.completer.complete(const InvoiceVoiceSuggestion(
      clientName: 'Jean Dupont',
      notes: 'Work completed',
    ));
    await tester.pumpAndSettle();
    await _scroll(tester, 'invoice-create-client');
    expect(find.text('Jean Dupont'), findsOneWidget);
    expect(find.byKey(const Key('invoice-create-notes')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(320, 568), const Size(390, 844),
    const Size(768, 1024), const Size(1024, 768),
  ]) {
    testWidgets('Invoice table and save remain reachable at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _launch(tester, const AddInvoiceScreen());
      await _scroll(tester, 'invoice-items-table');
      await _scroll(tester, 'invoice-create-save');
      expect(find.byKey(const Key('invoice-create-save')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');
    });
  }
}
