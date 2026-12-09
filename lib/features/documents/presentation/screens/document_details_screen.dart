import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../company/data/remote_company_repository.dart';
import '../../../../core/widgets/sign2digital_subscription_gate.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_outlined_button.dart';
import '../../../quotes/presentation/screens/review_quote_screen.dart';
import '../../../../core/widgets/sign2digital_information_table.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../../jobs/data/remote_job_repository.dart';
import '../../../jobs/domain/job_model.dart';
import '../../data/remote_document_repository.dart';
import '../../../clients/presentation/widgets/sign2digital_details_tabs.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_summary_card.dart';
import '../../../quotes/presentation/widgets/sign2digital_signature_action_card.dart';
import '../../../quotes/domain/quote_review_models.dart' show quoteMoney, QuoteReviewSessionStore;
import '../../../quotes/domain/quote_document_tracking.dart';
import '../../../quotes/services/quote_pdf_service.dart';
import '../../../quotes/presentation/widgets/sign2digital_financial_document_sections.dart';
import '../../../quotes/presentation/screens/send_quote_screen.dart';
import '../../../quotes/presentation/screens/quote_preview_screen.dart';
import '../../../quotes/data/remote_quote_repository.dart';
import '../../../quotes/data/remote_signature_request_repository.dart';
import '../../../quotes/presentation/screens/signature_request_screen.dart';
import '../../data/remote_addendum_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../data/document_activity_session.dart';
import '../../domain/document_record.dart';
import '../../domain/addendum_draft.dart';
import '../../domain/addendum_signature_request.dart';
import '../../services/addendum_pdf_service.dart';
import 'create_addendum_screen.dart';
import '../../../invoices/presentation/screens/invoices_screen.dart';
import '../widgets/sign2digital_document_history.dart';

typedef DocumentDetailsLoader = Future<DocumentRecord?> Function(String id);
typedef DocumentPdfLoader = Future<Uint8List?> Function(DocumentRecord record);
typedef DocumentPdfPreviewBuilder = Widget Function(Uint8List bytes);
typedef DocumentAttachmentLoader = Future<Uint8List> Function(
    DocumentRecord document, DocumentAttachmentReference attachment);
typedef DocumentFileAction = Future<void> Function(
    DocumentRecord record, String name, Uint8List bytes);
typedef DocumentVersionAction = Future<DocumentRecord> Function(
    DocumentRecord record, String name, Uint8List bytes);

/// Document details and its four tabs. No global bottom navigation.
class DocumentDetailsScreen extends StatefulWidget {
  const DocumentDetailsScreen({
    super.key,
    required this.documentId,
    this.document,
    this.loadDocument,
    this.loadSignedPdf,
    this.onAddAttachment,
    this.onDownloadAttachment,
    this.onAddVersion,
    this.pdfPreviewBuilder,
    this.onViewSignatures,
    this.requestAddendumSignature,
    this.onApproveAddendum,
    this.initialTab = 0,
  });

  final String documentId;
  final DocumentRecord? document;
  final DocumentDetailsLoader? loadDocument;
  final DocumentPdfLoader? loadSignedPdf;
  final DocumentFileAction? onAddAttachment;
  final DocumentAttachmentLoader? onDownloadAttachment;
  final DocumentVersionAction? onAddVersion;
  /// Optional renderer for isolated widget tests; normal UI uses PdfPreview.
  final DocumentPdfPreviewBuilder? pdfPreviewBuilder;
  final ValueChanged<DocumentHistoryEvent>? onViewSignatures;
  final AddendumSignatureRequestService? requestAddendumSignature;
  final Future<DocumentRecord> Function(DocumentRecord)? onApproveAddendum;
  final int initialTab;

  @override
  State<DocumentDetailsScreen> createState() => _DocumentDetailsScreenState();
}

/// Existing Sign2Digital bottom-sheet controls, not a new screen.
class _AddendumApprovalConfirmation extends StatefulWidget {
  const _AddendumApprovalConfirmation({
    required this.draft, required this.onConfirmed,
  });
  final AddendumDraft draft;
  final VoidCallback onConfirmed;

  @override
  State<_AddendumApprovalConfirmation> createState() =>
      _AddendumApprovalConfirmationState();
}

class _AddendumApprovalConfirmationState
    extends State<_AddendumApprovalConfirmation> {
  bool _confirmed = false;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const LocalizedUiText('Review Addendum',
        style: TextStyle(fontFamily: 'Inter', fontSize: 18,
          fontWeight: FontWeight.w600, color: AppColors.dark)),
      const SizedBox(height: 14),
      Text(widget.draft.number, style: const TextStyle(fontFamily: 'Inter',
        fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      Text(widget.draft.title),
      const SizedBox(height: 8),
      Text(widget.draft.description),
      if (widget.draft.items != null) ...[
        for (final item in widget.draft.items!) ...[
          const Divider(),
          Text(item.title),
          if (item.description.isNotEmpty) Text(item.description),
          Text('${item.quantity} × ${quoteMoney(item.priceMinor, widget.draft.currency)}'),
          Text(quoteMoney(item.totalMinor, widget.draft.currency)),
        ],
      ] else if (widget.draft.hasPricedWork) ...[
        const SizedBox(height: 8),
        Text(AppStrings.of(context).format('Additional work: {value}', {'value': widget.draft.additionalWork})),
        Text(AppStrings.of(context).format('Quantity: {value}', {'value': widget.draft.quantity})),
      ],
      const SizedBox(height: 8),
      Text(AppStrings.of(context).format('Total: {amount}', {'amount': quoteMoney(
        widget.draft.totalMinor, widget.draft.currency)})),
      const SizedBox(height: 12),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: _confirmed,
        activeColor: AppColors.primary,
        title: const LocalizedUiText(
          'I reviewed and approve this exact separate addendum.',
          style: TextStyle(fontFamily: 'Inter', fontSize: 13)),
        onChanged: (checked) =>
            setState(() => _confirmed = checked ?? false),
      ),
      Sign2DigitalPrimaryButton(
        key: const Key('addendum-confirm-approval'),
        label: 'Approve Addendum',
        enabled: _confirmed,
        onPressed: widget.onConfirmed,
      ),
    ],
  );
}

class _DocumentDetailsScreenState extends State<DocumentDetailsScreen> {
  DocumentRecord? _record;
  String? _loadError;
  bool _denied = false;
  bool _loading = false;
  int _tab = 0;
  // No action is selected until the user taps a card.
  int _action = -1;
  String _createdByCompany = '';
  Future<Uint8List?>? _pdfFuture;
  List<DocumentHistoryEvent> _extraHistory = const [];
  bool _requestingAddendum = false;
  bool _openingQuotePreview = false;
  bool _quoteActionBusy = false;
  bool _linkingJob = false;

