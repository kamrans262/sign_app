import 'dart:convert';
import 'dart:async';
import 'package:sign2digital/features/quotes/domain/quote_draft_input.dart';
import 'package:sign2digital/features/quotes/domain/quote_preparation_service.dart';
import 'package:sign2digital/features/quotes/presentation/screens/quote_ai_processing_screen.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/quotes/presentation/widgets/sign2digital_document_text_panel.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/widgets/sign2digital_header.dart';
import 'package:sign2digital/features/clients/data/client_repository.dart';
import 'package:sign2digital/features/clients/data/demo_client_repository.dart';
import 'package:sign2digital/features/clients/data/device_phone_contact_source.dart';
import 'package:sign2digital/features/clients/models/import_contact_model.dart';
import 'package:sign2digital/features/clients/presentation/screens/add_client_screen.dart';
import 'package:sign2digital/features/clients/presentation/widgets/sign2digital_details_tabs.dart';
import 'package:sign2digital/features/clients/domain/client_draft.dart';
import 'package:sign2digital/features/clients/domain/client_profile.dart';
import 'package:sign2digital/features/quotes/domain/quote_review_models.dart';
import 'package:sign2digital/features/quotes/domain/quote_extraction_models.dart';
import 'package:sign2digital/features/quotes/presentation/screens/review_quote_screen.dart';
import 'package:sign2digital/features/quotes/presentation/screens/quote_ai_processing_screen.dart';
import 'package:sign2digital/features/quotes/presentation/screens/quote_preview_screen.dart';
import 'package:sign2digital/features/quotes/presentation/widgets/sign2digital_quote_work_item_card.dart';
import 'package:sign2digital/features/quotes/presentation/widgets/sign2digital_quote_shadow_panel.dart';
import 'package:sign2digital/features/jobs/presentation/widgets/sign2digital_photo_source_card.dart';
import 'package:sign2digital/features/quotes/presentation/screens/create_quote_screen.dart';

class _PhotoPreparation implements QuotePreparationService {
  final controller = StreamController<QuotePreparationSnapshot>();
  final inputs = <QuoteDraftInput>[];
  @override
  Stream<QuotePreparationSnapshot> prepare(QuoteDraftInput input) {
    inputs.add(input);
    return controller.stream;
  }
}

class _QuoteClientDirectory extends ClientRepository {
  int loads = 0;
  static const profile = ClientProfile(
    id: '42', companyName: 'Anne Example', companyType: 'Individual client',
    email: 'anne@example.test', phone: '+41 21 123 45 67',
    address: 'Rue du Lac 12', jobCount: 0,
  );
  @override
  Future<List<ClientProfile>> listClients() async {
    loads++;
    return [profile];
  }
  @override
  Future<ClientProfile> createClient(ClientDraft draft) =>
      throw UnimplementedError();
}

class _QuotePhoneContacts implements PhoneContactSource {
  int reads = 0;
  @override
  Future<List<ImportContactModel>> load() async {
    reads++;
    return const [
      ImportContactModel(id: 'one', fullName: 'New Phone Client',
        phoneNumber: '+92 300 1234567', email: 'phone@example.test'),
      ImportContactModel(id: 'two', fullName: 'Another Contact',
        phoneNumber: '123456789', email: ''),
    ];
  }
}

