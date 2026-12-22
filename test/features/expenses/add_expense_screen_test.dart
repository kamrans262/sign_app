import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:sign2digital/core/theme/app_colors.dart';
import 'package:sign2digital/core/theme/app_text_styles.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import 'package:sign2digital/core/widgets/sign2digital_selection_field.dart';
import 'package:sign2digital/features/jobs/data/mock_jobs.dart';
import 'package:sign2digital/features/jobs/domain/job_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/expenses/domain/expense_record.dart';
import 'package:sign2digital/features/expenses/presentation/screens/add_expense_screen.dart';
import 'package:sign2digital/features/expenses/services/expense_voice_extraction_service.dart';
import 'package:sign2digital/features/jobs/data/local_job_photo_source.dart';
import 'package:sign2digital/core/widgets/sign2digital_bottom_navigation_bar.dart';
import 'package:sign2digital/features/clients/data/client_repository.dart';
import 'package:sign2digital/features/clients/domain/client_draft.dart';
import 'package:sign2digital/features/clients/domain/client_profile.dart';
import 'package:sign2digital/features/clients/presentation/screens/add_client_screen.dart';
import 'package:sign2digital/features/jobs/domain/create_job_draft.dart';
import 'package:sign2digital/features/jobs/presentation/screens/create_job_screen.dart';

class _ExpenseClients extends ClientRepository {
  final List<ClientProfile> clients = [];

  @override
  Future<List<ClientProfile>> listClients() async => List.of(clients);

  @override
  Future<ClientProfile> createClient(ClientDraft draft) async {
    final client = ClientProfile(id: 'new-customer',
      companyName: draft.displayName, companyType: '', email: draft.email,
      phone: draft.formattedPhone, jobCount: 0);
    clients.add(client);
    return client;
  }
}

class _Photos implements JobPhotoSource {
  @override
  Future<LocalJobPhotoSelection?> camera() async => null;
  @override
  Future<List<LocalJobPhotoSelection>> upload() async => [
    for (var i = 0; i < 3; i++)
      LocalJobPhotoSelection(
        name: 'receipt-$i.png',
        bytes: Uint8List.fromList(
          [0x89,0x50,0x4e,0x47,0x0d,0x0a,0x1a,0x0a]),
        sourceKey: 'receipt-$i',
      ),
  ];
}

JobModel _namedJob(String id, String title, {
  String clientId = '1', String clientName = 'Customer',
  JobCategory category = JobCategory.active,
}) => JobModel(
  id: id, title: title, clientId: clientId, clientName: clientName,
  description: 'Project work', referenceNumber: 'JOB-$id',
  imageAsset: 'assets/images/jobs_image.jpg',
  amountChf: 100, progressPercentage: 0, dueDate: DateTime(2026, 12, 31),
  stage: JobStage.planning, category: category,
);

