import '../../../../core/navigation/sign2digital_navigation.dart';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../../../core/widgets/sign2digital_pdf_preview.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../documents/data/document_activity_session.dart';
import '../../data/remote_signature_request_repository.dart';

import '../../../../core/theme/app_colors.dart';
import '../widgets/sign2digital_financial_document_sections.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../domain/quote_document_tracking.dart';
import '../../domain/quote_review_models.dart';
import '../../domain/quote_signature_draft.dart';
import '../../domain/quote_signing_context.dart';
import 'document_signed_success_screen.dart';
import '../../../clients/presentation/widgets/sign2digital_status_badge.dart';
import '../../services/quote_pdf_service.dart';
import '../../data/remote_quote_repository.dart';
import '../../../../core/services/sign_api_client.dart';
import 'send_quote_screen.dart';
import 'simplified_quote_sending_flow.dart';
import 'review_quote_screen.dart';
import 'signature_request_screen.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/widgets/sign2digital_subscription_gate.dart';

/// Mobile representation of the same structured quote sent to the PDF builder.
/// A locally validated quote is not represented as server-approved or delivered.
class QuotePreviewScreen extends StatefulWidget {
  const QuotePreviewScreen({
    super.key,
    required this.quote,
    this.customerView = false,
    this.draftPreview = false,
    this.documentTitle = 'Quote',
    this.description,
    this.tracking,
    this.onReviewAndSign,
    this.demoReviewEnabled = false,
    this.onInPersonSign,
    this.signingContext,
    this.onSubmitSignature,
    this.onSubmitVerifiedSignature,
    this.inPersonDocumentId,
    this.inPersonCustomerSignerId,
    this.inPersonBusinessSignerId,
    this.onSubmitInPersonSignature,
    this.verifiedBusinessSignature,
    this.verifiedSignedPdf,
  });

  final QuoteReviewDraft quote;

  /// Company-scoped, checksum-verified server evidence, not unsent UI ink.
  final VerifiedQuoteBusinessSignature? verifiedBusinessSignature;
  /// Immutable completed PDF, independently verified by the Documents API.
  final Uint8List? verifiedSignedPdf;

  /// Customer mode reuses the same billing, work item, payment and terms UI.
  /// Business Quote Preview retains its original layout by default.
  final bool customerView;
  /// Read-only preview of unsaved edits; never approve, deliver or sign here.
  final bool draftPreview;
  final String documentTitle;
  final String? description;
  final QuoteDocumentTracking? tracking;
  final Future<void> Function(QuoteReviewDraft quote)? onReviewAndSign;
  /// Enable a local signing UI demonstration only for explicitly demo quotes.
  final bool demoReviewEnabled;
  /// Optional owner-initiated flow; supplied only by a connected signing route.
  final VoidCallback? onInPersonSign;
  final QuoteSigningContext? signingContext;
  final Future<bool> Function(QuoteSignatureDraft)? onSubmitSignature;
  final Future<QuoteSignedDisplayData?> Function(QuoteSignatureDraft)?
      onSubmitVerifiedSignature;
  /// Only a trusted service supplies two authorized signer IDs and accepts
  /// the resulting signatures. No IDs are manufactured from contact names.
  final String? inPersonDocumentId;
  final String? inPersonCustomerSignerId;
  final String? inPersonBusinessSignerId;
  final Future<QuoteSignedDisplayData?> Function(
    QuoteInPersonSignatureSubmission,
  )? onSubmitInPersonSignature;

  @override
  State<QuotePreviewScreen> createState() => _QuotePreviewScreenState();
}

class _QuotePreviewScreenState extends State<QuotePreviewScreen> {
  bool _busy = false;
  late QuoteReviewDraft _quote = widget.quote.copy();
  VerifiedQuoteCustomerSignature? _customerEvidence;

  @override
  void initState() {
    super.initState();
    final signed = widget.verifiedSignedPdf;
    if (signed != null && signed.isNotEmpty && MobileAuthRepository.shared.isSignedIn) {
      _loadCustomerEvidence(signed);
    }
  }

