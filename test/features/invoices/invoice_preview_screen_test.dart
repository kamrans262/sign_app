import 'dart:convert';
import 'dart:typed_data';
import 'package:sign2digital/features/invoices/data/remote_invoice_repository.dart';
import 'package:sign2digital/core/services/sign_api_client.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/invoices/domain/invoice_record.dart';
import 'package:sign2digital/features/invoices/presentation/screens/invoice_preview_screen.dart';
import 'package:sign2digital/features/invoices/presentation/screens/invoice_details_screen.dart';
import 'package:sign2digital/features/jobs/data/local_job_photo_source.dart';

const _line = InvoiceLineItem(
  description: 'Kitchen Installation', quantity: 2, unitPriceMinor: 12500);

InvoiceRecord _invoice({List<LocalJobPhotoSelection> photos = const []}) =>
  InvoiceRecord(
    id: 'invoice-preview-test',
    number: 'INV-2026-0125',
    project: 'Riverside Villa',
    clientName: 'Jean Dupont',
    date: DateTime(2026, 8, 23),
    dueDate: DateTime(2026, 9, 23),
    amount: 270.25,
    currency: 'CHF',
    status: InvoiceStatus.draft,
    vatBasisPoints: 810,
    depositPaidMinor: 3000,
    iban: 'CH93 0076 2011 6238 5295 7',
    billingAddress: 'Riverside Villa, Geneva',
    clientEmail: 'test@example.com',
    clientPhone: '+41 00 000 00 00',
    terms: '1. Payment within 30 days.',
    items: const [_line],
    photos: photos,
  );

class _Repo extends InvoiceRepository {
  _Repo(this.record);
  InvoiceRecord record;
  int attachmentUpdates = 0;

  @override
  Future<List<InvoiceRecord>> listInvoices() async => [record];

  @override
  Future<InvoiceRecord> markAsPaid(String id) async =>
      throw StateError('Not supported by the preview test');

  @override
  Future<InvoiceRecord> updateAttachments(
      String invoiceId, List<LocalJobPhotoSelection> photos) async {
    expect(invoiceId, record.id);
    attachmentUpdates++;
    record = record.withPhotos(photos);
    return record;
  }
}

class _Photos implements JobPhotoSource {
  final bytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/SqsAAAAASUVORK5CYII=');
  @override
  Future<List<LocalJobPhotoSelection>> upload() async =>
    [LocalJobPhotoSelection(
      name: 'invoice.jpg', bytes: bytes, sourceKey: 'photo-1')];
  @override
  Future<LocalJobPhotoSelection?> camera() async => null;
}

Future<void> _reach(WidgetTester tester, String id) async {
  final target = find.byKey(Key(id));
  await tester.scrollUntilVisible(target, 170,
    scrollable: find.descendant(
      of: find.byKey(const Key('invoice-preview-scroll')),
      matching: find.byType(Scrollable)).first);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
}

class _FailingRemote extends RemoteInvoiceRepository {
  int reads = 0;
  @override
  Future<Uint8List> previewPdf(InvoiceRecord invoice) async {
    reads++;
    throw const SignApiException('Test error');
  }
}

InvoiceRecord _liveDraft(String id) => InvoiceRecord(
  id:id, number:'INV-TEST', project:'Kitchen', clientName:'Jean Dupont',
  amount:270.25, date:DateTime(2026,12,10), dueDate:DateTime(2027,1,10),
  status:InvoiceStatus.draft, demoOnly:false, items:const [_line],
  vatBasisPoints:810, lockVersion:1, terms:'Payment within 30 days.',
);

