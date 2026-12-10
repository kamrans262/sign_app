import 'package:sign2digital/core/localization/app_strings.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:printing/printing.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/sign2digital_bottom_navigation_bar.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../domain/job_details_model.dart';
import 'job_photos_screen.dart';
import 'job_notes_screen.dart';
import '../../domain/job_model.dart';
import '../../../quotes/presentation/screens/create_quote_screen.dart';
import '../../../quotes/data/remote_quote_repository.dart';
import '../../../quotes/presentation/screens/review_quote_screen.dart';
import '../../../quotes/presentation/screens/quote_preview_screen.dart';
import '../../../documents/presentation/screens/documents_screen.dart';
import '../../../documents/presentation/screens/document_details_screen.dart';
import '../../../documents/presentation/screens/create_addendum_screen.dart';
import '../../../documents/data/remote_document_repository.dart';
import '../../../documents/data/remote_addendum_repository.dart';
import '../../../documents/data/demo_document_repository.dart';
import '../widgets/job_addenda_bottom_sheet.dart';
import '../../../documents/presentation/screens/reports_screen.dart';
import '../../../expenses/presentation/screens/expenses_screen.dart';
import '../../../deposits/presentation/screens/deposits_screen.dart';
import '../../../invoices/presentation/screens/invoices_screen.dart';
import '../../../labour/presentation/screens/time_labour_screen.dart';
import '../../../reminders/presentation/screens/reminders_screen.dart';
import '../../../reminders/domain/reminder_record.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../documents/domain/document_record.dart';
import '../../../quotes/data/signed_quote_file_store.dart';
import '../../../clients/domain/client_profile.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../widgets/sign2digital_job_financial_card.dart';
import '../widgets/sign2digital_job_progress_indicator.dart';
import '../widgets/sign2digital_job_section_card.dart';
import '../widgets/sign2digital_job_status_badge.dart';
import '../widgets/sign2digital_remaining_balance_card.dart';
import '../../widgets/m14_verified_job_expenses.dart';
import '../../data/remote_job_repository.dart';

/// Job-specific details on a separate route. The underlying dashboard shell
/// keeps its selected filter/search state and bottom bar is never duplicated.
class JobDetailsScreen extends StatefulWidget {
  const JobDetailsScreen({
    super.key,
    required this.job,
    this.details,
    this.onSectionTap,
    this.onTabSelected,
    this.companyId,
    this.client,
    this.onManageJob,
  });

  final JobModel job;
  final JobDetailsModel? details;
  final ValueChanged<JobSection>? onSectionTap;
  final ValueChanged<int>? onTabSelected;
  /// Selected issuer from the dashboard; null for independent previews.
  final String? companyId;
  /// Resolved from the real local client ID, never a name-only match.
  final ClientProfile? client;
  /// Only supplied for authenticated, persisted jobs. Demo layout unchanged.
  final Future<bool> Function(JobModel job, String action)? onManageJob;

  @override
  State<JobDetailsScreen> createState() => _JobDetailsScreenState();
}

class _JobDetailsScreenState extends State<JobDetailsScreen> {
  JobDetailsModel? _freshDetails;
  int _financialLoadSerial = 0;

  // The backend refresh includes the current derived progress percentage.
  JobModel get job => _freshDetails?.job ?? widget.job;
  JobDetailsModel? get details => _freshDetails ?? widget.details;
  ValueChanged<JobSection>? get onSectionTap => widget.onSectionTap;
  ValueChanged<int>? get onTabSelected => widget.onTabSelected;
  String? get companyId => widget.companyId;
  ClientProfile? get client => widget.client;
  Future<bool> Function(JobModel job, String action)? get onManageJob =>
      widget.onManageJob;

  @override
  void initState() {
    super.initState();
    if (widget.details == null && _persistedLiveJob) {
      _refreshFinancials();
    }
  }

