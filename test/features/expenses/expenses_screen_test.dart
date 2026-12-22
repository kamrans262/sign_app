import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sign2digital/core/widgets/sign2digital_bottom_navigation_bar.dart';
import 'package:sign2digital/core/widgets/sign2digital_dashboard_header.dart';
import 'package:sign2digital/features/clients/presentation/screens/clients_screen.dart';
import 'package:sign2digital/features/clients/presentation/screens/more_screen.dart';
import 'package:sign2digital/features/clients/presentation/widgets/sign2digital_status_badge.dart';
import 'package:sign2digital/features/expenses/data/demo_expense_repository.dart';
import 'package:sign2digital/features/expenses/domain/expense_record.dart';
import 'package:sign2digital/features/expenses/presentation/screens/expense_details_screen.dart';
import 'package:sign2digital/features/expenses/presentation/screens/expenses_screen.dart';

class _StubRepository extends ExpenseRepository {
  _StubRepository(this.records, {this.fail = false});
  final List<ExpenseRecord> records;
  bool fail;
  @override
  Future<List<ExpenseRecord>> listExpenses() async {
    if (fail) throw StateError('offline');
    return records;
  }
  @override
  Future<void> saveDraft(ExpenseRecord expense) async => records.add(expense);
}

ExpenseRecord example(String id, ExpenseStatus status, double amount,
    DateTime date, {String title = 'Fuel'}) => ExpenseRecord(
  id: id,
  category: switch (title) {
    'Tools' => ExpenseCategory.tools,
    'Meals' => ExpenseCategory.meals,
    'Parking' => ExpenseCategory.parking,
    _ => ExpenseCategory.fuel,
  },
  title: title,
  job: 'Kitchen renovation',
  report: 'Site report',
  amount: amount,
  date: date,
  status: status,
);