void main() {
  testWidgets('unsaved creation draft never requests an invalid server ID', (tester) async {
    final repo = _FailingRemote();
    await tester.pumpWidget(MaterialApp(home:InvoicePreviewScreen(
      invoice:_liveDraft('local-invoice-123'),repository:repo,creationPreview:true)));
    await tester.pumpAndSettle();
    expect(repo.reads,0);
    expect(find.byKey(const Key('invoice-local-draft-preview')),findsOneWidget);
    expect(find.text('Jean Dupont'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });

  testWidgets('edited saved draft previews unsaved changes instead of stale server PDF', (tester) async {
    final repo = _FailingRemote();
    await tester.pumpWidget(MaterialApp(home:InvoicePreviewScreen(
      invoice:_liveDraft('invoice-31'),repository:repo,creationPreview:true,hasUnsavedChanges:true)));
    await tester.pumpAndSettle();
    expect(repo.reads,0);
    expect(find.byKey(const Key('invoice-local-draft-preview')),findsOneWidget);
  });

  testWidgets('saved preview errors use localized retry, not a red exception panel', (tester) async {
    final repo = _FailingRemote();
    await tester.pumpWidget(MaterialApp(home:InvoicePreviewScreen(
      invoice:_liveDraft('invoice-31'),repository:repo,creationPreview:true)));
    await tester.pumpAndSettle();
    expect(repo.reads,1);
    expect(find.text('Could not open invoice preview.'),findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(repo.reads,2);
    expect(tester.takeException(),isNull);
  });

  testWidgets('saved invoice uses a bounded viewer with persistent actions and photo manager',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _FailingRemote();
    await tester.pumpWidget(MaterialApp(home: InvoicePreviewScreen(
      invoice: _liveDraft('invoice-31'), repository: repo)));
    await tester.pumpAndSettle();
    final download = find.byKey(const Key('invoice-preview-download'));
    expect(download, findsOneWidget);
    expect(tester.getBottomRight(download).dy, lessThan(844));
    expect(find.byKey(const Key('invoice-preview-scroll')), findsNothing);
    await tester.tap(find.byKey(const Key('invoice-preview-manage-photos')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice-preview-add-photo')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Invoice uses real record data and shared quote sections',
      (tester) async {
    final repo = _Repo(_invoice());
    await tester.pumpWidget(MaterialApp(
      home: InvoicePreviewScreen(invoice: repo.record, repository: repo)));
    await tester.pumpAndSettle();
    expect(find.text('Invoice Preview'), findsOneWidget);
    expect(find.text('INV-2026-0125'), findsOneWidget);
    expect(find.text('Invoice'), findsOneWidget);
    expect(find.text('Jean Dupont'), findsOneWidget);
    await _reach(tester, 'quote-preview-items-table');
    expect(find.textContaining('Kitchen Installation'), findsWidgets);
    await _reach(tester, 'invoice-preview-photo-grid');
    expect(find.text('General Terms & Conditions'), findsOneWidget);
    // Optional payment details are intentionally absent for local demo invoices.
    expect(find.text('Payment QR unavailable'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Share and PDF download receive real valid PDF bytes',
      (tester) async {
    final repo = _Repo(_invoice());
    var shares = 0;
    var downloads = 0;
    await tester.pumpWidget(MaterialApp(home: InvoicePreviewScreen(
      invoice: repo.record, repository: repo,
      onShare: (invoice, bytes) async {
        shares++;
        expect(invoice.number, 'INV-2026-0125');
        expect(bytes.sublist(0, 4), [37, 80, 68, 70]);
      },
      onDownload: (invoice, bytes) async {
        downloads++;
        expect(invoice.id, repo.record.id);
        expect(bytes.length, greaterThan(200));
      },
    )));
    await tester.pumpAndSettle();
    await _reach(tester, 'invoice-preview-share');
    await tester.tap(find.byKey(const Key('invoice-preview-share')));
    await tester.pumpAndSettle();
    // The Share success SnackBar temporarily overlays the Download button.
    // Dismiss it before testing the second action rather than tapping through.
    ScaffoldMessenger.of(
      tester.element(find.byType(InvoicePreviewScreen)),
    ).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await _reach(tester, 'invoice-preview-download');
    await tester.tap(find.byKey(const Key('invoice-preview-download')));
    await tester.pumpAndSettle();
    expect(shares, 1);
    expect(downloads, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cancel photo selection leaves saved invoice untouched',
      (tester) async {
    final repo = _Repo(_invoice());
    await tester.pumpWidget(MaterialApp(home: InvoicePreviewScreen(
      invoice: repo.record, repository: repo, photoSource: _Photos())));
    await tester.pumpAndSettle();
    await _reach(tester, 'invoice-preview-add-photo');
    await tester.tap(find.byKey(const Key('invoice-preview-add-photo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invoice-preview-camera')));
    await tester.pumpAndSettle();
    expect(repo.attachmentUpdates, 0);
    expect(repo.record.photos, isEmpty);
  });

  testWidgets('Invoice Details opens preview of the selected record',
      (tester) async {
    final repo = _Repo(_invoice());
    await tester.pumpWidget(MaterialApp(home: InvoiceDetailsScreen(
      invoice: repo.record, repository: repo)));
    await tester.pumpAndSettle();
    final action = find.byKey(const Key('invoice-details-preview'));
    // Demo details expose Preview on the Items tab, in the sticky footer.
    await tester.tap(find.byKey(const Key('details-tab-1')));
    await tester.pumpAndSettle();
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.byType(InvoicePreviewScreen), findsOneWidget);
    expect(find.text('INV-2026-0125'), findsOneWidget);
  });

  for (final size in [
    const Size(320, 568), const Size(390, 844),
    const Size(768, 1024),
  ]) {
    testWidgets('Invoice Preview fits at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repo(_invoice());
      await tester.pumpWidget(MaterialApp(
        home: InvoicePreviewScreen(invoice: repo.record, repository: repo)));
      await tester.pumpAndSettle();
      await _reach(tester, 'invoice-preview-download');
      expect(tester.takeException(), isNull, reason: '$size');
    });
  }
}
