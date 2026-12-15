import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/clients/data/demo_client_repository.dart';
import 'package:sign2digital/features/clients/domain/client_draft.dart';
import 'package:sign2digital/features/clients/data/device_phone_contact_source.dart';
import 'package:sign2digital/features/clients/models/import_contact_model.dart';
import 'package:sign2digital/features/clients/domain/client_profile.dart';
import 'package:sign2digital/features/clients/presentation/screens/add_client_screen.dart';

class _LocalPhoneContacts implements PhoneContactSource {
  @override
  Future<List<ImportContactModel>> load() async => const [
    ImportContactModel(id: 'local', fullName: 'Local Client',
      phoneNumber: '0300 1234567', email: ''),
  ];
}

void main() {
  testWidgets('quote client save failure retains form and retry preserves unknown dialing code', (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = DemoClientRepository();
    ClientDraft? submitted;
    ClientProfile? result;
    var attempts = 0;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      Scaffold(body: TextButton(onPressed: () async {
        result = await Navigator.of(context).push<ClientProfile>(MaterialPageRoute(
          builder: (_) => AddClientScreen(contactSource: _LocalPhoneContacts(),
            saveForQuote: (draft) async {
              submitted = draft;
              if (++attempts == 1) throw StateError('Network unavailable');
              return repo.createClient(draft);
            },
          ),
        ));
      }, child: const Text('Create'))))));
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Import from Contacts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quote-contact-local')));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('save-client-button'));
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.byType(AddClientScreen), findsOneWidget);
    expect(result, isNull);
    expect(submitted?.dialingCode, '');
    expect(submitted?.phoneNumber, '0300 1234567');
    final requestKey = submitted?.requestKey;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(result?.fullName, 'Local Client');
    expect(submitted?.requestKey, requestKey);
    expect(attempts, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Add Client validates name, accepts multiline notes and creates a typed draft',
    (tester) async {
      tester.view.physicalSize = Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      ClientDraft? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: AddClientScreen(onSaveClient: (draft) => saved = draft),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add Client'), findsOneWidget);
      expect(find.byKey(const Key('delete-client-button')), findsNothing);

      final save = find.byKey(Key('save-client-button'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.text('Enter the client’s full name'), findsOneWidget);

      final name = find.byType(TextFormField).at(0);
      await tester.ensureVisible(name);
      await tester.enterText(name, 'Marc Dupont');
      final company = find.byType(TextFormField).at(1);
      await tester.ensureVisible(company);
      await tester.enterText(company, 'Dupont SA');
      final vat = find.byKey(const Key('client-vat-rate'));
      await tester.ensureVisible(vat);
      await tester.tap(vat);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('No VAT — 0%'));
      await tester.tap(find.text('No VAT — 0%'));
      await tester.pumpAndSettle();
      final notes = find.byKey(Key('client-notes-input'));
      await tester.ensureVisible(notes);
      await tester.enterText(
        notes,
        'Prefers morning appointments\nCalls first',
      );
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saved?.fullName, 'Marc Dupont');
      expect(saved?.companyName, 'Dupont SA');
      expect(saved?.dialingCode, '+41');
      expect(saved?.vatBasisPoints, 0);
      expect(saved?.notes.contains('morning'), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Edit Client has same-row save and delete, cancel preserves client', (tester) async {
    final repository = DemoClientRepository();
    final client = (await repository.listClients()).first;
    await tester.pumpWidget(MaterialApp(home: AddClientScreen(initialClient: client,
      onDeleteClient: () => repository.deleteClient(client.id))));
    await tester.pumpAndSettle();
    final save = find.byKey(const Key('save-client-button'));
    final delete = find.byKey(const Key('delete-client-button'));
    expect(tester.getCenter(save).dy, closeTo(tester.getCenter(delete).dy, 1));
    await tester.tap(delete);
    await tester.pumpAndSettle();
    expect(find.text('Delete Client'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await repository.listClients()).any((c) => c.id == client.id), isTrue);
    expect(tester.takeException(), isNull);
  });

  test(
    'demo repository adds and lists typed client drafts in memory',
    () async {
      final repository = DemoClientRepository();
      final initial = await repository.listClients();
      final created = await repository.createClient(
        ClientDraft(
          fullName: 'Marc Dupont',
          companyName: 'Dupont SA',
          address: 'Geneva',
          countryIsoCode: 'CH',
          dialingCode: '+41',
          phoneNumber: '21 123 45 67',
          email: 'marc@example.ch',
          notes: 'New lead',
        ),
      );
      final updated = await repository.listClients();
      expect(updated.length, initial.length + 1);
      expect(updated.first.id, created.id);
      expect(updated.first.matches('Marc'), isTrue);
      expect(updated.first.jobCount, 0);
    },
  );

  for (final size in [Size(320, 568), Size(430, 932), Size(800, 1180)]) {
    testWidgets('Add Client supports ${size.width}x${size.height}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(home: AddClientScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Add Client'), findsOneWidget);
      final save = find.byKey(Key('save-client-button'));
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