void main() {
  testWidgets('Expense lists saved customers without any jobs', (tester) async {
    final clients = _ExpenseClients()..clients.add(const ClientProfile(
      id: 'existing-customer', companyName: 'Fergus Industries',
      companyType: '', email: '', phone: '', jobCount: 0));
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      latestJobLoader: () async => null,
      jobListLoader: () async => [],
      clientRepository: clients,
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-add-client')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(
      const Key('expense-client-option-existing-customer')));
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalSelectionField>(
      find.byKey(const Key('expense-add-client'))).value, 'Fergus Industries');
    expect(tester.widget<Sign2DigitalSelectionField>(
      find.byKey(const Key('expense-add-job'))).value, isNull);
  });

  testWidgets('Expense creates a customer and job without losing its draft',
      (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final clients = _ExpenseClients();
    CreateJobDraft? submittedJob;
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      latestJobLoader: () async => null,
      jobListLoader: () async => [],
      clientRepository: clients,
      jobCreator: (draft) async {
        submittedJob = draft;
        return _namedJob('created', 'New chantier',
          clientId: draft.clientId, clientName: draft.clientName);
      },
    )));
    await tester.pumpAndSettle();
    final amount = find.descendant(
      of: find.byKey(const Key('expense-add-amount')),
      matching: find.byType(TextFormField));
    await tester.enterText(amount, '25.00');

    await tester.tap(find.byKey(const Key('expense-add-client')));
    await tester.pumpAndSettle();
    expect(find.text('No clients found'), findsOneWidget);
    await tester.tap(find.byKey(const Key('expense-client-create')));
    await tester.pumpAndSettle();
    expect(find.byType(AddClientScreen), findsOneWidget);
    await tester.enterText(find.descendant(
      of: find.byType(AddClientScreen), matching: find.byType(TextFormField)).first,
      'Fergus Industries');
    await tester.tap(find.byKey(const Key('save-client-button')));
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalSelectionField>(
      find.byKey(const Key('expense-add-client'))).value, 'Fergus Industries');
    expect(tester.widget<TextFormField>(amount).controller?.text, '25.00');

    await tester.tap(find.byKey(const Key('expense-add-job')));
    await tester.pumpAndSettle();
    expect(find.text('No matching projects'), findsOneWidget);
    await tester.tap(find.byKey(const Key('expense-job-create')));
    await tester.pumpAndSettle();
    expect(find.byType(CreateJobScreen), findsOneWidget);
    expect(tester.widget<Sign2DigitalSelectionField>(
      find.byKey(const Key('job-client-select'))).value, 'Fergus Industries');
    Navigator.of(tester.element(find.byType(CreateJobScreen))).pop(
      CreateJobDraft(title: 'New chantier', clientId: 'new-customer',
        clientName: 'Fergus Industries', address: '', description: 'New work',
        startDate: DateTime(2026, 12, 22), endDate: DateTime(2027, 1, 22),
        budgetChf: null, teamMemberIds: const []));
    await tester.pumpAndSettle();
    expect(submittedJob?.clientId, 'new-customer');
    expect(tester.widget<Sign2DigitalSelectionField>(
      find.byKey(const Key('expense-add-job'))).value, 'New chantier');
    expect(tester.widget<TextFormField>(amount).controller?.text, '25.00');
    expect(tester.takeException(), isNull);
  });

  test('Expense voice suggestions parse only recognized fields', () {
    final input = ExpenseVoiceSuggestion.fromJson({
      'jobReference':'JOB-A-001', 'expenseType':'Fuel',
      'date':'2026-08-25', 'amount':98.0,
      'description':'Refuel on site',
      'tags':['Transport', 'Transport','Site Visit'],
    });
    expect(input.category, ExpenseCategory.fuel);
    expect(input.date, DateTime(2026,8,25));
    expect(input.amount, 98);
    expect(input.tags, ['Transport','Site Visit']);
    expect(ExpenseVoiceSuggestion.fromJson({
      'expenseType':'Not a category', 'amount':-5, 'date':'2026-99-88',
    }).amount, isNull);
  });

  testWidgets('Create Expense uses the header, fields, reusable voice and nav',
      (tester) async {
    tester.view.physicalSize = const Size(430,932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: AddExpenseScreen()));
    expect(find.text('Expenses'), findsOneWidget);
    expect(find.text('Create with AI Voice'), findsOneWidget);
    final dateField = find.byKey(const Key('expense-add-date'));
    expect(tester.widget<Sign2DigitalSelectionField>(dateField).value,
      AppDisplayFormats.longDate(tester.element(dateField), DateUtils.dateOnly(DateTime.now())));
    for (final field in ['Client','Dupont Construction SA','Terrace Renovation','Expense Type','Date','Amount',
      'Description','Tags']) {
      expect(find.textContaining(field), findsWidgets);
    }
    final job = find.byKey(const Key('expense-add-job'));
    expect(find.descendant(of: job, matching: find.text('Job')), findsNothing);
    expect(find.descendant(of: job, matching: find.textContaining('JOB-A-001')),
        findsNothing);
    final name = find.descendant(of: job, matching: find.text('Terrace Renovation'));
    expect(tester.widget<Text>(name).style, AppTextStyles.fieldLabel);
    expect(find.byKey(const Key('expense-add-photo')), findsOneWidget);
    expect(find.byKey(const Key('expense-cancel')), findsOneWidget);
    expect(find.byKey(const Key('expense-save-draft')), findsOneWidget);
    expect(tester.widget<Sign2DigitalBottomNavigationBar>(
      find.byType(Sign2DigitalBottomNavigationBar)).selectedIndex, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Latest job is loaded once without marking the new form dirty',
      (tester) async {
    final latest = Completer<JobModel?>();
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      latestJobLoader: () {
        calls++;
        return latest.future;
      },
    )));
    final field = find.byKey(const Key('expense-add-job'));
    expect(tester.widget<Sign2DigitalSelectionField>(field).value, isNull);
    latest.complete(_namedJob('2', 'Latest House Construction'));
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalSelectionField>(field).label, 'Job');
    expect(tester.widget<Sign2DigitalSelectionField>(field).showLabel, isFalse);
    expect(tester.widget<Sign2DigitalSelectionField>(field).value,
      'Latest House Construction');
    expect(tester.widget<PopScope>(find.byType(PopScope)).canPop, isTrue);
    expect(calls, 1);
  });

  testWidgets('Job supplied by the caller takes priority over the default',
      (tester) async {
    var calls = 0;
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      initialJob: _namedJob('3', 'Selected Project'),
      latestJobLoader: () async {
        calls++;
        return MockJobsData.jobs.first;
      },
    )));
    final field = find.byKey(const Key('expense-add-job'));
    expect(tester.widget<Sign2DigitalSelectionField>(field).value,
      'Selected Project');
    expect(calls, 0);
  });

  testWidgets('A late default never overwrites an explicit No job choice',
      (tester) async {
    final latest = Completer<JobModel?>();
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      latestJobLoader: () => latest.future,
    )));
    final field = find.byKey(const Key('expense-add-job'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-job-none')));
    await tester.pumpAndSettle();
    latest.complete(MockJobsData.jobs[1]);
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalSelectionField>(field).value, isNull);
    expect(find.text('Not linked to a job'), findsOneWidget);
  });

  testWidgets('No eligible jobs leaves the form available as a general expense',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      latestJobLoader: () async => null,
    )));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('expense-add-job'));
    expect(tester.widget<Sign2DigitalSelectionField>(field).value, isNull);
    expect(find.text('Not linked to a job'), findsOneWidget);
  });

  testWidgets('Selecting a client filters projects and saves the exact project',
      (tester) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dupont = _namedJob('11', 'Dupont 01',
      clientId: '1', clientName: 'Mr. Dupont');
    final fergus1 = _namedJob('21', 'Fergus 01',
      clientId: '2', clientName: 'Fergus Industries');
    final fergus2 = _namedJob('22', 'Fergus 02',
      clientId: '2', clientName: 'Fergus Industries');
    final archived = _namedJob('23', 'Fergus archived',
      clientId: '2', clientName: 'Fergus Industries',
      category: JobCategory.archived);
    ExpenseRecord? saved;
    var jobListCalls = 0;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) =>
      Scaffold(body: TextButton(
        onPressed: () async {
          saved = await Navigator.of(context).push<ExpenseRecord>(
            MaterialPageRoute(builder: (_) => AddExpenseScreen(
              initialJob: dupont,
              jobListLoader: () async {
                jobListCalls++;
                return [dupont, fergus1, fergus2, archived];
              },
            )),
          );
        },
        child: const Text('Open Expense'),
      )),
    )));
    await tester.tap(find.text('Open Expense'));
    await tester.pumpAndSettle();

    final client = find.byKey(const Key('expense-add-client'));
    final project = find.byKey(const Key('expense-add-job'));
    expect(tester.widget<Sign2DigitalSelectionField>(client).value, 'Mr. Dupont');
    expect(tester.widget<Sign2DigitalSelectionField>(project).value, 'Dupont 01');
    await tester.tap(client);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-client-option-2')), findsOneWidget);
    await tester.tap(find.byKey(const Key('expense-client-option-2')));
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalSelectionField>(client).value, 'Fergus Industries');
    expect(tester.widget<Sign2DigitalSelectionField>(project).value, isNull);
    final save = find.byKey(const Key('expense-save-draft'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('Choose a project for the selected client or select General Expense.'),
        findsOneWidget);
    expect(saved, isNull);

    await tester.ensureVisible(project);
    await tester.tap(project);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-job-11')), findsNothing);
    expect(find.byKey(const Key('expense-job-23')), findsNothing);
    expect(find.byKey(const Key('expense-job-21')), findsOneWidget);
    expect(find.byKey(const Key('expense-job-22')), findsOneWidget);
    await tester.tap(find.byKey(const Key('expense-job-22')));
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalSelectionField>(project).value, 'Fergus 02');
    expect(tester.widget<Sign2DigitalSelectionField>(client).value, 'Fergus Industries');
    expect(jobListCalls, 1);

    final category = find.byKey(const Key('expense-add-category'));
    await tester.ensureVisible(category);
    await tester.tap(category);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-type-fuel')));
    await tester.pumpAndSettle();
    final amount = find.descendant(
      of: find.byKey(const Key('expense-add-amount')),
      matching: find.byType(TextFormField));
    await tester.ensureVisible(amount);
    await tester.enterText(amount, '50.00');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(saved?.jobId, '22');
    expect(saved?.clientName, 'Fergus Industries');
    expect(saved?.amount, 50);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Choosing General Expense clears both assignment fields',
      (tester) async {
    final job = _namedJob('11', 'Dupont 01',
      clientId: '1', clientName: 'Mr. Dupont');
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      initialJob: job, jobListLoader: () async => [job],
    )));
    final client = find.byKey(const Key('expense-add-client'));
    final project = find.byKey(const Key('expense-add-job'));
    await tester.tap(client);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-client-none')));
    await tester.pumpAndSettle();
    expect(tester.widget<Sign2DigitalSelectionField>(client).value, isNull);
    expect(tester.widget<Sign2DigitalSelectionField>(project).value, isNull);
    expect(find.text('Not linked to a job'), findsOneWidget);
  });

  testWidgets('Expense job search owns controller until sheet reverse animation ends',
      (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AddExpenseScreen()));
    await tester.tap(find.byKey(const Key('expense-add-job')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-job-search')), findsOneWidget);
    expect(tester.takeException(), isNull);

    final field = tester.widget<TextField>(
      find.byKey(const Key('expense-job-search')));
    expect(field.style?.color, AppColors.dark);
    expect(field.decoration?.hintStyle?.color, AppColors.dark);

    await tester.enterText(find.byKey(const Key('expense-job-search')),
      'no-job-has-this-name');
    await tester.pump();
    expect(find.text('No matching projects'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('expense-job-search')), '');
    await tester.pump();
    await tester.tap(find.byKey(Key('expense-job-${MockJobsData.jobs.first.id}')));
    // The route result completes before the reverse transition disposes
    // its still-mounted TextField. It must never see a disposed controller.
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-job-search')), findsNothing);
    expect(tester.takeException(), isNull);

    // Closing without choosing a job follows the same safe lifecycle.
    await tester.tap(find.byKey(const Key('expense-add-job')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('selection-sheet-close')));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Empty upload is full width, three receipts appear with Add Photo',
      (tester) async {
    await tester.pumpWidget(MaterialApp(home: AddExpenseScreen(
      photoSource: _Photos(),
    )));
    final add = find.byKey(const Key('expense-add-photo'));
    final grid = find.byKey(const Key('expense-photo-grid'));
    await tester.ensureVisible(add);
    expect(tester.getSize(add).width,
      closeTo(tester.getSize(grid).width, 1));
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-choose-gallery')));
    await tester.pump();
    for (var i=0;i<3;i++) {
      expect(find.byKey(Key('expense-photo-$i')), findsOneWidget);
    }
    expect(add, findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expense-photo-1')));
    await tester.tap(find.descendant(
      of: find.byKey(const Key('expense-photo-1')),
      matching: find.byType(IconButton)));
    await tester.pump();
    expect(find.byKey(const Key('expense-photo-2')), findsNothing);
    expect(find.byKey(const Key('expense-photo-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Tags are deduplicated, removable and wrap',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AddExpenseScreen()));
    await tester.ensureVisible(find.byKey(const Key('expense-tag-input')));
    await tester.enterText(find.byKey(const Key('expense-tag-input')),
      'Transport,Site Visit,Transport');
    await tester.pump();
    expect(find.byKey(const Key('expense-tag-Transport')), findsOneWidget);
    expect(find.byKey(const Key('expense-tag-Site Visit')), findsOneWidget);
    // InputChip deletion uses the framework's delete affordance, whose
    // icon may differ across Flutter versions. Verify its callback instead.
    tester.widget<InputChip>(
      find.byKey(const Key('expense-tag-Transport')),
    ).onDeleted?.call();
    await tester.pump();
    expect(find.byKey(const Key('expense-tag-Transport')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(320,568), const Size(375,667), const Size(390,844),
    const Size(430,932), const Size(600,950), const Size(768,1024),
    const Size(1024,768), const Size(720,390),
  ]) {
    testWidgets('Responsive Create Expense and reachable Save at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: AddExpenseScreen()));
      final scroll = find.byKey(const Key('create-expense-scroll'));
      final nav = find.byType(Sign2DigitalBottomNavigationBar);
      expect(tester.getBottomRight(scroll).dy,
        lessThanOrEqualTo(tester.getTopLeft(nav).dy + 1));
      await tester.ensureVisible(find.byKey(const Key('expense-save-draft')));
      await tester.pump();
      expect(find.byKey(const Key('expense-add-photo')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: '$size');
    });
  }
}
