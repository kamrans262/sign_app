import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/widgets/sign2digital_bottom_navigation_bar.dart';
import '../../../../core/widgets/sign2digital_dashboard_header.dart';
import '../../../../core/widgets/sign2digital_entry_list_card.dart';
import '../../../../core/widgets/sign2digital_list_sort_control.dart';
import '../../../../core/widgets/sign2digital_search_field.dart';
import '../../../clients/presentation/widgets/sign2digital_details_tabs.dart';
import '../../data/demo_invoice_repository.dart';
import '../../data/remote_invoice_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../../core/services/active_company_session.dart';
import '../../domain/invoice_record.dart';
import 'add_invoice_screen.dart';
import '../../../jobs/domain/job_model.dart';
import '../../../labour/data/demo_labour_repository.dart';
import 'invoice_details_screen.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../../quotes/data/remote_quote_repository.dart';
import '../../../quotes/domain/quote_review_models.dart';

/// Entry point shared by Home and the existing quotation details screen.
Future<void> openInvoiceCreation(BuildContext context, {int? quoteId, String? jobId, JobModel? initialJob}) async {
  await Sign2DigitalNavigation.runOnce<void>(context, 'invoice-conversion', () =>
    _openInvoiceCreation(context, quoteId: quoteId, jobId: jobId, initialJob: initialJob));
}

