import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sign2digital/features/expenses/domain/expense_record.dart';
import 'package:sign2digital/features/expenses/presentation/screens/expenses_screen.dart';

class _Repository extends ExpenseRepository {
  _Repository(this.records);
  final List<ExpenseRecord> records;
  @override
  Future<List<ExpenseRecord>> listExpenses() async => records;
  @override
  Future<void> saveDraft(ExpenseRecord expense) async => records.add(expense);
}

ExpenseRecord _expense(String id, DateTime date, double amount,
    String? jobId, String client, String job) => ExpenseRecord(
  id: id, category: ExpenseCategory.fuel, title: 'Fuel',
  job: job, report: '', amount: amount, date: date,
  status: ExpenseStatus.approved, jobId: jobId, clientName: client,
  supplier: 'Supplier A',
);

void main() {
  setUpAll(() async => initializeDateFormatting());

  testWidgets('combined filters apply together, reset and cancel preserve state',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final year = DateTime.now().year;
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(repository: _Repository([
      _expense('previous', DateTime(year - 1, 12, 31), 50, '1', 'Alice', 'Alpha'),
      _expense('alice', DateTime(year, 1, 1), 10, '1', 'Alice', 'Alpha'),
      _expense('bob', DateTime(year, 6, 1), 20, '2', 'Bob', 'Beta'),
    ]))));
    await tester.pumpAndSettle();
    final total = find.byKey(const Key('job-expense-overall-total'));
    expect(tester.widget<Text>(total).data, 'CHF 30.00');
    expect(find.byKey(const Key('expense-period-picker')), findsNothing);
    expect(find.byKey(const Key('expense-project-picker')), findsNothing);
    expect(find.byKey(const Key('expense-client-picker')), findsNothing);
    expect(find.text('Filter & Sort'), findsOneWidget);

    Future<void> open() async {
      await tester.ensureVisible(find.byKey(const Key('expenses-sort')));
      await tester.tap(find.byKey(const Key('expenses-sort')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('expense-filter-sort-list')), findsOneWidget);
    }
    Future<void> section(String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }
    await open();
    await section('expense-filter-client-section');
    await tester.enterText(find.byKey(const Key('expense-client-search')), 'ali');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-client-client:alice')));
    await tester.tap(find.byKey(const Key('expense-client-client:alice')));
    await tester.pumpAndSettle();
    // Staged selections cannot affect the background.
    expect(tester.widget<Text>(total).data, 'CHF 30.00');
    await tester.tap(find.byKey(const Key('expense-apply-filters')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 10.00');
    expect(find.byKey(const Key('expense-card-bob')), findsNothing);

    await open();
    await section('expense-filter-period-section');
    await tester.ensureVisible(find.byKey(const Key('expense-period-last-year')));
    await tester.tap(find.byKey(const Key('expense-period-last-year')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close).last);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 10.00');

    await open();
    await section('expense-filter-period-section');
    await tester.ensureVisible(find.byKey(const Key('expense-period-last-year')));
    await tester.tap(find.byKey(const Key('expense-period-last-year')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-apply-filters')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 50.00');

    await open();
    await tester.tap(find.byKey(const Key('expense-reset-filters')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-apply-filters')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(total).data, 'CHF 30.00');
    expect(tester.takeException(), isNull);
  });

  testWidgets('project selection and sort share the same sheet',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final year = DateTime.now().year;
    await tester.pumpWidget(MaterialApp(home: ExpensesScreen(repository: _Repository([
      _expense('alpha', DateTime(year, 1, 1), 10, '1', 'Alice', 'Alpha'),
      _expense('beta', DateTime(year, 6, 1), 20, '2', 'Bob', 'Beta'),
    ]))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expenses-sort')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-filter-project-section')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('expense-project-search')), 'beta');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-project-2')));
    await tester.tap(find.byKey(const Key('expense-project-2')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-filter-sort-section')));
    await tester.tap(find.byKey(const Key('expense-filter-sort-section')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('expense-sort-jobName')));
    await tester.tap(find.byKey(const Key('expense-sort-jobName')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('expense-apply-filters')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('job-expense-overall-total'))).data, 'CHF 20.00');
    expect(find.byKey(const Key('expense-card-alpha')), findsNothing);
    expect(find.byKey(const Key('expense-card-beta')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
