import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import '../../../../core/widgets/sign2digital_outlined_container.dart';
import '../../../../core/theme/dashboard_colors.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import '../../../../core/widgets/sign2digital_modal_guard.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_bottom_navigation_bar.dart';
import '../../../../core/widgets/sign2digital_dashboard_header.dart';
import '../../../../core/widgets/sign2digital_entry_list_card.dart';
import '../../../clients/presentation/widgets/sign2digital_details_tabs.dart';
import '../../data/demo_expense_repository.dart';
import '../../data/remote_expense_repository.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../domain/expense_record.dart';
import '../../../jobs/domain/job_model.dart';
import 'add_expense_screen.dart';
import 'expense_details_screen.dart';
import '../widgets/sign2digital_expense_category_icon.dart';
import '../widgets/expense_date_range_dialog.dart';

enum _ExpenseGroup { category, supplier, date, job }
enum ExpensePeriod { thisYear, allTime }

enum ExpenseSort {
  newest('Date (newest)'),
  oldest('Date (oldest)'),
  highest('Amount (highest)'),
  lowest('Amount (lowest)'),
  jobName('Project name'),
  clientName('Client name');

  const ExpenseSort(this.label);
  final String label;
}

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({
    super.key, this.repository, this.onExpenseTap, this.onCreateExpense,
    this.onNavigationSelected, this.onNotificationTap, this.onProfileTap,
    this.selectedNavigationIndex = 4,
    this.jobId, this.initialJob, this.initialPeriod = ExpensePeriod.thisYear,
  });

  final ExpenseRepository? repository;
  final String? jobId;
  final JobModel? initialJob;
  final ExpensePeriod initialPeriod;
  final ValueChanged<ExpenseRecord>? onExpenseTap;
  final VoidCallback? onCreateExpense;
  final ValueChanged<int>? onNavigationSelected;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onProfileTap;
  final int selectedNavigationIndex;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  late final ExpenseRepository _repository;
  List<ExpenseRecord> _all = [];
  bool _loading = true;
  String? _error;
  int _tab = 0;
  ExpenseSort _sort = ExpenseSort.newest;
  bool _breakdownExpanded = false;
  _ExpenseGroup _group = _ExpenseGroup.category;
  String? _selectedGroup;
  DateTimeRange? _dateRange;
  String? _selectedJobId;
  String? _selectedClientKey;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? (ActiveCompanySession.companyId == null &&
        !MobileAuthRepository.shared.isSignedIn
        ? const DemoExpenseRepository() : RemoteExpenseRepository.shared);
    final year = DateTime.now().year;
    if (widget.initialPeriod == ExpensePeriod.thisYear) {
      _dateRange = DateTimeRange(
        start: DateTime(year), end: DateTime(year, 12, 31));
    }
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final records = await _repository.listExpenses();
      if (!mounted) return;
      setState(() {
        _all = records; _loading = false;
        if (_selectedClientKey != null &&
            !_availableExpenses.any((item) => _clientKey(item) == _selectedClientKey)) {
          _selectedClientKey = null;
        }
        if (_selectedJobId != null &&
            !_clientExpenses.any((item) => _projectId(item) == _selectedJobId)) {
          _selectedJobId = null;
        }
        if (_selectedGroup != null && !_periodExpenses.any((item) => _groupKey(item) == _selectedGroup)) {
          _selectedGroup = null;
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load expenses';
        _loading = false;
      });
    }
  }

  // The overview is scoped to the actual job ID, never a matching job title.
  List<ExpenseRecord> get _availableExpenses => _all.where((item) =>
      widget.jobId == null || item.jobId == widget.jobId).toList();
  String _projectId(ExpenseRecord item) => item.jobId ??
      (item.job.trim().isEmpty ? 'unassigned' : 'name:${item.job.trim().toLowerCase()}');
  String _clientKey(ExpenseRecord item) => item.clientName?.trim().isNotEmpty == true
      ? 'client:${item.clientName!.trim().toLowerCase()}' : 'unassigned';
  List<ExpenseRecord> get _clientExpenses => _availableExpenses.where((item) =>
      _selectedClientKey == null || _clientKey(item) == _selectedClientKey).toList();
  List<ExpenseRecord> get _jobExpenses => _clientExpenses.where((item) =>
      _selectedJobId == null || _projectId(item) == _selectedJobId).toList();

  // Compare calendar days; both endpoints are inclusive.
  List<ExpenseRecord> get _periodExpenses {
    final range = _dateRange;
    final scoped = _jobExpenses;
    if (range == null) return scoped;
    final start = DateUtils.dateOnly(range.start);
    final end = DateUtils.dateOnly(range.end);
    return scoped.where((item) {
      final day = DateUtils.dateOnly(item.date);
      return !day.isBefore(start) && !day.isAfter(end);
    }).toList();
  }

  Future<void> _selectDateRange() async {
    var first = DateTime(2000);
    var last = DateTime(2100, 12, 31);
    for (final item in _jobExpenses) {
      final day = DateUtils.dateOnly(item.date);
      if (day.isBefore(first)) first = day;
      if (day.isAfter(last)) last = day;
    }
    final existing = _dateRange;
    if (existing != null) {
      if (existing.start.isBefore(first)) first = existing.start;
      if (existing.end.isAfter(last)) last = existing.end;
    }
    final scoped = _jobExpenses;
    DateTime? newest;
    for (final expense in scoped) {
      if (newest == null || expense.date.isAfter(newest)) newest = expense.date;
    }
    final selected = await Sign2DigitalModalGuard.run<DateTimeRange>(
      context, () => showDialog<DateTimeRange>(
        context: context,
        barrierColor: const Color(0x66000000),
        builder: (_) => ExpenseDateRangeDialog(
          firstDate: first,
          lastDate: last,
          initialRange: existing != null && !_wholeYear(existing) ? existing : null,
          initialMonth: newest,
        ),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _dateRange = selected;
      _selectedGroup = null;
    });
  }

  bool _wholeYear(DateTimeRange range) =>
      range.start.month == 1 && range.start.day == 1 &&
      range.end.year == range.start.year &&
      range.end.month == 12 && range.end.day == 31;

  void _setYear(int year) => setState(() {
    _dateRange = DateTimeRange(
      start: DateTime(year), end: DateTime(year, 12, 31));
    _selectedGroup = null;
  });

  Future<void> _selectPeriod() async {
    final choice = await showSign2DigitalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: LocalizedUiText('Period')),
          for (final option in const ['This year', 'Last year', 'All time',
              'Select year', 'Custom dates'])
            ListTile(
              key: Key('expense-period-${option.toLowerCase().replaceAll(' ', '-')}'),
              title: LocalizedUiText(option),
              onTap: () => Navigator.of(sheet).pop(option),
            ),
        ],
      )),
    );
    if (!mounted || choice == null) return;
    if (choice == 'This year') {
      _setYear(DateTime.now().year);
    } else if (choice == 'Last year') {
      _setYear(DateTime.now().year - 1);
    } else if (choice == 'All time') {
      setState(() { _dateRange = null; _selectedGroup = null; });
    } else if (choice == 'Select year') {
      await _selectYear();
    } else if (choice == 'Custom dates') {
      await _selectDateRange();
    }
  }

  Future<void> _selectJob() async {
    final jobs = <String, String>{};
    for (final item in _clientExpenses) {
      jobs.putIfAbsent(_projectId(item), () =>
          item.job.trim().isEmpty ? AppStrings.of(context).tr('Unassigned') : item.job.trim());
    }
    final entries = jobs.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    var query = '';
    final selected = await showSign2DigitalBottomSheet<String>(
      context: context,
      builder: (sheet) => StatefulBuilder(builder: (sheet, updateSheet) {
        return SafeArea(child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.65),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ListTile(title: LocalizedUiText('Select Project')),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('expense-project-search'),
                decoration: InputDecoration(
                  hintText: AppStrings.of(sheet).tr('Search projects'),
                  prefixIcon: const Icon(Icons.search)),
                onChanged: (value) => updateSheet(() => query = value.toLowerCase().trim()),
              )),
            Flexible(child: ListView(shrinkWrap: true, children: [
              if (query.isEmpty)
                ListTile(key: const Key('expense-project-all'),
                  title: const LocalizedUiText('All Projects'),
                  onTap: () => Navigator.of(sheet).pop('all')),
              for (final entry in entries)
                if (entry.value.toLowerCase().contains(query))
                  ListTile(key: Key('expense-project-${entry.key}'),
                    title: Text(entry.value),
                    onTap: () => Navigator.of(sheet).pop(entry.key)),
            ])),
          ]),
        ));
      }),
    );
    if (selected == null || !mounted) return;
    setState(() { _selectedJobId = selected == 'all' ? null : selected; _selectedGroup = null; });
  }

  Future<void> _selectClient() async {
    final clients = <String, String>{};
    for (final item in _availableExpenses) {
      clients.putIfAbsent(_clientKey(item), () =>
        item.clientName?.trim().isNotEmpty == true
            ? item.clientName!.trim() : AppStrings.of(context).tr('Unassigned'));
    }
    final entries = clients.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    var query = '';
    final selected = await showSign2DigitalBottomSheet<String>(
      context: context,
      builder: (sheet) => StatefulBuilder(builder: (sheet, updateSheet) =>
        SafeArea(child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.65),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ListTile(title: LocalizedUiText('Select Client')),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('expense-client-search'),
                decoration: InputDecoration(
                  hintText: AppStrings.of(sheet).tr('Search clients'),
                  prefixIcon: const Icon(Icons.search)),
                onChanged: (value) => updateSheet(() => query = value.toLowerCase().trim()),
              )),
            Flexible(child: ListView(shrinkWrap: true, children: [
              if (query.isEmpty)
                ListTile(key: const Key('expense-client-all'),
                  title: const LocalizedUiText('All Clients'),
                  onTap: () => Navigator.of(sheet).pop('all')),
              for (final entry in entries)
                if (entry.value.toLowerCase().contains(query))
                  ListTile(key: Key('expense-client-${entry.key}'),
                    title: Text(entry.value),
                    onTap: () => Navigator.of(sheet).pop(entry.key)),
            ])),
          ]),
        )),
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _selectedClientKey = selected == 'all' ? null : selected;
      if (_selectedJobId != null &&
          !_clientExpenses.any((item) => _projectId(item) == _selectedJobId)) {
        _selectedJobId = null;
      }
      _selectedGroup = null;
    });
  }

  Future<void> _selectYear() async {
    final years = <int>{DateTime.now().year,
      for (final expense in _jobExpenses) expense.date.year}.toList()
      ..sort((a, b) => b.compareTo(a));
    final year = await showSign2DigitalBottomSheet<int>(
      context: context,
      builder: (sheet) => SafeArea(child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.65),
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: LocalizedUiText('Select year')),
          for (final value in years)
            ListTile(
              key: Key('expense-year-$value'),
              title: Text('$value'),
              onTap: () => Navigator.of(sheet).pop(value),
            ),
        ]),
      )),
    );
    if (year == null || !mounted) return;
    _setYear(year);
  }

  String _rangeLabel(DateTimeRange range) {
    final start = AppDisplayFormats.longDate(context, range.start);
    if (DateUtils.isSameDay(range.start, range.end)) return start;
    return '$start – ${AppDisplayFormats.longDate(context, range.end)}';
  }

  String _periodLabel() {
    final range = _dateRange;
    if (range == null) return AppStrings.of(context).tr('All time');
    if (_wholeYear(range)) {
      final name = range.start.year == DateTime.now().year ? 'This year'
          : range.start.year == DateTime.now().year - 1 ? 'Last year' : 'Year';
      return '${AppStrings.of(context).tr(name)} ${range.start.year}';
    }
    return _rangeLabel(range);
  }

  String _groupKey(ExpenseRecord item) => switch (_group) {
    _ExpenseGroup.category => '${item.category.name}:${item.category == ExpenseCategory.other ? item.customCategory.trim().toLowerCase() : ''}',
    _ExpenseGroup.supplier => item.supplier.trim().toLowerCase(),
    _ExpenseGroup.date => '${item.date.year.toString().padLeft(4,'0')}-${item.date.month.toString().padLeft(2,'0')}-${item.date.day.toString().padLeft(2,'0')}',
    _ExpenseGroup.job => _projectId(item),
  };

  List<ExpenseRecord> get _visible {
    final list = _periodExpenses.where((item) =>
        (_tab == 0 || item.status == ExpenseStatus.values[_tab - 1]) &&
        (_selectedGroup == null || _groupKey(item) == _selectedGroup)).toList();
    list.sort((a, b) {
      int result = switch (_sort) {
        ExpenseSort.newest => b.date.compareTo(a.date),
        ExpenseSort.oldest => a.date.compareTo(b.date),
        ExpenseSort.highest => b.amount.compareTo(a.amount),
        ExpenseSort.lowest => a.amount.compareTo(b.amount),
        ExpenseSort.jobName => a.job.toLowerCase().compareTo(b.job.toLowerCase()),
        ExpenseSort.clientName => (a.clientName ?? '').toLowerCase()
            .compareTo((b.clientName ?? '').toLowerCase()),
      };
      return result == 0 ? a.id.compareTo(b.id) : result;
    });
    return list;
  }


  Future<void> _openFilterSort() async {
    DateTimeRange? period = _dateRange;
    String? client = _selectedClientKey;
    String? project = _selectedJobId;
    ExpenseSort sort = _sort;
    String clientQuery = '';
    String projectQuery = '';
    final available = _availableExpenses;
    final clientOptions = <String, String>{};
    for (final item in available) {
      clientOptions.putIfAbsent(_clientKey(item), () =>
          item.clientName?.trim().isNotEmpty == true
              ? item.clientName!.trim() : AppStrings.of(context).tr('Unassigned'));
    }
    final clients = clientOptions.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final years = <int>{DateTime.now().year,
      for (final item in available) item.date.year}.toList()
        ..sort((a, b) => b.compareTo(a));
    DateTimeRange yearRange(int year) => DateTimeRange(
      start: DateTime(year), end: DateTime(year, 12, 31));
    String periodLabel(DateTimeRange? value) {
      if (value == null) return 'All time';
      if (_wholeYear(value)) return value.start.year.toString();
      return _rangeLabel(value);
    }
    final applied = await showSign2DigitalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      allowExpandedHeight: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) {
          final names = <String, String>{};
          for (final item in available) {
            if (client != null && _clientKey(item) != client) continue;
            names.putIfAbsent(_projectId(item), () =>
                item.job.trim().isEmpty ? 'Unassigned' : item.job.trim());
          }
          final jobs = names.entries.toList()
            ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
          Widget option(String key, String label, bool selected, VoidCallback onTap) =>
            ListTile(
              key: Key(key),
              dense: true,
              title: Text(AppStrings.of(sheet).tr(label)),
              trailing: selected ? const Icon(Icons.check_circle, color: AppColors.primary) : null,
              onTap: onTap,
            );
          Widget heading(String label, String value, IconData icon) => Row(children: [
            Icon(icon, color: AppColors.primary, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(AppStrings.of(sheet).tr(label),
              style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark))),
            Flexible(child: Text(value, textAlign: TextAlign.right,
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.primary))),
          ]);
          final periodYear = period != null && _wholeYear(period!)
              ? period!.start.year : null;
          return SafeArea(child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.85),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(padding: const EdgeInsets.fromLTRB(20, 10, 10, 6),
                child: Row(children: [
                  Expanded(child: Text(AppStrings.of(sheet).tr('Filter & Sort'),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700,
                      color: AppColors.dark))),
                  IconButton(onPressed: () => Navigator.of(sheet).pop(false),
                    icon: const Icon(Icons.close)),
                ])),
              const Divider(height: 1),
              Flexible(child: ListView(
                key: const Key('expense-filter-sort-list'),
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                children: [
                  ExpansionTile(
                    key: const Key('expense-filter-period-section'),
                    title: heading('Period', periodLabel(period),
                      Icons.calendar_month_outlined),
                    children: [
                      option('expense-period-this-year', 'This year',
                        periodYear == DateTime.now().year,
                        () => update(() => period = yearRange(DateTime.now().year))),
                      option('expense-period-last-year', 'Last year',
                        periodYear == DateTime.now().year - 1,
                        () => update(() => period = yearRange(DateTime.now().year - 1))),
                      option('expense-period-all-time', 'All time', period == null,
                        () => update(() => period = null)),
                      for (final year in years)
                        if (year != DateTime.now().year &&
                            year != DateTime.now().year - 1)
                          option('expense-year-' + year.toString(), year.toString(),
                            periodYear == year,
                            () => update(() => period = yearRange(year))),
                      ListTile(
                        key: const Key('expense-date-range-picker'),
                        title: Text(AppStrings.of(sheet).tr('Custom dates')),
                        trailing: const Icon(Icons.date_range_outlined, color: AppColors.primary),
                        onTap: () async {
                          var first = DateTime(2000), last = DateTime(2100, 12, 31);
                          DateTime? newest;
                          for (final item in available) {
                            final day = DateUtils.dateOnly(item.date);
                            if (day.isBefore(first)) first = day;
                            if (day.isAfter(last)) last = day;
                            if (newest == null || day.isAfter(newest)) newest = day;
                          }
                          final selected = await showDialog<DateTimeRange>(
                            context: sheet,
                            builder: (_) => ExpenseDateRangeDialog(
                              firstDate: first, lastDate: last,
                              initialMonth: newest,
                              initialRange: period != null && !_wholeYear(period!)
                                  ? period : null));
                          if (selected != null && sheet.mounted) {
                            update(() => period = selected);
                          }
                        },
                      ),
                    ],
                  ),
                  if (widget.jobId == null) ...[
                    ExpansionTile(
                      key: const Key('expense-filter-client-section'),
                      title: heading('Client', client == null ? 'All Clients'
                        : clientOptions[client] ?? 'Unassigned', Icons.person_outline),
                      children: [
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: TextField(
                            key: const Key('expense-client-search'),
                            decoration: InputDecoration(
                              hintText: AppStrings.of(sheet).tr('Search clients'),
                              prefixIcon: const Icon(Icons.search)),
                            onChanged: (value) => update(() =>
                                clientQuery = value.toLowerCase().trim()))),
                        option('expense-client-all', 'All Clients', client == null,
                          () => update(() => client = null)),
                        for (final entry in clients)
                          if (entry.value.toLowerCase().contains(clientQuery))
                            option('expense-client-' + entry.key, entry.value,
                              client == entry.key, () => update(() {
                                client = entry.key;
                                if (project != null && !available.any((item) =>
                                    _clientKey(item) == client &&
                                    _projectId(item) == project)) project = null;
                              })),
                      ],
                    ),
                    ExpansionTile(
                      key: const Key('expense-filter-project-section'),
                      title: heading('Project', project == null ? 'All Projects'
                        : names[project] ?? 'All Projects', Icons.work_outline),
                      children: [
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: TextField(
                            key: const Key('expense-project-search'),
                            decoration: InputDecoration(
                              hintText: AppStrings.of(sheet).tr('Search projects'),
                              prefixIcon: const Icon(Icons.search)),
                            onChanged: (value) => update(() =>
                                projectQuery = value.toLowerCase().trim()))),
                        option('expense-project-all', 'All Projects', project == null,
                          () => update(() => project = null)),
                        for (final entry in jobs)
                          if (entry.value.toLowerCase().contains(projectQuery))
                            option('expense-project-' + entry.key, entry.value,
                              project == entry.key,
                              () => update(() => project = entry.key)),
                      ],
                    ),
                  ],
                  ExpansionTile(
                    key: const Key('expense-filter-sort-section'),
                    title: heading('Sort By', AppStrings.of(sheet).tr(sort.label),
                      Icons.sort),
                    children: [
                      for (final choice in ExpenseSort.values)
                        option('expense-sort-' + choice.name, choice.label,
                          choice == sort, () => update(() => sort = choice)),
                    ],
                  ),
                ],
              )),
              const Divider(height: 1),
              Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Row(children: [
                  Expanded(child: OutlinedButton(
                    key: const Key('expense-reset-filters'),
                    onPressed: () => update(() {
                      period = yearRange(DateTime.now().year);
                      client = null;
                      project = null;
                      sort = ExpenseSort.newest;
                      clientQuery = '';
                      projectQuery = '';
                    }),
                    child: Text(AppStrings.of(sheet).tr('Reset Filters')))),
                  const SizedBox(width: 12),
                  Expanded(child: ElevatedButton(
                    key: const Key('expense-apply-filters'),
                    onPressed: () => Navigator.of(sheet).pop(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.white),
                    child: Text(AppStrings.of(sheet).tr('Apply Filters')))),
                ])),
            ]),
          ));
        },
      ),
    );
    if (applied != true || !mounted) return;
    setState(() {
      _dateRange = period;
      _selectedClientKey = client;
      _selectedJobId = project;
      _sort = sort;
      _selectedGroup = null;
    });
  }

  Future<void> _open(ExpenseRecord expense) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.onExpenseTap != null) {
      widget.onExpenseTap!(expense);
      return;
    }
    await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
      builder: (_) => ExpenseDetailsScreen(
        expense: expense, repository: _repository,
        loadExpense: _repository is RemoteExpenseRepository
            ? _repository.getExpense : null,
        onRequestReimbursement: _repository is RemoteExpenseRepository
            ? _repository.requestReimbursement : null,
        selectedNavigationIndex: widget.selectedNavigationIndex,
        onNavigationSelected: widget.onNavigationSelected,
      )));
    if (mounted) await _load();
  }

  Future<void> _create() async {
    if (widget.onCreateExpense != null) {
      widget.onCreateExpense!();
      return;
    }
    final draft = await Sign2DigitalNavigation.push<ExpenseRecord>(context,
      MaterialPageRoute<ExpenseRecord>(
        builder: (_) => AddExpenseScreen(
          initialJob: widget.initialJob,
          selectedNavigationIndex: widget.selectedNavigationIndex,
          onNavigationSelected: widget.onNavigationSelected,
        ),
      ),
    );
    if (draft == null || !mounted) return;
    try {
      await _repository.saveDraft(draft);
      if (!mounted) return;
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_repository is RemoteExpenseRepository
              ? 'Expense saved for review.' : 'Expense saved locally for review.')));
      }
    } on SignApiException catch (error) {
      // A receipt may fail after the expense itself was committed.
      // Refresh the list and display the actual server-side outcome.
      if (mounted) {
        await _load();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(error.message)));
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: LocalizedUiText('Unable to save the expense draft.')));
      }
    }
  }

  void _navigation(int index) {
    if (widget.onNavigationSelected == null) {
      Navigator.of(context).maybePop();
      return;
    }
    Navigator.of(context).pop();
    widget.onNavigationSelected!(index);
  }

  int _sumMinor(Iterable<ExpenseRecord> records) =>
      records.fold(0, (total, record) => total + (record.amount * 100).round());

  String _money(int minor) => AppDisplayFormats.money(context, minor, 'CHF',
    english: 'CHF ${(minor / 100).toStringAsFixed(2)}');

  String _groupLabel(ExpenseRecord item) => switch (_group) {
    _ExpenseGroup.category => item.category == ExpenseCategory.other &&
        item.customCategory.trim().isNotEmpty ? item.customCategory.trim()
        : AppStrings.of(context).tr(item.category.label),
    _ExpenseGroup.supplier => item.supplier.trim().isEmpty
        ? AppStrings.of(context).tr('No supplier specified') : item.supplier.trim(),
    _ExpenseGroup.date => AppDisplayFormats.longDate(context, item.date),
    _ExpenseGroup.job => item.job.trim().isEmpty
        ? AppStrings.of(context).tr('Unassigned') : item.job.trim(),
  };

  Widget _expenseOverview() {
    final scoped = _periodExpenses;
    final total = _sumMinor(_visible);
    final scopedTotal = _sumMinor(scoped);
    final groups = <String,List<ExpenseRecord>>{};
    for (final item in scoped) {
      groups.putIfAbsent(_groupKey(item), () => []).add(item);
    }
    final selected = groups[_selectedGroup];
    final entries = groups.entries.toList()..sort((a,b) {
      if (_group == _ExpenseGroup.date) return b.key.compareTo(a.key);
      if (_group == _ExpenseGroup.job) {
        return _groupLabel(a.value.first).toLowerCase()
            .compareTo(_groupLabel(b.value.first).toLowerCase());
      }
      final result = _sumMinor(b.value).compareTo(_sumMinor(a.value));
      return result == 0 ? a.key.compareTo(b.key) : result;
    });
    const amountStyle = TextStyle(fontFamily: 'Inter', fontSize: 15,
      color: AppColors.dark, fontWeight: FontWeight.w600);
    return Sign2DigitalOutlinedContainer(
      key: const Key('job-expense-overview'),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.initialJob != null) ...[
          Text(widget.initialJob!.title, maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
              fontWeight: FontWeight.w600, color: AppColors.dark)),
          if (widget.initialJob!.clientName.trim().isNotEmpty)
            Text(widget.initialJob!.clientName, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: 'Inter', fontSize: 12,
                color: AppColors.secondaryText)),
          const SizedBox(height: 14),
        ],
        Row(children: [
          Container(width: 48, height: 48, decoration: const BoxDecoration(
            color: DashboardColors.paleBlue, shape: BoxShape.circle),
            child: const Icon(Icons.account_balance_wallet_outlined,
              color: AppColors.primary, size: 25)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const LocalizedUiText('Total Expenses', style: TextStyle(fontFamily: 'Inter',
              fontSize: 13, color: AppColors.secondaryText, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
              child: Text(_money(total), key: const Key('job-expense-overall-total'),
                style: const TextStyle(fontFamily: 'Inter', fontSize: 24,
                  color: AppColors.primary, fontWeight: FontWeight.w700))),
            Text(_periodLabel(), key: const Key('expense-total-period'),
              style: const TextStyle(fontFamily: 'Inter', fontSize: 12,
                color: AppColors.secondaryText)),
          ])),
        ]),
        const SizedBox(height: 12),
        if (selected != null && selected.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_groupLabel(selected.first), maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.primary)),
              Text(_money(_sumMinor(selected)), key: const Key('expense-selected-total'),
                style: amountStyle),
            ])),
            TextButton(key: const Key('expense-clear-breakdown-filter'),
              onPressed: () => setState(() { _selectedGroup = null; _tab = 0; }),
              child: const LocalizedUiText('Clear filter')),
          ]),
        ],
        const SizedBox(height: 12),
        const Divider(height: 1, color: AppColors.lightBorder),
        InkWell(key: const Key('job-expense-breakdown-toggle'),
          borderRadius: BorderRadius.circular(10),
          onTap: () => setState(() => _breakdownExpanded = !_breakdownExpanded),
          child: Padding(padding: const EdgeInsets.only(top: 13, bottom: 2),
            child: Row(children: [
              const Expanded(child: LocalizedUiText('Expense Breakdown',
                style: TextStyle(fontFamily: 'Inter', fontSize: 14,
                  color: AppColors.dark, fontWeight: FontWeight.w600))),
              Icon(_breakdownExpanded ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded, color: AppColors.primary),
            ]))),
        if (_breakdownExpanded) ...[
          const SizedBox(height: 12),
          Sign2DigitalDetailsTabs(key: const Key('expense-breakdown-tabs'),
            labels: const ['Category','Supplier','Date','Job'], selectedIndex: _group.index,
            filledSelection: true, expandToWidth: true,
            onSelected: (index) => setState(() {
              if (_group.index != index) {
                _group = _ExpenseGroup.values[index];
                _selectedGroup = null;
                _tab = 0;
              }
            })),
          const SizedBox(height: 12),
          if (entries.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 12),
              child: LocalizedUiText(range == null
                ? 'No expenses in this category' : 'No expenses in this date range',
                style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.secondaryText))),
          for (final entry in entries) ...[
            Semantics(selected: _selectedGroup == entry.key, button: true,
              child: Material(color: _selectedGroup == entry.key ? DashboardColors.paleBlue : AppColors.white,
                borderRadius: BorderRadius.circular(8),
                child: InkWell(key: ValueKey('expense-breakdown-group-${entry.key}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() {
                    _selectedGroup = _selectedGroup == entry.key ? null : entry.key;
                    _tab = 0;
                  }),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Icon(_group == _ExpenseGroup.category
                        ? Sign2DigitalExpenseCategoryIcon.iconFor(entry.value.first.category)
                        : _group == _ExpenseGroup.supplier ? Icons.storefront_outlined
                        : Icons.calendar_today_outlined, color: AppColors.primary, size: 18),
                      const SizedBox(width: 8),
                      Expanded(child: Text(_groupLabel(entry.value.first),
                        style: const TextStyle(fontFamily: 'Inter', fontSize: 13,
                          color: AppColors.dark, fontWeight: FontWeight.w500))),
                      const SizedBox(width: 8),
                      Text(_money(_sumMinor(entry.value)),
                        textAlign: TextAlign.right, style: amountStyle),
                      const SizedBox(width: 8),
                      Icon(_selectedGroup == entry.key ? Icons.check_circle_rounded
                        : Icons.chevron_right_rounded, color: AppColors.primary, size: 18),
                    ]),
                    const SizedBox(height: 8),
                    ClipRRect(borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: scopedTotal > 0 ? (_sumMinor(entry.value) / scopedTotal).clamp(0.0,1.0).toDouble() : 0.0,
                        minHeight: 5, color: AppColors.primary,
                        backgroundColor: DashboardColors.paleBlue)),
                  ]))))),
          ],
        ],
      ]),
    );
  }

  Widget _sortControl() => Align(
    alignment: Alignment.centerLeft,
    child: InkWell(
      key: const Key('expenses-sort'),
      onTap: _openFilterSort,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.tune_rounded, color: AppColors.primary, size: 21),
          const SizedBox(width: 8),
          Text(AppStrings.of(context).tr('Filter & Sort'),
            key: const Key('expenses-sort-value'),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 16,
              fontWeight: FontWeight.w600, color: AppColors.primary)),
          const SizedBox(width: 6),
          const Icon(Icons.keyboard_arrow_down_rounded,
            color: AppColors.primary),
        ]),
      ),
    ),
  );

  Widget _card(ExpenseRecord record) => Sign2DigitalEntryListCard(
    key: Key('expense-card-${record.id}'),
    leading: Sign2DigitalExpenseCategoryIcon(category: record.category),
    title: record.title,
    titleKey: Key('expense-title-${record.id}'),
    subtitle: [record.job, record.report]
      .where((part) => part.isNotEmpty).join(', '),
    dateText: _shortDate(record.date),
    trailingValue: record.formattedAmount,
    trailingKey: Key('expense-amount-${record.id}'),
    status: record.status.label,
    onTap: () => _open(record),
  );

  static String _shortDate(DateTime date) {
    const m = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug',
      'Sep','Oct','Nov','Dec'];
    return '${m[date.month - 1]} ${date.day}, ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(bottom: false, child: Column(children: [
        Sign2DigitalDashboardHeader(
          onNotificationTap: widget.onNotificationTap,
          onProfileTap: widget.onProfileTap,
        ),
        Expanded(child: Stack(children: [
            CustomScrollView(
              key: const Key('expenses-scroll'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  sliver: SliverToBoxAdapter(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_loading && _error == null) ...[
                        _expenseOverview(),
                        const SizedBox(height: 20),
                      ],
                      Stack(children: [
                        const Positioned(
                          left: 0, right: 0, bottom: 0,
                          child: Divider(height: 1, thickness: 1,
                            color: AppColors.lightBorder)),
                        Sign2DigitalDetailsTabs(
                          labels: const [
                            'All', 'To Review', 'Approved', 'Reimbursed'],
                          selectedIndex: _tab,
                          onSelected: (index) => setState(() => _tab = index),
                        ),
                      ]),
                      const SizedBox(height: 20),
                      _sortControl(),
                    ],
                  )),
                ),
                if (_loading)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator(
                      key: Key('expenses-loading'))))
                else if (_error != null)
                  SliverFillRemaining(hasScrollBody: false,
                    child: Center(child: TextButton(
                      key: const Key('expenses-retry'), onPressed: _load,
                      child: Text('$_error. Tap to retry.'))))
                else if (visible.isEmpty)
                  SliverFillRemaining(hasScrollBody: false,
                    child: Center(child: LocalizedUiText(
                      _dateRange == null || _periodExpenses.isNotEmpty
                        ? 'No expenses in this category' : 'No expenses in this date range',
                      key: const Key('expenses-empty'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontFamily: 'Inter',
                        fontSize: 14, color: AppColors.secondaryText))))
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 95),
                    sliver: SliverList.builder(
                      itemCount: visible.length,
                      itemBuilder: (context, index) => Padding(
                        padding: EdgeInsets.only(
                          bottom: index == visible.length - 1 ? 0 : 20),
                        child: _card(visible[index]),
                      ),
                    ),
                  ),
              ],
            ),
            if (ActiveCompanySession.canWrite('expenses'))
            Positioned(right: 20, bottom: 20,
              child: SizedBox(width: 50, height: 50,
                child: FloatingActionButton(
                  key: const Key('expenses-create'),
                  heroTag: 'expenses-create',
                  onPressed: _create, elevation: 3,
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.white,
                  child: const Icon(Icons.add, size: 30)))),
          ]),
        ),
      ])),
      bottomNavigationBar: Sign2DigitalBottomNavigationBar(
        selectedIndex: widget.selectedNavigationIndex,
        onSelected: _navigation),
    );
  }
}