void main() {
  // Date symbols are preloaded in lib/main.dart; widget tests skip app startup.
  setUpAll(() async => initializeDateFormatting());
  setUp(DemoExpenseRepository.clearDrafts);

  test('demo data is typed and has four unique expenses', () async {
    final demo = await const DemoExpenseRepository().listExpenses();
    expect(demo.map((x) => x.id).toSet().length, 4);
    expect(demo.map((x) => x.title).toList(),
      ['Fuel','Tools','Parking','Meals']);
    expect(demo[0].formattedAmount, 'CHF 78.80');
    expect(demo[1].status, ExpenseStatus.toReview);
    expect(demo[0].matches('kitchen'), isTrue);
    expect(demo[0].matches('no-match'), isFalse);
  });

  testWidgets('job overview totals, supplier and date grouping are scoped to job',
      (tester) async {
    final records = [
      example('one', ExpenseStatus.approved, 10.25, DateTime(2026,12,13))
          .copyWith(jobId: '7', supplier: 'Shell'),
      example('two', ExpenseStatus.toReview, 20.75, DateTime(2026,12,14), title: 'Tools')
          .copyWith(jobId: '7', supplier: 'Jumbo'),
      example('three', ExpenseStatus.reimbursed, 1.25, DateTime(2026,12,13))
          .copyWith(jobId: '7', supplier: ' shell '),
      example('unrelated', ExpenseStatus.approved, 900, DateTime(2026,12,13))
          .copyWith(jobId: '8', supplier: 'Shell'),
    ];
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime,
      jobId: '7', repository: _StubRepository(records))));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('job-expense-overall-total'))).data,
      'CHF 32.25');
    await tester.tap(find.byKey(const Key('job-expense-breakdown-toggle')));
    await tester.pumpAndSettle();
    final tabs = find.byKey(const Key('expense-breakdown-tabs'));
    await tester.tap(find.descendant(of: tabs, matching: find.text('Supplier')));
    await tester.pumpAndSettle();
    final shell = find.byKey(const ValueKey('expense-breakdown-group-shell'));
    expect(find.descendant(of: shell, matching: find.text('CHF 11.50')), findsOneWidget);
    await tester.ensureVisible(shell);
    await tester.tap(shell);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('expense-selected-total'))).data, 'CHF 11.50');
    expect(find.descendant(of: shell, matching: find.byIcon(Icons.check_circle_rounded)), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('job-expense-breakdown-toggle')));
    await tester.tap(find.byKey(const Key('job-expense-breakdown-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-card-two')), findsNothing);
    expect(find.byKey(const Key('expense-card-unrelated')), findsNothing);
    expect(find.byKey(const Key('expense-card-one')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expense-clear-breakdown-filter')));
    await tester.tap(find.byKey(const Key('expense-clear-breakdown-filter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-selected-total')), findsNothing);
    await tester.tap(find.byKey(const Key('job-expense-breakdown-toggle')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: tabs, matching: find.text('Date')));
    await tester.pumpAndSettle();
    final date = find.byKey(const ValueKey('expense-breakdown-group-2026-12-13'));
    expect(find.descendant(of: date, matching: find.text('CHF 11.50')), findsOneWidget);
    await tester.ensureVisible(date);
    await tester.tap(date);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('expense-selected-total'))).data, 'CHF 11.50');
    await tester.ensureVisible(tabs);
    await tester.tap(find.descendant(of: tabs, matching: find.text('Category')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-selected-total')), findsNothing);
    final tools = find.byKey(const ValueKey('expense-breakdown-group-tools:'));
    await tester.ensureVisible(tools);
    await tester.tap(tools);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('expense-selected-total'))).data, 'CHF 20.75');
    await tester.ensureVisible(find.byKey(const Key('job-expense-breakdown-toggle')));
    await tester.tap(find.byKey(const Key('job-expense-breakdown-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-card-two')), findsOneWidget);
    expect(find.byKey(const Key('expense-card-one')), findsNothing);
    expect(find.byKey(const Key('expense-card-unrelated')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('general expenses overview includes linked and unlinked purchases', (tester) async {
    final repository = _StubRepository([
      example('linked', ExpenseStatus.approved, 10.25, DateTime(2026)).copyWith(jobId: '7'),
      example('general', ExpenseStatus.toReview, 20.75, DateTime(2026)),
    ]);
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime, repository: repository)));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('job-expense-overall-total'))).data,
      'CHF 31.00');
    expect(find.text('Search expenses'), findsNothing);
    expect(find.byKey(const Key('job-expense-breakdown-toggle')), findsOneWidget);
  });

  testWidgets('dashboard More tab keeps original More navigation', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ClientsScreen()));
    await tester.tap(find.byKey(const Key('dashboard-tab-4')));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.widget<Sign2DigitalBottomNavigationBar>(
      find.byType(Sign2DigitalBottomNavigationBar).last).selectedIndex, 4);
    expect(find.byType(MoreScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('More tile opens existing Expenses screen', (tester) async {
    // Isolate the navigation route from the Home tab's ongoing animations.
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: MoreScreen()),
    ));
    await tester.scrollUntilVisible(
      find.byKey(const Key('open-expenses')), 200,
      scrollable: find.descendant(
        of: find.byKey(const Key('more-menu-scroll')),
        matching: find.byType(Scrollable)).first,
    );
    final entry = find.byKey(const Key('open-expenses'));
    await tester.ensureVisible(entry);
    await tester.pump();
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(ExpensesScreen), findsOneWidget);
    expect(find.byType(Sign2DigitalDashboardHeader), findsOneWidget);
    expect(find.text('Search expenses'), findsNothing);
    expect(find.byKey(const Key('job-expense-overall-total')), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('To Review'), findsWidgets);
    expect(find.text('Approved'), findsWidgets);
    expect(find.text('Reimbursed'), findsOneWidget);
    expect(tester.widget<Sign2DigitalBottomNavigationBar>(
      find.byType(Sign2DigitalBottomNavigationBar).last).selectedIndex, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('status tabs and sort retain numeric amount/date ordering',
      (tester) async {
    final repository = _StubRepository([
      example('older', ExpenseStatus.approved, 9, DateTime(2025), title: 'Fuel'),
      example('newer', ExpenseStatus.toReview, 101, DateTime(2026), title: 'Tools'),
      example('middle', ExpenseStatus.approved, 35, DateTime(2025, 8), title: 'Meals'),
    ]);
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime,
      repository: repository)));
    await tester.pumpAndSettle();
    expect(find.text('Filter & Sort'), findsOneWidget);
    final scroll = find.byKey(const Key('expenses-scroll'));
    expect(find.byKey(const Key('expense-card-newer')), findsOneWidget);
    await tester.tap(find.byKey(const Key('details-tab-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-card-newer')), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('expense-card-older')),
      160, scrollable: scroll);
    expect(find.byKey(const Key('expense-card-older')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expenses-sort')));
    await tester.pump();
    // Tap the real InkWell, not its full-width Align wrapper.
    await tester.tap(find.descendant(
      of: find.byKey(const Key('expenses-sort')),
      matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-filter-sort-section')));
    await tester.tap(find.byKey(const Key('expense-filter-sort-section')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-sort-highest')));
    await tester.tap(find.byKey(const Key('expense-sort-highest')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-apply-filters')));
    await tester.pumpAndSettle();
    final middle = find.byKey(const Key('expense-card-middle'));
    final older = find.byKey(const Key('expense-card-older'));
    await tester.scrollUntilVisible(older, 160, scrollable: scroll);
    expect(tester.getTopLeft(middle).dy, lessThan(tester.getTopLeft(older).dy));
    await tester.tap(find.byKey(const Key('details-tab-0')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('expense-card-newer')),
      -160, scrollable: scroll);
    expect(find.byKey(const Key('expense-card-newer')), findsOneWidget);
    expect(scroll, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card opens matching expense; amount, badge and arrow visible',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime, )));
    await tester.pumpAndSettle();
    final fuel = find.byKey(const Key('expense-card-demo-expense-1'));
    expect(fuel, findsOneWidget);
    // Only viewport-visible rows are built by SliverList.builder.
    expect(find.byKey(const Key('expense-amount-demo-expense-1')),
      findsOneWidget);
    final badge = find.descendant(of: fuel,
      matching: find.byType(Sign2DigitalStatusBadge));
    expect(tester.widget<Sign2DigitalStatusBadge>(badge).status, 'Approved');
    final icon = find.descendant(of: fuel, matching: find.byIcon(
      Icons.local_gas_station_outlined));
    expect(icon, findsOneWidget);
    final arrow = find.descendant(of: fuel,
      matching: find.byIcon(Icons.chevron_right_rounded));
    expect((tester.getCenter(arrow).dy - tester.getCenter(fuel).dy).abs(),
      lessThan(4));
    final fuelText = find.descendant(of: fuel, matching: find.text('Fuel'));
    expect(tester.getTopLeft(fuelText).dx,
      lessThan(tester.getTopLeft(badge).dx));

    await tester.tap(fuel);
    await tester.pumpAndSettle();
    expect(find.byType(ExpenseDetailsScreen), findsOneWidget);
    final details = tester.widget<ExpenseDetailsScreen>(
      find.byType(ExpenseDetailsScreen));
    expect(details.expense.id, 'demo-expense-1');
    expect(find.text('CHF 78.80'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('FAB creates local To Review draft, validation stays honest',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime, )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expenses-create')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-save-draft')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expense-save-draft')));
    await tester.tap(find.byKey(const Key('expense-save-draft')));
    await tester.pump();
    expect(find.byKey(const Key('expense-add-error')), findsOneWidget);
    expect(find.text('Terrace Renovation'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expense-add-category')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('expense-add-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-type-fuel')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-add-date')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('expense-add-date')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(
      of: find.byKey(const Key('expense-add-amount')),
      matching: find.byType(TextFormField)), '12.50');
    await tester.ensureVisible(find.byKey(const Key('expense-save-draft')));
    await tester.tap(find.byKey(const Key('expense-save-draft')));
    await tester.pumpAndSettle();
    final all = await const DemoExpenseRepository().listExpenses();
    expect(all, hasLength(5));
    final draft = all.last;
    expect(draft.amount, 12.5);
    expect(draft.jobId, 'demo-active-1');
    expect(draft.status, ExpenseStatus.toReview);
    expect(draft.demoOnly, isTrue);
    expect(find.byKey(Key('expense-card-${draft.id}')), findsOneWidget);
  });

  for (final clearSelectedJob in [false, true]) {
    testWidgets('Create expense without job or photos (clear: $clearSelectedJob)',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime, )));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('expenses-create')));
      await tester.pumpAndSettle();

      expect(find.text('Job'), findsNothing);
      expect(find.text('Terrace Renovation'), findsOneWidget);
      expect(find.byKey(const Key('expense-photos-optional')), findsOneWidget);
      final jobField = find.byKey(const Key('expense-add-job'));
      await tester.ensureVisible(jobField);
      await tester.tap(jobField);
      await tester.pumpAndSettle();
      if (clearSelectedJob) {
        final job = find.byKey(const Key('expense-job-demo-active-2'));
        await tester.ensureVisible(job);
        await tester.tap(job);
        await tester.pumpAndSettle();
        await tester.tap(jobField);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const Key('expense-job-none')));
      await tester.pumpAndSettle();
      expect(find.text('Not linked to a job'), findsOneWidget);

      final category = find.byKey(const Key('expense-add-category'));
      await tester.ensureVisible(category);
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('expense-type-fuel')));
      await tester.pumpAndSettle();
      await tester.enterText(find.descendant(
        of: find.byKey(const Key('expense-add-amount')),
        matching: find.byType(TextFormField)), '12.50');
      final save = find.byKey(const Key('expense-save-draft'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final repository = const DemoExpenseRepository();
      final draft = (await repository.listExpenses()).last;
      expect(draft.jobId, isNull);
      expect(draft.job, isEmpty);
      expect(draft.photos, isEmpty);
      expect(draft.amount, 12.5);
      expect(find.byKey(Key('expense-card-${draft.id}')), findsOneWidget);
      await repository.updateExpense(draft.copyWith(description: 'Updated'));
      expect((await repository.listExpenses()).last.description, 'Updated');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('empty, failed/retry lists use repository, not fake items',
      (tester) async {
    final stub = _StubRepository([], fail: true);
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime,
      repository: stub)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expenses-retry')), findsOneWidget);
    stub.fail = false;
    await tester.tap(find.byKey(const Key('expenses-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expenses-empty')), findsOneWidget);
    expect(find.text('Fuel'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final size in [
    const Size(320, 650), const Size(375, 667),
    const Size(390, 844), const Size(430, 932),
    const Size(600, 900), const Size(768, 1024),
    const Size(1024, 768), const Size(720, 390),
  ]) {
    testWidgets('responsive no-overflow cards/tabs/FAB at $size',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime, )));
      await tester.pumpAndSettle();
      final scroll = find.byKey(const Key('expenses-scroll'));
      final nav = find.byType(Sign2DigitalBottomNavigationBar);
      final fab = find.byKey(const Key('expenses-create'));
      expect(tester.getBottomRight(scroll).dy,
        lessThanOrEqualTo(tester.getTopLeft(nav).dy + 1));
      expect(tester.getBottomRight(fab).dy,
        lessThanOrEqualTo(tester.getTopLeft(nav).dy + 1));
      await tester.scrollUntilVisible(
        find.byKey(const Key('expense-card-demo-expense-4')), 130,
        scrollable: find.descendant(of: scroll,
          matching: find.byType(Scrollable)).first);
      expect(tester.takeException(), isNull, reason: '$size');
    });
  }
}
