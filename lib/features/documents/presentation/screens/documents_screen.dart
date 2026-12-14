import 'package:sign2digital/core/localization/app_strings.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/services/active_company_session.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import 'package:file_picker/file_picker.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_search_field.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../clients/presentation/widgets/sign2digital_details_tabs.dart';
import 'document_details_screen.dart';
import '../../../invoices/data/remote_invoice_repository.dart';
import '../../../invoices/domain/invoice_record.dart';
import '../../../invoices/presentation/screens/invoice_details_screen.dart';
import 'general_document_details_screen.dart';
import 'create_addendum_screen.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_summary_card.dart';
import '../../../quotes/presentation/screens/create_quote_screen.dart';
import '../../../quotes/data/signed_quote_file_store.dart';
import '../../data/remote_document_repository.dart';
import '../../data/remote_addendum_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../data/demo_document_repository.dart';
import '../../domain/document_record.dart';
import '../../domain/document_browse_options.dart';
import '../../domain/addendum_signature_request.dart';
import '../../domain/addendum_draft.dart';

/// Documents tab content inside the existing dashboard header/navigation shell.
class DocumentsScreen extends StatefulWidget {
  const DocumentsScreen({
    super.key,
    this.repository,
    this.onDocumentTap,
    this.initialCategory,
    this.refreshRevision = 0,
    this.requestAddendumSignature,
    this.jobId,
    this.invoiceRepository,
    this.quotesOnly = false,
  });

  final DocumentRepository? repository;
  final InvoiceRepository? invoiceRepository;
  final ValueChanged<DocumentRecord>? onDocumentTap;
  /// Optional deep link from Home; the usual Documents tab starts at All.
  final DocumentCategory? initialCategory;
  final int refreshRevision;
  final AddendumSignatureRequestService? requestAddendumSignature;
  /// Optional job-scoped route opened from Job Details.
  final String? jobId;
  final bool quotesOnly;

  @override
  State<DocumentsScreen> createState() => _DocumentsScreenState();
}

/// Display only the latest verified signed document card for each quotation.
/// Source quotes and older signed artifacts remain intact on Laravel.
List<DocumentRecord> latestQuotationCards(List<DocumentRecord> documents) {
  String identity(DocumentRecord item) =>
      '${item.number.trim().toUpperCase()}|${item.jobId?.trim() ?? ''}';
  bool original(DocumentRecord item) =>
      item.category == DocumentCategory.quotes &&
      RegExp(r'^quote-[1-9][0-9]*$').hasMatch(item.id);
  bool signed(DocumentRecord item) =>
      item.category == DocumentCategory.quotes &&
      RegExp(r'^signed-[1-9][0-9]*$').hasMatch(item.id) &&
      item.status.toLowerCase() == 'signed' &&
      item.verifiedSignedPdfAvailable;
  final latest = <String, DocumentRecord>{};
  for (final item in documents.where(signed)) {
    final previous = latest[identity(item)];
    if (previous == null || item.timestamp.isAfter(previous.timestamp) ||
        (item.timestamp.isAtSameMomentAs(previous.timestamp) &&
         (int.tryParse(item.id.substring(7)) ?? 0) >
         (int.tryParse(previous.id.substring(7)) ?? 0))) {
      latest[identity(item)] = item;
    }
  }
  return documents.where((item) {
    if (original(item) && latest.containsKey(identity(item))) return false;
    if (signed(item) && latest[identity(item)]?.id != item.id) return false;
    return true;
  }).toList(growable: false);
}
class _DocumentsScreenState extends State<DocumentsScreen> {
  final TextEditingController _search = TextEditingController();
  late final DocumentRepository _repository;
  List<DocumentRecord> _documents = const [];
  Map<String, InvoiceRecord> _invoices = const {};
  int _loadGeneration = 0;
  DocumentCategory? _category;
  DocumentBrowseType _advancedType = DocumentBrowseType.all;
  DocumentSortOrder _sort = DocumentSortOrder.asListed;
  bool _loading = true;
  String? _error;
  bool _invoiceLoadFailed = false;