void main() {
  testWidgets('special instructions allow manual entry without private notes', (tester) async {
    var value = '';
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(
      builder: (context, setState) => Sign2DigitalSpecialInstructionsPanel(
        keyPrefix: 'test-document', value: value,
        onChanged: (text) => setState(() => value = text),
      ),
    ))));
    await tester.tap(find.byKey(const Key('test-document-instructions-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('test-document-select-client-notes')), findsNothing);
    await tester.enterText(find.byKey(const Key('test-document-instructions-edit')), 'Call before arrival.');
    await tester.pumpAndSettle();
    expect(value, 'Call before arrival.');
    final quote = QuoteReviewDraft.figmaDemo()..specialInstructions = value;
    expect(quote.copy().specialInstructions, value);
    expect(tester.takeException(), isNull);
  });

  setUp(QuoteReviewSessionStore.clear);

  testWidgets('incomplete quote shows partial VAT and the missing title', (tester) async {
    final draft = QuoteReviewDraft(
      id: 'partial-vat-quote', date: DateTime(2026, 12, 22),
      vatBasisPoints: 810, vatConfirmed: true,
      items: [
        QuoteReviewWorkItem(id: 'untitled', title: '', description: '',
          quantity: '1', unitPrice: '120,00'),
        QuoteReviewWorkItem(id: 'pending', title: 'Pending', description: '',
          quantity: '1', unitPrice: ''),
      ],
    );
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(initialDraft: draft)));
    expect(find.text('Title required'), findsOneWidget);
    expect(find.text('CHF 9.72 (partial)'), findsOneWidget);
    expect(find.text('CHF 129.72 (partial)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('document VAT override confirms zero on a quotation', (tester) async {
    final draft = QuoteReviewDraft(id: 'vat-override-quote',
      date: DateTime(2026, 12, 19), clientName: 'Example Client',
      vatBasisPoints: 810, vatConfirmed: false,
      items: [QuoteReviewWorkItem(id: 'vat-item', title: 'Work',
        description: '', quantity: '1', unitPrice: '100')]);
    QuoteReviewDraft? saved;
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: draft, onSaved: (value) => saved = value)));
    final vat = find.byKey(const Key('quote-edit-vat'));
    await tester.ensureVisible(vat);
    await tester.tap(vat);
    await tester.pumpAndSettle();
    final noVat = find.text('No VAT — 0%');
    await tester.scrollUntilVisible(noVat, 80, scrollable: find.descendant(
      of: find.byKey(const Key('selection-sheet-options')),
      matching: find.byType(Scrollable)).first);
    await tester.ensureVisible(noVat);
    await tester.tap(noVat);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quote-save-draft')));
    await tester.pumpAndSettle();
    expect(saved?.vatBasisPoints, 0);
    expect(saved?.vatConfirmed, isTrue);
    expect(saved?.vatOverridden, isTrue);
    expect(saved?.totalMinor, 10000);
    expect(draft.vatBasisPoints, 810);
    expect(tester.takeException(), isNull);
  });

  test('quote photo and AI labels are localized in all supported languages', () {
    for (final language in ['fr', 'de', 'it']) {
      final strings = AppStrings(Locale(language));
      for (final label in ['Upload Image', 'Enter Prompt here', 'Quote Draft Ready',
        'Additional Work Details', 'VAT not specified — confirm rate', 'Take a photo']) {
        expect(strings.tr(label), isNot(label), reason: '$language: $label');
      }
    }
  });

  testWidgets('individual work item can hide photo attachment controls', (tester) async {
    final item = QuoteReviewWorkItem(id: 'camera-test', title: 'Tap', description: '',
      quantity: '1', unitPrice: '50');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: Sign2DigitalQuoteWorkItemCard(item: item, number: 1, currency: 'CHF', onChanged: () {}, showPhotoAttachments: false),
    ))));
    final shortcut = find.byKey(const ValueKey('quote-item-camera-shortcut-camera-test'));
    expect(shortcut, findsNothing);
    expect(find.byKey(const ValueKey('quote-item-upload-camera-test')), findsNothing);
    expect(find.byKey(const ValueKey('quote-item-camera-camera-test')), findsNothing);
  });

  test('removing work items retains all attached photos including the last item', () {
    final draft = QuoteReviewDraft(id: 'remove-model', date: DateTime(2026, 12, 13), items: [
      QuoteReviewWorkItem(id: 'a', title: 'First', description: '', quantity: '1', unitPrice: '120', photos: ['a-photo']),
      QuoteReviewWorkItem(id: 'b', title: 'Second', description: '', quantity: '2', unitPrice: '50', photos: ['b-photo']),
    ]);
    expect(draft.removeWorkItem('a'), isTrue);
    expect(draft.subtotalMinor, 10000);
    expect(draft.attachedPhotos, ['b-photo', 'a-photo']);
    expect(draft.removeWorkItem('b'), isTrue);
    expect(draft.items, isEmpty);
    expect(draft.pendingPhotos, ['b-photo', 'a-photo']);
    expect(draft.removeWorkItem('b'), isFalse);
    draft.items.add(QuoteReviewWorkItem(id: 'c', title: 'New', description: ''));
    draft.flushPendingPhotos();
    expect(draft.items.single.photos, ['b-photo', 'a-photo']);
  });

  testWidgets('delete action removes AI and manual work items including the last one', (tester) async {
    final draft = QuoteReviewDraft(id: 'remove-ui', date: DateTime(2026, 12, 13), items: [
      QuoteReviewWorkItem(id: 'ai-1', title: 'AI replacement', description: '', quantity: '1', unitPrice: '120'),
      QuoteReviewWorkItem(id: 'manual-2', title: 'Manual service', description: '', quantity: '2', unitPrice: '50'),
    ]);
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(initialDraft: draft)));
    for (final id in ['ai-1', 'manual-2']) {
      final action = find.byKey(ValueKey('quote-remove-item-$id'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('quote-work-item-$id')), findsNothing);
    }
    expect(find.text('No work items yet. Add an item to continue.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('photos selected before items survive copying and move to existing storage', () {
    final draft = QuoteReviewDraft(id: 'pending-photos', date: DateTime(2026, 12, 13), items: []);
    draft.addAttachedPhotos(['photo-a']);
    final copy = draft.copy();
    expect(copy.attachedPhotos, ['photo-a']);
    copy.items.add(QuoteReviewWorkItem(id: 'new', title: 'New work', description: '', quantity: '1', unitPrice: '50'));
    copy.flushPendingPhotos();
    expect(copy.pendingPhotos, isEmpty);
    expect(copy.items.first.photos, ['photo-a']);
    expect(draft.pendingPhotos, ['photo-a']);
  });

  testWidgets('only one attachment pair exists outside multiple work items', (tester) async {
    final draft = QuoteReviewDraft(id: 'shared-photos', date: DateTime(2026, 12, 13), items: [
      QuoteReviewWorkItem(id: 'one', title: 'Work one', description: '', quantity: '1', unitPrice: '50'),
      QuoteReviewWorkItem(id: 'two', title: 'Work two', description: '', quantity: '1', unitPrice: '80'),
    ]);
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(initialDraft: draft)));
    expect(find.byType(Sign2DigitalQuoteWorkItemCard), findsNWidgets(2));
    expect(find.byType(Sign2DigitalPhotoSourceCard), findsNWidgets(2));
    final shared = find.byKey(const Key('quote-attached-photos'));
    expect(shared, findsOneWidget);
    expect(find.descendant(of: shared, matching: find.byType(Sign2DigitalPhotoSourceCard)), findsNWidgets(2));
    expect(find.descendant(of: find.byType(Sign2DigitalQuoteWorkItemCard),
      matching: find.byType(Sign2DigitalPhotoSourceCard)), findsNothing);
  });

  testWidgets('Work Items camera captures directly then opens analysis', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final draft = QuoteReviewDraft(id: 'photo-ai-header', date: DateTime(2026, 12, 13),
      currency: 'CHF', items: [
        QuoteReviewWorkItem(id: 'existing', title: 'Existing work', description: '',
          quantity: '1', unitPrice: '50'),
      ]);
    final service = _PhotoPreparation();
    addTearDown(service.controller.close);
    ImageSource? pickedSource;
    final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAusB9Wl6j2EAAAAASUVORK5CYII=');
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(initialDraft: draft,
      photoAiService: service,
      pickPhotoAiImage: (source) async {
        pickedSource = source;
        return XFile.fromData(bytes, path: '/test/work-photo.png', name: 'work-photo.png', mimeType: 'image/png');
      },
    )));
    final icon = find.byKey(const Key('quote-work-items-photo-ai'));
    expect(icon, findsOneWidget);
    expect(tester.widget<IconButton>(icon).onPressed, isNotNull);
    await tester.ensureVisible(icon);
    await tester.tap(icon);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(pickedSource, ImageSource.camera);
    expect(find.text('Choose from Gallery'), findsNothing);
    expect(find.byType(CreateQuoteScreen), findsNothing);
    final route = tester.widget<QuoteAiProcessingScreen>(find.byType(QuoteAiProcessingScreen));
    expect(route.directPhoto, isTrue);
    expect(route.input?.photoPath, '/test/work-photo.png');
    expect(route.returnDraft, isTrue);
    expect(route.input?.photoCurrency, 'CHF');
    expect(route.sourcePhotoBytes, bytes);
    expect(service.inputs.single.photoEstimate, isTrue);
    service.controller.add(const QuotePreparationSnapshot(
      stage: QuotePreparationStage.completed, currency: 'CHF',
      items: [QuotePreparedWorkItem(title: 'Generated work', description: 'Fit replacement',
        quantity: 1, unitPriceMinor: 12000)]));
    await tester.pumpAndSettle();
    expect(find.text('Existing work'), findsOneWidget);
    expect(find.text('Generated work'), findsOneWidget);
    expect(find.byType(QuoteAiProcessingScreen), findsNothing);
    final cards = tester.widgetList<Sign2DigitalQuoteWorkItemCard>(find.byType(Sign2DigitalQuoteWorkItemCard));
    expect(cards.singleWhere((card) => card.item.title == 'Generated work').item.photos, [base64Encode(bytes)]);
  });

  testWidgets('quote client contact import reviews and saves one client before opening quote', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = DemoClientRepository();
    final contacts = _QuotePhoneContacts();
    final count = (await repository.listClients()).length;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      Scaffold(body: TextButton(
        onPressed: () => CreateQuoteScreen.openReview(context, repository: repository,
          contactSource: contacts),
        child: const Text('Start quote'),
      )))));
    await tester.tap(find.text('Start quote'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Client'));
    await tester.pumpAndSettle();
    expect(find.byType(AddClientScreen), findsOneWidget);
    final tabs = find.byKey(const Key('quote-client-creation-mode'));
    expect(tester.widget<Sign2DigitalDetailsTabs>(tabs).selectedIndex, 1);
    expect(contacts.reads, 0);
    await tester.tap(find.text('Import from Contacts'));
    await tester.pumpAndSettle();
    expect(contacts.reads, 1);
    await tester.tap(find.byKey(const ValueKey('quote-contact-one')));
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalDetailsTabs>(tabs).selectedIndex, 0);
    expect((await repository.listClients()).length, count);
    final fields = find.byType(TextFormField);
    expect(tester.widget<TextFormField>(fields.at(0)).controller!.text, 'New Phone Client');
    expect(tester.widget<TextFormField>(fields.at(3)).controller!.text, '3001234567');
    await tester.ensureVisible(fields.at(4));
    await tester.enterText(fields.at(4), 'edited@example.test');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('save-client-button'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(AddClientScreen), findsNothing);
    final review = tester.widget<ReviewQuoteScreen>(find.byType(ReviewQuoteScreen));
    final saved = (await repository.listClients()).first;
    expect((await repository.listClients()).length, count + 1);
    expect(saved.dialingCode, '+92');
    expect(review.initialDraft?.clientId, saved.id);
    expect(review.initialDraft?.clientName, 'New Phone Client');
    expect(review.initialDraft?.clientEmail, 'edited@example.test');
    expect(find.text('Dictate AI'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('date opens issue date then validity with no separate validity row', (tester) async {
    final draft = QuoteReviewDraft(id: 'inline-dates', date: DateTime(2026, 12, 7),
      validUntil: DateTime(2027, 1, 7), quoteNumber: 'Q-008', clientName: 'Anne', items: []);
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(initialDraft: draft)));
    expect(find.text('Q-008'), findsOneWidget);
    expect(find.byKey(const Key('quote-inline-valid-until')), findsNothing);
    final date = find.byKey(const Key('quote-inline-date'));
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(find.text('Select validity date'), findsOneWidget);
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(QuoteReviewSessionStore.load(draft.id)?.date, DateTime(2026, 12, 15));
    expect(QuoteReviewSessionStore.load(draft.id)?.validUntil, DateTime(2027, 1, 20));
    expect(QuoteReviewSessionStore.load(draft.id)?.quoteNumber, 'Q-008');
    expect(tester.takeException(), isNull);
  });

  testWidgets('cancelling validity leaves both original dates intact', (tester) async {
    final draft = QuoteReviewDraft(id: 'cancel-inline-dates', date: DateTime(2026, 12, 7),
      validUntil: DateTime(2027, 1, 7), clientName: 'Anne', items: []);
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(initialDraft: draft)));
    final date = find.byKey(const Key('quote-inline-date'));
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quote-view-draft')));
    await tester.pumpAndSettle();
    final preview = tester.widget<QuotePreviewScreen>(find.byType(QuotePreviewScreen));
    expect(preview.quote.date, DateTime(2026, 12, 7));
    expect(preview.quote.validUntil, DateTime(2027, 1, 7));
    expect(tester.takeException(), isNull);
  });

  testWidgets('new manual quote starts empty and adds work items below the list', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      Scaffold(body: TextButton(
        onPressed: () => CreateQuoteScreen.openReview(context, clientId: '42',
          clientName: 'Anne Example', repository: _QuoteClientDirectory()),
        child: const Text('Start quote'),
      )))));
    await tester.tap(find.text('Start quote'));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewQuoteScreen), findsOneWidget);
    expect(find.byType(Sign2DigitalQuoteWorkItemCard), findsNothing);
    expect(find.byType(Sign2DigitalQuoteShadowPanel), findsNWidgets(3));
    final edit = find.byKey(const Key('quote-edit-details'));
    expect(tester.widget(edit), isA<IconButton>());
    final add = find.byKey(const Key('quote-add-items'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.byType(Sign2DigitalQuoteWorkItemCard), findsOneWidget);
    final item = find.byType(Sign2DigitalQuoteWorkItemCard);
    expect(tester.getTopLeft(add).dy, greaterThan(tester.getTopLeft(item).dy));
    final sources = tester.widgetList<Sign2DigitalPhotoSourceCard>(
      find.byType(Sign2DigitalPhotoSourceCard));
    expect(sources.length, 2);
    expect(sources.every((source) => source.decoration?.boxShadow?.isNotEmpty == true), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('draft preview uses current edits without saving or approving', (tester) async {
    final draft = QuoteReviewDraft(id: 'draft-preview-current', date: DateTime(2026, 12, 7),
      clientName: 'Current Client', terms: 'Current terms', items: [
        QuoteReviewWorkItem(id: 'one', title: 'Current work', description: '',
          quantity: '1', unitPrice: '100.00'),
      ]);
    var saves = 0;
    var approvals = 0;
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: draft, onSaved: (_) => saves++, onApproved: (_) => approvals++)));
    final save = find.byKey(const Key('quote-save-draft'));
    final view = find.byKey(const Key('quote-view-draft'));
    expect(tester.getTopLeft(save).dy, tester.getTopLeft(view).dy);
    expect(tester.getTopLeft(save).dx, lessThan(tester.getTopLeft(view).dx));
    await tester.tap(view);
    await tester.pumpAndSettle();
    final preview = tester.widget<QuotePreviewScreen>(find.byType(QuotePreviewScreen));
    expect(preview.draftPreview, isTrue);
    expect(preview.quote.clientName, 'Current Client');
    expect(preview.quote.items.single.title, 'Current work');
    expect(preview.quote.approvedLocally, isFalse);
    expect(find.byKey(const Key('quote-draft-preview-label')), findsOneWidget);
    expect(find.byKey(const Key('quote-preview-share')), findsNothing);
    expect(saves, 0);
    expect(approvals, 0);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(view, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inline AI support belongs to header and actions remain at bottom', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    final draft = QuoteReviewDraft(id: 'inline-footer-layout', date: DateTime(2026, 12, 6),
      clientName: 'Anne Example', items: []);
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: draft, allowAiCreation: true)));
    await tester.pumpAndSettle();
    final send = find.byKey(const Key('quote-approve'));
    expect(tester.getBottomLeft(send).dy, greaterThan(780));
    final manualBottom = tester.getBottomLeft(send).dy;
    await tester.tap(find.byKey(const Key('details-tab-1')));
    await tester.pumpAndSettle();
    final support = find.byKey(const Key('ai-support-sample-quotes'));
    expect(find.descendant(of: find.byType(Sign2DigitalHeader), matching: support), findsOneWidget);
    expect(find.byType(ReviewQuoteScreen), findsOneWidget);
    final generate = find.byKey(const Key('quote-generate-draft'));
    expect(tester.getBottomLeft(generate).dy, closeTo(manualBottom, 1));
    await tester.tap(find.byKey(const Key('quote-method-text')));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(generate).dy, closeTo(manualBottom, 1));
    await tester.tap(find.byKey(const Key('details-tab-0')));
    await tester.pumpAndSettle();
    expect(find.text('Anne Example'), findsOneWidget);
    expect(tester.getBottomLeft(send).dy, closeTo(manualBottom, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('processing demo navigates to clearly labelled review demo', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: QuoteAiProcessingScreen(
      initialSnapshot: QuotePreparationSnapshot.figmaPreview,
    )));
    await tester.ensureVisible(find.byKey(const Key('quote-demo-review')));
    await tester.tap(find.byKey(const Key('quote-demo-review')));
    await tester.pumpAndSettle();
    expect(find.byType(ReviewQuoteScreen), findsOneWidget);
    expect(find.byKey(const Key('quote-review-demo-banner')), findsOneWidget);
    expect(find.text('Create Quote'), findsOneWidget);
  });

  testWidgets('complete local quote opens preview without claiming server approval',
      (tester) async {
    final draft = QuoteReviewDraft(
      id: 'complete-review-test', clientName: 'Customer Example',
      quoteNumber: 'Q-TEST-1', date: DateTime(2026, 10, 12),
      currency: 'CHF', vatBasisPoints: 800,
      items: [QuoteReviewWorkItem(
        id: 'line-1', title: 'Window installation', description: 'Fitting',
        quantity: '2', unitPrice: '100.00',
      )],
      terms: 'Sample conditions agreed with customer',
    );
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(initialDraft: draft)));
    await tester.ensureVisible(find.byKey(const Key('quote-approve')));
    await tester.tap(find.byKey(const Key('quote-approve')));
    await tester.pumpAndSettle();
    expect(find.byType(QuotePreviewScreen), findsOneWidget);
    expect(find.text('Q-TEST-1'), findsOneWidget);
    expect(find.text('CHF 216.00'), findsWidgets);
  });

  testWidgets('editing from Documents uses fresh saved quote, not stale session',
      (tester) async {
    final stale = QuoteReviewDraft(
      id:'server-quote-12', serverId:12,
      clientName:'Stale Customer',quoteNumber:'Q-12',
      date:DateTime.utc(2026,11,12),terms:'Old Terms',
      items:[QuoteReviewWorkItem(
        id:'one',title:'Old Item',description:'',quantity:'1',
        unitPrice:'10.00')],
    );
    QuoteReviewSessionStore.save(stale);
    final fresh = stale.copy()
      ..clientName='Current Customer'
      ..terms='Fresh Saved Terms';
    await tester.pumpWidget(MaterialApp(home:ReviewQuoteScreen(
      initialDraft:fresh,preferInitialDraft:true,
    )));
    expect(find.text('Current Customer'),findsOneWidget);
    expect(find.text('Stale Customer'),findsNothing);
    expect(find.text('Old Terms'),findsNothing);
    await tester.ensureVisible(find.byKey(const Key('quote-terms-toggle')));
    await tester.tap(find.byKey(const Key('quote-terms-toggle')));
    await tester.pump();
    expect(find.byType(TextFormField),findsWidgets);
    expect(tester.widget<TextFormField>(
      find.byKey(const Key('quote-terms-edit'))).initialValue,
      'Fresh Saved Terms');
  });

  testWidgets('missing unit price blocks approval but permits local draft', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: QuoteReviewDraft.figmaDemo(),
    )));
    expect(find.byType(Sign2DigitalQuoteWorkItemCard), findsNWidgets(2));
    expect(find.text('£765.00 (partial)'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('quote-approve')));
    await tester.tap(find.byKey(const Key('quote-approve')));
    await tester.pump();
    expect(find.textContaining('Cannot approve:'), findsOneWidget);
    // Dismiss the approval notice before interacting with the bottom action.
    // A snackbar overlays and absorbs taps on an otherwise visible button.
    ScaffoldMessenger.of(tester.element(find.byType(ReviewQuoteScreen)))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.ensureVisible(find.byKey(const Key('quote-save-draft')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quote-save-draft')));
    await tester.pump();
    expect(QuoteReviewSessionStore.load('figma-quote-review-demo'), isNotNull);
  });

  testWidgets('Add Items creates editable work item with sequential number', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: QuoteReviewDraft.figmaDemo(),
    )));
    await tester.ensureVisible(find.byKey(const Key('quote-add-items')));
    await tester.tap(find.byKey(const Key('quote-add-items')));
    await tester.pump();
    expect(find.byType(Sign2DigitalQuoteWorkItemCard), findsNWidgets(3));
    expect(tester.widgetList<Sign2DigitalQuoteWorkItemCard>(
      find.byType(Sign2DigitalQuoteWorkItemCard)).last.number, 3);
  });

  testWidgets('Quote Details edit and Terms expand use real input', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: QuoteReviewDraft.figmaDemo(),
    )));
    await tester.tap(find.byKey(const Key('quote-edit-details')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byKey(const Key('quote-edit-client')),
        matching: find.byType(TextField),
      ),
      'Anne Example',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.tap(find.byKey(const Key('quote-details-apply')));
    await tester.pumpAndSettle();
    expect(find.text('Anne Example'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('quote-terms-toggle')));
    await tester.tap(find.byKey(const Key('quote-terms-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quote-terms-edit')), findsOneWidget);
  });

  testWidgets('quote prefetches client directory and selection fills billing fields', (tester) async {
    final directory = _QuoteClientDirectory();
    final draft = QuoteReviewDraft(id: 'directory-quote', date: DateTime(2026, 11, 30),
      vatConfirmed: false, items: []);
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: draft, clientRepository: directory)));
    await tester.pumpAndSettle();
    expect(directory.loads, 1);
    await tester.tap(find.byKey(const Key('quote-edit-details')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quote-edit-client')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quote-client-42')));
    await tester.pumpAndSettle();
    expect(find.text('Anne Example'), findsOneWidget);
    expect(find.text('Rue du Lac 12'), findsOneWidget);
    await tester.tap(find.byKey(const Key('quote-details-apply')));
    await tester.pumpAndSettle();
    final saved = QuoteReviewSessionStore.load(draft.id)!;
    expect(saved.clientId, '42');
    expect(saved.clientName, 'Anne Example');
    expect(saved.billingAddress, 'Rue du Lac 12');
    expect(saved.clientEmail, 'anne@example.test');
    expect(saved.clientPhone, '+41 21 123 45 67');
    expect(saved.vatConfirmed, isFalse);
    expect(directory.loads, 1);
  });

  testWidgets('responsive body does not overflow at narrow and landscape widths', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final size in [const Size(320, 640), const Size(740, 370),
      const Size(1080, 800)]) {
      // Unmount first so scroll/focus/render objects are not detached while
      // viewport metrics are changing.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
        initialDraft: QuoteReviewDraft.figmaDemo(),
      )));
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'Viewport $size');
    }
  });
  testWidgets('multiple unpriced extracted items display editable content',
      (tester) async {
    final draft = QuoteReviewDraft.fromExtraction(
      QuotePreparationSnapshot(
        stage: QuotePreparationStage.completed,
        currency: 'CHF',
        items: [
          for (var i = 1; i <= 8; i++)
            QuotePreparedWorkItem(title: 'Renovation item $i',
              description: 'Description from AI $i', quantity: i),
        ],
      ),
      null,
    );
    await tester.pumpWidget(MaterialApp(home: ReviewQuoteScreen(
      initialDraft: draft,
    )));
    await tester.pump();
    expect(find.byKey(const Key('review-quote-scroll')), findsOneWidget);
    expect(find.byKey(const Key('quote-edit-details')), findsOneWidget);
    expect(find.byKey(const Key('quote-add-items')), findsOneWidget);
    expect(find.byType(Sign2DigitalQuoteWorkItemCard), findsNWidgets(8));
    expect(find.text('Pricing incomplete — resolve amber fields before approval.'),
      findsOneWidget);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.ensureVisible(find.byKey(const Key('quote-approve')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quote-approve')));
    await tester.pump();
    expect(find.textContaining('Cannot approve:'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}
