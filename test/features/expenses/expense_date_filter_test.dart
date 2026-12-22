import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sign2digital/features/expenses/domain/expense_record.dart';
import 'package:sign2digital/features/expenses/presentation/screens/expenses_screen.dart';
import 'package:sign2digital/features/expenses/presentation/widgets/expense_date_range_dialog.dart';

class _Repository extends ExpenseRepository {
  _Repository(this.records);
  final List<ExpenseRecord> records;
  @override
  Future<List<ExpenseRecord>> listExpenses() async => records;
  @override
  Future<void> saveDraft(ExpenseRecord expense) async => records.add(expense);
}

ExpenseRecord _expense(String id, DateTime date, double amount, String? jobId,
    {ExpenseCategory category = ExpenseCategory.fuel, String job = '',
      String? clientName}) => ExpenseRecord(
  id: id, category: category, title: category.label,
  job: job, report: '', amount: amount, date: date,
  status: ExpenseStatus.approved, jobId: jobId, supplier: 'Supplier A',
  clientName: clientName,
);

void main() {
  setUpAll(() async => initializeDateFormatting());

  testWidgets('current year, prior year and project selection keep history',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final year = DateTime.now().year;
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(repository: _Repository([
      _expense('old', DateTime(year - 1, 12, 31), 50, '1',
        job: 'Alpha', clientName: 'Alice'),
      _expense('alpha', DateTime(year, 1, 1), 10, '1',
        job: 'Alpha', clientName: 'Alice'),
      _expense('beta', DateTime(year, 6, 1), 20, '2',
        job: 'Beta', clientName: 'Bob'),
    ]))));
    await tester.pumpAndSettle();
    final total = find.byKey(const Key('job-expense-overall-total'));
    expect(tester.widget<Text>(total).data, 'CHF 30.00');
    expect(tester.widget<Text>(find.byKey(const Key('expense-total-period'))).data,
      'This year $year');
    expect(find.byKey(const Key('expense-card-old')), findsNothing);

    await tester.tap(find.byKey(const Key('expense-client-picker')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('expense-client-search')), 'ali');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-client-client:alice')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 10.00');
    expect(find.byKey(const Key('expense-card-beta')), findsNothing);

    await tester.tap(find.byKey(const Key('expense-client-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-client-all')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 30.00');

    await tester.tap(find.byKey(const Key('expense-project-picker')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('expense-project-search')), 'beta');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-project-2')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 20.00');
    expect(find.byKey(const Key('expense-card-alpha')), findsNothing);

    await tester.tap(find.byKey(const Key('expense-period-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-period-last-year')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 0.00');

    await tester.tap(find.byKey(const Key('expense-project-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-project-all')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 50.00');
    expect(find.byKey(const Key('expense-card-old')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expenses-sort')));
    await tester.tap(find.descendant(
      of: find.byKey(const Key('expenses-sort')),
      matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-sort-jobName')));
    await tester.tap(find.byKey(const Key('expense-sort-jobName')));
    await tester.pumpAndSettle();
    expect(find.text('Project name'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('expenses-sort')));
    await tester.tap(find.descendant(
      of: find.byKey(const Key('expenses-sort')),
      matching: find.byType(InkWell)));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-sort-clientName')));
    await tester.tap(find.byKey(const Key('expense-sort-clientName')));
    await tester.pumpAndSettle();
    expect(find.text('Client name'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('calendar filters inclusive dates and updates the displayed job total',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime,
      jobId: '7', repository: _Repository([
        _expense('before', DateTime(2026, 12, 10, 23, 59), 5, '7'),
        _expense('start', DateTime(2026, 12, 11), 10, '7'),
        _expense('end', DateTime(2026, 12, 12, 23, 59), 20, '7',
          category: ExpenseCategory.tools),
        _expense('after', DateTime(2026, 12, 13), 40, '7'),
        _expense('other-job', DateTime(2026, 12, 12), 900, '8'),
      ]),
    )));
    await tester.pumpAndSettle();

    final toggle = find.byKey(const Key('job-expense-breakdown-toggle'));
    final tabs = find.byKey(const Key('expense-breakdown-tabs'));
    final picker = find.byKey(const Key('expense-date-range-picker'));
    final total = find.byKey(const Key('job-expense-overall-total'));
    final clear = find.byKey(const Key('expense-clear-date-range'));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: tabs, matching: find.text('Date')));
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    expect(find.byKey(const ValueKey('expense-breakdown-group-2026-12-13')), findsOneWidget);

    Future<void> choose(DateTimeRange? range) async {
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      final dialog = find.byType(ExpenseDateRangeDialog);
      expect(dialog, findsOneWidget);
      // Calendar opens to the latest expense month or the applied range.
      if (range == null) {
        await tester.tap(find.byKey(const Key('expense-calendar-close')));
      } else {
        String key(DateTime day) => 'expense-calendar-day-${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
        await tester.tap(find.byKey(ValueKey(key(range.start))));
        await tester.pumpAndSettle();
        if (!DateUtils.isSameDay(range.start, range.end)) {
          await tester.tap(find.byKey(ValueKey(key(range.end))));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const Key('expense-calendar-apply')));
      }
      await tester.pumpAndSettle();
    }

    await choose(DateTimeRange(start: DateTime(2026, 12, 11), end: DateTime(2026, 12, 12)));
    expect(tester.widget<Text>(total).data, 'CHF 30.00');
    expect(find.byKey(const ValueKey('expense-breakdown-group-2026-12-10')), findsNothing);
    expect(find.byKey(const ValueKey('expense-breakdown-group-2026-12-13')), findsNothing);
    expect(find.byKey(const ValueKey('expense-breakdown-group-2026-12-11')), findsOneWidget);
    expect(find.byKey(const ValueKey('expense-breakdown-group-2026-12-12')), findsOneWidget);

    await tester.ensureVisible(tabs);
    await tester.tap(find.descendant(of: tabs, matching: find.text('Category')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 30.00');
    final tools = find.byKey(const ValueKey('expense-breakdown-group-tools:'));
    expect(find.descendant(of: tools, matching: find.text('CHF 20.00')), findsOneWidget);
    await tester.ensureVisible(tabs);
    await tester.tap(find.descendant(of: tabs, matching: find.text('Date')));
    await tester.pumpAndSettle();

    // Cancelling preserves the previous range.
    await choose(null);
    expect(tester.widget<Text>(total).data, 'CHF 30.00');

    // Single-day filtering still includes an expense late that evening.
    await choose(DateTimeRange(start: DateTime(2026, 12, 12), end: DateTime(2026, 12, 12)));
    expect(tester.widget<Text>(total).data, 'CHF 20.00');
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('expense-card-end')), findsOneWidget);
    expect(find.byKey(const Key('expense-card-start')), findsNothing);
    expect(find.byKey(const Key('expense-card-other-job')), findsNothing);

    await tester.tap(clear);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 75.00');
    expect(find.byKey(const Key('expense-card-after')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty period displays zero and can be cleared for general expenses',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(initialPeriod: ExpensePeriod.allTime, repository: _Repository([
      _expense('unlinked', DateTime(2026, 12, 12), 20, null),
    ]))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('job-expense-breakdown-toggle')));
    await tester.pumpAndSettle();
    final tabs = find.byKey(const Key('expense-breakdown-tabs'));
    await tester.tap(find.descendant(of: tabs, matching: find.text('Date')));
    await tester.pumpAndSettle();
    final picker = find.byKey(const Key('expense-date-range-picker'));
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-calendar-previous')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expense-calendar-day-2026-11-01')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('expense-calendar-day-2026-11-02')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-calendar-apply')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('job-expense-overall-total'))).data, 'CHF 0.00');
    expect(find.text('No expenses in this date range'), findsWidgets);
    expect(find.byKey(const Key('expense-card-unlinked')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('expense-clear-date-range')));
    await tester.tap(find.byKey(const Key('expense-clear-date-range')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('expense-breakdown-group-2026-12-12')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