  @override
  void didUpdateWidget(covariant JobDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.job.id != widget.job.id ||
        oldWidget.details != widget.details) {
      ++_financialLoadSerial;
      _freshDetails = null;
      if (widget.details == null && _persistedLiveJob) {
        _refreshFinancials();
      }
    }
  }

  Future<void> _refreshFinancials() async {
    if (!mounted || !_persistedLiveJob) return;
    final company = ActiveCompanySession.companyId;
    final id = job.id;
    final version = ++_financialLoadSerial;
    if (company == null) return;
    try {
      final refreshed = await RemoteJobRepository.shared.loadDetails(job);
      if (!mounted || version != _financialLoadSerial ||
          ActiveCompanySession.companyId != company || job.id != id) return;
      setState(() => _freshDetails = refreshed);
    } catch (_) {
      // Keep the last verified snapshot. Do not invent any financial amounts.
    }
  }

  Future<void> _openAndRefresh(BuildContext context,
      JobSection section) async {
    await _openSection(context, section);
    if (mounted) await _refreshFinancials();
  }

  Future<void> _showJobActions(BuildContext context) async {
    final manage = onManageJob;
    if (manage == null) return;
    final options = job.category == JobCategory.archived
        ? const ['Restore Job']
        : <String>[
            'Edit Job',
            if (job.stage == JobStage.planning) 'Start Job',
            if (job.stage == JobStage.inProgress ||
                job.stage == JobStage.overdue) 'Set to Planning',
            if (job.category == JobCategory.completed) 'Reopen Job',
            if (job.category != JobCategory.completed) 'Mark Completed',
            'Archive Job',
          ];
    var action = await Sign2DigitalSelectionSheet.show(
      context, title: 'Manage Job', icon: Icons.work_outline,
      subtitle: job.referenceNumber, options: options,
    );
    if (!context.mounted || action == null) return;
    if (action == 'Archive Job') {
      final confirmation = await Sign2DigitalSelectionSheet.show(
        context, title: 'Archive Job',
        icon: Icons.archive_outlined,
        subtitle: 'This job can be restored later.',
        options: const ['Cancel', 'Archive Job'],
      );
      if (!context.mounted || confirmation != 'Archive Job') return;
    }
    final updated = await manage(job, action);
    if (context.mounted && updated) {
      Navigator.of(context).pop();
    }
  }


  bool get _persistedLiveJob => MobileAuthRepository.shared.isSignedIn &&
      int.tryParse(job.id) != null;

  Future<void> _openJobAddenda(BuildContext context) async {
    final live = _persistedLiveJob;
    final documentService = RemoteDocumentRepository.shared;
    final choice = await showSign2DigitalBottomSheet<JobAddendaSelection>(
      context: context,
      isScrollControlled: true,
      builder: (_) => JobAddendaBottomSheet(
        key: const Key('job-addenda-bottom-sheet'),
        jobId: job.id,
        jobReference: job.referenceNumber,
        live: live,
        canCreate: !live || ActiveCompanySession.canWrite('documents'),
        loadDocuments: (jobId) async {
          if (live) return documentService.listDocuments(jobId: jobId);
          // Do not query unverified demo signed files for a job-specific
          // sheet. Only saved, server-owned jobs have an audit-backed link.
          return const <DocumentRecord>[];
        },
        loadDetails: documentService.details,
      ),
    );
    if (!context.mounted || choice == null) return;
    try {
      if (choice.isExisting) {
        final detail = live
            ? await documentService.details(choice.document.id)
            : choice.document;
        if (!context.mounted) return;
        if (detail.id != choice.document.id ||
            (detail.jobId != job.id && detail.quote?.jobId != job.id)) {
          throw const FormatException('Addendum does not belong to this job.');
        }
        await Sign2DigitalNavigation.push<void>(context,
          MaterialPageRoute<void>(builder: (_) => DocumentDetailsScreen(
            documentId: detail.id,
            document: detail,
            loadDocument: live ? documentService.details : null,
            loadSignedPdf: live ? documentService.downloadPdf : null,
            requestAddendumSignature: live
                ? RemoteAddendumRepository.shared.requestSignature : null,
            onApproveAddendum: live ? (record) async {
              final number = int.parse(
                record.id.substring('addendum-'.length));
              final saved = await RemoteAddendumRepository.shared.get(number);
              await RemoteAddendumRepository.shared.approve(saved);
              return documentService.details(record.id);
            } : null,
          )),
        );
      } else {
        final original = choice.signedOriginal ?? choice.document;
        if (live && (!RegExp(r'^signed-[1-9][0-9]*$')
            .hasMatch(original.id) ||
            !original.verifiedSignedPdfAvailable)) {
          throw const FormatException(
              'Sign this quotation before creating an addendum.');
        }
        await Sign2DigitalNavigation.push<void>(context,
          MaterialPageRoute<void>(builder: (_) => CreateAddendumScreen(
            linkedDocument: original,
            jobId: job.id,
            repository: live ? documentService
                : const DemoDocumentRepository(),
            requestAddendumSignature: live
                ? RemoteAddendumRepository.shared.requestSignature : null,
          )),
        );
      }
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Could not open job addendum: $error')));
    }
  }

  Future<void> _openSection(BuildContext context, JobSection section) async {
    // Addenda always opens the job-scoped selection sheet, even when the
    // originating dashboard supplies an onSectionTap callback.
    if (section == JobSection.addenda) {
      await _openJobAddenda(context);
      return;
    }
    if (onSectionTap != null) {
      onSectionTap!(section);
      return;
    }
    if (section == JobSection.quotes) {
      // Offer existing real quotes without replacing the original Create Quote
      // route or introducing a separate, inconsistent UI design.
      if (onManageJob != null || _persistedLiveJob) {
        try {
          final saved = await RemoteQuoteRepository.shared.listQuotes(jobId:job.id);
          if (!context.mounted) return;
          final visible = saved.where((quote) =>
              quote.serverStatus != 'archived').toList();
          if (visible.isNotEmpty) {
            String optionFor(int index) =>
                '${visible[index].quoteNumber} — ${visible[index].serverStatus}';
            final options = [
              'Create New Quote',
              for (var i = 0; i < visible.length; i++) optionFor(i),
            ];
            final choice = await Sign2DigitalSelectionSheet.show(
              context,
              title: 'Job Quotes',
              subtitle: job.referenceNumber,
              icon: Icons.description_outlined,
              options: options,
              optionFontWeight: FontWeight.w600,
            );
            if (!context.mounted || choice == null) return;
            if (choice != 'Create New Quote') {
              final index = options.indexOf(choice) - 1;
              if (index >= 0 && index < visible.length) {
                final selected = visible[index];
                await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
                  builder: (_) => selected.approvedLocally
                      ? QuotePreviewScreen(quote: selected)
                      : ReviewQuoteScreen(initialDraft: selected),
                ));
              }
              return;
            }
          }
        } catch (error) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Could not load saved quotes: $error'),
          ));
        }
      }
      await CreateQuoteScreen.openReview(context,
          jobId: job.id,
          clientId: job.clientId,
          clientName: client?.id == job.clientId
              ? client!.companyName : job.clientName,
          clientEmail: client?.id == job.clientId ? client!.email : null,
          clientPhone: client?.id == job.clientId ? client!.phone : null,
          clientAddress: client?.id == job.clientId ? client!.address : null,
          companyId: companyId,
      );
      return;
    }
    if (section == JobSection.documents) {
      // The real job dossier includes every company-scoped document, not
      // only signed quote PDFs. Reuse the approved Documents screen and API.
      if (onManageJob != null || _persistedLiveJob) {
        await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            backgroundColor: AppColors.white,
            body: SafeArea(child: Column(children: [
              Sign2DigitalHeader(translateTitle: true, title: 'Job Documents',
                onBack: () => Navigator.of(context).maybePop()),
              Expanded(child: DocumentsScreen(jobId: job.id)),
            ])),
          ),
        ));
        return;
      }
      // Preserve the existing card layout; only show signed PDFs when a
      // verified document has actually been indexed under this job ID.
      try {
        final signed = await SignedQuoteFileStore.shared.forJob(job.id);
        if (!context.mounted) return;
        if (signed.isNotEmpty) {
          await showSign2DigitalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            builder: (sheetContext) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LocalizedUiText('Signed Job Documents',
                      style: TextStyle(fontSize: 18,
                          fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    for (final file in signed)
                      ListTile(
                        key: Key('signed-job-document-${file.documentId}'),
                        leading: const Icon(Icons.picture_as_pdf_outlined),
                        title: Text(file.quoteNumber),
                        subtitle: Text(AppStrings.of(sheetContext).format('Signed {date}', {'date': file.signedAt.toLocal()})),
                        onTap: () async {
                          try {
                            final bytes = await SignedQuoteFileStore.shared.read(file);
                            await Printing.sharePdf(
                              bytes: bytes,
                              filename: 'Signed_${file.fileName}',
                            );
                          } catch (_) {
                            if (!sheetContext.mounted) return;
                            ScaffoldMessenger.of(sheetContext).showSnackBar(
                              const SnackBar(content: LocalizedUiText(
                                'Could not open this signed PDF.')),
                            );
                          }
                        },
                      ),
                  ],
                ),
              ),
            ),
          );
          return;
        }
      } catch (_) {
        // Leave the original placeholder intact if local storage is unavailable.
      }
      if (!context.mounted) return;
    }
    if (section == JobSection.time) {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => TimeLabourScreen(
          jobId: int.tryParse(job.id) == null ? null : job.id,
          initialJob: job,
          onNavigationSelected: (index) => _selectTab(context,index),
        ),
      ));
      return;
    }
    if (section == JobSection.purchases) {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => ExpensesScreen(
          jobId: int.tryParse(job.id) == null ? null : job.id,
          initialJob: job,
          onNavigationSelected: (index) => _selectTab(context, index),
        ),
      ));
      return;
    }
    if (section == JobSection.deposits) {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => DepositsScreen(
          jobId: int.tryParse(job.id) != null ? job.id : null,
          initialJob: job,
          onNavigationSelected: (index) => _selectTab(context, index),
        ),
      ));
      return;
    }
    if (section == JobSection.invoices) {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => InvoicesScreen(
          jobId: int.tryParse(job.id) != null ? job.id : null,
          initialJob: job,
          onNavigationSelected: (index) => _selectTab(context, index),
        ),
      ));
      return;
    }
    if (section == JobSection.acceptance) {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => ReportsScreen(
          jobId: int.tryParse(job.id) != null ? job.id : null,
          initialKind: ReportKind.workAcceptance,
          onNavigationSelected: (index) => _selectTab(context, index),
        ),
      ));
      return;
    }
    if (section == JobSection.siteReports) {
      await Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
        builder: (_) => ReportsScreen(
          jobId: int.tryParse(job.id) != null ? job.id : null,
          onNavigationSelected: (index) => _selectTab(context, index),
        ),
      ));
      return;
    }
    if (section == JobSection.photos) {
      await Sign2DigitalNavigation.push<void>(context,
        MaterialPageRoute(
          builder: (_) => JobPhotosScreen(
            job: job,
            onTabSelected: (index) => _selectTab(context, index),
          ),
        ),
      );
      return;
    }
    if (section == JobSection.notes) {
      await Sign2DigitalNavigation.push<void>(context,
        MaterialPageRoute(
          builder: (_) => JobNotesScreen(
            job: job,
            onTabSelected: (index) => _selectTab(context, index),
          ),
        ),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${section.label} is not connected yet.')),
    );
  }

  void _selectTab(BuildContext context, int index) {
    if (index == 1) return;
    if (onTabSelected != null) {
      onTabSelected!(index);
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = details ?? (int.tryParse(job.id) != null
        ? JobDetailsModel.liveUnconnected(job)
        : JobDetailsModel.demoFor(job));
    // Presentation-only allowlist; all underlying job sections remain intact.
    const visibleSections = [JobSection.quotes, JobSection.invoices, JobSection.purchases];
    final sections = [
      for (final section in visibleSections)
        data.sections.firstWhere((item) => item.section == section,
            orElse: () => JobSectionDetails(section, 'Tap to view')),
    ];
    return Scaffold(
      backgroundColor: AppColors.white,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Sign2DigitalHeader(
              title: job.title,
              onBack: () => Navigator.of(context).maybePop(),
              trailing: onManageJob == null || !ActiveCompanySession.canWrite('jobs')
                  ? null : SizedBox(
                width: 40, height: 40,
                child: Material(
                  color: AppColors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: const BorderSide(color: AppColors.lightBorder),
                  ),
                  child: IconButton(
                    key: const Key('manage-job-action'),
                    tooltip: 'Manage Job',
                    padding: EdgeInsets.zero,
                    onPressed: () => _showJobActions(context),
                    icon: const Icon(Icons.more_horiz_rounded,
                      color: AppColors.primary, size: 22),
                  ),
                ),
              ),
            ),
            Expanded(
              child: SizedBox(
                width: double.infinity,
                child: SingleChildScrollView(
                  key: const Key('job-details-scroll'),
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _JobSummary(job: job),
                      const SizedBox(height: 15),
                      const LocalizedUiText(
                        'Job Progress',
                        style: TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppColors.dark,
                        ),
                      ),
                      const SizedBox(height: 9),
                      Sign2DigitalJobProgressIndicator(
                        percentage: job.progressPercentage,
                        percentageColor: AppColors.primary,
                      ),
                      const SizedBox(height: 25),
                      _ResponsiveCardGrid(
                        count: 4,
                         builder: (index) => switch (index) {
                          0 => Sign2DigitalJobFinancialCard(
                            label: 'Quote amount',
                            amountChf: data.quoteAmountChf,
                            showAmount: data.financialAvailableFor('quote_amount'),
                            icon: Icons.description_outlined,
                            iconAsset: 'assets/icons/description.svg',
                          ),
                          1 => int.tryParse(job.id) != null
                              ? M14VerifiedJobExpensesCard(jobId: int.parse(job.id))
                              : Sign2DigitalJobFinancialCard(
                                  label: 'Expenses',
                                  amountChf: data.expensesChf,
                                  showAmount: data.financialAvailableFor('expenses'),
                                  icon: Icons.shopping_cart_outlined,
                                ),
                          2 => Sign2DigitalJobFinancialCard(
                            label: 'Invoiced',
                            amountChf: data.invoicedChf,
                            showAmount: data.financialAvailableFor('invoiced'),
                            icon: Icons.description_outlined,
                            iconAsset: 'assets/icons/doc_numbering.svg',
                          ),
                          _ => Sign2DigitalJobFinancialCard(
                            label: 'Received',
                            amountChf: data.receivedChf,
                            showAmount: data.financialAvailableFor('received'),
                            icon: Icons.check_circle,
                          ),
                        },
                      ),
                      const SizedBox(height: 20),
                      Sign2DigitalRemainingBalanceCard(
                        balanceChf: data.remainingBalanceChf,
                        showAmount: data.financialAvailableFor('remaining_balance'),
                        emptyLabel: data.financialAvailableFor('quote_amount') &&
                            data.financialAvailableFor('received')
                            ? 'No accepted quotation' : 'Not available',
                      ),
                      if (int.tryParse(job.id) != null) ...[
                        const SizedBox(height: 20),
                        M14VerifiedJobExpensesCard(
                          jobId: int.parse(job.id), budgetRemaining: true),
                      ],
                      const SizedBox(height: 20),
                      _ResponsiveCardGrid(
                        count: sections.length + 1,
                         builder: (index) => index == sections.length
                             ? Sign2DigitalJobSectionCard.reminders(
                                 onTap: () => Sign2DigitalNavigation.push<void>(
                                   context, MaterialPageRoute<void>(
                                     builder: (_) => RemindersScreen(
                                       jobReference: ReminderRelatedItem(
                                         type: ReminderType.job,
                                         id: job.id,
                                         title: job.title,
                                       ),
                                       selectedNavigationIndex: 1,
                                       onNavigationSelected: (index) =>
                                           _selectTab(context, index),
                                     ),
                                   ),
                                 ),
                               )
                             : Sign2DigitalJobSectionCard(
                                 details: sections[index],
                                 onTap: () => _openAndRefresh(
                                   context, sections[index].section,
                                 ),
                               ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: Sign2DigitalBottomNavigationBar(
        selectedIndex: 1,
        onSelected: (index) => _selectTab(context, index),
      ),
    );
  }
}

/// Lays out entire rows at their natural content height instead of forcing
/// every card into an 82px GridView cell. At the reference width, compact
/// one-line cards retain the 82px minimum; a wrapped label can grow without
/// clipping. IntrinsicHeight keeps both cards in a row the same height.
class _ResponsiveCardGrid extends StatelessWidget {
  const _ResponsiveCardGrid({required this.count, required this.builder});

  final int count;
  final Widget Function(int index) builder;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 335
            ? 1
            : constraints.maxWidth >= 1040
            ? 4
            : constraints.maxWidth >= 700
            ? 3
            : 2;
        final rowCount = (count + columns - 1) ~/ columns;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var row = 0; row < rowCount; row++) ...[
              if (row > 0) const SizedBox(height: 16),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var column = 0; column < columns; column++) ...[
                      if (column > 0) const SizedBox(width: 12),
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 82),
                          child: row * columns + column < count
                              ? builder(row * columns + column)
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _JobSummary extends StatelessWidget {
  const _JobSummary({required this.job});

  final JobModel job;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final imageWidth = constraints.maxWidth < 310 ? 88.0 : 106.0;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset(
                job.imageAsset,
                key: Key('job-detail-image-${job.id}'),
                width: imageWidth,
                height: 90,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => Container(
                  width: imageWidth,
                  height: 90,
                  color: const Color(0xFFE3ECF0),
                  alignment: Alignment.center,
                  child: const Icon(Icons.image_outlined),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: LayoutBuilder(
                builder: (context, available) {
                  final title = Text(
                    job.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyles.fieldLabel,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (available.maxWidth >= 245)
                        Row(
                          children: [
                            Expanded(child: title),
                            const SizedBox(width: 6),
                            Sign2DigitalJobStatusBadge(stage: job.stage),
                          ],
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 5,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            title,
                            Sign2DigitalJobStatusBadge(stage: job.stage),
                          ],
                        ),
                      const SizedBox(height: 5),
                      Text(
                        job.clientName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -0.3,
                          color: AppColors.placeholder,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 12,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            job.referenceNumber,
                            maxLines: 1,
                            style: const TextStyle(
                              fontFamily: 'Inter',
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppColors.placeholder,
                            ),
                          ),
                          SizedBox(
                            width: math.min(available.maxWidth, 165.0),
                            child: Row(
                              children: [
                                SvgPicture.asset(
                                  'assets/icons/calendar-outlined.svg',
                                  width: 14,
                                  height: 14,
                                  colorFilter: const ColorFilter.mode(
                                    AppColors.placeholder,
                                    BlendMode.srcIn,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    job.formattedDueDate,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Inter',
                                      fontWeight: FontWeight.w500,
                                      fontSize: 13,
                                      color: AppColors.placeholder,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