  // Temporarily hide inactive categories from the main Documents tab.
  // Keep job-scoped entry points and stored documents intact.
  static const _mainTabs = ['All', 'Quotes', 'Invoices'];
  static const _mainTabCategories = <DocumentCategory?>[
    null, DocumentCategory.quotes, DocumentCategory.invoices,
  ];
  static const _jobTabs = ['All', 'Quotes', 'Contacts', 'Reports', 'Addends', 'Invoices'];
  static const _jobTabCategories = <DocumentCategory?>[
    null, DocumentCategory.quotes, DocumentCategory.contacts,
    DocumentCategory.reports, DocumentCategory.addends, DocumentCategory.invoices,
  ];
  List<String> get _tabs => widget.jobId == null ? _mainTabs : _jobTabs;
  List<DocumentCategory?> get _tabCategories =>
      widget.jobId == null ? _mainTabCategories : _jobTabCategories;
  DocumentCategory? get _initialCategory => widget.quotesOnly
      ? DocumentCategory.quotes
      : _tabCategories.contains(widget.initialCategory)
          ? widget.initialCategory : null;
  int get _tabIndex => _tabCategories.contains(_category) ? _tabCategories.indexOf(_category) : 0;
  InvoiceRepository get _invoiceRepository => widget.invoiceRepository ?? RemoteInvoiceRepository.shared;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ??
        (MobileAuthRepository.shared.isSignedIn
            ? RemoteDocumentRepository.shared : const DemoDocumentRepository());
    _category = _initialCategory;
    _load();
  }

  @override
  void didUpdateWidget(covariant DocumentsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialCategory != widget.initialCategory ||
        oldWidget.jobId != widget.jobId || oldWidget.quotesOnly != widget.quotesOnly) {
      setState(() => _category = _initialCategory);
    }
    if (oldWidget.refreshRevision != widget.refreshRevision ||
        oldWidget.jobId != widget.jobId || oldWidget.invoiceRepository != widget.invoiceRepository) {
      _load();
    }
  }

  Future<List<DocumentRecord>> _liveDocuments() =>
      RemoteDocumentRepository.shared.listDocuments(jobId: widget.jobId);

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final company = ActiveCompanySession.companyId;
    setState(() {
      _loading = true;
      _error = null;
      _invoiceLoadFailed = false;
    });
    try {
      final records = widget.repository == null &&
              MobileAuthRepository.shared.isSignedIn
          ? await _liveDocuments()
          : await _repository.listDocuments();
      if (!mounted || generation != _loadGeneration || company != ActiveCompanySession.companyId) return;
      final live = MobileAuthRepository.shared.isSignedIn && (_repository is RemoteDocumentRepository);
      var invoices = <InvoiceRecord>[];
      var invoiceLoadFailed = false;
      if (!widget.quotesOnly && (live || widget.invoiceRepository != null) && ActiveCompanySession.canRead('invoices')) {
        try {
          invoices = await _invoiceRepository.listInvoices();
        } catch (error) {
          // An invoice endpoint failure must not hide successfully loaded quotes.
          debugPrint('Documents: invoice listing failed (${error.runtimeType})');
          invoiceLoadFailed = true;
        }
      }
      if (!mounted || generation != _loadGeneration || company != ActiveCompanySession.companyId) return;
      final scoped = invoices.where((i) => widget.jobId == null || i.jobId == widget.jobId).toList();
      final invoiceRecords = <DocumentRecord>[
        for (final invoice in scoped) DocumentRecord(
          id: invoice.id, category: DocumentCategory.invoices,
          number: invoice.number, title: 'Invoice # ${invoice.number}',
          project: invoice.project, customer: invoice.clientName,
          timestamp: invoice.createdAt ?? invoice.date,
          status: invoice.awaitingCustomerSignature ? 'Awaiting Signature' : invoice.status.label,
          demoOnly: invoice.demoOnly, jobId: invoice.jobId,
          createdAt: invoice.createdAt, updatedAt: invoice.updatedAt),
      ];
      final invoiceIds = scoped.map((i) => i.id).toSet();
      final merged = [...records.where((d) => !invoiceIds.contains(d.id) &&
          (!invoiceLoadFailed || d.category != DocumentCategory.invoices)), ...invoiceRecords];
      if (scoped.isNotEmpty) merged.sort((a,b) => b.timestamp.compareTo(a.timestamp));
      setState(() {
        _invoiceLoadFailed = invoiceLoadFailed;
        _invoices = {for (final i in scoped) i.id: i};
        _documents = latestQuotationCards(merged);
        _loading = false;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration || company != ActiveCompanySession.companyId) return;
      setState(() {
        _loading = false;
        _error = 'Documents could not be loaded';
      });
    }
  }

  void _selectCategory(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _category = _tabCategories[index];
      _advancedType = DocumentBrowseType.all;
    });
  }

  void _openDocumentFilters() {
    FocusManager.instance.primaryFocus?.unfocus();
    showSign2DigitalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .8,
          ),
          child: ListView(
            key: const Key('documents-filter-sheet'),
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 14),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: LocalizedUiText('Filter documents', style: TextStyle(
                  fontFamily: 'Inter', fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dark,
                )),
              ),
              for (final type in DocumentBrowseType.values)
                ListTile(
                  key: Key('documents-filter-${type.name}'),
                  title: Text(type.label),
                  trailing: type == _advancedType
                      ? const Icon(Icons.check, color: AppColors.primary)
                      : null,
                  onTap: () {
                    setState(() {
                      _advancedType = type;
                      _category = null;
                    });
                    Navigator.pop(sheetContext);
                  },
                ),
              const Divider(),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: LocalizedUiText('Sort documents', style: TextStyle(
                  fontFamily: 'Inter', fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.dark,
                )),
              ),
              for (final option in DocumentSortOrder.values)
                ListTile(
                  key: Key('documents-sort-${option.name}'),
                  title: Text(option.label),
                  trailing: option == _sort
                      ? const Icon(Icons.check, color: AppColors.primary)
                      : null,
                  onTap: () {
                    setState(() => _sort = option);
                    Navigator.pop(sheetContext);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _createJobAddendum() async {
    if (widget.jobId == null || !ActiveCompanySession.canWrite('documents')) {
      return;
    }
    // Addenda are derived only from the exact verified signed original for
    // this job, never from the newest unrelated company document.
    final sources = _documents.where((record) =>
        record.id.startsWith('signed-') &&
        record.status.toLowerCase() == 'signed' &&
        record.verifiedSignedPdfAvailable &&
        record.jobId == widget.jobId).toList();
    if (sources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('A signed document for this job is required '
            'before creating an addendum.'),
      ));
      return;
    }
    await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
      builder: (_) => CreateAddendumScreen(
        jobId: widget.jobId,
        linkedDocument: sources.length == 1 ? sources.single : null,
        repository: _repository,
        requestAddendumSignature: widget.requestAddendumSignature,
      ),
    ));
    if (mounted) await _load();
  }

  Future<void> _uploadPdf() async {
    try {
      final chosen = await FilePicker.pickFiles(
        type: FileType.custom, allowedExtensions: ['pdf'],
        withData: true,
      );
      if (chosen == null || chosen.files.isEmpty || !mounted) return;
      final file = chosen.files.single;
      if (file.bytes == null || file.bytes!.isEmpty) {
        throw const FormatException('The selected PDF could not be read.');
      }
      final category = await showSign2DigitalBottomSheet<DocumentCategory>(
        context: context,
        builder: (sheet) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 14),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                child: LocalizedUiText('Document category', style: TextStyle(
                  fontFamily: 'Inter', fontSize: 18,
                  fontWeight: FontWeight.w600, color: AppColors.dark,
                )),
              ),
              for (final category in [
                DocumentCategory.reports, DocumentCategory.addends,
                DocumentCategory.receipts, DocumentCategory.invoices,
                DocumentCategory.contacts, DocumentCategory.other,
              ])
                ListTile(
                  title: Text(AppStrings.of(sheet).tr(category.name)),
                  onTap: () => Navigator.pop(sheet, category),
                ),
            ],
          ),
        ),
      );
      if (category == null || !mounted) return;
      final name = file.name;
      final title = name.replaceFirst(RegExp(r'\.pdf$', caseSensitive: false), '');
      await RemoteDocumentRepository.shared.uploadPdf(
        name: name, bytes: file.bytes!, title: title,
        category: category, jobId: widget.jobId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('Document uploaded securely.'),
      ));
      await _load();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('Could not upload this document PDF.'),
      ));
    }
  }

  Future<void> _openDocument(DocumentRecord record) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final handler = widget.onDocumentTap;
    if (handler != null) {
      handler(record);
      return;
    }
    final invoice = _invoices[record.id];
    if (invoice != null && record.category == DocumentCategory.invoices) {
      if (!ActiveCompanySession.canRead('invoices')) return;
      final company = ActiveCompanySession.companyId;
      try {
        final detail = _invoiceRepository is RemoteInvoiceRepository
          ? await _invoiceRepository.invoiceDetail(invoice.id) : invoice;
        if (!mounted || company != ActiveCompanySession.companyId) return;
        await Sign2DigitalNavigation.open<void>(context, InvoiceDetailsScreen(
          invoice: detail, repository: _invoiceRepository, fromDocuments: true));
        if (mounted && company == ActiveCompanySession.companyId) await _load();
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: LocalizedUiText('Could not open document details.')));
      }
      return;
    }
    final live = MobileAuthRepository.shared.isSignedIn &&
        (widget.repository == null ||
            widget.repository is RemoteDocumentRepository);
    var selected = record;
    if (live && RegExp(r'^(quote|signed|managed|addendum)-[1-9][0-9]*$')
        .hasMatch(record.id)) {
      try {
        selected = await RemoteDocumentRepository.shared.details(record.id);
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: LocalizedUiText('Could not open document details.'),
        ));
        return;
      }
      if (!mounted) return;
    }
    final general = RegExp(r'^general-([1-9][0-9]*)$')
        .firstMatch(selected.id);
    if (general != null) {
      await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
        builder: (_) => GeneralDocumentDetailsScreen(
          documentId: int.parse(general.group(1)!),
          summary: selected),
      ));
      if (mounted) await _load();
      return;
    }
    if (selected.addendumDraftId != null &&
        ActiveCompanySession.canWrite('documents') &&
        AddendumDraftSession.load(selected.addendumDraftId!)
                ?.isCreatedLocally != true) {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => CreateAddendumScreen(
          draftId: selected.addendumDraftId,
          jobId: widget.jobId,
          repository: _repository,
          requestAddendumSignature: widget.requestAddendumSignature,
        ),
      ));
    } else {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => DocumentDetailsScreen(
          documentId: selected.id,
          document: selected,
          loadDocument: live ? RemoteDocumentRepository.shared.details : null,
          requestAddendumSignature: widget.requestAddendumSignature ??
              (live ? RemoteAddendumRepository.shared.requestSignature : null),
          onApproveAddendum: live ? (record) async {
            final id = int.parse(record.id.substring('addendum-'.length));
            final saved = await RemoteAddendumRepository.shared.get(id);
            await RemoteAddendumRepository.shared.approve(saved);
            return RemoteDocumentRepository.shared.details(record.id);
          } : null,
          onAddVersion: live ? RemoteDocumentRepository.shared.addVersion : null,
          onAddAttachment: live ? RemoteDocumentRepository.shared.addAttachment : null,
          onDownloadAttachment: live
              ? RemoteDocumentRepository.shared.downloadAttachment : null,
          loadSignedPdf: (selectedRecord) async {
            if (live && RegExp(r'^(quote|signed|managed|addendum)-[1-9][0-9]*$')
                .hasMatch(selectedRecord.id)) {
              return RemoteDocumentRepository.shared.downloadPdf(selectedRecord);
            }
            final files = await SignedQuoteFileStore.shared.list();
            final exact = files.where(
              (file) => file.documentId == selectedRecord.id,
            ).toList();
            if (exact.length == 1) {
              return SignedQuoteFileStore.shared.read(exact.single);
            }
            final quote = selectedRecord.quote;
            if (quote == null || quote.jobId == null ||
                !selectedRecord.verifiedSignedPdfAvailable) {
              return null;
            }
            final linked = files.where((file) =>
                file.quoteId == quote.id && file.jobId == quote.jobId).toList()
              ..sort((a, b) => b.signedAt.compareTo(a.signedAt));
            if (linked.isEmpty) return null;
            return SignedQuoteFileStore.shared.read(linked.first);
          },
        ),
      ));
    }
    if (mounted) await _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = browseDocuments(
      _documents,
      mainTab: widget.quotesOnly ? DocumentCategory.quotes : _category,
      type: _advancedType,
      order: _sort,
      query: _search.text,
    ).where((record) {
      final jobId = widget.jobId;
      if (jobId == null) return true;
      if (record.jobId == jobId || record.quote?.jobId == jobId) return true;
      if (record.id.startsWith('m8-signed-') && record.project == jobId) {
        return true;
      }
      final draftId = record.addendumDraftId;
      return draftId != null &&
          AddendumDraftSession.load(draftId)?.linkedJobId == jobId;
    }).toList();

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth:
            MediaQuery.sizeOf(context).width >= 900 ? double.infinity : 720),
        child: CustomScrollView(
          key: const Key('documents-scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Sign2DigitalSearchField(
                      controller: _search,
                      hintText: 'Search documents',
                      onChanged: (_) => setState(() {}),
                      onTrailingTap: widget.quotesOnly
                          ? () => FocusManager.instance.primaryFocus?.unfocus()
                          : _openDocumentFilters,
                    ),
                    if (widget.jobId != null &&
                        widget.initialCategory == DocumentCategory.addends &&
                        ActiveCompanySession.canWrite('documents')) ...[
                      const SizedBox(height: 15),
                      Sign2DigitalPrimaryButton(
                        key: const Key('job-addenda-create'),
                        label: 'Create Addendum',
                        height: 48,
                        leading: const Icon(Icons.add, size: 20,
                          color: AppColors.white),
                        onPressed: _createJobAddendum,
                      ),
                    ],
                    if (widget.quotesOnly && ActiveCompanySession.canWrite('quotes')) ...[
                      const SizedBox(height: 15),
                      Sign2DigitalPrimaryButton(
                        label: 'Create Quote', height: 48,
                        onPressed: () async {
                          await CreateQuoteScreen.openReview(context);
                          if (mounted) await _load();
                        },
                      ),
                    ],
                    if (!widget.quotesOnly && widget.repository == null &&
                        MobileAuthRepository.shared.isSignedIn &&
                        ActiveCompanySession.canWrite('documents')) ...[
                      const SizedBox(height: 15),
                      Sign2DigitalPrimaryButton(
                        key: const Key('documents-upload-pdf'),
                        label: 'Upload PDF',
                        height: 48,
                        leading: const Icon(
                          Icons.upload_file_outlined,
                          size: 20, color: AppColors.white,
                        ),
                        onPressed: _uploadPdf,
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (!widget.quotesOnly) Stack(
                      children: [
                        const Positioned(
                          left: 0, right: 0, bottom: 0,
                          child: Divider(height: 1, thickness: 1,
                            color: AppColors.lightBorder),
                        ),
                        Sign2DigitalDetailsTabs(
                          labels: _tabs,
                          expandToWidth: widget.jobId == null,
                          selectedIndex: _tabIndex,
                          onSelected: _selectCategory,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (!_loading && _invoiceLoadFailed && (_category == null || _category == DocumentCategory.invoices))
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                sliver: SliverToBoxAdapter(child: TextButton(
                  key: const Key('documents-invoices-retry'),
                  onPressed: _load,
                  child: const LocalizedUiText('Invoices could not be loaded. Tap to retry.'),
                )),
              ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: CircularProgressIndicator(
                    key: Key('documents-loading'),
                  ),
                ),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: TextButton(
                    key: const Key('documents-retry'),
                    onPressed: _load,
                    child: Text('$_error. Tap to retry.'),
                  ),
                ),
              )
            else if (visible.isEmpty && !(_invoiceLoadFailed && (_category == null || _category == DocumentCategory.invoices)))
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _search.text.trim().isNotEmpty
                          ? 'No documents match your search'
                          : _category == null &&
                              _advancedType == DocumentBrowseType.all
                              ? 'No documents yet'
                              : 'No documents in this category',
                      key: const Key('documents-empty'),
                      style: const TextStyle(
                        fontFamily: 'Inter', fontSize: 14,
                        color: AppColors.secondaryText,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (context, index) {
                    final record = visible[index];
                    return Padding(
                      key: ValueKey(record.id),
                      padding: EdgeInsets.only(
                        bottom: index == visible.length - 1 ? 0 : 20,
                      ),
                      child: Sign2DigitalQuoteSummaryCard(
                        key: Key('document-card-${record.id}'),
                        quoteNumber: record.number,
                        titleOverride: _invoices.containsKey(record.id)
                          ? '${AppStrings.of(context).tr('Invoice')} # ${record.number}' : record.title,
                        projectName: _invoices.containsKey(record.id) && record.project.isEmpty
                            ? AppStrings.of(context).tr('Not linked to a job') : record.project,
                        amountText: _invoices[record.id]?.formattedAmount,
                        customerName: record.customer,
                        documentDate: record.timestamp,
                        status: record.status,
                        subtitleGap: 5,
                        listStyle: true,
                        onTap: () => _openDocument(record),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
