import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/clients/presentation/screens/clients_screen.dart';
import 'package:sign2digital/features/jobs/data/mock_jobs.dart';
import 'package:sign2digital/features/jobs/presentation/screens/jobs_screen.dart';
import 'package:sign2digital/features/clients/data/demo_client_repository.dart';
import 'package:sign2digital/features/clients/presentation/screens/add_client_screen.dart';
import 'package:sign2digital/features/jobs/domain/job_model.dart';
import 'package:sign2digital/core/widgets/sign2digital_search_field.dart';
import 'package:sign2digital/features/jobs/presentation/widgets/sign2digital_job_card.dart';
import 'package:sign2digital/features/jobs/presentation/widgets/sign2digital_job_progress_indicator.dart';

// The existing Home dashboard has unrelated ongoing asynchronous widgets.
 // Use bounded frames, as the M4 client tests do, instead of pumpAndSettle.
Future<void> pumpUi(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  test('demo category counts and combined search are coherent', () {
    expect(MockJobsData.count(JobCategory.active), 12);
    expect(MockJobsData.count(JobCategory.completed), 8);
    expect(MockJobsData.count(JobCategory.archived), 2);
    expect(
      MockJobsData.search(
        category: JobCategory.active,
        query: 'JOB-A-001',
      ).single.id,
      'demo-active-1',
    );
    expect(
      MockJobsData.search(category: JobCategory.archived, query: 'JOB-A-001'),
      isEmpty,
    );
    expect(MockJobsData.jobs.first.formattedAmount, 'CHF 24,500');
    expect(MockJobsData.jobs.first.formattedDueDate, 'Due 12 Aug, 2026');
  });

  testWidgets('bottom Jobs tab shows working filters, cards, and search', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ClientsScreen()));
    await pumpUi(tester);
    await tester.tap(find.byKey(const Key('dashboard-tab-1')));
    await pumpUi(tester);
    // The bottom navigation retains the Jobs label, but the content no
    // longer repeats its heading or descriptive text above the search field.
    final jobsContent = find.byKey(const Key('jobs-scroll'));
    expect(find.descendant(
      of: jobsContent, matching: find.text('Jobs')), findsNothing);
    expect(find.descendant(
      of: jobsContent,
      matching: find.text('Manage your clients and contacts'),
    ), findsNothing);
    final searchField = find.descendant(
      of: jobsContent,
      matching: find.byType(Sign2DigitalSearchField),
    );
    expect(searchField, findsOneWidget);
    expect(tester.getTopLeft(searchField).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('details-tab-0'))).dy));
    expect(find.text('Active (12)'), findsOneWidget);
    expect(find.text('Completed (8)'), findsOneWidget);
    expect(find.text('Archived (2)'), findsOneWidget);
    expect(find.byType(Sign2DigitalJobCard), findsWidgets);
    expect(find.byKey(const Key('create-job-button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('details-tab-1')));
    await pumpUi(tester);
    final completed = tester.widgetList<Sign2DigitalJobCard>(
      find.byType(Sign2DigitalJobCard),
    );
    expect(completed, isNotEmpty);
    expect(
      completed.every((card) => card.job.category == JobCategory.completed),
      isTrue,
    );

    await tester.enterText(find.byType(TextField), 'not-a-matching-job');
    await pumpUi(tester);
    expect(find.text('No jobs found'), findsOneWidget);
    expect(find.byKey(const Key('create-job-button')), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Terrace');
    await pumpUi(tester);
    expect(find.byType(Sign2DigitalJobCard), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Jobs prompts only on entry with no clients and offers a clickable empty state', (tester) async {
    final repository = DemoClientRepository();
    for (final client in await repository.listClients()) {
      await repository.deleteClient(client.id);
    }
    Widget screen(bool active) => MaterialApp(home: Scaffold(body: JobsScreen(
      clientRepository: repository, isActive: active, includeDemoJobs: false)));
    await tester.pumpWidget(screen(false));
    await tester.pumpAndSettle();
    expect(find.text('Before creating a job, you need to add a client. Please create your first client to continue.'), findsNothing);
    await tester.pumpWidget(screen(true));
    await tester.pumpAndSettle();
    expect(find.text('Before creating a job, you need to add a client. Please create your first client to continue.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('No jobs found'), findsNothing);
    final link = find.byKey(const Key('jobs-create-client-first'));
    expect(link, findsOneWidget);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byType(AddClientScreen), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Marc Dupont');
    await tester.tap(find.byKey(const Key('save-client-button')));
    await tester.pumpAndSettle();
    expect(find.text('No jobs found'), findsOneWidget);
    expect(link, findsNothing);
    expect((await repository.listClients()).length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Jobs with an existing client and no jobs does not show client prompt', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: JobsScreen(
      clientRepository: DemoClientRepository(), includeDemoJobs: false))));
    await tester.pumpAndSettle();
    expect(find.text('No jobs found'), findsOneWidget);
    expect(find.byKey(const Key('jobs-create-client-first')), findsNothing);
    expect(find.text('Create a Client First'), findsNothing);
  });

  testWidgets('progress clamps invalid percentages', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 250,
            child: Sign2DigitalJobProgressIndicator(percentage: 150),
          ),
        ),
      ),
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      1,
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 250,
            child: Sign2DigitalJobProgressIndicator(percentage: -20),
          ),
        ),
      ),
    );
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0,
    );
  });

  for (final size in [
    const Size(320, 568),
    const Size(430, 932),
    const Size(800, 1180),
  ]) {
    testWidgets(
      'Jobs content and bottom navigation at ${size.width}x${size.height}',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(const MaterialApp(home: ClientsScreen()));
        await pumpUi(tester);
        await tester.tap(find.byKey(const Key('dashboard-tab-1')));
        await pumpUi(tester);
        expect(find.byKey(const Key('dashboard-tab-1')), findsOneWidget);
        expect(find.text('Jobs'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