  Future<void> _loadCustomerEvidence(Uint8List pdf) async {
    try {
      final evidence = await RemoteSignatureRequestRepository.shared.verifiedCustomerSignature(_quote, pdf);
      if (mounted) setState(() => _customerEvidence = evidence);
    } catch (_) {
      // Keep the original verified PDF available; never substitute unverified ink.
    }
  }

  String? get _customerSignedDate {
    final time = _customerEvidence?.signedAt.toUtc();
    if (time == null) return null;
    return '${time.day.toString().padLeft(2, '0')}/'
        '${time.month.toString().padLeft(2, '0')}/${time.year}';
  }

  Widget? _customerInk() {
    final evidence = _customerEvidence;
    if (evidence == null) return null;
    final png = evidence.pngBytes;
    if (png != null && png.isNotEmpty) {
      return Image.memory(png, key: const Key('quote-preview-customer-signature'),
        height: 65, fit: BoxFit.contain, alignment: Alignment.bottomLeft);
    }
    return SizedBox(width: 185, height: 65, child: CustomPaint(
      key: const Key('quote-preview-customer-signature'),
      painter: _VerifiedCustomerInkPainter(evidence.strokes),
    ));
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr(message))));
  }

  QuoteDocumentTracking? get _matchingTracking =>
      widget.tracking?.quoteId == _quote.id ? widget.tracking : null;

  String get _customerStatus {
    final tracking = _matchingTracking;
    if (tracking == null) return 'Not sent';
    if (tracking.completed) return 'Completed';
    if (tracking.signed) return 'Signed';
    if (tracking.viewed) return 'Viewed by Customer';
    if (tracking.requestIsActive) return 'Sent for signature';
    if (tracking.sent) return 'Document sent';
    return 'Not sent';
  }

  Future<void> _reviewAndSign() async {
    final tracking = _matchingTracking;
    if (_quote.isDemo && !widget.demoReviewEnabled) {
      _message('Figma demo: electronic signing is not available.');
      return;
    }
    if (!(widget.demoReviewEnabled && _quote.isDemo) &&
        (tracking == null || tracking.requestId == null ||
        tracking.usableUrl(DateTime.now()) == null ||
        !tracking.requestIsActive || tracking.signed || tracking.completed)) {
      _message('A valid, active signature request is required to sign.');
      return;
    }
    if (widget.onReviewAndSign == null) {
      _message('The electronic signature workflow is not connected yet.');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onReviewAndSign!(_quote.copy());
    } catch (error) {
      _message('Could not open signing workflow: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _customerHeading() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(children: [
        Expanded(child: Text(
          'Quote ${_quote.quoteNumber.trim().isEmpty ? '—' : _quote.quoteNumber}',
          key: const Key('customer-document-quote-number'),
          style: _text(24, weight: FontWeight.bold),
          softWrap: true,
        )),
        const SizedBox(width: 20),
        Flexible(child: Sign2DigitalStatusBadge(status: _customerStatus)),
      ]),
      if (widget.description != null && widget.description!.trim().isNotEmpty) ...[
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(left: 20),
          child: Text(widget.description!.trim(),
            key: const Key('customer-document-description'),
            style: _text(14, color: AppColors.secondaryText)),
        ),
      ],
      const SizedBox(height: 20),
    ],
  );

  Widget _customerAction() => SizedBox(
    width: double.infinity,
    height: 48,
    child: FilledButton(
      key: const Key('customer-document-review-sign'),
      onPressed: _busy ? null : _reviewAndSign,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.primary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10)),
      ),
      child: LocalizedUiText('Review and Sign', style: _text(16, weight: FontWeight.w600, color: Colors.white)),
    ),
  );

  String get _filename {
    final number = _quote.quoteNumber.trim().isEmpty ? 'draft' : _quote.quoteNumber;
    final sanitized = number.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return 'Sign2Digital_Quote_$sanitized.pdf';
  }

  Future<void> _downloadPdf() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // New M7 quotes must use their immutable, server-approved PDF.
      // Historical M6 quotes have no stored artifact: allow local download
      // with a clear warning, but NEVER use that file as a verified attachment.
      var legacyCopy = false;
      final bytes = await (() async {
        if (widget.verifiedSignedPdf case final Uint8List signed
            when signed.isNotEmpty) return signed;
        if (_quote.serverId != null && _quote.approvedLocally && !_quote.isDemo) {
          try {
            return await RemoteQuoteRepository.shared.fetchApprovedPdf(_quote);
          } on SignApiException catch (error) {
            if (error.statusCode != 409 ||
                !error.message.contains('no verified approved PDF')) {
              rethrow;
            }
            legacyCopy = true;
          }
        }
        if(_serverPreview && !legacyCopy)return _previewBytes();
        return const Sign2DigitalQuotePdfBuilder().build(_quote);
      })();
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save Quote PDF', fileName: _filename,
        type: FileType.custom, allowedExtensions: ['pdf'], bytes: bytes,
      );
      if (path != null) {
        DocumentActivitySession.downloaded(
          _quote.id, demoOnly: _quote.isDemo);
        _message(legacyCopy
            ? 'Legacy quote PDF saved from current details. Not approval-verified.'
            : 'PDF saved to the selected location.');
      }
    } catch (error) {
      _message('Could not save PDF: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendToCustomer() async {
    if (_busy || widget.customerView || widget.verifiedSignedPdf != null) return;
    setState(() => _busy = true);
    try {
      var current = _quote.copy();
      final tracking = _matchingTracking;
      final live = MobileAuthRepository.shared.isSignedIn && !current.isDemo;
      if (live) {
        if (!ActiveCompanySession.canWrite('quotes')) {
          _message('Permission denied for this document.');
          return;
        }
        final company = ActiveCompanySession.companyId;
        if (current.companyId != null &&
            int.tryParse(current.companyId!) != company) {
          _message('Quotation status changed. Reopen the document.');
          return;
        }
        final repository = RemoteQuoteRepository.shared;
        if (current.serverId != null) {
          current = await repository.getQuote(current.serverId!);
        }
        if (!mounted || ActiveCompanySession.companyId != company) return;
        if (current.serverStatus == 'draft' &&
            (!SimplifiedQuoteSendingFlow.hasValidEmail(current) ||
              current.terms.trim().isEmpty || current.approvalIssues.any(
              (issue) => issue != 'Quote Number is required.'))) {
          // Keep the existing editable review screen for genuinely missing data.
          await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
            builder: (_) => ReviewQuoteScreen(initialDraft: current,
              preferInitialDraft: true),
          ));
          if (mounted && ActiveCompanySession.companyId == company && current.serverId != null) {
            final refreshed = await repository.getQuote(current.serverId!);
            if (mounted && ActiveCompanySession.companyId == company) {
              setState(() { _quote = refreshed; _serverPdf = null; });
            }
          }
          return;
        }
        current = await SimplifiedQuoteSendingFlow.approve(current,
          onDraftSaved: (saved) {
            if (!mounted || ActiveCompanySession.companyId != company) return;
            QuoteReviewSessionStore.save(saved);
            DocumentActivitySession.saved(saved);
            setState(() { _quote = saved; _serverPdf = null; });
          });
        if (!mounted || ActiveCompanySession.companyId != company) return;
        QuoteReviewSessionStore.save(current);
        DocumentActivitySession.approved(current);
        setState(() { _quote = current; _serverPdf = null; });
        // An already delivered request remains a tracking action, not a
        // second signature or delivery attempt.
        if (current.serverStatus.toLowerCase() == 'sent') {
          final request = await RemoteSignatureRequestRepository.shared.latest(current);
          if (!mounted || ActiveCompanySession.companyId != company) return;
          if (request?.emailConfirmed == true || request?.tracking.signed == true ||
              request?.tracking.completed == true) {
            await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
              builder: (_) => SignatureRequestScreen(quote: current.copy()),
            ));
            return;
          }
        }
        await SimplifiedQuoteSendingFlow.sendApproved(context, current, company);
        return;
      } else {
        if (current.approvalIssues.isNotEmpty || current.terms.trim().isEmpty) {
          _message('Complete and validate the quote in Review Quote before sharing.');
          return;
        }
        current.approvedLocally = true;
        setState(() => _quote = current);
      }
      if (!mounted) return;
      await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
        builder: (_) => SendQuoteScreen(
          quote: current.copy(),
          tracking: tracking,
          signingContext: widget.signingContext,
          onSubmitSignature: widget.onSubmitSignature,
          onSubmitVerifiedSignature: widget.onSubmitVerifiedSignature,
        ),
      ));
    } catch (error) {
      if (mounted && !await Sign2DigitalSubscriptionGate.handle(context, error)) {
        _message('Could not open Send Quote: $error');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  TextStyle _text(double size, {Color color = AppColors.dark,
      FontWeight weight = FontWeight.w500}) => TextStyle(
    fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: color,
    letterSpacing: -0.3,
  );

  Sign2DigitalFinancialDocumentSections get _sections =>
      Sign2DigitalFinancialDocumentSections(
        document: _quote,
        documentTitle: widget.customerView ? widget.documentTitle : 'Quote',
        showSignature: !widget.customerView,
        signatureEvidence: widget.customerView ? null : _signatureEvidence(),
        customerSignature: _customerInk(), customerSignedDate: _customerSignedDate,
      );

  // Always render the original approved/sent Quote Preview layout.
  // The signed PDF remains the immutable downloadable artifact, not an
  // embedded viewer replacing the quote's payment and terms sections.
  bool get _serverPreview => !_quote.isDemo && !widget.draftPreview &&
      (_quote.serverId!=null || widget.verifiedSignedPdf!=null) &&
      MobileAuthRepository.shared.isSignedIn;
  Future<Uint8List>? _serverPdf;
  Future<Uint8List> _previewBytes()=>_serverPdf??=() async {
    if(widget.verifiedSignedPdf case final Uint8List signed when signed.isNotEmpty)return signed;
    final repository=RemoteQuoteRepository.shared;
    if(_quote.approvedLocally)return repository.fetchApprovedPdf(_quote);
    return repository.fetchReviewPdf(_quote);
  }();
  void _retryPreview() => setState(() => _serverPdf = null);

  Widget _serverDocument() => FutureBuilder<Uint8List>(
    future: _previewBytes(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const LocalizedUiText('Unable to load the PDF preview.'),
          TextButton(onPressed: _retryPreview, child: const LocalizedUiText('Retry')),
        ]));
      }
      return Sign2DigitalPdfPreview(
        key: const Key('quote-server-pdf'),
        bytes: snapshot.data!, onRetry: _retryPreview,
      );
    },
  );

  Widget? _signatureEvidence() {
    if (widget.verifiedSignedPdf case final Uint8List signed
        when signed.isNotEmpty) {
      if (_customerEvidence != null) return null;
      return Text(
        'Signed document verified. Signatures and signing dates are '
        'available in the final PDF.',
        key: const Key('quote-preview-signed-evidence'),
        style: _text(12, color: AppColors.secondaryText),
      );
    }
    final verified = widget.verifiedBusinessSignature;
    if (verified == null) return null;
    final time = verified.signedAt.toLocal();
    final date = '${time.day.toString().padLeft(2, '0')}/'
        '${time.month.toString().padLeft(2, '0')}/${time.year}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LocalizedUiText('Business Signature', style: _text(14, weight: FontWeight.w600)),
        const SizedBox(height: 10),
        Image.memory(verified.pngBytes,
          key: const Key('quote-preview-verified-business-signature'),
          height: 72, width: 185, fit: BoxFit.contain,
          alignment: Alignment.centerLeft),
        const SizedBox(height: 10),
        Text('${verified.signerName}  ·  $date',
          style: _text(12, color: AppColors.secondaryText)),
        const SizedBox(height: 8),
        LocalizedUiText('Customer signature pending',
          key: const Key('quote-preview-customer-signature-pending'),
          style: _text(12, color: AppColors.primary)),
      ],
    );
  }

  Widget _paymentDetails() => _sections.paymentDetails();
  Widget _terms() => _sections.terms();

  Widget _actions() => LayoutBuilder(builder: (context, constraints) {
    final save = SizedBox(height: 48, child: OutlinedButton(
      key: const Key('quote-preview-download'),
      onPressed: _busy ? null : _downloadPdf,
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      child: LocalizedUiText('Download PDF', textAlign: TextAlign.center,
        style: _text(16, weight: FontWeight.w600, color: AppColors.primary)),
    ));
    final send = SizedBox(height: 48, child: FilledButton(
      key: const Key('quote-preview-share'),
      onPressed: _busy ? null : _sendToCustomer,
      style: FilledButton.styleFrom(backgroundColor: AppColors.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      child: LocalizedUiText('Send to Customer', textAlign: TextAlign.center,
        style: _text(16, weight: FontWeight.w600, color: Colors.white)),
    ));
    if (widget.verifiedSignedPdf != null) {
      return SizedBox(width: double.infinity, child: save);
    }
    if (constraints.maxWidth < 350) {
      return Column(children: [
        SizedBox(width: double.infinity, child: save),
        const SizedBox(height: 10),
        SizedBox(width: double.infinity, child: send),
      ]);
    }
    return Row(children: [Expanded(child: save), const SizedBox(width: 10),
      Expanded(child: send)]);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: widget.draftPreview ? 'Draft Preview' : widget.customerView ? 'Create Quote' : 'Quote Preview',
          height: _serverPreview ? 76 : 109,
          onBack: () => Navigator.of(context).maybePop()),
      if (_serverPreview) ...[
        if (widget.customerView) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _customerHeading(),
        ),
        Expanded(child: _serverDocument()),
        if (!widget.draftPreview) Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: widget.customerView ? _customerAction() : _actions(),
        ),
      ] else Expanded(child: SingleChildScrollView(
        key: const Key('quote-preview-scroll'),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 30),
        child: Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_quote.isDemo) Padding(
                padding: const EdgeInsets.only(bottom: 15),
                child: Text('FIGMA DEMO — no AI quote or server approval has occurred.',
                  style: _text(12, color: const Color(0xFFE6A23C)))),
              if (widget.draftPreview) ...[
                LocalizedUiText('Draft — not approved or sent', key: const Key('quote-draft-preview-label'),
                  style: _text(14, color: AppColors.secondaryText)),
                const SizedBox(height: 12),
              ],
              if (widget.customerView && !widget.draftPreview) _customerHeading(),
              _sections.invoiceOrQuoteDocument(),
              if (_sections.paymentPayload != null) ...[
                const SizedBox(height: 20),
                _paymentDetails(),
              ],
              const SizedBox(height: 20),
              _terms(),
              const SizedBox(height: 60),
              if (!widget.draftPreview) ...[
                if (widget.customerView) _customerAction() else _actions(),
              ],
            ]),
        )),
      )),
    ])),
  );
}

class _VerifiedCustomerInkPainter extends CustomPainter {
  const _VerifiedCustomerInkPainter(this.strokes);
  final List<List<({double x, double y})>> strokes;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..color = AppColors.dark..strokeWidth = 2
      ..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.x * size.width, stroke.first.y * size.height);
      for (final point in stroke.skip(1)) {
        path.lineTo(point.x * size.width, point.y * size.height);
      }
      canvas.drawPath(path, pen);
    }
  }
  @override
  bool shouldRepaint(covariant _VerifiedCustomerInkPainter oldDelegate) =>
      oldDelegate.strokes != strokes;
}
