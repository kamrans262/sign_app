import 'dart:async';
import 'package:sign2digital/features/invoices/domain/invoice_record.dart';
import 'package:sign2digital/features/invoices/presentation/screens/invoice_details_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/core/widgets/sign2digital_bottom_navigation_bar.dart';
import 'package:sign2digital/features/clients/presentation/screens/clients_screen.dart';
import 'package:sign2digital/features/documents/data/demo_document_repository.dart';
import 'package:sign2digital/features/documents/domain/document_record.dart';
import 'package:sign2digital/features/documents/presentation/screens/documents_screen.dart';
import 'package:sign2digital/features/documents/presentation/screens/document_details_screen.dart';
import 'package:sign2digital/features/documents/presentation/screens/create_addendum_screen.dart';
import 'package:sign2digital/features/quotes/presentation/widgets/sign2digital_quote_summary_card.dart';

class _DocumentSource implements DocumentRepository {
  _DocumentSource(this.load);
  final Future<List<DocumentRecord>> Function() load;
  @override
  Future<List<DocumentRecord>> listDocuments() => load();
}

class _InvoiceSource extends InvoiceRepository {
  @override
  Future<List<InvoiceRecord>> listInvoices() async => [InvoiceRecord(
    id: 'invoice-41', number: 'INV-041', project: '', clientName: 'Marie Dubois',
    amount: 108.10, date: DateTime(2026, 12, 8), status: InvoiceStatus.draft,
    items: const [InvoiceLineItem(description: 'Work', quantity: 1, unitPriceMinor: 10000)],
    vatBasisPoints: 810, sourceQuoteId: 31)];
  @override
  Future<InvoiceRecord> markAsPaid(String id) => throw UnsupportedError('Not supported');
}

class _FailingInvoiceSource extends _InvoiceSource {
  @override
  Future<List<InvoiceRecord>> listInvoices() async => throw StateError('Invoice endpoint failed');
}

Future<DocumentRepository> _fixtureRepository(WidgetTester tester) async {
  // Read the authentic demo fixtures outside FakeAsync. Native private-file
  // cache IO cannot be awaited by pumpAndSettle's virtual-frame loop.
  final records = await tester.runAsync(
    () => const DemoDocumentRepository().listDocuments());
  if (records == null || records.length < 5) {
    throw StateError('Demo document fixtures could not be loaded.');
  }
  return _DocumentSource(() async => records);
}

