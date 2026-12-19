import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sign2digital/core/services/active_company_session.dart';
import 'package:sign2digital/features/deposits/data/demo_deposit_repository.dart';
import 'package:sign2digital/features/invoices/data/remote_invoice_repository.dart';
import 'package:sign2digital/features/invoices/domain/invoice_record.dart';
import 'package:sign2digital/features/invoices/presentation/screens/add_invoice_screen.dart';
import 'package:sign2digital/features/quotes/domain/quote_review_models.dart';

class _RemoteInvoices extends RemoteInvoiceRepository {
  int creates = 0;
  bool reject = false;
  InvoiceRecord? saved;
  @override
  Future<InvoiceRecord> createInvoice(InvoiceRecord invoice,
      {bool copyQuotePhotos = false}) async {
    creates++;
    if (reject) throw StateError('Server unavailable');
    return saved = InvoiceRecord(
      id: 'invoice-25', number: 'INV-025', project: invoice.project,
      clientName: invoice.clientName, clientId: invoice.clientId,
      jobId: invoice.jobId, amount: invoice.amount, date: invoice.date,
      dueDate: invoice.dueDate, status: InvoiceStatus.draft, demoOnly: false,
      items: invoice.items, sourceQuoteId: invoice.sourceQuoteId,
      vatBasisPoints: invoice.vatBasisPoints, terms: invoice.terms,
      lockVersion: 1,
    );
  }

  @override
  Future<InvoiceRecord> invoiceDetail(String identifier, {bool includeAttachments = true}) async => saved!;
}

Future<void> _open(WidgetTester tester, _RemoteInvoices repository) async {
  final quote = QuoteReviewDraft(
    id: 'quote-4', serverId: 4, clientId: '8', companyId: '5',
    clientName: 'Dupont', quoteNumber: 'Q-004',
    date: DateTime(2026, 12, 18), serverStatus: 'approved',
    approvedLocally: true, vatBasisPoints: 810,
    items: const [],
  );
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
    builder: (context) => TextButton(
      onPressed: () => Navigator.of(context).push<InvoiceRecord>(
        MaterialPageRoute<InvoiceRecord>(builder: (_) => AddInvoiceScreen(
          repository: repository, depositRepository: const DemoDepositRepository(),
          sourceQuote: quote, jobs: const [],
          initialItems: const [InvoiceLineItem(description: 'Materials',
            quantity: 1, unitPriceMinor: 10000)],
        )),
      ), child: const Text('Open invoice'),
    ),
  ))));
  await tester.tap(find.text('Open invoice'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async => initializeDateFormatting());
  setUp(() => ActiveCompanySession.set(5));
  tearDown(ActiveCompanySession.clear);

  testWidgets('back automatically persists invoice as draft', (tester) async {
    final repository = _RemoteInvoices();
    await _open(tester, repository);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(repository.creates, 1);
    expect(repository.saved?.status, InvoiceStatus.draft);
    expect(repository.saved?.sourceQuoteId, 4);
    expect(find.text('Open invoice'), findsOneWidget);
    expect(find.byType(AddInvoiceScreen), findsNothing);
  });

  testWidgets('failed autosave retains editor unless explicitly discarded', (tester) async {
    final repository = _RemoteInvoices()..reject = true;
    await _open(tester, repository);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(find.text('Discard Invoice?'), findsOneWidget);
    await tester.tap(find.text('Keep Editing'));
    await tester.pumpAndSettle();
    expect(find.byType(AddInvoiceScreen), findsOneWidget);
    expect(repository.saved, isNull);
    repository.reject = false;
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(repository.creates, 2);
    expect(repository.saved?.status, InvoiceStatus.draft);
    expect(find.byType(AddInvoiceScreen), findsNothing);
  });

  testWidgets('failed delivery due to missing email retains exactly one saved invoice', (tester) async {
    final repository = _RemoteInvoices();
    await _open(tester, repository);
    await tester.tap(find.byKey(const Key('invoice-create-send')));
    await tester.pumpAndSettle();
    expect(repository.creates, 1);
    expect(repository.saved?.status, InvoiceStatus.draft);
    expect(find.byKey(const Key('invoice-create-error')), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back_ios_new_rounded));
    await tester.pumpAndSettle();
    expect(repository.creates, 1);
    expect(find.byType(AddInvoiceScreen), findsNothing);
  });
}