  static const tabs = ['Details', 'Preview', 'Related', 'History'];

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 3).toInt();
    _record = widget.document?.id == widget.documentId ? widget.document : null;
    _loadCompanyName();
    // Hydrate quote list snapshots for action/status correctness. Keep all
    // other document screens' existing initialization behavior unchanged.
    if (widget.loadDocument != null &&
        (_record == null ||
         (_record!.id.startsWith('quote-') && _record!.quote == null))) {
      _load();
    }
  }

  Future<void> _loadCompanyName() async {
    final companyId = ActiveCompanySession.companyId;
    if (companyId == null || companyId < 1) return;
    try {
      final company = await RemoteCompanyRepository.shared
          .byId(companyId.toString());
      if (!mounted || ActiveCompanySession.companyId != companyId ||
          company?.id != companyId.toString()) return;
      setState(() => _createdByCompany = company!.companyName.trim());
    } catch (_) {
      // Preserve recorded author information if the company lookup fails.
    }
  }

  Future<void> _load() async {
    if (widget.loadDocument == null) return;
    setState(() { _loading = true; _loadError = null; _denied = false; });
    try {
      final data = await widget.loadDocument!(widget.documentId);
      if (!mounted) { return; }
      setState(() {
        _record = data?.id == widget.documentId ? data : null;
        _loading = false;
        _pdfFuture = null;
      });
    } on DocumentPermissionDeniedException {
      if (mounted) { setState(() { _loading = false; _denied = true; }); }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false; _loadError = 'Could not load document details.';
        });
      }
    }
  }

  void _message(String value) {
    if (!mounted) { return; }
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr(value))));
  }

  bool get _signed => _record?.status.toLowerCase() == 'signed';

  /// A linked, verified signed artifact is the signing source of truth.
  /// The original approved quote remains immutable and retains its API status.
  DocumentRecord? _linkedSignedQuote(DocumentRecord record) {
    if (record.demoOnly || !RegExp(r'^quote-[1-9][0-9]*$').hasMatch(record.id) ||
        record.category != DocumentCategory.quotes) return null;
    for (final related in record.related) {
      if (RegExp(r'^signed-[1-9][0-9]*$').hasMatch(related.id) &&
          related.category == DocumentCategory.quotes &&
          related.status.toLowerCase() == 'signed' &&
          related.verifiedSignedPdfAvailable &&
          related.number == record.number &&
          related.jobId == record.jobId) {
        return related;
      }
    }
    return null;
  }

  bool _isVerifiedSignedQuote(DocumentRecord record) =>
      record.status.toLowerCase() == 'signed' ||
      _linkedSignedQuote(record) != null;

  bool _isApprovedUnsignedQuote(DocumentRecord record) =>
      record.category == DocumentCategory.quotes &&
      record.quote?.approvedLocally == true &&
      !record.demoOnly && !_isVerifiedSignedQuote(record);


  /// Only authoritative catalog quotes use the read-only fallback.
  /// Locally composed quotes may have numeric IDs too.
  bool _needsReadOnlyQuotePreview(DocumentRecord record) {
    if (record.demoOnly || record.verifiedSignedPdfAvailable ||
        _linkedSignedQuote(record) != null) return false;
    final match = RegExp(r'^quote-([1-9][0-9]*)$').firstMatch(record.id);
    if (match == null) return false;
    final serverId = int.parse(match.group(1)!);
    return record.quote?.serverId == serverId ||
        (record.quote == null && widget.loadDocument != null);
  }

  Future<Uint8List?> _makePdf(DocumentRecord record) async {
    // Opening an original quotation after signing must use the authoritative
    // linked signed artifact, not an unsigned local reconstruction.
    final signedQuote = _linkedSignedQuote(record);
    if (signedQuote != null) {
      if (widget.loadSignedPdf == null) {
        throw const FormatException('Verified signed quote PDF is unavailable.');
      }
      final pdf = await widget.loadSignedPdf!(signedQuote);
      if (pdf == null || pdf.isEmpty) {
        throw const FormatException('Verified signed quote PDF is unavailable.');
      }
      return pdf;
    }
    // A saved/approved/signed M10 addendum must use the exact server PDF,
    // never a newly rendered local preview of the frozen original.
    if (!record.demoOnly && record.verifiedSignedPdfAvailable &&
        widget.loadSignedPdf != null) {
      final pdf = await widget.loadSignedPdf!(record);
      if (pdf == null || pdf.isEmpty) {
        throw const FormatException('Verified document PDF is unavailable.');
      }
      return pdf;
    }
    if (record.category == DocumentCategory.addends &&
        record.addendumDraftId != null) {
      final draft = AddendumDraftSession.load(record.addendumDraftId!);
      if (draft == null || !draft.isCreatedLocally) {
        return null;
      }
      final originals = record.related.where(
        (source) => source.id == draft.linkedDocumentId &&
            source.category != DocumentCategory.addends,
      ).toList();
      if (originals.length != 1) {
        throw const FormatException('Original addendum reference is missing.');
      }
      return const AddendumPdfService().build(draft, originals.single);
    }
    if (record.reportKind == ReportKind.workAcceptance) {
      if (record.demoOnly) return null;
      return record.workAcceptance?.verifiedReportPdf;
    }
    if (record.status.toLowerCase() == 'signed' && !record.demoOnly) {
      if (!record.verifiedSignedPdfAvailable || widget.loadSignedPdf == null) {
        throw const FormatException('Verified signed PDF is not available.');
      }
      final pdf = await widget.loadSignedPdf!(record);
      if (pdf == null || pdf.isEmpty) {
        throw const FormatException('Verified signed PDF is not available.');
      }
      return pdf;
    }
    // An M6 draft/legacy quote may have saved structured data but no
    // immutable approved file. Its in-app preview must never be exported as
    // the original customer-approved or signed PDF.
    if (_needsReadOnlyQuotePreview(record)) {
      throw const FormatException(
        'No verified approved PDF is available for this quote.');
    }
    if (record.quote == null) return null;
    return const Sign2DigitalQuotePdfBuilder().build(record.quote!);
  }

  Future<Uint8List?> _pdf(DocumentRecord record) =>
      _pdfFuture ??= _makePdf(record);

  String _filename(DocumentRecord record) =>
      'Sign2Digital_${record.category.name}_${record.number.replaceAll(
        RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf';

  bool _isUnapprovedServerAddendum(DocumentRecord record) {
    if (record.category != DocumentCategory.addends ||
        record.verifiedSignedPdfAvailable) {
      return false;
    }
    final draft = AddendumDraftSession.load(record.addendumDraftId ?? '');
    return draft?.serverId != null;
  }

  Future<void> _doDownload() async {
    final record = _record;
    if (record == null) return;
    if (_isUnapprovedServerAddendum(record)) {
      _message('This is an unsigned draft preview. Approve the addendum '
          'before downloading an official PDF.');
      return;
    }
    if (_needsReadOnlyQuotePreview(record)) {
      _message('No verified quote PDF exists. The Preview tab shows '
          'saved quote details only.');
      return;
    }
    setState(() => _action = 1);
    try {
      final bytes = await _pdf(record);
      if (bytes == null) { _message('No document PDF is available.'); return; }
      final savedPath = await FilePicker.saveFile(
        dialogTitle: 'Save document',
        fileName: _filename(record),
        type: FileType.custom,
        allowedExtensions: ['pdf'],
        bytes: bytes,
      );
      if (savedPath != null && mounted && !record.demoOnly) {
        DocumentActivitySession.downloaded(record.id);
        final existingIds = record.history.map((event) => event.id).toSet();
        setState(() => _extraHistory = DocumentActivitySession
            .forDocument(record.id)
            .where((event) => !existingIds.contains(event.id))
            .toList());
      }
    } catch (_) { _message('Could not export this document PDF.'); }
  }

  Future<void> _doShare() async {
    final record = _record;
    if (record == null) return;
    if (_isUnapprovedServerAddendum(record)) {
      _message('This is an unsigned draft preview. Approve the addendum '
          'before sharing an official PDF.');
      return;
    }
    if (_needsReadOnlyQuotePreview(record)) {
      _message('No verified quote PDF exists. The Preview tab shows '
          'saved quote details only.');
      return;
    }
    setState(() => _action = 2);
    try {
      final bytes = await _pdf(record);
      if (bytes == null) { _message('No document PDF is available.'); return; }
      await Printing.sharePdf(bytes: bytes, filename: _filename(record));
    } catch (_) { _message('Could not open the document share sheet.'); }
  }

  bool _canApproveAddendum(DocumentRecord record) =>
      ActiveCompanySession.canWrite('documents') &&
      record.category == DocumentCategory.addends &&
      record.status.toLowerCase() == 'draft' &&
      RegExp(r'^addendum-[1-9][0-9]*$').hasMatch(record.id) &&
      (widget.onApproveAddendum != null ||
          (widget.loadDocument != null &&
              MobileAuthRepository.shared.isSignedIn));

  String _addendumApprovalError(Object error) {
    if (error is SignApiException) {
      switch (error.statusCode) {
        case 403:
          return 'You do not have permission to approve this addendum.';
        case 404:
          return 'The saved addendum was not found for this company.';
        case 409:
          return 'The addendum or signed original changed. Reload and review again.';
        case 422:
          return 'Check the addendum details: ${error.message}';
        case 503:
          return 'The original PDF could not be verified or the approved PDF '
              'could not be stored. Approval was not recorded.';
      }
      return 'Could not approve addendum: ${error.message}';
    }
    return 'Could not approve addendum. Check your connection and try again.';
  }

  Future<void> _approveAddendum() async {
    final record = _record;
    if (record == null || !_canApproveAddendum(record) ||
        _requestingAddendum) {
      _message('A saved server addendum draft is required for approval.');
      return;
    }
    // Both Job → Addenda and Documents → Addenda must verify the SAME
    // authoritative draft before the user confirms approval. Never approve
    // a cached version or a different revision after the confirmation sheet.
    final live = widget.loadDocument != null &&
        MobileAuthRepository.shared.isSignedIn;
    AddendumDraft? draft;
    try {
      draft = live
          ? await RemoteAddendumRepository.shared.get(
              int.parse(record.id.substring('addendum-'.length)))
          : AddendumDraftSession.load(record.addendumDraftId ?? '');
      if (!mounted) return;
      if (draft == null || draft.serverId == null ||
          draft.serverStatus != 'draft' || draft.validationIssues.isNotEmpty) {
        _message('A saved, valid addendum draft is required for approval.');
        return;
      }
      if (live && draft.serverRevision != record.version) {
        await _load();
        if (mounted) _message(
          'The addendum was updated. Review the latest version before approving.');
        return;
      }
    } catch (error) {
      if (!mounted) return;
      if (!await Sign2DigitalSubscriptionGate.handle(context, error) &&
          mounted) {
        _message(_addendumApprovalError(error));
      }
      return;
    }

    final reviewedDraft = draft;
    final approved = await showSign2DigitalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: _AddendumApprovalConfirmation(
            draft: reviewedDraft,
            onConfirmed: () => Navigator.pop(sheet, true),
          ),
        ),
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _requestingAddendum = true);
    try {
      DocumentRecord latest;
      if (live) {
        // The approved revision is the revision the user actually reviewed.
        // Server rejects concurrent edits with 409; never silently approve
        // a newer revision or create a replacement addendum.
        await RemoteAddendumRepository.shared.approve(reviewedDraft);
        final loaded = await widget.loadDocument!(record.id);
        if (loaded == null || loaded.id != record.id ||
            loaded.status.toLowerCase() != 'approved') {
          throw const SignApiException(
            'Approval succeeded but refreshed document status was unavailable.');
        }
        latest = loaded;
      } else {
        latest = await widget.onApproveAddendum!(record);
      }
      if (!mounted) return;
      setState(() {
        _record = latest;
        _pdfFuture = null;
      });
      _message('Addendum approved and PDF frozen securely.');
    } catch (error) {
      if (mounted && !await Sign2DigitalSubscriptionGate.handle(
          context, error) && mounted) {
        _message(_addendumApprovalError(error));
      }
    } finally {
      if (mounted) setState(() => _requestingAddendum = false);
    }
  }

  /// Show the authoritative receipt. Email delivery has no raw capability
  /// token; legacy/manual link receipts still offer Copy secure link.
  Future<void> _showAddendumSigningLink(
    AddendumDraft draft,
    DocumentRecord source,
    AddendumSignatureRequest response,
  ) async {
    final link = response.secureUrl?.toString();
    await showSign2DigitalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const LocalizedUiText('Addendum Signature Request',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600,
              color: AppColors.dark)),
          const SizedBox(height: 10),
          Text(AppStrings.of(context).format('Addendum: {value}', {'value': draft.number})),
          Text(AppStrings.of(context).format('Original document: {value}', {'value': source.number})),
          Text(
            response.emailTransportAccepted
                ? AppStrings.of(context).tr('Status: Email sent (awaiting signature)')
                : AppStrings.of(context).format('Status: {status}', {'status': AppStrings.of(context).tr(response.confirmedSentAt == null ? 'Link ready (not emailed)' : response.status)}),
            key: const Key('addendum-signature-request-status')),
          const SizedBox(height: 10),
          const LocalizedUiText('The customer must sign the separate addendum. '
            'The original signed document remains unchanged.'),
          if (response.emailTransportAccepted) ...[
            const SizedBox(height: 10),
            const LocalizedUiText('The email was accepted by the sending service. '
              'Inbox delivery is not yet confirmed.'),
          ],
          if (link != null) ...[
            const SizedBox(height: 10),
            SelectableText(link),
            TextButton.icon(
              key: const Key('addendum-copy-secure-link'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
                if (!sheet.mounted) return;
                ScaffoldMessenger.of(sheet).showSnackBar(
                  const SnackBar(content: LocalizedUiText('Secure link copied. '
                    'Copying does not confirm delivery.')),
                );
              },
              icon: const Icon(Icons.copy_outlined),
              label: const LocalizedUiText('Copy secure link'),
            ),
            if (draft.serverId != null &&
                MobileAuthRepository.shared.isSignedIn &&
                response.confirmedSentAt == null) ...[
              const SizedBox(height: 14),
              Sign2DigitalPrimaryButton(
                key: const Key('addendum-email-existing-link'),
                label: 'Email Customer',
                onPressed: () {
                  Navigator.pop(sheet);
                  _emailExistingReadyAddendumLink(draft, source);
                },
              ),
            ],
          ],
        ]),
      )),
    );
  }

  Future<bool> _confirmReplacingReadyAddendumLink() async {
    final answer = await showSign2DigitalBottomSheet<bool>(
      context: context,
      builder: (sheet) => SafeArea(child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const LocalizedUiText('Replace Unsent Link?',
              style: TextStyle(fontFamily: 'Inter', fontSize: 18,
                fontWeight: FontWeight.w600, color: AppColors.dark)),
            const SizedBox(height: 12),
            const LocalizedUiText('An active signing link was created but not emailed. '
              'Replacing it will invalidate that old link and email a new '
              'secure link to the original verified customer.'),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: Sign2DigitalOutlinedButton(
                label: 'Cancel',
                onPressed: () => Navigator.pop(sheet, false),
              )),
              const SizedBox(width: 12),
              Expanded(child: Sign2DigitalPrimaryButton(
                label: 'Send Email',
                onPressed: () => Navigator.pop(sheet, true),
              )),
            ]),
          ],
        ),
      )),
    );
    return answer == true;
  }

  Future<AddendumSignatureRequest?> _handleActiveAddendumRequest(
    AddendumDraft current,
    DocumentRecord source,
  ) async {
    if (current.serverId == null || !MobileAuthRepository.shared.isSignedIn) {
      _message('A signing request is already active. Check its status.');
      return null;
    }
    try {
      final status = await RemoteAddendumRepository.shared
          .activeSignatureRequestStatus(current.serverId!);
      if (!mounted) return null;
      if (status == 'sent') {
        _message('An email signing request is already active. '
          'Do not send a duplicate request.');
        return null;
      }
      if (status == 'viewed') {
        _message('The customer has already opened an active signing link. '
          'It cannot be silently replaced; revoke it before issuing a new one.');
        return null;
      }
      if (status != 'ready') {
        _message('The signing request changed. Reopen the document to refresh.');
        return null;
      }
      if (!await _confirmReplacingReadyAddendumLink() || !mounted) return null;
      return await RemoteAddendumRepository.shared.requestSignature(
        current, source, replaceReadyLink: true);
    } on SignApiException catch (error) {
      if (mounted) _message('Could not send the addendum: ${error.message}');
    } catch (_) {
      if (mounted) _message('Could not verify the current signing request.');
    }
    return null;
  }

  /// A cached copyable link remains accessible, but Email Customer must
  /// explicitly replace it using the guarded server workflow.
  Future<void> _emailExistingReadyAddendumLink(
    AddendumDraft draft,
    DocumentRecord source,
  ) async {
    if (_requestingAddendum || !mounted || draft.serverId == null) return;
    setState(() => _requestingAddendum = true);
    try {
      final current = await RemoteAddendumRepository.shared.get(draft.serverId!);
      if (current.linkedDocumentId != source.id) {
        throw const SignApiException('Signed original mismatch.');
      }
      final receipt = await _handleActiveAddendumRequest(current, source);
      if (receipt == null || !mounted) return;
      if (!receipt.valid) {
        throw const SignApiException('Email transport was not confirmed.');
      }
      AddendumSignatureRequestSession.remember(current, source, receipt);
      final record = _record;
      if (record != null && widget.loadDocument != null) {
        try {
          final refreshed = await widget.loadDocument!(record.id);
          if (refreshed != null && refreshed.id == record.id && mounted) {
            setState(() { _record = refreshed; _pdfFuture = null; });
          }
        } catch (_) {}
      }
      if (mounted) await _showAddendumSigningLink(current, source, receipt);
    } on SignApiException catch (error) {
      if (mounted) _message('Could not send addendum: ${error.message}');
    } catch (_) {
      if (mounted) _message('Could not email the existing addendum link.');
    } finally {
      if (mounted) setState(() => _requestingAddendum = false);
    }
  }

  Future<void> _sendAddendumForSignature() async {
    final record = _record;
    if (record == null || _requestingAddendum) return;
    final service = widget.requestAddendumSignature;
    if (service == null) {
      _message('Sending an addendum for signature requires a connected '
          'verified signing service.');
      return;
    }
    final id = record.addendumDraftId;
    final draft = id == null ? null : AddendumDraftSession.load(id);
    if (draft == null || !draft.isCreatedLocally ||
        draft.validationIssues.isNotEmpty) {
      _message('Create and review the addendum before requesting signature.');
      return;
    }
    final sources = record.related.where((source) =>
        source.id == draft.linkedDocumentId &&
        source.category != DocumentCategory.addends).toList();
    if (sources.length != 1) {
      _message('The original reference is missing or has changed.');
      return;
    }
    final source = sources.single;
    // Session-confirmed email receipts and legacy copied-link receipts are
    // not submitted again. Laravel remains authoritative after app restart.
    final existing = AddendumSignatureRequestSession.forAddendum(draft.id);
    if (existing != null && existing.valid &&
        existing.originalDocumentId == source.id) {
      await _showAddendumSigningLink(draft, source, existing);
      return;
    }

    setState(() => _requestingAddendum = true);
    AddendumSignatureRequest? response;
    AddendumDraft current = draft;
    try {
      // Refresh status and revision from Laravel rather than a cached draft.
      current = draft.serverId != null && MobileAuthRepository.shared.isSignedIn
          ? await RemoteAddendumRepository.shared.get(draft.serverId!)
          : draft;
      if (current.linkedDocumentId != source.id ||
          current.validationIssues.isNotEmpty) {
        throw const FormatException('The signed original has changed.');
      }
      try {
        response = await service(current, source);
      } on SignApiException catch (error) {
        if (error.statusCode != 409) rethrow;
        response = await _handleActiveAddendumRequest(current, source);
        if (response == null) return;
      }
      if (response == null || !response.valid) {
        throw const FormatException(
            'The service did not return a valid signing receipt.');
      }
      // Only server-confirmed receipts are cached. No signature is fabricated.
      AddendumSignatureRequestSession.remember(current, source, response);
      if (widget.loadDocument != null && mounted) {
        try {
          final latest = await widget.loadDocument!(record.id);
          if (latest != null && latest.id == record.id && mounted) {
            setState(() {
              _record = latest;
              _pdfFuture = null;
            });
          }
        } catch (_) {
          // Receipt remains genuine even when refreshing the list fails.
        }
      }
    } on SignApiException catch (error) {
      if (mounted) _message('Could not send addendum: ${error.message}');
      return;
    } catch (_) {
      if (mounted) _message('Could not send the addendum for signature. '
          'Please check its saved status.');
      return;
    } finally {
      if (mounted) setState(() => _requestingAddendum = false);
    }
    if (!mounted) return;
    try {
      await _showAddendumSigningLink(current, source, response);
    } catch (_) {
      if (mounted) _message('The signing request was accepted, '
          'but its confirmation could not be displayed.');
    }
  }

  Future<void> _addDocumentFile({required bool newVersion}) async {
    final record = _record;
    if (record == null) return;
    try {
      final selection = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: newVersion
            ? ['pdf'] : ['pdf', 'png', 'jpg', 'jpeg'],
        withData: true,
      );
      if (selection == null || selection.files.isEmpty || !mounted) return;
      final file = selection.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('Selected file could not be read.');
      }
      if (newVersion) {
        if (widget.onAddVersion == null) return;
        await widget.onAddVersion!(record, file.name, bytes);
      } else {
        if (widget.onAddAttachment == null) return;
        await widget.onAddAttachment!(record, file.name, bytes);
      }
      if (!mounted) return;
      _pdfFuture = null;
      if (widget.loadDocument != null) {
        await _load();
      }
      _message(newVersion
          ? 'New PDF version was saved.'
          : 'Attachment added. Original PDF unchanged.');
    } catch (_) {
      _message(newVersion
          ? 'Unable to upload document version.'
          : 'Unable to add document attachment.');
    }
  }

  Future<void> _saveAttachment(
      DocumentRecord record, DocumentAttachmentReference attachment) async {
    final loader = widget.onDownloadAttachment;
    if (loader == null) return;
    try {
      final bytes = await loader(record, attachment);
      if (!mounted) return;
      final extension = switch (attachment.mimeType) {
        'application/pdf' => 'pdf',
        'image/png' => 'png',
        _ => 'jpg',
      };
      final cleaned = attachment.name.replaceAll(
          RegExp(r'[^A-Za-z0-9._-]'), '_');
      final filename = cleaned.toLowerCase().endsWith('.$extension')
          ? cleaned : 'Sign2Digital_Attachment_${attachment.id}.$extension';
      final saved = await FilePicker.saveFile(
        dialogTitle: 'Save attachment',
        fileName: filename,
        type: FileType.custom,
        allowedExtensions: [extension],
        bytes: bytes,
      );
      if (saved != null) {
        _message('Attachment saved.');
      }
    } catch (_) {
      _message('Unable to download this attachment.');
    }
  }

  Future<void> _chooseAttachment() async {
    final record = _record;
    if (record == null || record.attachments.isEmpty ||
        widget.onDownloadAttachment == null) {
      return;
    }
    await showSign2DigitalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .7,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: LocalizedUiText('Attachments', style: TextStyle(
                  fontFamily: 'Inter', fontWeight: FontWeight.w600,
                  fontSize: 18, color: AppColors.dark,
                )),
              ),
              for (final attachment in record.attachments)
                ListTile(
                  key: Key('document-attachment-${attachment.id}'),
                  leading: const Icon(Icons.download_outlined),
                  title: Text(attachment.name),
                  onTap: () {
                    Navigator.pop(sheet);
                    _saveAttachment(record, attachment);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _viewQuoteStatus(DocumentRecord record) async {
    final quote = record.quote;
    if (quote == null || !quote.approvedLocally || quote.isDemo ||
        _isVerifiedSignedQuote(record)) return;
    await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
      builder: (_) => SignatureRequestScreen(quote: quote.copy()),
    ));
    if (mounted && widget.loadDocument != null) await _load();
  }

  Future<void> _openLinkedSignedQuote(DocumentRecord record) async {
    final signed = _linkedSignedQuote(record);
    if (signed == null) {
      _message('No verified signed quote is available yet.');
      return;
    }
    await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
      builder: (_) => DocumentDetailsScreen(
        documentId: signed.id,
        document: signed,
        loadDocument: widget.loadDocument,
        loadSignedPdf: widget.loadSignedPdf,
        onAddAttachment: widget.onAddAttachment,
        onDownloadAttachment: widget.onDownloadAttachment,
        onAddVersion: widget.onAddVersion,
        onViewSignatures: widget.onViewSignatures,
      ),
    ));
    if (mounted && widget.loadDocument != null) await _load();
  }

  void _requestQuoteSignature(DocumentRecord record) {
    final quote = record.quote;
    if (quote == null || !quote.approvedLocally || quote.isDemo) {
      _message('A saved approved quote is required to request a signature.');
      return;
    }
    if (_isVerifiedSignedQuote(record)) {
      _message('This quote is already signed. Open its verified signed document.');
      return;
    }
    _viewQuoteStatus(record);
  }

  bool _canConvertToInvoice(DocumentRecord record) =>
      record.category == DocumentCategory.quotes && !record.demoOnly &&
      ActiveCompanySession.canWrite('invoices') &&
      (record.quote?.approvedLocally == true || _isVerifiedSignedQuote(record));

  void _convertToInvoice(DocumentRecord record) {
    if (!_canConvertToInvoice(record)) return;
    final related = record.related.where((item) =>
        RegExp(r'^quote-[1-9][0-9]*
    final canSend = isQuote && record.quote != null &&
        !_isVerifiedSignedQuote(record) &&
        ['draft', 'approved', 'sent'].contains(record.status.toLowerCase()) &&
        ActiveCompanySession.canWrite('quotes');
    if (isQuote && !canConvert && !canSend &&
        !_isApprovedUnsignedQuote(record) && _linkedSignedQuote(record) == null) {
      _message('No additional actions available.');
      return;
    }
    setState(() => _action = 3);
    showSign2DigitalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (canConvert)
            ListTile(
              key: const Key('document-convert-to-invoice'),
              leading: const Icon(Icons.receipt_long_outlined, color: AppColors.primary),
              title: const LocalizedUiText('Convert to Invoice'),
              onTap: () {
                Navigator.pop(sheet);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _convertToInvoice(record);
                });
              },
            ),
          if (_isApprovedUnsignedQuote(record) &&
              ActiveCompanySession.canWrite('quotes'))
            ListTile(
              key: const Key('document-more-request-signature'),
              leading: const Icon(Icons.draw_outlined,
                  color: AppColors.primary),
              title: const LocalizedUiText('Request Signature'),
              onTap: () {
                Navigator.pop(sheet);
                _requestQuoteSignature(record);
              },
            ),
          if (_isApprovedUnsignedQuote(record))
            ListTile(
              key: const Key('document-view-document-status'),
              leading: const Icon(Icons.track_changes_outlined),
              title: const LocalizedUiText('View Document Status'),
              onTap: () {
                Navigator.pop(sheet);
                _viewQuoteStatus(record);
              },
            ),
          if (_linkedSignedQuote(record) != null)
            ListTile(
              key: const Key('document-view-signed-quote'),
              leading: const Icon(Icons.verified_outlined),
              title: const LocalizedUiText('View Signed Document'),
              onTap: () {
                Navigator.pop(sheet);
                _openLinkedSignedQuote(record);
              },
            ),
          if (canSend)
            ListTile(
              key: const Key('document-send-quote'),
              leading: const Icon(Icons.send_outlined),
              title: const LocalizedUiText('Send Quote'),
              onTap: () {
                Navigator.pop(sheet);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _sendQuoteToCustomer(record);
                });
              },
            ),
          if (record.category == DocumentCategory.addends &&
              record.status.toLowerCase() == 'draft' &&
              RegExp(r'^addendum-[1-9][0-9]*$').hasMatch(record.id) &&
              _canApproveAddendum(record))
            ListTile(
              key: const Key('addendum-edit-server-draft'),
              leading: const Icon(Icons.edit_outlined),
              title: const LocalizedUiText('Edit Addendum Draft'),
              onTap: () async {
                Navigator.pop(sheet);
                await Sign2DigitalNavigation.push<void>(context,
                  MaterialPageRoute<void>(
                    builder: (_) => CreateAddendumScreen(
                      draftId: record.id,
                      linkedDocument: record.related.firstWhere(
                        (item) => item.id.startsWith('signed-'),
                      ),
                    ),
                  ),
                );
                if (mounted && widget.loadDocument != null) {
                  await _load();
                }
              },
            ),
          if (record.category == DocumentCategory.addends &&
              record.status.toLowerCase() == 'draft' &&
              RegExp(r'^addendum-[1-9][0-9]*$').hasMatch(record.id) &&
              _canApproveAddendum(record))
            ListTile(
              key: const Key('addendum-approve'),
              leading: const Icon(Icons.verified_outlined),
              title: const LocalizedUiText('Review and Approve Addendum'),
              onTap: () {
                Navigator.pop(sheet);
                // Do not open a second modal while the More sheet is still
                // processing its pop; this affects both Job and Documents.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _approveAddendum();
                });
              },
            ),
          if (ActiveCompanySession.canWrite('documents') &&
              record.category == DocumentCategory.addends &&
              AddendumDraftSession.load(record.addendumDraftId ?? '')
                  ?.isCreatedLocally == true &&
              (AddendumDraftSession.load(record.addendumDraftId ?? '')
                      ?.serverId == null ||
                  ['approved','sent'].contains(record.status.toLowerCase())))
            ListTile(
              key: const Key('addendum-send-for-signature'),
              leading: const Icon(Icons.draw_outlined),
              title: const LocalizedUiText('Send for Signature'),
              onTap: () {
                Navigator.pop(sheet);
                // A second modal cannot open until More begins closing.
                // Match the existing approval action's post-frame handoff.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _sendAddendumForSignature();
                });
              },
            ),
          if (!isQuote && widget.onDownloadAttachment != null &&
              record.attachments.isNotEmpty)
            ListTile(
              key: const Key('document-download-attachment'),
              leading: const Icon(Icons.download_outlined),
              title: const LocalizedUiText('Download Attachment'),
              onTap: () {
                Navigator.pop(sheet);
                _chooseAttachment();
              },
            ),
          if (!isQuote && ActiveCompanySession.canWrite('documents') &&
              widget.onAddAttachment != null &&
              RegExp(r'^(quote|signed|managed)-').hasMatch(record.id))
            ListTile(
              key: const Key('document-add-attachment'),
              leading: const Icon(Icons.attach_file_outlined),
              title: const LocalizedUiText('Add Attachment'),
              onTap: () {
                Navigator.pop(sheet);
                _addDocumentFile(newVersion: false);
              },
            ),
          if (ActiveCompanySession.canWrite('documents') &&
              widget.onAddVersion != null &&
              record.id.startsWith('managed-'))
            ListTile(
              key: const Key('document-add-version'),
              leading: const Icon(Icons.upload_file_outlined),
              title: const LocalizedUiText('Add PDF Version'),
              onTap: () {
                Navigator.pop(sheet);
                _addDocumentFile(newVersion: true);
              },
            ),
          if (!isQuote) ListTile(
          key: const Key('document-copy-reference'),
          leading: const Icon(Icons.copy_outlined),
          title: const LocalizedUiText('Copy document reference'),
          onTap: () async {
            Navigator.pop(sheet);
            await Clipboard.setData(ClipboardData(text: record.number));
            _message('Document reference copied.');
          },
        ),
        ]),
      ),
    );
  }

  void _selectTab(int index) {
    setState(() {
      _tab = index;
      if (index == 1) _pdfFuture = null;
    });
    // Re-read the verified signed/unsigned state when opening a quotation
    // Preview. An approval or customer signature may have completed while
    // this screen was open; never reuse a cached unsigned PDF after signing.
    if (index == 1 && widget.loadDocument != null &&
        _record?.id.startsWith('quote-') == true) {
      _load();
    }
  }

  bool _historyCanPreview(DocumentRecord record) {
    if (record.category == DocumentCategory.addends &&
        record.addendumDraftId != null) {
      return AddendumDraftSession.load(record.addendumDraftId!)
              ?.isCreatedLocally == true;
    }
    if (record.reportKind == ReportKind.workAcceptance) {
      return !record.demoOnly &&
          (record.workAcceptance?.verifiedReportPdf?.isNotEmpty ?? false);
    }
    if (record.status.toLowerCase() == 'signed' && !record.demoOnly) {
      return record.verifiedSignedPdfAvailable &&
          widget.loadSignedPdf != null;
    }
    return record.quote != null ||
        (_linkedSignedQuote(record) != null && widget.loadSignedPdf != null) ||
        (record.verifiedSignedPdfAvailable && widget.loadSignedPdf != null);
  }

  Future<void> _openLatestQuotePreview(DocumentRecord record) async {
    if (_openingQuotePreview) return;
    setState(() => _openingQuotePreview = true);
    try {
      final quoteMatch = RegExp(r'^quote-([1-9][0-9]*)$')
          .firstMatch(record.id);
      final relatedQuote = record.related.where(
        (item) => RegExp(r'^quote-[1-9][0-9]*$').hasMatch(item.id),
      ).toList();
      final serverId = quoteMatch != null
          ? int.parse(quoteMatch.group(1)!)
          : relatedQuote.isNotEmpty
              ? int.parse(relatedQuote.first.id.substring(6))
              : record.quote?.serverId;

      // A production quotation is always reloaded from Laravel. Do not
      // show saved but potentially stale details after a quote was revised.
      final isLive = !record.demoOnly &&
          (widget.loadDocument != null || (serverId != null &&
              MobileAuthRepository.shared.isSignedIn));
      if (isLive && (serverId == null || serverId <= 0)) {
        throw const FormatException('The original quotation is unavailable.');
      }
      final latest = isLive
          ? await RemoteQuoteRepository.shared.getQuote(serverId!)
          : record.quote?.copy();
      if (latest == null) {
        throw const FormatException('No quotation preview data is available.');
      }
      DocumentRecord current = record;
      if (isLive && widget.loadDocument != null) {
        final loaded = await widget.loadDocument!(record.id);
        if (loaded == null || loaded.id != record.id) {
          throw const FormatException('Quotation details changed. Reopen this record.');
        }
        current = loaded;
      }
      final signedArtifact = record.id.startsWith('signed-') &&
              current.verifiedSignedPdfAvailable
          ? current : _linkedSignedQuote(current);
      Uint8List? signedPdf;
      if (signedArtifact != null) {
        if (widget.loadSignedPdf == null) {
          throw const FormatException('The verified signed PDF is unavailable.');
        }
        signedPdf = await widget.loadSignedPdf!(signedArtifact);
        if (signedPdf == null || signedPdf.isEmpty) {
          throw const FormatException('The verified signed PDF is unavailable.');
        }
      }
      VerifiedQuoteBusinessSignature? businessSignature;
      QuoteDocumentTracking? tracking;
      if (isLive && signedPdf == null && latest.approvedLocally) {
        final request = await RemoteSignatureRequestRepository.shared.latest(latest);
        tracking = request?.tracking;
        if (signedPdf == null && request != null &&
            request.businessSignedAt != null) {
          businessSignature = await RemoteSignatureRequestRepository.shared
              .verifiedBusinessSignature(latest, signingRequest: request);
        }
      }
      if (!mounted) return;
      await Sign2DigitalNavigation.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => QuotePreviewScreen(
          quote: latest,
          tracking: tracking,
          verifiedBusinessSignature: businessSignature,
          verifiedSignedPdf: signedPdf,
        )),
      );
    } catch (error) {
      if (mounted) _message('Could not open latest quotation: $error');
    } finally {
      if (mounted) setState(() => _openingQuotePreview = false);
    }
  }

  void _view() {
    final record = _record;
    if (record == null) return;
    setState(() => _action = 0);
    if (record.category == DocumentCategory.quotes &&
        (record.quote != null ||
         RegExp(r'^(quote|signed)-[1-9][0-9]*$').hasMatch(record.id))) {
      _openLatestQuotePreview(record);
      return;
    }
    // Only the quotation View card opens the separate Quote Preview screen.
    // All other modules preserve the established Preview-tab behavior.
    _selectTab(1);
  }

  /// Draft editing and approval always use the existing Review Quote flow.
  /// Re-read from the authorized company API before opening an editable quote.
  Future<void> _reviewDraftQuote(DocumentRecord record) async {
    if (_quoteActionBusy || !ActiveCompanySession.canWrite('quotes')) return;
    setState(() => _quoteActionBusy = true);
    try {
      final fresh = widget.loadDocument == null
          ? record : await widget.loadDocument!(record.id);
      if (!mounted) return;
      if (fresh == null || fresh.id != record.id ||
          fresh.status.toLowerCase() != 'draft') {
        _message('This quotation is no longer a draft. Reopen the document.');
        if (widget.loadDocument != null) await _load();
        return;
      }
      final quote = fresh.quote;
      if (quote == null || (!quote.isDemo && quote.serverId == null)) {
        _message('The saved quotation could not be loaded for editing.');
        return;
      }
      await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
        builder: (_) => ReviewQuoteScreen(
          initialDraft: quote.copy(),
          preferInitialDraft: true,
        ),
      ));
      if (mounted && widget.loadDocument != null) await _load();
    } catch (error) {
      if (mounted) _message('Could not open quotation for review: $error');
    } finally {
      if (mounted) setState(() => _quoteActionBusy = false);
    }
  }

  Future<void> _sendQuoteToCustomer(DocumentRecord record) async {
    if (_quoteActionBusy || !ActiveCompanySession.canWrite('quotes')) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _quoteActionBusy = true);
    try {
      final fresh = widget.loadDocument == null
          ? record : await widget.loadDocument!(record.id);
      if (!mounted || ActiveCompanySession.companyId != company) return;
      if (fresh == null || fresh.id != record.id) {
        _message('Quotation status changed. Reopen the document.');
        return;
      }
      if (_isVerifiedSignedQuote(fresh)) {
        _message('This quote is already signed. Open its verified signed document.');
        if (widget.loadDocument != null) await _load();
        return;
      }
      if (!['draft', 'approved', 'sent'].contains(fresh.status.toLowerCase())) {
        _message('Quotation status changed. Reopen the document.');
        if (widget.loadDocument != null) await _load();
        return;
      }
      var quote = fresh.quote;
      if (quote == null) {
        _message('The saved quotation could not be loaded for editing.');
        return;
      }
      final live = MobileAuthRepository.shared.isSignedIn && !quote.isDemo;
      if (live) {
        if (quote.serverId == null ||
            (quote.companyId != null && int.tryParse(quote.companyId!) != company)) {
          _message('Quotation status changed. Reopen the document.');
          return;
        }
        quote = await RemoteQuoteRepository.shared.getQuote(quote.serverId!);
        if (!mounted || ActiveCompanySession.companyId != company) return;
        final current = quote;
        if (current.serverStatus == 'draft' &&
            (current.terms.trim().isEmpty || current.approvalIssues.any(
              (issue) => issue != 'Quote Number is required.'))) {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => ReviewQuoteScreen(initialDraft: current.copy(),
              preferInitialDraft: true),
          ));
          if (mounted && widget.loadDocument != null) await _load();
          return;
        }
        final wasDraft = current.serverStatus.toLowerCase() == 'draft';
        quote = await RemoteQuoteRepository.shared.approveForSending(current);
        if (!mounted || ActiveCompanySession.companyId != company) return;
        QuoteReviewSessionStore.save(quote);
        DocumentActivitySession.approved(quote);
        final approved = quote;
        final request = wasDraft ? null :
            await RemoteSignatureRequestRepository.shared.latest(approved);
        if (!mounted || ActiveCompanySession.companyId != company) return;
        final tracking = request?.tracking;
        if (tracking?.signed == true || tracking?.completed == true ||
            tracking?.requestIsActive == true) {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => SignatureRequestScreen(quote: approved.copy()),
          ));
        } else {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => SendQuoteScreen(quote: approved.copy(), tracking: tracking),
          ));
        }
      } else {
        final local = quote.copy();
        if (local.approvalIssues.isNotEmpty || local.terms.trim().isEmpty) {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => ReviewQuoteScreen(initialDraft: local, preferInitialDraft: true),
          ));
        } else {
          local.approvedLocally = true;
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => SendQuoteScreen(quote: local),
          ));
        }
      }
      if (mounted && widget.loadDocument != null) await _load();
    } catch (error) {
      if (mounted && !await Sign2DigitalSubscriptionGate.handle(context, error)) {
        _message('Could not open Send Quote: $error');
      }
    } finally {
      if (mounted) setState(() => _quoteActionBusy = false);
    }
  }

  /// The four existing View / Download / Share / More cards stay intact.
  /// Two equal-width, status-specific buttons appear beneath the quote detail.
  /// Signed quotes also expose the existing invoice conversion as a full-width action.
  Widget _quoteBottomActions(DocumentRecord record) {
    if (record.category != DocumentCategory.quotes) {
      return const SizedBox.shrink();
    }
    final status = _isVerifiedSignedQuote(record)
        ? 'signed' : record.status.toLowerCase();
    String? leftLabel, rightLabel;
    String? leftKey, rightKey;
    VoidCallback? leftAction, rightAction;
    var leftEnabled = !_quoteActionBusy;
    var rightEnabled = !_quoteActionBusy;

    switch (status) {
      case 'draft':
        leftLabel = 'Edit';
        rightLabel = 'Send to Customer';
        leftKey = 'document-quote-edit';
        rightKey = 'document-quote-approve';
        leftAction = () => _reviewDraftQuote(record);
        rightAction = () => _sendQuoteToCustomer(record);
        leftEnabled &= ActiveCompanySession.canWrite('quotes') &&
            record.quote != null;
        rightEnabled = leftEnabled;
      case 'approved':
        leftLabel = 'Download';
        rightLabel = 'Send to Customer';
        leftKey = 'document-quote-download';
        rightKey = 'document-quote-send';
        leftAction = _doDownload;
        rightAction = () => _sendQuoteToCustomer(record);
        leftEnabled &= record.verifiedSignedPdfAvailable ||
            (record.demoOnly && record.quote != null);
        rightEnabled &= ActiveCompanySession.canWrite('quotes') &&
            record.quote?.approvedLocally == true;
      case 'sent':
        leftLabel = 'Download';
        rightLabel = 'View Status';
        leftKey = 'document-quote-download';
        rightKey = 'document-quote-status';
        leftAction = _doDownload;
        rightAction = () => _viewQuoteStatus(record);
        leftEnabled &= record.verifiedSignedPdfAvailable ||
            (record.demoOnly && record.quote != null);
        rightEnabled &= record.quote?.approvedLocally == true;
      case 'signed':
        leftLabel = 'View Signed Document';
        rightLabel = 'Download Signed PDF';
        leftKey = 'document-quote-view-signed';
        rightKey = 'document-quote-download-signed';
        leftAction = () {
          if (_linkedSignedQuote(record) != null) {
            _openLinkedSignedQuote(record);
          } else if (record.verifiedSignedPdfAvailable) {
            // A standalone signed artifact is already the authoritative PDF.
            _selectTab(1);
          } else {
            _view();
          }
        };
        rightAction = _doDownload;
        leftEnabled &= record.verifiedSignedPdfAvailable ||
            _linkedSignedQuote(record) != null;
        rightEnabled = leftEnabled;
      default:
        return const SizedBox.shrink();
    }
    return Padding(
      key: const Key('document-quote-status-actions'),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(child: Sign2DigitalOutlinedButton(
              key: Key(leftKey), label: leftLabel,
              primaryOutline: true, enabled: leftEnabled,
              compactLabel: true,
              onPressed: leftAction,
            )),
            const SizedBox(width: 10),
            Expanded(child: Sign2DigitalPrimaryButton(
              key: Key(rightKey), label: rightLabel,
              compactLabel: true, height: 52, enabled: rightEnabled,
              onPressed: rightAction,
            )),
          ]),
          if (status == 'signed' && _canConvertToInvoice(record)) ...[
            const SizedBox(height: 10),
            Sign2DigitalPrimaryButton(
              key: const Key('document-quote-convert-to-invoice'),
              label: 'Convert to Invoice', height: 52,
              compactLabel: true, enabled: !_quoteActionBusy,
              onPressed: () => _convertToInvoice(record),
            ),
          ],
        ],
      ),
    );
  }

  static const _label = TextStyle(
    fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w500,
    letterSpacing: -0.3, color: AppColors.placeholder,
  );

  String _date(DateTime? date) {
    if (date == null) return 'Not available';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return AppDisplayFormats.date(context, date, short: true,
      english: '${months[date.month - 1]} ${date.day}, ${date.year}');
  }

  bool _canLinkJob(DocumentRecord record) =>
      !record.demoOnly && (record.jobId == null || record.jobId!.isEmpty) &&
      record.category == DocumentCategory.quotes &&
      RegExp(r'^(quote|signed)-[1-9][0-9]*$').hasMatch(record.id) &&
      ['draft','approved','sent','signed'].contains(record.status.toLowerCase()) &&
      MobileAuthRepository.shared.isSignedIn &&
      ActiveCompanySession.canRead('jobs') &&
      ActiveCompanySession.canRead('documents') &&
      ActiveCompanySession.canWrite('documents') &&
      ActiveCompanySession.canWrite('quotes');

  Future<void> _linkJob(DocumentRecord record) async {
    if (_linkingJob || !_canLinkJob(record)) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _linkingJob = true);
    try {
      final clientId = record.clientId ?? record.quote?.clientId;
      if (clientId == null || clientId.isEmpty) {
        _message('The quotation needs a linked client before selecting a job.');
        return;
      }
      final jobs = (await RemoteJobRepository.shared.listJobs())
          .where((job) => job.clientId == clientId && job.category != JobCategory.archived)
          .toList();
      if (!mounted || company != ActiveCompanySession.companyId) return;
      final selection = await Sign2DigitalSelectionSheet.showCustom<JobModel>(
        context: context, title: 'Select Job', icon: Icons.work_outline,
        subtitle: 'Choose a job for this quotation',
        builder: (sheet) => jobs.isEmpty
            ? const Padding(padding: EdgeInsets.all(20),
                child: LocalizedUiText('No jobs available for this client.'))
            : ListView.separated(
                shrinkWrap: true, padding: const EdgeInsets.fromLTRB(14,10,14,14),
                itemCount: jobs.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final job = jobs[index];
                  return ListTile(
                    key: ValueKey('document-link-job-${job.id}'),
                    title: Text(job.title), subtitle: Text(job.referenceNumber),
                    onTap: () => Navigator.of(sheet).pop(job),
                  );
                },
              ),
      );
      if (selection == null || !mounted || company != ActiveCompanySession.companyId) return;
      final updated = await RemoteDocumentRepository.shared.linkJob(record.id, selection.id);
      if (!mounted || company != ActiveCompanySession.companyId) return;
      if (updated.id != record.id || updated.jobId != selection.id) return;
      setState(() { _record = updated; _pdfFuture = null; });
      _message('Job linked successfully.');
    } on SignApiException catch (error) {
      if (mounted && company == ActiveCompanySession.companyId) _message(error.message);
    } catch (_) {
      if (mounted && company == ActiveCompanySession.companyId) _message('Unable to link job. Please try again.');
    } finally {
      if (mounted) setState(() => _linkingJob = false);
    }
  }

  Widget _details(DocumentRecord record) {
    final data = <(String, String)>[
      ('Document Type:', switch (record.category) {
        DocumentCategory.quotes => 'Quote',
        DocumentCategory.contacts => 'Contact',
        DocumentCategory.reports => 'Report',
        DocumentCategory.addends => 'Addendum',
        DocumentCategory.receipts => 'Receipt',
        DocumentCategory.invoices => 'Invoice',
        DocumentCategory.other => 'Other',
      }),
      (switch (record.category) {
        DocumentCategory.addends => 'Addendum Number:',
        DocumentCategory.reports => 'Report Number:',
        DocumentCategory.receipts => 'Receipt Number:',
        DocumentCategory.invoices => 'Invoice Number:',
        DocumentCategory.other || DocumentCategory.contacts =>
          'Document Number:',
        DocumentCategory.quotes => 'Quote Number:',
      }, record.number),
      ('Job', record.project),
      ('Client:', record.customer),
      ('Created By:', _createdByCompany.isNotEmpty
        ? _createdByCompany : (record.createdBy ?? 'Not available')),
      ('Created Date:', _date(record.createdAt ?? record.quote?.date)),
      ('Last Update:', _date(record.updatedAt ?? record.timestamp)),
      if (!record.demoOnly) ('Version:', 'v${record.version}'),
      if (!record.demoOnly && record.attachmentNames.isNotEmpty)
        ('Attachments:', record.attachmentNames.join(', ')),
      ('Valid Until:', _date(record.validUntil ?? record.quote?.validUntil)),
      ('Status:', _linkedSignedQuote(record) != null ? 'Signed' : record.status),
    ];
    return Sign2DigitalInformationTable(
      heading: 'Document Information',
      rows: [
        for (var i = 0; i < data.length; i++)
          Sign2DigitalInformationRow(data[i].$1, data[i].$2,
            isStatus: i == data.length - 1,
            onTap: data[i].$1 == 'Job' && _canLinkJob(record) && !_linkingJob
                ? () => _linkJob(record)
                : data[i].$1 == 'Attachments:' &&
                    record.category == DocumentCategory.quotes &&
                    record.attachments.isNotEmpty && widget.onDownloadAttachment != null
                    ? _chooseAttachment : null),
      ],
    );
  }

  Widget _actions() => Row(
    key: const Key('document-detail-actions'),
    children: [
      for (var i = 0; i < 4; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: Sign2DigitalSignatureActionCard(
            key: Key('document-action-$i'),
            label: ['View', 'Download', 'Share', 'More'][i],
            icon: [
              Icons.visibility_outlined, Icons.download_outlined,
              Icons.link_outlined, Icons.more_horiz,
            ][i],
            selected: _action == i,
            documentStyling: true,
            height: 74,
            onTap: [ _view, _doDownload, _doShare, _more ][i],
          ),
        ),
      ],
    ],
  );

  Widget _preview(DocumentRecord record) {
    // Existing M6 drafts and legacy approved quotes without frozen PDF bytes
    // can still display their current saved fields using the approved
    // Sign2Digital Quote Preview styling. This is NOT a signed/approved PDF.
    if (_needsReadOnlyQuotePreview(record)) {
      final quote = record.quote;
      if (quote == null) {
        return const LocalizedUiText(
          'The saved quote preview is unavailable for this account.',
          key: Key('document-quote-preview-unavailable'),
          style: _label,
        );
      }
      final isDraft = record.status.toLowerCase() == 'draft';
      return Column(
        key: const Key('document-read-only-quote-preview'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              isDraft
                  ? 'DRAFT PREVIEW — saved quote details, not an approved PDF.'
                  : 'UNVERIFIED QUOTE PREVIEW — the original approved PDF '
                    'is unavailable. These are saved quote details, not '
                    'the original approved or signed document.',
              key: const Key('document-quote-preview-notice'),
              style: const TextStyle(
                fontFamily: 'Inter', fontSize: 12,
                fontWeight: FontWeight.w500, color: AppColors.primary,
              ),
            ),
          ),
          Sign2DigitalFinancialDocumentSections(
            document: quote, showSignature: false,
          ).invoiceOrQuoteDocument(),
        ],
      );
    }
    if (_signed && !record.demoOnly &&
        (!record.verifiedSignedPdfAvailable || widget.loadSignedPdf == null)) {
      return const LocalizedUiText(
        'The verified signed document is not available yet.',
        key: Key('document-signed-pdf-unavailable'),
        style: _label,
      );
    }
    final hasWorkAcceptancePdf =
        record.reportKind == ReportKind.workAcceptance &&
        !record.demoOnly &&
        (record.workAcceptance?.verifiedReportPdf?.isNotEmpty ?? false);
    final addendumReady = record.category == DocumentCategory.addends &&
        record.addendumDraftId != null &&
        AddendumDraftSession.load(record.addendumDraftId!)?.isCreatedLocally ==
            true;
    if (record.quote == null &&
        !record.verifiedSignedPdfAvailable &&
        _linkedSignedQuote(record) == null &&
        !hasWorkAcceptancePdf && !addendumReady) {
      return const LocalizedUiText('No document preview is available.', style: _label);
    }
    return FutureBuilder<Uint8List?>(
      future: _pdf(record),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const LocalizedUiText('Unable to load the PDF preview.', style: _label);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return const LocalizedUiText('No document preview is available.', style: _label);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (record.demoOnly)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: LocalizedUiText(
                  'DEMO PDF — not a verified signed document.',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 12,
                    color: AppColors.primary),
                ),
              ),
            SizedBox(
              height: 480,
              child: widget.pdfPreviewBuilder?.call(bytes) ?? PdfPreview(
                key: const Key('document-pdf-preview'),
                build: (_) async => bytes,
                allowPrinting: false,
                allowSharing: false,
                canChangeOrientation: false,
                canChangePageFormat: false,
                useActions: false,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _related(DocumentRecord record) {
    final linked = record.related.where((item) => item.id != record.id).toList();
    if (linked.isEmpty) {
      return const LocalizedUiText('No related documents are available.',
        key: Key('document-related-empty'), style: _label);
    }
    return Column(children: [
      for (var i = 0; i < linked.length; i++) ...[
        Sign2DigitalQuoteSummaryCard(
          quoteNumber: linked[i].number,
          titleOverride: linked[i].title,
          projectName: linked[i].project,
          customerName: linked[i].customer,
          status: linked[i].status,
          documentDate: linked[i].timestamp,
          listStyle: true,
          onTap: () => Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => DocumentDetailsScreen(
              documentId: linked[i].id,
              document: widget.loadDocument != null &&
                      (linked[i].id.startsWith('quote-') &&
                              !linked[i].verifiedSignedPdfAvailable ||
                          linked[i].id.startsWith('addendum-'))
                  ? null : linked[i],
              loadDocument: widget.loadDocument,
              loadSignedPdf: widget.loadSignedPdf,
              onAddVersion: widget.onAddVersion,
              onAddAttachment: widget.onAddAttachment,
              onDownloadAttachment: widget.onDownloadAttachment,
              onViewSignatures: widget.onViewSignatures,
              onApproveAddendum: widget.onApproveAddendum,
              requestAddendumSignature: widget.requestAddendumSignature,
            ),
          )),
        ),
        if (i < linked.length - 1) const SizedBox(height: 20),
      ],
    ]);
  }

  Widget _body(DocumentRecord record) => SingleChildScrollView(
    key: const Key('document-details-scroll'),
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Center(child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth:
          MediaQuery.sizeOf(context).width >= 900 ? double.infinity : 720),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Sign2DigitalQuoteSummaryCard(
            detailsStyle: true,
            quoteNumber: record.number,
            titleOverride: record.title,
            projectName: record.project,
             onProjectTap: _canLinkJob(record) && !_linkingJob ? () => _linkJob(record) : null,
            status: _linkedSignedQuote(record) != null ? 'Signed' : record.status,
          ),
          const SizedBox(height: 20),
          if (_tab != 3) ...[
            _actions(),
            const SizedBox(height: 20),
          ],
          Stack(children: [
            const Positioned(
              bottom: 0, left: 0, right: 0,
              child: Divider(height: 1, thickness: 1,
                color: AppColors.lightBorder),
            ),
            Sign2DigitalDetailsTabs(
              labels: tabs, selectedIndex: _tab,
              onSelected: _selectTab,
            ),
          ]),
          SizedBox(height: _tab == 3 ? 25 : 20),
          if (_tab == 0) _details(record)
          else if (_tab == 1) _preview(record)
          else if (_tab == 2) _related(record)
          else Sign2DigitalDocumentHistory(
            document: record,
            onViewSignatures: widget.onViewSignatures,
            onOpenDocument: _selectTab,
            canPreview: _historyCanPreview(record),
            additionalEvents: _extraHistory),
        ],
      ),
    )),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(child: Column(
      children: [
        Sign2DigitalHeader(translateTitle: true, title: 'Documents',
          onBack: () => Navigator.of(context).maybePop()),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(
                  key: Key('document-details-loading')))
              : _denied
                  ? const Center(child: LocalizedUiText('Permission denied for this document.'))
                  : _loadError != null
                      ? Center(child: TextButton(
                          key: const Key('document-details-retry'),
                          onPressed: _load, child: Text('$_loadError Retry')))
                      : _record == null
                          ? const Center(child: LocalizedUiText('Document not found.',
                              key: Key('document-details-missing')))
                          : _body(_record!),
        ),
        // Two equal-width actions for the current quote status. Other
        // document categories retain their existing footer and four cards.
        if (_record != null && _tab != 3 &&
            _record!.category == DocumentCategory.quotes)
          _quoteBottomActions(_record!),
      ],
    )),
  );
}
).hasMatch(item.id));
    final id = record.quote?.serverId ??
        int.tryParse(record.id.startsWith('quote-') ? record.id.substring(6) : '') ??
        (related.isNotEmpty ? int.tryParse(related.first.id.substring(6)) : null);
    if (id == null || id < 1) {
      _message('The original quotation is unavailable.');
      return;
    }
    openInvoiceCreation(context, quoteId: id);
  }

  void _more() {
    final record = _record;
    if (record == null) return;
    final isQuote = record.category == DocumentCategory.quotes;
    final canConvert = _canConvertToInvoice(record);
    final canSend = isQuote && record.quote != null &&
        !_isVerifiedSignedQuote(record) &&
        ['draft', 'approved', 'sent'].contains(record.status.toLowerCase()) &&
        ActiveCompanySession.canWrite('quotes');
    if (isQuote && !canConvert && !canSend &&
        !_isApprovedUnsignedQuote(record) && _linkedSignedQuote(record) == null) {
      _message('No additional actions available.');
      return;
    }
    setState(() => _action = 3);
    showSign2DigitalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (canConvert)
            ListTile(
              key: const Key('document-convert-to-invoice'),
              leading: const Icon(Icons.receipt_long_outlined, color: AppColors.primary),
              title: const LocalizedUiText('Convert to Invoice'),
              onTap: () {
                Navigator.pop(sheet);
                final related = record.related.where((item) =>
                  RegExp(r'^quote-[1-9][0-9]*$').hasMatch(item.id));
                final id = record.quote?.serverId ??
                    int.tryParse(record.id.startsWith('quote-') ? record.id.substring(6) : '') ??
                    (related.isNotEmpty ? int.tryParse(related.first.id.substring(6)) : null);
                if (id == null) { _message('The original quotation is unavailable.'); return; }
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) openInvoiceCreation(context, quoteId: id);
                });
              },
            ),
          if (_isApprovedUnsignedQuote(record) &&
              ActiveCompanySession.canWrite('quotes'))
            ListTile(
              key: const Key('document-more-request-signature'),
              leading: const Icon(Icons.draw_outlined,
                  color: AppColors.primary),
              title: const LocalizedUiText('Request Signature'),
              onTap: () {
                Navigator.pop(sheet);
                _requestQuoteSignature(record);
              },
            ),
          if (_isApprovedUnsignedQuote(record))
            ListTile(
              key: const Key('document-view-document-status'),
              leading: const Icon(Icons.track_changes_outlined),
              title: const LocalizedUiText('View Document Status'),
              onTap: () {
                Navigator.pop(sheet);
                _viewQuoteStatus(record);
              },
            ),
          if (_linkedSignedQuote(record) != null)
            ListTile(
              key: const Key('document-view-signed-quote'),
              leading: const Icon(Icons.verified_outlined),
              title: const LocalizedUiText('View Signed Document'),
              onTap: () {
                Navigator.pop(sheet);
                _openLinkedSignedQuote(record);
              },
            ),
          if (canSend)
            ListTile(
              key: const Key('document-send-quote'),
              leading: const Icon(Icons.send_outlined),
              title: const LocalizedUiText('Send Quote'),
              onTap: () {
                Navigator.pop(sheet);
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _sendQuoteToCustomer(record);
                });
              },
            ),
          if (record.category == DocumentCategory.addends &&
              record.status.toLowerCase() == 'draft' &&
              RegExp(r'^addendum-[1-9][0-9]*$').hasMatch(record.id) &&
              _canApproveAddendum(record))
            ListTile(
              key: const Key('addendum-edit-server-draft'),
              leading: const Icon(Icons.edit_outlined),
              title: const LocalizedUiText('Edit Addendum Draft'),
              onTap: () async {
                Navigator.pop(sheet);
                await Sign2DigitalNavigation.push<void>(context,
                  MaterialPageRoute<void>(
                    builder: (_) => CreateAddendumScreen(
                      draftId: record.id,
                      linkedDocument: record.related.firstWhere(
                        (item) => item.id.startsWith('signed-'),
                      ),
                    ),
                  ),
                );
                if (mounted && widget.loadDocument != null) {
                  await _load();
                }
              },
            ),
          if (record.category == DocumentCategory.addends &&
              record.status.toLowerCase() == 'draft' &&
              RegExp(r'^addendum-[1-9][0-9]*$').hasMatch(record.id) &&
              _canApproveAddendum(record))
            ListTile(
              key: const Key('addendum-approve'),
              leading: const Icon(Icons.verified_outlined),
              title: const LocalizedUiText('Review and Approve Addendum'),
              onTap: () {
                Navigator.pop(sheet);
                // Do not open a second modal while the More sheet is still
                // processing its pop; this affects both Job and Documents.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _approveAddendum();
                });
              },
            ),
          if (ActiveCompanySession.canWrite('documents') &&
              record.category == DocumentCategory.addends &&
              AddendumDraftSession.load(record.addendumDraftId ?? '')
                  ?.isCreatedLocally == true &&
              (AddendumDraftSession.load(record.addendumDraftId ?? '')
                      ?.serverId == null ||
                  ['approved','sent'].contains(record.status.toLowerCase())))
            ListTile(
              key: const Key('addendum-send-for-signature'),
              leading: const Icon(Icons.draw_outlined),
              title: const LocalizedUiText('Send for Signature'),
              onTap: () {
                Navigator.pop(sheet);
                // A second modal cannot open until More begins closing.
                // Match the existing approval action's post-frame handoff.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _sendAddendumForSignature();
                });
              },
            ),
          if (!isQuote && widget.onDownloadAttachment != null &&
              record.attachments.isNotEmpty)
            ListTile(
              key: const Key('document-download-attachment'),
              leading: const Icon(Icons.download_outlined),
              title: const LocalizedUiText('Download Attachment'),
              onTap: () {
                Navigator.pop(sheet);
                _chooseAttachment();
              },
            ),
          if (!isQuote && ActiveCompanySession.canWrite('documents') &&
              widget.onAddAttachment != null &&
              RegExp(r'^(quote|signed|managed)-').hasMatch(record.id))
            ListTile(
              key: const Key('document-add-attachment'),
              leading: const Icon(Icons.attach_file_outlined),
              title: const LocalizedUiText('Add Attachment'),
              onTap: () {
                Navigator.pop(sheet);
                _addDocumentFile(newVersion: false);
              },
            ),
          if (ActiveCompanySession.canWrite('documents') &&
              widget.onAddVersion != null &&
              record.id.startsWith('managed-'))
            ListTile(
              key: const Key('document-add-version'),
              leading: const Icon(Icons.upload_file_outlined),
              title: const LocalizedUiText('Add PDF Version'),
              onTap: () {
                Navigator.pop(sheet);
                _addDocumentFile(newVersion: true);
              },
            ),
          if (!isQuote) ListTile(
          key: const Key('document-copy-reference'),
          leading: const Icon(Icons.copy_outlined),
          title: const LocalizedUiText('Copy document reference'),
          onTap: () async {
            Navigator.pop(sheet);
            await Clipboard.setData(ClipboardData(text: record.number));
            _message('Document reference copied.');
          },
        ),
        ]),
      ),
    );
  }

  void _selectTab(int index) {
    setState(() {
      _tab = index;
      if (index == 1) _pdfFuture = null;
    });
    // Re-read the verified signed/unsigned state when opening a quotation
    // Preview. An approval or customer signature may have completed while
    // this screen was open; never reuse a cached unsigned PDF after signing.
    if (index == 1 && widget.loadDocument != null &&
        _record?.id.startsWith('quote-') == true) {
      _load();
    }
  }

  bool _historyCanPreview(DocumentRecord record) {
    if (record.category == DocumentCategory.addends &&
        record.addendumDraftId != null) {
      return AddendumDraftSession.load(record.addendumDraftId!)
              ?.isCreatedLocally == true;
    }
    if (record.reportKind == ReportKind.workAcceptance) {
      return !record.demoOnly &&
          (record.workAcceptance?.verifiedReportPdf?.isNotEmpty ?? false);
    }
    if (record.status.toLowerCase() == 'signed' && !record.demoOnly) {
      return record.verifiedSignedPdfAvailable &&
          widget.loadSignedPdf != null;
    }
    return record.quote != null ||
        (_linkedSignedQuote(record) != null && widget.loadSignedPdf != null) ||
        (record.verifiedSignedPdfAvailable && widget.loadSignedPdf != null);
  }

  Future<void> _openLatestQuotePreview(DocumentRecord record) async {
    if (_openingQuotePreview) return;
    setState(() => _openingQuotePreview = true);
    try {
      final quoteMatch = RegExp(r'^quote-([1-9][0-9]*)$')
          .firstMatch(record.id);
      final relatedQuote = record.related.where(
        (item) => RegExp(r'^quote-[1-9][0-9]*$').hasMatch(item.id),
      ).toList();
      final serverId = quoteMatch != null
          ? int.parse(quoteMatch.group(1)!)
          : relatedQuote.isNotEmpty
              ? int.parse(relatedQuote.first.id.substring(6))
              : record.quote?.serverId;

      // A production quotation is always reloaded from Laravel. Do not
      // show saved but potentially stale details after a quote was revised.
      final isLive = !record.demoOnly &&
          (widget.loadDocument != null || (serverId != null &&
              MobileAuthRepository.shared.isSignedIn));
      if (isLive && (serverId == null || serverId <= 0)) {
        throw const FormatException('The original quotation is unavailable.');
      }
      final latest = isLive
          ? await RemoteQuoteRepository.shared.getQuote(serverId!)
          : record.quote?.copy();
      if (latest == null) {
        throw const FormatException('No quotation preview data is available.');
      }
      DocumentRecord current = record;
      if (isLive && widget.loadDocument != null) {
        final loaded = await widget.loadDocument!(record.id);
        if (loaded == null || loaded.id != record.id) {
          throw const FormatException('Quotation details changed. Reopen this record.');
        }
        current = loaded;
      }
      final signedArtifact = record.id.startsWith('signed-') &&
              current.verifiedSignedPdfAvailable
          ? current : _linkedSignedQuote(current);
      Uint8List? signedPdf;
      if (signedArtifact != null) {
        if (widget.loadSignedPdf == null) {
          throw const FormatException('The verified signed PDF is unavailable.');
        }
        signedPdf = await widget.loadSignedPdf!(signedArtifact);
        if (signedPdf == null || signedPdf.isEmpty) {
          throw const FormatException('The verified signed PDF is unavailable.');
        }
      }
      VerifiedQuoteBusinessSignature? businessSignature;
      QuoteDocumentTracking? tracking;
      if (isLive && signedPdf == null && latest.approvedLocally) {
        final request = await RemoteSignatureRequestRepository.shared.latest(latest);
        tracking = request?.tracking;
        if (signedPdf == null && request != null &&
            request.businessSignedAt != null) {
          businessSignature = await RemoteSignatureRequestRepository.shared
              .verifiedBusinessSignature(latest, signingRequest: request);
        }
      }
      if (!mounted) return;
      await Sign2DigitalNavigation.push<void>(
        context,
        MaterialPageRoute<void>(builder: (_) => QuotePreviewScreen(
          quote: latest,
          tracking: tracking,
          verifiedBusinessSignature: businessSignature,
          verifiedSignedPdf: signedPdf,
        )),
      );
    } catch (error) {
      if (mounted) _message('Could not open latest quotation: $error');
    } finally {
      if (mounted) setState(() => _openingQuotePreview = false);
    }
  }

  void _view() {
    final record = _record;
    if (record == null) return;
    setState(() => _action = 0);
    if (record.category == DocumentCategory.quotes &&
        (record.quote != null ||
         RegExp(r'^(quote|signed)-[1-9][0-9]*$').hasMatch(record.id))) {
      _openLatestQuotePreview(record);
      return;
    }
    // Only the quotation View card opens the separate Quote Preview screen.
    // All other modules preserve the established Preview-tab behavior.
    _selectTab(1);
  }

  /// Draft editing and approval always use the existing Review Quote flow.
  /// Re-read from the authorized company API before opening an editable quote.
  Future<void> _reviewDraftQuote(DocumentRecord record) async {
    if (_quoteActionBusy || !ActiveCompanySession.canWrite('quotes')) return;
    setState(() => _quoteActionBusy = true);
    try {
      final fresh = widget.loadDocument == null
          ? record : await widget.loadDocument!(record.id);
      if (!mounted) return;
      if (fresh == null || fresh.id != record.id ||
          fresh.status.toLowerCase() != 'draft') {
        _message('This quotation is no longer a draft. Reopen the document.');
        if (widget.loadDocument != null) await _load();
        return;
      }
      final quote = fresh.quote;
      if (quote == null || (!quote.isDemo && quote.serverId == null)) {
        _message('The saved quotation could not be loaded for editing.');
        return;
      }
      await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
        builder: (_) => ReviewQuoteScreen(
          initialDraft: quote.copy(),
          preferInitialDraft: true,
        ),
      ));
      if (mounted && widget.loadDocument != null) await _load();
    } catch (error) {
      if (mounted) _message('Could not open quotation for review: $error');
    } finally {
      if (mounted) setState(() => _quoteActionBusy = false);
    }
  }

  Future<void> _sendQuoteToCustomer(DocumentRecord record) async {
    if (_quoteActionBusy || !ActiveCompanySession.canWrite('quotes')) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _quoteActionBusy = true);
    try {
      final fresh = widget.loadDocument == null
          ? record : await widget.loadDocument!(record.id);
      if (!mounted || ActiveCompanySession.companyId != company) return;
      if (fresh == null || fresh.id != record.id) {
        _message('Quotation status changed. Reopen the document.');
        return;
      }
      if (_isVerifiedSignedQuote(fresh)) {
        _message('This quote is already signed. Open its verified signed document.');
        if (widget.loadDocument != null) await _load();
        return;
      }
      if (!['draft', 'approved', 'sent'].contains(fresh.status.toLowerCase())) {
        _message('Quotation status changed. Reopen the document.');
        if (widget.loadDocument != null) await _load();
        return;
      }
      var quote = fresh.quote;
      if (quote == null) {
        _message('The saved quotation could not be loaded for editing.');
        return;
      }
      final live = MobileAuthRepository.shared.isSignedIn && !quote.isDemo;
      if (live) {
        if (quote.serverId == null ||
            (quote.companyId != null && int.tryParse(quote.companyId!) != company)) {
          _message('Quotation status changed. Reopen the document.');
          return;
        }
        quote = await RemoteQuoteRepository.shared.getQuote(quote.serverId!);
        if (!mounted || ActiveCompanySession.companyId != company) return;
        final current = quote;
        if (current.serverStatus == 'draft' &&
            (current.terms.trim().isEmpty || current.approvalIssues.any(
              (issue) => issue != 'Quote Number is required.'))) {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => ReviewQuoteScreen(initialDraft: current.copy(),
              preferInitialDraft: true),
          ));
          if (mounted && widget.loadDocument != null) await _load();
          return;
        }
        final wasDraft = current.serverStatus.toLowerCase() == 'draft';
        quote = await RemoteQuoteRepository.shared.approveForSending(current);
        if (!mounted || ActiveCompanySession.companyId != company) return;
        QuoteReviewSessionStore.save(quote);
        DocumentActivitySession.approved(quote);
        final approved = quote;
        final request = wasDraft ? null :
            await RemoteSignatureRequestRepository.shared.latest(approved);
        if (!mounted || ActiveCompanySession.companyId != company) return;
        final tracking = request?.tracking;
        if (tracking?.signed == true || tracking?.completed == true ||
            tracking?.requestIsActive == true) {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => SignatureRequestScreen(quote: approved.copy()),
          ));
        } else {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => SendQuoteScreen(quote: approved.copy(), tracking: tracking),
          ));
        }
      } else {
        final local = quote.copy();
        if (local.approvalIssues.isNotEmpty || local.terms.trim().isEmpty) {
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => ReviewQuoteScreen(initialDraft: local, preferInitialDraft: true),
          ));
        } else {
          local.approvedLocally = true;
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => SendQuoteScreen(quote: local),
          ));
        }
      }
      if (mounted && widget.loadDocument != null) await _load();
    } catch (error) {
      if (mounted && !await Sign2DigitalSubscriptionGate.handle(context, error)) {
        _message('Could not open Send Quote: $error');
      }
    } finally {
      if (mounted) setState(() => _quoteActionBusy = false);
    }
  }

  /// The four existing View / Download / Share / More cards stay intact.
  /// Two equal-width, status-specific buttons appear beneath the quote detail.
  /// No new PDF/signing/approval UI is introduced.
  Widget _quoteBottomActions(DocumentRecord record) {
    if (record.category != DocumentCategory.quotes) {
      return const SizedBox.shrink();
    }
    final status = _isVerifiedSignedQuote(record)
        ? 'signed' : record.status.toLowerCase();
    String? leftLabel, rightLabel;
    String? leftKey, rightKey;
    VoidCallback? leftAction, rightAction;
    var leftEnabled = !_quoteActionBusy;
    var rightEnabled = !_quoteActionBusy;

    switch (status) {
      case 'draft':
        leftLabel = 'Edit';
        rightLabel = 'Send to Customer';
        leftKey = 'document-quote-edit';
        rightKey = 'document-quote-approve';
        leftAction = () => _reviewDraftQuote(record);
        rightAction = () => _sendQuoteToCustomer(record);
        leftEnabled &= ActiveCompanySession.canWrite('quotes') &&
            record.quote != null;
        rightEnabled = leftEnabled;
      case 'approved':
        leftLabel = 'Download';
        rightLabel = 'Send to Customer';
        leftKey = 'document-quote-download';
        rightKey = 'document-quote-send';
        leftAction = _doDownload;
        rightAction = () => _sendQuoteToCustomer(record);
        leftEnabled &= record.verifiedSignedPdfAvailable ||
            (record.demoOnly && record.quote != null);
        rightEnabled &= ActiveCompanySession.canWrite('quotes') &&
            record.quote?.approvedLocally == true;
      case 'sent':
        leftLabel = 'Download';
        rightLabel = 'View Status';
        leftKey = 'document-quote-download';
        rightKey = 'document-quote-status';
        leftAction = _doDownload;
        rightAction = () => _viewQuoteStatus(record);
        leftEnabled &= record.verifiedSignedPdfAvailable ||
            (record.demoOnly && record.quote != null);
        rightEnabled &= record.quote?.approvedLocally == true;
      case 'signed':
        leftLabel = 'View Signed Document';
        rightLabel = 'Download Signed PDF';
        leftKey = 'document-quote-view-signed';
        rightKey = 'document-quote-download-signed';
        leftAction = () {
          if (_linkedSignedQuote(record) != null) {
            _openLinkedSignedQuote(record);
          } else if (record.verifiedSignedPdfAvailable) {
            // A standalone signed artifact is already the authoritative PDF.
            _selectTab(1);
          } else {
            _view();
          }
        };
        rightAction = _doDownload;
        leftEnabled &= record.verifiedSignedPdfAvailable ||
            _linkedSignedQuote(record) != null;
        rightEnabled = leftEnabled;
      default:
        return const SizedBox.shrink();
    }
    return Padding(
      key: const Key('document-quote-status-actions'),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: Row(children: [
        Expanded(child: Sign2DigitalOutlinedButton(
          key: Key(leftKey), label: leftLabel,
          primaryOutline: true, enabled: leftEnabled,
          // Match the primary action's single-line compact treatment.
          compactLabel: true,
          onPressed: leftAction,
        )),
        const SizedBox(width: 10),
        Expanded(child: Sign2DigitalPrimaryButton(
          key: Key(rightKey), label: rightLabel,
          compactLabel: true, height: 52, enabled: rightEnabled,
          onPressed: rightAction,
        )),
      ]),
    );
  }

  static const _label = TextStyle(
    fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w500,
    letterSpacing: -0.3, color: AppColors.placeholder,
  );

  String _date(DateTime? date) {
    if (date == null) return 'Not available';
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return AppDisplayFormats.date(context, date, short: true,
      english: '${months[date.month - 1]} ${date.day}, ${date.year}');
  }

  bool _canLinkJob(DocumentRecord record) =>
      !record.demoOnly && (record.jobId == null || record.jobId!.isEmpty) &&
      record.category == DocumentCategory.quotes &&
      RegExp(r'^(quote|signed)-[1-9][0-9]*$').hasMatch(record.id) &&
      ['draft','approved','sent','signed'].contains(record.status.toLowerCase()) &&
      MobileAuthRepository.shared.isSignedIn &&
      ActiveCompanySession.canRead('jobs') &&
      ActiveCompanySession.canRead('documents') &&
      ActiveCompanySession.canWrite('documents') &&
      ActiveCompanySession.canWrite('quotes');

  Future<void> _linkJob(DocumentRecord record) async {
    if (_linkingJob || !_canLinkJob(record)) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _linkingJob = true);
    try {
      final clientId = record.clientId ?? record.quote?.clientId;
      if (clientId == null || clientId.isEmpty) {
        _message('The quotation needs a linked client before selecting a job.');
        return;
      }
      final jobs = (await RemoteJobRepository.shared.listJobs())
          .where((job) => job.clientId == clientId && job.category != JobCategory.archived)
          .toList();
      if (!mounted || company != ActiveCompanySession.companyId) return;
      final selection = await Sign2DigitalSelectionSheet.showCustom<JobModel>(
        context: context, title: 'Select Job', icon: Icons.work_outline,
        subtitle: 'Choose a job for this quotation',
        builder: (sheet) => jobs.isEmpty
            ? const Padding(padding: EdgeInsets.all(20),
                child: LocalizedUiText('No jobs available for this client.'))
            : ListView.separated(
                shrinkWrap: true, padding: const EdgeInsets.fromLTRB(14,10,14,14),
                itemCount: jobs.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final job = jobs[index];
                  return ListTile(
                    key: ValueKey('document-link-job-${job.id}'),
                    title: Text(job.title), subtitle: Text(job.referenceNumber),
                    onTap: () => Navigator.of(sheet).pop(job),
                  );
                },
              ),
      );
      if (selection == null || !mounted || company != ActiveCompanySession.companyId) return;
      final updated = await RemoteDocumentRepository.shared.linkJob(record.id, selection.id);
      if (!mounted || company != ActiveCompanySession.companyId) return;
      if (updated.id != record.id || updated.jobId != selection.id) return;
      setState(() { _record = updated; _pdfFuture = null; });
      _message('Job linked successfully.');
    } on SignApiException catch (error) {
      if (mounted && company == ActiveCompanySession.companyId) _message(error.message);
    } catch (_) {
      if (mounted && company == ActiveCompanySession.companyId) _message('Unable to link job. Please try again.');
    } finally {
      if (mounted) setState(() => _linkingJob = false);
    }
  }

  Widget _details(DocumentRecord record) {
    final data = <(String, String)>[
      ('Document Type:', switch (record.category) {
        DocumentCategory.quotes => 'Quote',
        DocumentCategory.contacts => 'Contact',
        DocumentCategory.reports => 'Report',
        DocumentCategory.addends => 'Addendum',
        DocumentCategory.receipts => 'Receipt',
        DocumentCategory.invoices => 'Invoice',
        DocumentCategory.other => 'Other',
      }),
      (switch (record.category) {
        DocumentCategory.addends => 'Addendum Number:',
        DocumentCategory.reports => 'Report Number:',
        DocumentCategory.receipts => 'Receipt Number:',
        DocumentCategory.invoices => 'Invoice Number:',
        DocumentCategory.other || DocumentCategory.contacts =>
          'Document Number:',
        DocumentCategory.quotes => 'Quote Number:',
      }, record.number),
      ('Job', record.project),
      ('Client:', record.customer),
      ('Created By:', _createdByCompany.isNotEmpty
        ? _createdByCompany : (record.createdBy ?? 'Not available')),
      ('Created Date:', _date(record.createdAt ?? record.quote?.date)),
      ('Last Update:', _date(record.updatedAt ?? record.timestamp)),
      if (!record.demoOnly) ('Version:', 'v${record.version}'),
      if (!record.demoOnly && record.attachmentNames.isNotEmpty)
        ('Attachments:', record.attachmentNames.join(', ')),
      ('Valid Until:', _date(record.validUntil ?? record.quote?.validUntil)),
      ('Status:', _linkedSignedQuote(record) != null ? 'Signed' : record.status),
    ];
    return Sign2DigitalInformationTable(
      heading: 'Document Information',
      rows: [
        for (var i = 0; i < data.length; i++)
          Sign2DigitalInformationRow(data[i].$1, data[i].$2,
            isStatus: i == data.length - 1,
            onTap: data[i].$1 == 'Job' && _canLinkJob(record) && !_linkingJob
                ? () => _linkJob(record)
                : data[i].$1 == 'Attachments:' &&
                    record.category == DocumentCategory.quotes &&
                    record.attachments.isNotEmpty && widget.onDownloadAttachment != null
                    ? _chooseAttachment : null),
      ],
    );
  }

  Widget _actions() => Row(
    key: const Key('document-detail-actions'),
    children: [
      for (var i = 0; i < 4; i++) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: Sign2DigitalSignatureActionCard(
            key: Key('document-action-$i'),
            label: ['View', 'Download', 'Share', 'More'][i],
            icon: [
              Icons.visibility_outlined, Icons.download_outlined,
              Icons.link_outlined, Icons.more_horiz,
            ][i],
            selected: _action == i,
            documentStyling: true,
            height: 74,
            onTap: [ _view, _doDownload, _doShare, _more ][i],
          ),
        ),
      ],
    ],
  );

  Widget _preview(DocumentRecord record) {
    // Existing M6 drafts and legacy approved quotes without frozen PDF bytes
    // can still display their current saved fields using the approved
    // Sign2Digital Quote Preview styling. This is NOT a signed/approved PDF.
    if (_needsReadOnlyQuotePreview(record)) {
      final quote = record.quote;
      if (quote == null) {
        return const LocalizedUiText(
          'The saved quote preview is unavailable for this account.',
          key: Key('document-quote-preview-unavailable'),
          style: _label,
        );
      }
      final isDraft = record.status.toLowerCase() == 'draft';
      return Column(
        key: const Key('document-read-only-quote-preview'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              isDraft
                  ? 'DRAFT PREVIEW — saved quote details, not an approved PDF.'
                  : 'UNVERIFIED QUOTE PREVIEW — the original approved PDF '
                    'is unavailable. These are saved quote details, not '
                    'the original approved or signed document.',
              key: const Key('document-quote-preview-notice'),
              style: const TextStyle(
                fontFamily: 'Inter', fontSize: 12,
                fontWeight: FontWeight.w500, color: AppColors.primary,
              ),
            ),
          ),
          Sign2DigitalFinancialDocumentSections(
            document: quote, showSignature: false,
          ).invoiceOrQuoteDocument(),
        ],
      );
    }
    if (_signed && !record.demoOnly &&
        (!record.verifiedSignedPdfAvailable || widget.loadSignedPdf == null)) {
      return const LocalizedUiText(
        'The verified signed document is not available yet.',
        key: Key('document-signed-pdf-unavailable'),
        style: _label,
      );
    }
    final hasWorkAcceptancePdf =
        record.reportKind == ReportKind.workAcceptance &&
        !record.demoOnly &&
        (record.workAcceptance?.verifiedReportPdf?.isNotEmpty ?? false);
    final addendumReady = record.category == DocumentCategory.addends &&
        record.addendumDraftId != null &&
        AddendumDraftSession.load(record.addendumDraftId!)?.isCreatedLocally ==
            true;
    if (record.quote == null &&
        !record.verifiedSignedPdfAvailable &&
        _linkedSignedQuote(record) == null &&
        !hasWorkAcceptancePdf && !addendumReady) {
      return const LocalizedUiText('No document preview is available.', style: _label);
    }
    return FutureBuilder<Uint8List?>(
      future: _pdf(record),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const LocalizedUiText('Unable to load the PDF preview.', style: _label);
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final bytes = snapshot.data;
        if (bytes == null) {
          return const LocalizedUiText('No document preview is available.', style: _label);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (record.demoOnly)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: LocalizedUiText(
                  'DEMO PDF — not a verified signed document.',
                  style: TextStyle(fontFamily: 'Inter', fontSize: 12,
                    color: AppColors.primary),
                ),
              ),
            SizedBox(
              height: 480,
              child: widget.pdfPreviewBuilder?.call(bytes) ?? PdfPreview(
                key: const Key('document-pdf-preview'),
                build: (_) async => bytes,
                allowPrinting: false,
                allowSharing: false,
                canChangeOrientation: false,
                canChangePageFormat: false,
                useActions: false,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _related(DocumentRecord record) {
    final linked = record.related.where((item) => item.id != record.id).toList();
    if (linked.isEmpty) {
      return const LocalizedUiText('No related documents are available.',
        key: Key('document-related-empty'), style: _label);
    }
    return Column(children: [
      for (var i = 0; i < linked.length; i++) ...[
        Sign2DigitalQuoteSummaryCard(
          quoteNumber: linked[i].number,
          titleOverride: linked[i].title,
          projectName: linked[i].project,
          customerName: linked[i].customer,
          status: linked[i].status,
          documentDate: linked[i].timestamp,
          listStyle: true,
          onTap: () => Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => DocumentDetailsScreen(
              documentId: linked[i].id,
              document: widget.loadDocument != null &&
                      (linked[i].id.startsWith('quote-') &&
                              !linked[i].verifiedSignedPdfAvailable ||
                          linked[i].id.startsWith('addendum-'))
                  ? null : linked[i],
              loadDocument: widget.loadDocument,
              loadSignedPdf: widget.loadSignedPdf,
              onAddVersion: widget.onAddVersion,
              onAddAttachment: widget.onAddAttachment,
              onDownloadAttachment: widget.onDownloadAttachment,
              onViewSignatures: widget.onViewSignatures,
              onApproveAddendum: widget.onApproveAddendum,
              requestAddendumSignature: widget.requestAddendumSignature,
            ),
          )),
        ),
        if (i < linked.length - 1) const SizedBox(height: 20),
      ],
    ]);
  }

  Widget _body(DocumentRecord record) => SingleChildScrollView(
    key: const Key('document-details-scroll'),
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    child: Center(child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth:
          MediaQuery.sizeOf(context).width >= 900 ? double.infinity : 720),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Sign2DigitalQuoteSummaryCard(
            detailsStyle: true,
            quoteNumber: record.number,
            titleOverride: record.title,
            projectName: record.project,
             onProjectTap: _canLinkJob(record) && !_linkingJob ? () => _linkJob(record) : null,
            status: _linkedSignedQuote(record) != null ? 'Signed' : record.status,
          ),
          const SizedBox(height: 20),
          if (_tab != 3) ...[
            _actions(),
            const SizedBox(height: 20),
          ],
          Stack(children: [
            const Positioned(
              bottom: 0, left: 0, right: 0,
              child: Divider(height: 1, thickness: 1,
                color: AppColors.lightBorder),
            ),
            Sign2DigitalDetailsTabs(
              labels: tabs, selectedIndex: _tab,
              onSelected: _selectTab,
            ),
          ]),
          SizedBox(height: _tab == 3 ? 25 : 20),
          if (_tab == 0) _details(record)
          else if (_tab == 1) _preview(record)
          else if (_tab == 2) _related(record)
          else Sign2DigitalDocumentHistory(
            document: record,
            onViewSignatures: widget.onViewSignatures,
            onOpenDocument: _selectTab,
            canPreview: _historyCanPreview(record),
            additionalEvents: _extraHistory),
        ],
      ),
    )),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(child: Column(
      children: [
        Sign2DigitalHeader(translateTitle: true, title: 'Documents',
          onBack: () => Navigator.of(context).maybePop()),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(
                  key: Key('document-details-loading')))
              : _denied
                  ? const Center(child: LocalizedUiText('Permission denied for this document.'))
                  : _loadError != null
                      ? Center(child: TextButton(
                          key: const Key('document-details-retry'),
                          onPressed: _load, child: Text('$_loadError Retry')))
                      : _record == null
                          ? const Center(child: LocalizedUiText('Document not found.',
                              key: Key('document-details-missing')))
                          : _body(_record!),
        ),
        // Two equal-width actions for the current quote status. Other
        // document categories retain their existing footer and four cards.
        if (_record != null && _tab != 3 &&
            _record!.category == DocumentCategory.quotes)
          _quoteBottomActions(_record!),
      ],
    )),
  );
}