void main() {
  testWidgets('invoice loading failure leaves quotation cards available', (tester) async {
    final quote = DocumentRecord(
      id: 'quote-42', category: DocumentCategory.quotes,
      title: 'Quote Q-42', number: 'Q-42', project: 'Renovation',
      customer: 'Customer', timestamp: DateTime(2026,12,10), status: 'signed',
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocumentsScreen(
      repository: _DocumentSource(() async => [quote]),
      invoiceRepository: _FailingInvoiceSource(),
    ))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('documents-invoices-retry')), findsOneWidget);
    expect(find.byKey(const Key('document-card-quote-42')), findsOneWidget);
    expect(find.byKey(const Key('documents-retry')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('latest invoice is listed in Documents and opens quote-style details', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocumentsScreen(
      repository: _DocumentSource(() async => []), invoiceRepository: _InvoiceSource()))));
    await tester.pumpAndSettle();
    expect(find.text('Invoice # INV-041'), findsOneWidget);
    expect(find.text('Marie Dubois'), findsOneWidget);
    await tester.tap(find.byKey(const Key('document-card-invoice-41')));
    await tester.pumpAndSettle();
    expect(find.byType(InvoiceDetailsScreen), findsOneWidget);
    expect(find.text('Preview'), findsOneWidget);
    await tester.tap(find.byKey(const Key('details-tab-1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quote-preview-document-title')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('five independent UI fixtures preserve the selected quote IDs',
      () async {
    final records = await const DemoDocumentRepository().listDocuments();
    expect(records, hasLength(5));
    expect(records.map((record) => record.id).toSet(), hasLength(5));
    expect(records.every((record) => record.demoOnly), isTrue);
    expect(records.every((record) => record.quote?.id == record.id), isTrue);
    expect(records.every((record) => !record.verifiedSignedPdfAvailable), isTrue);
    expect(records.first.matches('kitchen'), isTrue);
    expect(records.first.matches('jean'), isTrue);
    expect(records.first.matches('Q-12800'), isTrue);
    expect(records.first.matches('reports'), isFalse);
  });

  testWidgets('Documents tab uses existing header, cards and navigation',
      (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final repository = await _fixtureRepository(tester);
    await tester.pumpWidget(MaterialApp(
      home: ClientsScreen(documentRepository: repository)));
    await tester.tap(find.byKey(const Key('dashboard-tab-3')));
    await tester.pumpAndSettle();

    expect(find.text('Search documents'), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Quotes'), findsOneWidget);
    expect(find.text('Contacts'), findsNothing);
    expect(find.text('Reports'), findsNothing);
    expect(find.text('Addends'), findsNothing);
    expect(find.text('Invoices'), findsOneWidget);
    expect(find.byKey(const Key('details-tab-3')), findsNothing);
    expect(find.byType(Sign2DigitalQuoteSummaryCard), findsNWidgets(5));
    expect(find.byKey(const Key('documents-scroll')), findsOneWidget);
    final tabs = tester.widget<Sign2DigitalBottomNavigationBar>(
      find.byType(Sign2DigitalBottomNavigationBar),
    );
    expect(tabs.selectedIndex, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('search and category filters retain their selected state',
      (tester) async {
    final repository = await _fixtureRepository(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DocumentsScreen(repository: repository)),
    ));
    await tester.pumpAndSettle();
    // SliverList.builder lazily mounts only visible cards at 800x600.
    // Verify the actual fifth record by scrolling to it.
    expect(find.byType(Sign2DigitalQuoteSummaryCard), findsWidgets);
    await tester.scrollUntilVisible(
      find.byKey(const Key('document-card-documents-figma-quote-5')),
      150,
      scrollable: find.descendant(
        of: find.byKey(const Key('documents-scroll')),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(
      find.byKey(const Key('document-card-documents-figma-quote-5')),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('clients-search-input')));
    await tester.pump();

    await tester.tap(find.byKey(const Key('details-tab-2')));
    await tester.pumpAndSettle();
    expect(find.text('No documents in this category'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('clients-search-input')), 'unmatched',
    );
    await tester.pump();
    expect(find.text('No documents match your search'), findsOneWidget);

    await tester.tap(find.byKey(const Key('details-tab-1')));
    await tester.pumpAndSettle();
    expect(find.text('No documents match your search'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('clients-search-input')), 'Jean',
    );
    await tester.pumpAndSettle();
    expect(find.byType(Sign2DigitalQuoteSummaryCard), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected demo document opens the corresponding quote preview',
      (tester) async {
    final repository = await _fixtureRepository(tester);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DocumentsScreen(repository: repository)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('document-card-documents-figma-quote-1')));
    await tester.pumpAndSettle();
    expect(find.byType(DocumentDetailsScreen), findsOneWidget);
    final details = tester.widget<DocumentDetailsScreen>(
      find.byType(DocumentDetailsScreen),
    );
    expect(details.documentId, 'documents-figma-quote-1');
    expect(details.document!.number, 'Q-12800');
    expect(details.document!.demoOnly, isTrue);
    expect(find.text('Document Information'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('job Addenda provides a working Create Addendum for signed original',
      (tester) async {
    final signed = DocumentRecord(
      id:'signed-44',category:DocumentCategory.quotes,
      number:'Q-044',title:'Signed Quote Q-044',
      project:'Renovation',customer:'Test',
      timestamp:DateTime.utc(2026,11,16),status:'signed',
      jobId:'22',verifiedSignedPdfAvailable:true,
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocumentsScreen(
      repository:_DocumentSource(() async => [signed]),
      jobId:'22',initialCategory:DocumentCategory.addends,
    ))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('job-addenda-create')),findsOneWidget);
    await tester.tap(find.byKey(const Key('job-addenda-create')));
    await tester.pumpAndSettle();
    expect(find.byType(CreateAddendumScreen),findsOneWidget);
    expect(find.byKey(const Key('addendum-linked-document')),findsOneWidget);
    expect(find.text('Signed Quote Q-044'),findsWidgets);
    expect(tester.takeException(),isNull);
  });

  testWidgets('job Addenda refuses unsafe creation without signed original',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DocumentsScreen(
      repository:_DocumentSource(() async => []),
      jobId:'22',initialCategory:DocumentCategory.addends,
    ))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('job-addenda-create')));
    await tester.pump();
    expect(find.textContaining('A signed document for this job is required'),
        findsOneWidget);
    expect(find.byType(CreateAddendumScreen),findsNothing);
  });

  testWidgets('loading, error, retry and empty dataset states',
      (tester) async {
    final first = Completer<List<DocumentRecord>>();
    var loads = 0;
    final repo = _DocumentSource(() {
      loads++;
      if (loads == 1) return first.future;
      return Future.value(<DocumentRecord>[]);
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: DocumentsScreen(repository: repo)),
    ));
    expect(find.byKey(const Key('documents-loading')), findsOneWidget);
    first.completeError(StateError('offline'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('documents-retry')), findsOneWidget);
    await tester.tap(find.byKey(const Key('documents-retry')));
    await tester.pumpAndSettle();
    expect(find.text('No documents yet'), findsOneWidget);
    expect(loads, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px and landscape document layouts do not overflow',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = await _fixtureRepository(tester);
    for (final size in [
      const Size(320, 650),
      const Size(720, 390),
      const Size(1024, 768),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: DocumentsScreen(repository: repository)),
      ));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('documents-scroll')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');
    }
  });
}