Future<void> _openInvoiceCreation(BuildContext context, {int? quoteId, String? jobId, JobModel? initialJob}) async {
  final company = ActiveCompanySession.companyId;
  if (company == null || !ActiveCompanySession.canWrite('invoices')) return;
  if (quoteId != null && !ActiveCompanySession.canRead('quotes')) return;
  final repository = RemoteInvoiceRepository.shared;
  void notice(String message) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: LocalizedUiText(message)));
  }
  bool getActive() => context.mounted && ActiveCompanySession.companyId == company;
  try {
    final jobs = await repository.jobs();
    if (!getActive()) return;
    final scopedJobId = jobId ?? initialJob?.id;
    final JobModel? scopedJob;
    if (scopedJobId != null) {
      final matches = jobs.where((j) => j.id == scopedJobId).toList();
      if (matches.length != 1) { notice('Job is no longer available.'); return; }
      scopedJob = matches.single;
    } else {
      scopedJob = null;
    }
    QuoteReviewDraft? source;
    if (quoteId == null && ActiveCompanySession.canRead('quotes')) {
      final quotes = await RemoteQuoteRepository.shared.listQuotes();
      if (!getActive()) return;
      final options = quotes.where((q) => q.serverId != null &&
          q.approvedLocally && q.currency == 'CHF' &&
          (scopedJob == null || (q.clientId == scopedJob.clientId && (q.jobId == null || q.jobId == scopedJob.id)))).toList();
      final selected = await Sign2DigitalSelectionSheet.showCustom<String>(
        context: context, title: 'Create Invoice',
        subtitle: 'Select a quotation or create an invoice manually',
        icon: Icons.receipt_long_outlined, isScrollControlled: true,
        builder: (sheet) => SafeArea(child: SizedBox(
          height: MediaQuery.sizeOf(sheet).height * .55,
          child: ListView(children: [
            ListTile(leading: const Icon(Icons.add),
              title: const LocalizedUiText('Create Invoice Manually',
                style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () => Navigator.of(sheet).pop('manual')),
            for (final quote in options)
              ListTile(title: Text(quote.quoteNumber,
                style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(quote.clientName),
                onTap: () => Navigator.of(sheet).pop(quote.serverId.toString())),
          ]),
        )),
      );
      if (!getActive() || selected == null) return;
      if (selected != 'manual') quoteId = int.tryParse(selected);
    }
    JobModel? job = scopedJob;
    final items = <InvoiceLineItem>[];
    if (quoteId != null) {
      final selectedQuote = await RemoteQuoteRepository.shared.getQuote(quoteId);
      source = selectedQuote;
      if (!getActive()) return;
      if (!selectedQuote.approvedLocally || selectedQuote.currency != 'CHF' || selectedQuote.serverId != quoteId || selectedQuote.clientId == null) {
        notice('Only approved CHF quotations can be converted into invoices.');
        return;
      }
      if (scopedJob != null && (selectedQuote.clientId != scopedJob.clientId ||
          (selectedQuote.jobId != null && selectedQuote.jobId != scopedJob.id))) {
        notice('The quotation job is no longer available.'); return;
      }
      // Standalone quotes convert directly; linked quotes keep their exact job.
      if (selectedQuote.jobId != null) {
        final matching = jobs.where((j) => j.clientId == selectedQuote.clientId &&
            j.id == selectedQuote.jobId).toList();
        if (matching.length != 1) {
          notice('The quotation job is no longer available.');
          return;
        }
        job = matching.single;
      }
      for (final item in selectedQuote.items) {
        final line = InvoiceLineItem(description: quoteWorkItemDocumentText(item),
          quantity: int.tryParse(item.quantity.trim()) ?? 0,
          unitPriceMinor: item.priceMinor);
        if (!line.valid || line.unitPriceMinor == null || line.description.length > 1000) {
          notice('Review the quotation work items before creating an invoice.');
          return;
        }
        items.add(line);
      }
      if (items.isEmpty) {
        notice('Review the quotation work items before creating an invoice.');
        return;
      }
    }
    if (!getActive()) return;
    await Sign2DigitalNavigation.open<InvoiceRecord>(context, AddInvoiceScreen(
      repository: repository, jobs: jobs, initialJob: job,
      sourceQuote: source, initialItems: items,
      initialIban: source?.payment?.iban ?? '',
      vatBasisPoints: source?.vatBasisPoints ?? 0,
    ));
  } catch (_) {
    notice('Unable to load approved invoice sources.');
  }
}


enum InvoiceSort {
  newest('Date (newest)'),
  oldest('Date (oldest)'),
  highest('Amount (highest)'),
  lowest('Amount (lowest)');

  const InvoiceSort(this.label);
  final String label;
}

class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({
    super.key, this.repository, this.onInvoiceTap, this.onCreateInvoice,
    this.onNavigationSelected, this.onNotificationTap, this.onProfileTap,
    this.selectedNavigationIndex = 4,
    this.jobId,
    this.initialJob,
  });

  final InvoiceRepository? repository;
  final ValueChanged<InvoiceRecord>? onInvoiceTap;
  final VoidCallback? onCreateInvoice;
  final ValueChanged<int>? onNavigationSelected;
  final VoidCallback? onNotificationTap;
  final VoidCallback? onProfileTap;
  final int selectedNavigationIndex;
  /// A Job Details route filters this screen to its persisted job ID.
  final String? jobId;
  final JobModel? initialJob;

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  final _search = TextEditingController();
  late InvoiceRepository _repository;
  List<InvoiceRecord> _all = [];
  bool _loading = true;
  String? _error;
  int _tab = 0;
  InvoiceSort _sort = InvoiceSort.newest;
  int _loadSerial=0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ??
        (!MobileAuthRepository.shared.isSignedIn &&
            ActiveCompanySession.companyId==null
            ? const DemoInvoiceRepository() : RemoteInvoiceRepository.shared);
    ActiveCompanySession.selected.addListener(_companyChanged);
    _load();
  }

  @override
  void dispose() {
    ActiveCompanySession.selected.removeListener(_companyChanged);
    _search.dispose();
    super.dispose();
  }

  void _companyChanged() {
    if(!mounted)return;
    if(widget.repository==null){
      _repository=(!MobileAuthRepository.shared.isSignedIn &&
          ActiveCompanySession.companyId==null)
          ?const DemoInvoiceRepository():RemoteInvoiceRepository.shared;
    }
    setState((){
      _all=[];
      _loading=true;
      _error=null;
    });
    _load();
  }

  Future<void> _load() async {
    final serial=++_loadSerial;
    final company=ActiveCompanySession.companyId;
    if (!mounted) { return; }
    setState(() { _loading = true; _error = null; });
    try {
      final records = await _repository.listInvoices();
      if (!mounted||serial!=_loadSerial||
          ActiveCompanySession.companyId!=company) { return; }
      setState(() { _all = records; _loading = false; });
    } catch (_) {
      if (!mounted||serial!=_loadSerial||
          ActiveCompanySession.companyId!=company) { return; }
      setState(() {
        _error = 'Unable to load invoices';
        _loading = false;
      });
    }
  }

  List<InvoiceRecord> get _visible {
    final list = _all.where((item) =>
        (widget.jobId == null || item.jobId == widget.jobId) &&
        (_tab == 0 || item.status == InvoiceStatus.values[_tab - 1] ||
          // Pending includes partially settled invoices; keep six approved tabs.
          (_tab == 3 && item.status == InvoiceStatus.partiallyPaid)) &&
        item.matches(_search.text)).toList();
    list.sort((a, b) {
      int result = switch (_sort) {
        InvoiceSort.newest => b.date.compareTo(a.date),
        InvoiceSort.oldest => a.date.compareTo(b.date),
        InvoiceSort.highest => b.amount.compareTo(a.amount),
        InvoiceSort.lowest => a.amount.compareTo(b.amount),
      };
      return result == 0 ? a.id.compareTo(b.id) : result;
    });
    return list;
  }

  Future<void> _selectSort() async {
    final choice = await showSign2DigitalBottomSheet<InvoiceSort>(
      context: context,
      builder: (sheet) => SafeArea(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: LocalizedUiText('Sort By')),
          for (final sort in InvoiceSort.values)
            ListTile(
              key: Key('invoice-sort-${sort.name}'),
              title: Text(AppStrings.of(sheet).tr(sort.label)),
              trailing: _sort == sort
                  ? const Icon(Icons.check, color: AppColors.primary) : null,
              onTap: () => Navigator.of(sheet).pop(sort),
            ),
        ],
      )),
    );
    if (choice != null && mounted) {
      setState(() => _sort = choice);
    }
  }

  void _notice(String message) {
    if (!mounted) { return; }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: LocalizedUiText(message)));
  }

  Future<void> _open(InvoiceRecord invoice) async {
    await Sign2DigitalNavigation.runOnce<void>(
      context, 'invoice-details:${invoice.id}',
      () => _openInvoice(invoice),
    );
  }

  Future<void> _openInvoice(InvoiceRecord invoice) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.onInvoiceTap != null) {
      widget.onInvoiceTap!(invoice);
      return;
    }
    var selected=invoice;
    if(_repository is RemoteInvoiceRepository){
      try{
        selected=await (_repository as RemoteInvoiceRepository)
            .invoiceDetail(invoice.id);
      }catch(_){
        _notice('Unable to load verified invoice details.');
        return;
      }
    }
    if(!mounted)return;
    await Sign2DigitalNavigation.push<void>(context,
      MaterialPageRoute<void>(
        builder: (_) => InvoiceDetailsScreen(
          invoice: selected,
          repository: _repository,
          selectedNavigationIndex: widget.selectedNavigationIndex,
          onNavigationSelected: widget.onNavigationSelected,
        ),
      ),
    );
    if (mounted) { await _load(); }
  }

  Future<void> _create() async {
    await Sign2DigitalNavigation.runOnce<void>(
      context, 'invoice-create', _createInvoice,
    );
  }

  Future<void> _createInvoice() async {
    if (widget.onCreateInvoice != null) {
      widget.onCreateInvoice!();
      return;
    }
    if (_repository == RemoteInvoiceRepository.shared) {
      await openInvoiceCreation(context, jobId: widget.jobId, initialJob: widget.initialJob);
      if (mounted) await _load();
      return;
    }
    final company=ActiveCompanySession.companyId;
    List<JobModel>? jobs;
    if(_repository is RemoteInvoiceRepository){
      try{
        jobs=await (_repository as RemoteInvoiceRepository).jobs();
      }catch(_){
        _notice('Unable to load current jobs.');
        return;
      }
    }
    if (widget.jobId != null) {
      jobs ??= LabourDemoJobs.all;
      jobs = jobs.where((job) => job.id == widget.jobId).toList();
      if (jobs.isEmpty) { _notice('Job is no longer available.'); return; }
    }
    if(!mounted||company!=ActiveCompanySession.companyId)return;
    final draft = await Sign2DigitalNavigation.push<InvoiceRecord>(context,
      MaterialPageRoute<InvoiceRecord>(
        builder: (_) => AddInvoiceScreen(
          jobs:jobs,
          initialJob: widget.initialJob ?? (widget.jobId == null ? null : jobs?.first),
          repository: _repository,
          selectedNavigationIndex: widget.selectedNavigationIndex,
          onNavigationSelected: widget.onNavigationSelected,
        ),
      ),
    );
    if (draft == null || !mounted) { return; }
    // The create route awaited repository.saveDraft before returning.
    // Do not save twice (or falsely report a duplicate as an error).
    await _load();
    if (mounted && draft.lifecycleStatus == 'draft') { _notice('Invoice draft saved.'); }
  }

  void _navigation(int index) {
    if (Sign2DigitalNavigation.selectDashboardTab(context, index)) return;
    if (widget.onNavigationSelected == null) {
      Navigator.of(context).maybePop();
      return;
    }
    Navigator.of(context).pop();
    widget.onNavigationSelected!(index);
  }

  Widget _sortControl() => Sign2DigitalListSortControl(
    key: const Key('invoices-sort'),
    value: _sort.label,
    valueKey: const Key('invoices-sort-value'),
    onTap: _selectSort,
  );

  Widget _card(InvoiceRecord record) => LayoutBuilder(
    builder: (context, constraints) {
      // Keep the full Figma layout on standard phones; compact narrowly.
      final compact = constraints.maxWidth < 300;
      return Sign2DigitalEntryListCard(
    key: Key('invoice-card-${record.id}'),
    shadow: true,
    leading: CircleAvatar(
      radius: compact ? 16 : 20,
      backgroundColor: const Color(0xFFE3ECF0),
      child: SvgPicture.asset('assets/icons/description.svg',
        width: compact ? 20 : 24, height: compact ? 20 : 24,
        colorFilter: const ColorFilter.mode(
          AppColors.primary, BlendMode.srcIn)),
    ),
    title: '${AppStrings.of(context).tr('Invoice')} # ${record.number}',
    titleKey: Key('invoice-title-${record.id}'),
    subtitle: [record.clientName, if (record.project.trim().isNotEmpty) record.project].join('\n'),
    dateText: AppDisplayFormats.date(context, record.date, english: _shortDate(record.date)),
    trailingValue: record.formattedAmount,
    trailingKey: Key('invoice-amount-${record.id}'),
    status: record.awaitingCustomerSignature ? 'Awaiting Signature' : (compact && record.status == InvoiceStatus.pending
        ? 'Pending' : record.status.label),
    onTap: () => _open(record),
      );
    },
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
        Expanded(child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Stack(children: [
            CustomScrollView(
              key: const Key('invoices-scroll'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  sliver: SliverToBoxAdapter(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Sign2DigitalSearchField(
                        controller: _search,
                        hintText: 'Search Invoices',
                        onChanged: (_) => setState(() {}),
                        onTrailingTap: () =>
                          FocusManager.instance.primaryFocus?.unfocus()),
                      const SizedBox(height: 20),
                      Stack(children: [
                        const Positioned(
                          left: 0, right: 0, bottom: 0,
                          child: Divider(height: 1, thickness: 1,
                            color: AppColors.lightBorder)),
                        Sign2DigitalDetailsTabs(
                          labels: const [
                            'All', 'Draft', 'Sent', 'Pending', 'Paid', 'Overdue',
                            'Partially Paid'],
                          horizontalPadding: 15,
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
                      key: Key('invoices-loading'))))
                else if (_error != null)
                  SliverFillRemaining(hasScrollBody: false,
                    child: Center(child: TextButton(
                      key: const Key('invoices-retry'), onPressed: _load,
                      child: Text('$_error. Tap to retry.'))))
                else if (visible.isEmpty)
                  SliverFillRemaining(hasScrollBody: false,
                    child: Center(child: Text(
                      _search.text.trim().isNotEmpty
                          ? 'No invoices match your search'
                          : 'No invoices in this category',
                      key: const Key('invoices-empty'),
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
            if (ActiveCompanySession.canWrite('invoices'))
            Positioned(right: 20, bottom: 20,
              child: SizedBox(width: 50, height: 50,
                child: FloatingActionButton(
                  key: const Key('invoices-create'),
                  heroTag: 'invoices-create',
                  onPressed: _create, elevation: 3,
                  backgroundColor: AppColors.primary,
                  foregroundColor: AppColors.white,
                  child: const Icon(Icons.add, size: 30)))),
          ]),
        ))),
      ])),
      bottomNavigationBar: Sign2DigitalBottomNavigationBar(
        selectedIndex: widget.selectedNavigationIndex,
        onSelected: _navigation),
    );
  }
}
