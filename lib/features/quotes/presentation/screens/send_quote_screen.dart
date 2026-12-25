import '../../../profile/data/document_preferences_repository.dart';
import 'package:crypto/crypto.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_approved_confirmation.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import '../../../documents/data/document_activity_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:printing/printing.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../domain/quote_document_tracking.dart';
import '../../domain/quote_tracking_home_session.dart';
import '../../domain/quote_review_models.dart';
import '../../data/remote_quote_repository.dart';
import '../../data/remote_signature_request_repository.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../domain/quote_signature_draft.dart';
import '../../domain/quote_signing_context.dart';
import 'document_signed_success_screen.dart';
import 'quote_preview_screen.dart';
import '../../../documents/data/remote_document_repository.dart';
import '../../services/quote_pdf_service.dart';
import '../widgets/sign2digital_quote_shadow_panel.dart';
import '../widgets/sign2digital_sending_method_card.dart';
import 'signature_request_screen.dart';
import 'add_signature_screen.dart';

/// Opening an email/share chooser does not prove that a quote was delivered.
/// Secure links require a trusted provider, not a locally manufactured URL.
enum QuoteSendingMethod { email, secureLink, other }

class QuoteSendDraft {
  QuoteSendDraft({required this.name, required this.email,
    required this.phone, required this.address, required this.message,
    this.method = QuoteSendingMethod.email, this.pdfAttached = true});

  String name;
  String email;
  String phone;
  String address;
  String message;
  QuoteSendingMethod method;
  bool pdfAttached;

  QuoteSendDraft copy() => QuoteSendDraft(name: name, email: email,
    phone: phone, address: address, message: message,
    method: method, pdfAttached: pdfAttached);
}

/// Session-local changes: does not mutate permanent customer records.
class QuoteSendSessionStore {
  QuoteSendSessionStore._();
  static final Map<String, QuoteSendDraft> _drafts = {};
  static bool _listeningForCompanyChanges = false;
  static void _ensureCompanyIsolation() {
    if (_listeningForCompanyChanges) return;
    _listeningForCompanyChanges = true;
    ActiveCompanySession.selected.addListener(clear);
  }
  static QuoteSendDraft? load(String id) {
    _ensureCompanyIsolation();
    return _drafts[id]?.copy();
  }
  static void save(String id, QuoteSendDraft draft) {
    _ensureCompanyIsolation();
    _drafts[id] = draft.copy();
  }
  static void clear() => _drafts.clear();
}

typedef QuotePdfGenerator = Future<Uint8List> Function(QuoteReviewDraft quote);

class SendQuoteScreen extends StatefulWidget {
  const SendQuoteScreen({super.key, required this.quote,
    this.pdfGenerator, this.secureDocumentUrl, this.secureLinkExpiresAt,
    this.secureLinkDelivery, this.secureLinkLoader, this.tracking, this.signingContext,
    this.onSubmitSignature, this.onSubmitVerifiedSignature});

  final QuoteReviewDraft quote;
  final QuoteDocumentTracking? tracking;
  final QuoteSigningContext? signingContext;
  final Future<bool> Function(QuoteSignatureDraft)? onSubmitSignature;
  final Future<QuoteSignedDisplayData?> Function(QuoteSignatureDraft)?
      onSubmitVerifiedSignature;
  final QuotePdfGenerator? pdfGenerator;
  /// A genuine HTTPS link returned by a trusted backend, if integrated.
  final String? secureDocumentUrl;
  final DateTime? secureLinkExpiresAt;
  /// Must actually dispatch via a connected delivery service. No fake success.
  final Future<bool> Function(Uri link, QuoteSendDraft draft)? secureLinkDelivery;
  /// Optional trusted service override for widget tests/integrations.
  /// In production, the existing tenant-authorized quote share API issues
  /// a protected read-only URL without sending an email or signing request.
  final Future<Map<String, dynamic>> Function(QuoteReviewDraft quote)?
      secureLinkLoader;

  @override
  State<SendQuoteScreen> createState() => _SendQuoteScreenState();
}

class _SendQuoteScreenState extends State<SendQuoteScreen> {
  late final QuoteReviewDraft _quote = widget.quote.copy();
  late QuoteSendDraft _sendDraft;
  late final TextEditingController _messageController;
  Uint8List? _pdfBytes;
  bool _preparing = false;
  bool _busy = false;
  bool _messageEdited = false;
  bool _templateChosen = false;
  Map<String, String> _customTexts = const {};
  String? _pdfError;
  String? _serverSecureLink;
  DateTime? _serverLinkExpiresAt;
  bool _loadingSecureLink = false;
  String? _secureLinkError;
  RemoteSigningRequest? _currentRequest;
  bool get _liveSigning => MobileAuthRepository.shared.isSignedIn &&
      !_quote.isDemo && _quote.serverId != null;
  bool get _linkMode => !_liveSigning && _sendDraft.method == QuoteSendingMethod.secureLink;
  bool get _alreadySigned => _currentRequest?.status == 'signed';

  static const _border = AppColors.lightBorder;
  static const _hint = AppColors.placeholder;
  static const _infoBlue = Color(0xFFE3ECF0);

  @override
  void initState() {
    super.initState();
    final existingDraft = QuoteSendSessionStore.load(_quote.id);
    _sendDraft = existingDraft ?? QuoteSendDraft(
      name: _quote.clientName,
      email: _quote.clientEmail,
      phone: _quote.clientPhone,
      address: _quote.billingAddress,
      message: _templateText('professional'),
    );
    // Keep the currently selected quote accessible from the Home tab.
    // Do not invent a delivered or signed event.
    QuoteTrackingHomeSession.remember(_quote);
    final trustedTracking = widget.tracking;
    if (trustedTracking != null && trustedTracking.quoteId == _quote.id) {
      QuoteTrackingHomeSession.rememberVerifiedTracking(trustedTracking);
    }
    if (_liveSigning) _sendDraft.method = QuoteSendingMethod.email;
    _messageController = TextEditingController(text: _sendDraft.message);
    _messageEdited = _sendDraft.message != _templateText('professional');
    if (_sendDraft.pdfAttached) { _preparePdf(); }
    _loadDefaultTexts(existingDraft == null);
    // A server-approved quote should already have its protected view link
    // before the customer chooses Email or Secure Link.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_linkMode) { _ensureSecureLink(); }
    });
  }

  @override
  void dispose() {
    _saveSession();
    _messageController.dispose();
    super.dispose();
  }

  void _saveSession() {
    _sendDraft.message = _messageController.text;
    QuoteSendSessionStore.save(_quote.id, _sendDraft);
  }

  void _notify(String message) {
    if (!mounted) { return; }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr(message))));
  }

  String get _pdfFilename {
    final cleaned = (_quote.quoteNumber.isEmpty ? 'draft' : _quote.quoteNumber)
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return 'Sign2Digital_Quote_$cleaned.pdf';
  }

  Future<void> _loadDefaultTexts(bool prefill) async {
    if (_quote.isDemo || !DocumentPreferencesRepository.shared.available) return;
    try {
      final preferences = await DocumentPreferencesRepository.shared.load();
      if (!mounted) return;
      setState(() => _customTexts = preferences.texts);
      if (prefill && !_messageEdited && !_templateChosen && !_busy) {
        _messageController.text = _templateText('professional');
        _saveSession();
      }
    } catch (_) {
      if (mounted) _notify('Unable to load default texts.');
    }
  }

  String _templateText(String kind) {
    final key = switch (kind) {
      'short' => 'quote_short_message',
      'professional' => 'quote_email_message',
      _ => '',
    };
    final custom = _customTexts[key];
    if (custom != null) return DocumentPreferences.render(custom, {
      'client': _quote.clientName, 'number': _quote.quoteNumber,
      'date': DocumentPreferences.date(_quote.validUntil),
      'amount': quoteMoney(_quote.totalMinor, _quote.currency),
    });
    final firstName = _quote.clientName.trim().split(RegExp(r'\s+')).first;
    final greeting = firstName.isEmpty ? 'there' : firstName;
    return switch (kind) {
      'short' => 'Hi $greeting,\n\nPlease find your quote ${_quote.quoteNumber} attached.\n\nBest regards,\nSign2Digital',
      'followup' => 'Hi $greeting,\n\nFollowing up on quote ${_quote.quoteNumber}. Please let us know if you have any questions.\n\nBest regards,\nSign2Digital',
      _ => 'Hi $greeting,\n\nPlease find your quote attached.\n\nIf you have any questions please let me know.\n\nBest Regards\nSign2Digital',
    };
  }

  Future<void> _preparePdf() async {
    if (_preparing) { return; }
    setState(() { _preparing = true; _pdfError = null; _pdfBytes = null; });
    try {
      final data = await (() async {
        if (widget.pdfGenerator != null) {
          return widget.pdfGenerator!(_quote);
        }
        if (_quote.serverId != null && _quote.approvedLocally && !_quote.isDemo) {
          try {
            return await RemoteQuoteRepository.shared.fetchApprovedPdf(_quote);
          } on SignApiException catch (error) {
            // Historical M6 quotes can still use the OS share sheet with
            // an explicitly unverified local copy; never backend email it.
            if (_sendDraft.method != QuoteSendingMethod.other ||
                error.statusCode != 409 ||
                !error.message.contains('no verified approved PDF')) {
              rethrow;
            }
            _notify('Legacy PDF copy is not approval-verified. Sharing is manual.');
          }
        }
        return const Sign2DigitalQuotePdfBuilder().build(_quote);
      })();
      if (data.isEmpty) { throw StateError('The PDF is empty.'); }
      if (mounted) { setState(() => _pdfBytes = data); }
    } on SignApiException catch (error) {
      if (mounted) {
        setState(() => _pdfError =
          error.statusCode == 409 &&
          error.message.contains('no verified approved PDF')
              ? 'This older quote has no verified PDF. Send a secure link instead.'
              : 'Approved PDF unavailable: ${error.message}');
      }
    } catch (error) {
      if (mounted) {
        setState(() => _pdfError = 'Approved PDF unavailable: $error');
      }
    } finally {
      if (mounted) { setState(() => _preparing = false); }
    }
  }

  void _changeMethod(QuoteSendingMethod method) {
    if (_busy || _loadingSecureLink) return;
    setState(() => _sendDraft.method = method);
    _saveSession();
    if (_linkMode) {
      if (_liveSigning) { _refreshSigningRequest(); }
      else { _ensureSecureLink(); }
    }
  }

  Future<void> _refreshSigningRequest() async {
    if (!_liveSigning || _loadingSecureLink || _busy) return;
    setState(() { _loadingSecureLink = true; _secureLinkError = null; });
    try {
      final result = await RemoteSignatureRequestRepository.shared.latest(_quote);
      if (!mounted) return;
      if (result != null) {
        _rememberSignatureRequest(result);
      } else {
        setState(() { _currentRequest = null; _serverSecureLink = null; _serverLinkExpiresAt = null; });
      }
    } catch (_) {
      if (mounted) setState(() {
        _serverSecureLink = null;
        _secureLinkError = 'Unable to load the protected link. Retry when connected.';
      });
    } finally {
      if (mounted) setState(() => _loadingSecureLink = false);
    }
  }

  Uri? get _usableLink {
    final text = _liveSigning ? _serverSecureLink : (_serverSecureLink ?? widget.secureDocumentUrl);
    if (text == null) { return null; }
    final link = Uri.tryParse(text.trim());
    if (link == null || link.scheme != 'https' || link.host.isEmpty) { return null; }
    final expiresAt = _serverLinkExpiresAt ?? widget.secureLinkExpiresAt;
    if (expiresAt != null && !DateTime.now().isBefore(expiresAt)) {
      return null;
    }
    return link;
  }

  bool get _canGenerateSecureLink => !_liveSigning && _quote.serverId != null &&
      _quote.approvedLocally && !_quote.isDemo &&
      (widget.secureLinkLoader != null ||
          (MobileAuthRepository.shared.isSignedIn &&
              ActiveCompanySession.canWrite('quotes')));

  /// Fetch/renew a Laravel-signed read-only URL. This call never sends an
  /// email or creates a signature request. The server enforces tenant
  /// authorization, approved/sent state, revision validity and expiry.
  Future<Uri?> _ensureSecureLink({bool force = false}) async {
    final existing = _usableLink;
    if (!force && existing != null) {
      final expiry = _serverLinkExpiresAt ?? widget.secureLinkExpiresAt;
      if (expiry == null ||
          expiry.difference(DateTime.now()) > const Duration(minutes: 5)) {
        return existing;
      }
    }
    if (!_canGenerateSecureLink || _loadingSecureLink) return _usableLink;
    setState(() {
      _loadingSecureLink = true;
      _secureLinkError = null;
    });
    try {
      final result = await (widget.secureLinkLoader?.call(_quote.copy()) ??
          RemoteQuoteRepository.shared.share(_quote,
              method: 'secure_link'));
      if (!mounted) return null;
      final url = Uri.tryParse((result['secure_link'] ?? '').toString());
      final expiry = DateTime.tryParse((result['expires_at'] ?? '').toString());
      if (url == null || url.scheme != 'https' || url.host.isEmpty ||
          expiry == null || !DateTime.now().isBefore(expiry)) {
        throw const FormatException('Server returned an invalid protected link.');
      }
      setState(() {
        _serverSecureLink = url.toString();
        _serverLinkExpiresAt = expiry;
      });
      return url;
    } catch (error) {
      if (mounted) {
        setState(() => _secureLinkError =
            'Unable to load the protected link. Retry when connected.');
      }
      return null;
    } finally {
      if (mounted) setState(() => _loadingSecureLink = false);
    }
  }

  Future<void> _copyLink() async {
    final link = _liveSigning ? _usableLink : await _ensureSecureLink();
    if (!mounted) return;
    if (link == null) {
      _notify('Secure link unavailable. Retry when connected.');
      return;
    }
    await Clipboard.setData(ClipboardData(text: link.toString()));
    _notify('Secure link copied.');
  }

  Future<void> _editCustomer() async {
    // The TextFormFields own their controllers. Do not dispose text controllers
    // when showDialog returns: the closing dialog may still be animating.
    final editing = _sendDraft.copy();
    final formKey = GlobalKey<FormState>();
    final result = await showDialog<QuoteSendDraft>(
      context: context,
      builder: (dialogContext) => Sign2DigitalFormDialog(
        title: const LocalizedUiText('Edit Recipient'),
        content: SingleChildScrollView(
          child: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Sign2DigitalInputField(
                  label: 'Name', hintText: 'Enter name',
                  iconAsset: '', leadingIcon: Icons.person_outline,
                  initialValue: editing.name,
                  onChanged: (value) => editing.name = value,
                ),
                const SizedBox(height: 12),
                Sign2DigitalInputField(
                  label: 'Email', hintText: 'Enter email',
                  iconAsset: '', leadingIcon: Icons.email_outlined,
                  initialValue: editing.email,
                  keyboardType: TextInputType.emailAddress,
                  validator: (value) => RegExp(
                    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                  ).hasMatch((value ?? '').trim())
                      ? null
                      : 'Enter a valid email address',
                  onChanged: (value) => editing.email = value,
                ),
                const SizedBox(height: 12),
                Sign2DigitalInputField(
                  label: 'Phone', hintText: 'Enter phone',
                  iconAsset: '', leadingIcon: Icons.phone_outlined,
                  initialValue: editing.phone,
                  keyboardType: TextInputType.phone,
                  onChanged: (value) => editing.phone = value,
                ),
                const SizedBox(height: 12),
                Sign2DigitalInputField(
                  label: 'Address', hintText: 'Enter address',
                  iconAsset: '', leadingIcon: Icons.location_on_outlined,
                  initialValue: editing.address,
                  onChanged: (value) => editing.address = value,
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const LocalizedUiText('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, editing.copy());
              }
            },
            child: const LocalizedUiText('Save'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) { return; }
    setState(() {
      _sendDraft.name = result.name.trim();
      _sendDraft.email = result.email.trim();
      _sendDraft.phone = result.phone.trim();
      _sendDraft.address = result.address.trim();
    });
    _saveSession();
  }

  Future<void> _chooseTemplate() async {
    final choice = await showSign2DigitalBottomSheet<String>(context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: LocalizedUiText('Message Template')),
          ListTile(title: const LocalizedUiText('Professional quote email'),
              onTap: () => Navigator.pop(ctx, 'professional')),
          ListTile(title: const LocalizedUiText('Short quote message'),
              onTap: () => Navigator.pop(ctx, 'short')),
          ListTile(title: const LocalizedUiText('Follow-up message'),
              onTap: () => Navigator.pop(ctx, 'followup')),
        ])));
    if (!mounted || choice == null) { return; }
    if (_messageEdited) {
      final replace = await showDialog<bool>(context: context, builder: (ctx) =>
        Sign2DigitalApprovedConfirmation(title: const LocalizedUiText('Replace your message?'),
          content: const LocalizedUiText('Your current message has been edited. Replacing it will discard those changes.'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const LocalizedUiText('Keep')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const LocalizedUiText('Replace'))]));
      if (!mounted || replace != true) { return; }
    }
    setState(() {
      _templateChosen = true;
      _messageController.text = _templateText(choice);
      _messageEdited = false;
    });
    _saveSession();
  }

  void _rememberSignatureRequest(RemoteSigningRequest result) {
    if (!mounted) return;
    setState(() {
      final active = ['ready', 'sent', 'viewed'].contains(result.status);
      final sameRequest = _currentRequest?.id == result.id;
      if (!active || !result.hasVerifiedBusinessSignature) {
        _serverSecureLink = null;
      } else if (result.tracking.secureUrl != null) {
        _serverSecureLink = result.tracking.secureUrl.toString();
      } else if (!sameRequest) {
        _serverSecureLink = null;
      }
      _currentRequest = result;
      _serverLinkExpiresAt = result.tracking.expiresAt;
    });
    QuoteTrackingHomeSession.rememberVerifiedTracking(result.tracking);
  }

  Future<bool> _confirmSigningChange(String title, String message, String action) async =>
    await showDialog<bool>(context: context, builder: (dialog) =>
      Sign2DigitalApprovedConfirmation(
        title: LocalizedUiText(title), content: LocalizedUiText(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false), child: const LocalizedUiText('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: LocalizedUiText(action)),
        ])) == true;

  Future<void> _sendForSignature() async {
    if (_busy || _loadingSecureLink) return;
    final recipient = (_linkMode ? _quote.clientEmail : _sendDraft.email).trim();
    if (recipient.isEmpty ||
        recipient.toLowerCase() != _quote.clientEmail.trim().toLowerCase()) {
      _notify('Signature requests must use the email on the approved customer record.');
      return;
    }
    if (_sendDraft.method == QuoteSendingMethod.email &&
        _messageController.text.trim().isEmpty) {
      _notify('Write a message before sending.'); return;
    }
    setState(() => _busy = true);
    try {
      final service = RemoteSignatureRequestRepository.shared;
      final existing = await service.latest(_quote);
      if (!mounted) return;
      if (existing != null && (existing.tracking.signed ||
          existing.tracking.completed || existing.status == 'signed')) {
        _rememberSignatureRequest(existing);
        _notify('This quote is already signed. Open Documents to view the final PDF.');
        return;
      }
      final delivery = _sendDraft.method == QuoteSendingMethod.email ? 'email' : 'link';
      int? replaceRequestId;
      if (existing != null && ['ready', 'sent', 'viewed'].contains(existing.status)) {
        _rememberSignatureRequest(existing);
        if (existing.hasVerifiedBusinessSignature) {
          if (delivery == 'email') {
            final ok = await _confirmSigningChange('Resend signature request?',
              'Email another signing request? The previous link will stop working.', 'Resend Request');
            if (!mounted || !ok) return;
            setState(() => _serverSecureLink = null);
            final result = await service.resend(_quote, existing.id);
            if (!mounted) return;
            _rememberSignatureRequest(result);
            _notify('Customer signing request sent by email.');
          } else if (_usableLink == null) {
            final ok = await _confirmSigningChange('Copy Signing Link',
              'Generating a new link invalidates the previous signing link.', 'Generate New Link');
            if (!mounted || !ok) return;
            final result = await service.rotateLink(_quote, existing.id);
            if (!mounted) return;
            _rememberSignatureRequest(result);
          }
          if (delivery == 'link' && _sendDraft.method == QuoteSendingMethod.other && _usableLink != null) {
            await _copyLink();
          }
          return;
        }
        final replace = await _confirmSigningChange('Replace signing request?',
          'This quotation has an earlier request without a business signature. The old link will stop working only after you confirm your business signature.',
          'Continue');
        if (!mounted || !replace) return;
        replaceRequestId = existing.id;
      }

      Future<RemoteSigningRequest> create({
        BusinessSignatureContext? context,
        QuoteSignatureDraft? signature,
      }) => service.create(
        _quote,
        signerName: _quote.clientName,
        signerEmail: _quote.clientEmail.trim(),
        delivery: delivery,
        message: _messageController.text.trim(),
        attachPdf: _sendDraft.method == QuoteSendingMethod.email &&
            _sendDraft.pdfAttached,
        replaceRequestId: replaceRequestId,
        businessContext: context,
        businessSignature: signature,
      );

      {
        final context = await service.prepareBusiness(_quote);
        if (!mounted) return;
        RemoteSigningRequest? created;
        final result = await Sign2DigitalNavigation.push<QuoteSignatureDraft>(
          this.context,
          MaterialPageRoute<QuoteSignatureDraft>(
            builder: (_) => AddSignatureScreen(
              allowSavedSignature: true,
              isBusinessSigner: true,
              quoteId: context.quoteId,
              documentId: context.documentId,
              requestId: context.requestId,
              signerId: context.signerId,
              documentVersion: context.documentVersion,
              consentReference: context.consentReference,
              termsText: _quote.terms,
              onSubmit: (signature) async {
                created = await create(context: context, signature: signature);
                 if (!created!.hasVerifiedBusinessSignature) {
                   throw const SignApiException('The business signature could not be verified. Check View document status.');
                 }
                 if (mounted) _rememberSignatureRequest(created!);
                 return true;
              },
            ),
          ),
        );
        if (!mounted || result == null || created == null) return;
        // Success is only issued after the backend has saved the issuer ink
        // and recorded its signing time. The customer is NOT signed yet.
        final confirmed = created!;
        if (!confirmed.hasVerifiedBusinessSignature ||
            (confirmed.status != 'ready' && confirmed.status != 'sent' &&
             confirmed.status != 'viewed')) {
          _notify('The business signature was submitted, but its verification '
              'is unavailable. Check View document status.');
          return;
        }
        if (delivery == 'email' && !confirmed.tracking.sent && confirmed.status == 'ready') {
          // Signature is stored; only email delivery failed. Never require a second signature.
          _notify('Business signature saved. Email was not confirmed. Use Resend Request or Copy Link.');
          await Sign2DigitalNavigation.push<void>(this.context, MaterialPageRoute<void>(
            builder: (_) => SignatureRequestScreen(quote: _quote.copy(), tracking: confirmed.tracking),
          ));
          return;
        }
        if (delivery == 'link') {
          // Stay on Send Quote: the link is the only content of the link tab.
          // A recovered request without a token offers an explicit renewal.
          if (_sendDraft.method == QuoteSendingMethod.other && _usableLink != null) {
            await _copyLink();
          }
          return;
        }
        final quoteId = _quote.serverId!;
        final requestId = confirmed.id;
        final currentQuote = _quote.copy();
        // Replace Send Quote, do not create another app-wide route or a
        // second success design. Preview uses fresh server state on each tap.
        Navigator.of(this.context).pushReplacement<void, void>(
          MaterialPageRoute<void>(
            builder: (_) => DocumentSignedSuccessScreen(
              businessSignaturePending: true,
              data: QuoteSignedDisplayData(
                documentId: confirmed.tracking.requestId ?? 'quote-$quoteId',
                quoteNumber: currentQuote.quoteNumber,
                projectName: currentQuote.jobId == null
                    ? 'Not linked to a job' : 'Job #${currentQuote.jobId}',
                signerName: confirmed.businessSignerName,
                signedAt: confirmed.businessSignedAt!,
                quoteId: currentQuote.id,
                jobId: currentQuote.jobId,
              ),
              onPreviewQuote: (successContext) async {
                try {
                  final latest = await RemoteQuoteRepository.shared.getQuote(quoteId);
                  final request = await RemoteSignatureRequestRepository.shared
                      .show(latest, requestId);
                  final evidence = await RemoteSignatureRequestRepository.shared
                      .verifiedBusinessSignature(latest, signingRequest: request);
                  if (evidence == null) {
                    throw const SignApiException(
                      'The verified business signature is unavailable.');
                  }
                  Uint8List? finalPdf;
                  if (request.status == 'signed') {
                    final details = await RemoteDocumentRepository.shared
                        .details('quote-$quoteId');
                    final signed = details.related.where(
                      (record) => record.id.startsWith('signed-') &&
                          record.status == 'signed' &&
                          record.verifiedSignedPdfAvailable,
                    ).toList();
                    if (signed.isEmpty) {
                      throw const SignApiException('The final signed PDF is unavailable.');
                    }
                    finalPdf = await RemoteDocumentRepository.shared
                        .downloadPdf(signed.first);
                  }
                  if (!successContext.mounted) return;
                  await Sign2DigitalNavigation.push<void>(
                    successContext,
                    MaterialPageRoute<void>(
                      builder: (_) => QuotePreviewScreen(
                        quote: latest,
                        tracking: request.tracking,
                        verifiedBusinessSignature: finalPdf == null ? evidence : null,
                        verifiedSignedPdf: finalPdf,
                      ),
                    ),
                  );
                } catch (error) {
                  if (!successContext.mounted) return;
                  ScaffoldMessenger.of(successContext).showSnackBar(
                    SnackBar(content: Text(
                      'Unable to open verified quotation preview: $error')),
                  );
                }
              },
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) _notify('Could not send signing request: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Business-signed PDFs are emailed directly; never generate signing links.
  Future<bool> _ensureBusinessSignature() async {
    if (!mounted) return false;
    try {
      final signatures = await DocumentPreferencesRepository.shared.signatures();
      final contextData = await RemoteSignatureRequestRepository.shared.prepareBusiness(_quote);
      if (!mounted) return false;
      QuoteSignatureDraft? submitted;
      final result = await Sign2DigitalNavigation.push<QuoteSignatureDraft>(
        context,
        MaterialPageRoute<QuoteSignatureDraft>(
          builder: (_) => AddSignatureScreen(
            quoteId: contextData.quoteId,
            documentId: contextData.documentId,
            requestId: contextData.requestId,
            signerId: contextData.signerId,
            documentVersion: contextData.documentVersion,
            consentReference: contextData.consentReference,
            termsText: _quote.terms,
            allowSavedSignature: signatures.isNotEmpty,
            isBusinessSigner: true,
            onSubmit: (draft) async {
              submitted = draft;
              try {
                final rows = await DocumentPreferencesRepository.shared.signatures();
                final hash = sha256.convert(draft.pngBytes).toString();
                SavedSignature? matching;
                for (final row in rows) {
                  if (sha256.convert(row.png).toString() == hash) {
                    matching = row;
                    break;
                  }
                }
                final current = matching != null ? rows : await DocumentPreferencesRepository.shared.addSignature(draft.pngBytes);
                final target = current.firstWhere(
                  (row) => matching != null ? row.id == matching!.id : row.id == current.last.id,
                  orElse: () => current.first,
                );
                if (!target.isDefault) {
                  await DocumentPreferencesRepository.shared.makeDefault(target.id);
                }
                return true;
              } catch (error) {
                _notify(error is SignApiException
                    ? error.message
                    : 'Could not save the business signature. Please try again.');
                return false;
              }
            },
          ),
        ),
      );
      if (result == null || submitted == null) return false;
      return true;
    } catch (error) {
      _notify(error is SignApiException
          ? error.message
          : 'Could not open the business signature screen.');
      return false;
    }
  }

  Future<void> _sendBusinessPdf() async {
    if (_busy) return;
    if (!await _ensureBusinessSignature()) return;
    final email=_sendDraft.email.trim();
    if (email.toLowerCase() != _quote.clientEmail.trim().toLowerCase()) {
      _notify('Use the customer email saved on this quotation.');
      return;
    }
    if (_messageController.text.trim().isEmpty) {
      _notify('Write a message before sending.');
      return;
    }
    setState(() => _busy = true);
    try {
      var ready = _quote.copy();
      if (!ready.approvedLocally || !['approved', 'sent']
          .contains(ready.serverStatus.toLowerCase())) {
        ready = await SimplifiedQuoteSendingFlow.approve(
          ready,
          onDraftSaved: (saved) {
            QuoteReviewSessionStore.save(saved);
            DocumentActivitySession.saved(saved);
          },
        );
      }
      await RemoteQuoteRepository.shared.sendApprovedPdf(
        ready, message: _messageController.text.trim());
      if (!mounted) return;
      DocumentActivitySession.deliveryConfirmed(_quote.id);
      Navigator.of(context).pushReplacement<void, void>(
        MaterialPageRoute<void>(builder: (_) => DocumentSignedSuccessScreen.created(
          title: 'Quote Created!', documentLabel: 'Quote',
          number: _quote.quoteNumber,
          projectName: _quote.jobId == null
              ? 'Not linked to a job' : 'Job #' + _quote.jobId!,
          sent: true, createdAt: _quote.date,
          onPreviewQuote: (successContext) async {
            await Sign2DigitalNavigation.push<void>(successContext,
              MaterialPageRoute<void>(builder: (_) => QuotePreviewScreen(quote: _quote)));
          },
        )),
      );
    } catch (error) {
      if (mounted) _notify(error is SignApiException
          ? error.message : 'Could not send quotation. Please retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    if (_busy || _loadingSecureLink || (_preparing && !_linkMode)) { return; }
    if (!_quote.approvedLocally || _quote.approvalIssues.isNotEmpty) {
      _notify('Please validate your quote in Review Quote before sharing.');
      return;
    }
    if (_liveSigning) {
      await _sendBusinessPdf();
      return;
    }
    if (_sendDraft.method == QuoteSendingMethod.secureLink) {
      final link = _usableLink;
      if (link == null || widget.secureLinkDelivery == null) {
        _notify('Secure link delivery requires a real connected service.');
        return;
      }
      setState(() => _busy = true);
      try {
        final delivered = await widget.secureLinkDelivery!(link, _sendDraft.copy());
        if (delivered) {
          DocumentActivitySession.deliveryConfirmed(_quote.id);
        }
        _notify(delivered ? 'Secure link delivery confirmed by the service.' :
          'Secure link delivery was not confirmed.');
      } catch (error) { _notify('Could not send secure link: $error'); }
      finally { if (mounted) { setState(() => _busy = false); } }
      return;
    }
    if (_sendDraft.method == QuoteSendingMethod.email) {
      if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_sendDraft.email)) {
        _notify('Enter a valid recipient email address.');
        return;
      }
      if (_messageController.text.trim().isEmpty) {
        _notify('Write a message before sending.');
        return;
      }
    }
    if (!_sendDraft.pdfAttached) {
      _notify('Reattach the quote PDF before sharing.');
      return;
    }
    if (_pdfBytes == null) {
      await _preparePdf();
      if (!mounted) { return; }
      if (_pdfBytes == null) { _notify('PDF generation failed. Please retry.'); return; }
    }
    setState(() => _busy = true);
    try {
      if (_sendDraft.method == QuoteSendingMethod.email) {
        // Printing shares a real PDF. It cannot pre-fill the body/recipient of
        // every email app; copy them for manual pasting rather than pretend.
        await Clipboard.setData(ClipboardData(
          text: 'To: ${_sendDraft.email}\n\n${_messageController.text}',
        ));
      }
      await Printing.sharePdf(bytes: _pdfBytes!, filename: _pdfFilename);
      if (_sendDraft.method == QuoteSendingMethod.email) {
        _notify('Choose your email app; recipient and message copied for pasting. Delivery is not confirmed.');
      } else {
        _notify('The device share sheet was opened. Delivery is not confirmed.');
      }
    } catch (error) {
      _notify('Could not open the share workflow: $error');
    } finally { if (mounted) { setState(() => _busy = false); } }
  }

  TextStyle _style(double size, {Color color = AppColors.dark,
      FontWeight weight = FontWeight.w500}) => TextStyle(
    fontFamily: 'Inter', fontSize: size, fontWeight: weight, color: color,
    letterSpacing: -0.3,
  );

  Widget _outlinedAction(String label, VoidCallback action, IconData icon) =>
    SizedBox(height: 34, child: OutlinedButton.icon(onPressed: action,
      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 9),
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
      icon: Icon(icon, size: 16, color: AppColors.primary),
      label: Text(label, style: _style(14, color: AppColors.primary))));

  Widget _panel(Widget child) => Sign2DigitalQuoteShadowPanel(
    padding: const EdgeInsets.all(20), child: child);

  Widget _heading(String text, {Widget? trailing}) => Row(children: [
    Expanded(child: Text(text, style: _style(18, weight: FontWeight.w600))),
    if (trailing != null) ...[const SizedBox(width: 7), trailing],
  ]);

  Widget _methods() => LayoutBuilder(builder: (context, constraints) {
    if (_liveSigning) {
      return Sign2DigitalSendingMethodCard(
        key: const Key('send-method-email'), label: 'E-mail',
        icon: Icons.chat_bubble_outline, selected: true,
        onTap: () => _changeMethod(QuoteSendingMethod.email));
    }
    final gap = constraints.maxWidth < 330 ? 8.0 : 15.0;
    return Row(children: [
      Expanded(child: Sign2DigitalSendingMethodCard(
        key: const Key('send-method-email'), label: 'E-mail',
        icon: Icons.chat_bubble_outline,
        selected: _sendDraft.method == QuoteSendingMethod.email,
        onTap: () => _changeMethod(QuoteSendingMethod.email))),
      SizedBox(width: gap),
      Expanded(child: Sign2DigitalSendingMethodCard(
        key: const Key('send-method-link'), label: 'Secure Link',
        icon: Icons.link,
        selected: _sendDraft.method == QuoteSendingMethod.secureLink,
        onTap: () => _changeMethod(QuoteSendingMethod.secureLink))),
      SizedBox(width: gap),
      Expanded(child: Sign2DigitalSendingMethodCard(
        key: const Key('send-method-other'), label: 'Other',
        icon: Icons.more_horiz,
        selected: _sendDraft.method == QuoteSendingMethod.other,
        onTap: () => _changeMethod(QuoteSendingMethod.other))),
    ]);
  });

  Widget _customerRow(IconData icon, String value, {bool divider = true}) =>
    Column(children: [
      Padding(padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Icon(icon, size: 24, color: AppColors.dark),
          const SizedBox(width: 10),
          Expanded(child: Text(value.isEmpty ? 'Not provided' : value,
              style: _style(14, weight: FontWeight.w400,
                color: value.isEmpty ? _hint : AppColors.dark))),
        ])),
      if (divider) const Divider(height: 1, color: _border),
    ]);

  Widget _customer() => _panel(Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _heading('Customer Information', trailing:
          _outlinedAction('Edit', _editCustomer, Icons.edit_outlined)),
      const SizedBox(height: 20),
      _customerRow(Icons.person_outline, _sendDraft.name),
      _customerRow(Icons.mail_outline, _sendDraft.email),
      _customerRow(Icons.call_outlined, _sendDraft.phone),
      _customerRow(Icons.location_on_outlined, _sendDraft.address, divider: false),
    ]));

  Widget _message() => _panel(Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _heading('Message', trailing:
          _outlinedAction('Template', _chooseTemplate, Icons.edit_outlined)),
      const SizedBox(height: 20),
      TextField(
        key: const Key('send-message-input'),
        controller: _messageController,
        minLines: 6,
        maxLines: null,
        onChanged: (_) { _messageEdited = true; _saveSession(); },
        style: _style(16, color: _hint, weight: FontWeight.w400),
        decoration: InputDecoration(
          isDense: false,
          contentPadding: const EdgeInsets.all(20),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _border)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: _border)),
        ),
      ),
    ]));

  String get _pdfSize {
    if (_pdfBytes == null) { return 'Preparing PDF…'; }
    final length = _pdfBytes!.length;
    if (length < 1024 * 1024) { return '${(length / 1024).toStringAsFixed(1)} KB'; }
    return '${(length / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  Widget _assetIcon(String name, IconData fallback,
      {double size = 24, Color color = AppColors.primary,
        bool preserveArtwork = false}) =>
    SvgPicture.asset('assets/icons_2/$name.svg', width: size, height: size,
      colorFilter: preserveArtwork ? null : ColorFilter.mode(color, BlendMode.srcIn),
      errorBuilder: (context, error, stackTrace) => Icon(fallback, size: size, color: color));

  Widget _attachments() => _panel(Column(
    crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _heading('Attachments'),
      const SizedBox(height: 10),
      if (_sendDraft.pdfAttached)
        Container(decoration: BoxDecoration(borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _border)),
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            _assetIcon('pdf', Icons.picture_as_pdf, color: const Color(0xFFE34B51), preserveArtwork: true),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Quote ${_quote.quoteNumber.isEmpty ? 'Draft' : _quote.quoteNumber}',
                  maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: _style(14, weight: FontWeight.w600)),
                const SizedBox(height: 5),
                Text(_pdfError ?? _pdfSize, style: _style(12, color: _hint)),
              ])),
            IconButton(key: const Key('send-remove-attachment'),
              tooltip: 'Remove attachment',
              onPressed: () {setState(() => _sendDraft.pdfAttached = false); _saveSession();},
              icon: const Icon(Icons.close, size: 20)),
          ]))
      else OutlinedButton.icon(
        key: const Key('send-restore-attachment'),
        onPressed: () { setState(() => _sendDraft.pdfAttached = true);
          _saveSession(); _preparePdf(); },
        icon: const Icon(Icons.add), label: const LocalizedUiText('Reattach Quote PDF')),
      if (_pdfError != null && _sendDraft.pdfAttached)
        TextButton(onPressed: _preparePdf, child: const LocalizedUiText('Retry PDF generation')),
    ]));

  Widget _linkBox() {
    final link = _usableLink;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _infoBlue,
        borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        _assetIcon('link', Icons.link),
        const SizedBox(width: 10),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LocalizedUiText(link != null ? 'Secure document link' :
                _alreadySigned ? 'Quotation Signed' :
                _loadingSecureLink ? 'Preparing secure document link' :
                'Secure document link unavailable',
                style: _style(14, weight: FontWeight.w600)),
            const SizedBox(height: 4),
            LocalizedUiText(link?.toString() ??
                (_loadingSecureLink
                    ? 'Generating a protected link for this approved quote…'
                    : _secureLinkError ?? (_liveSigning
                      ? (_alreadySigned ? 'Open Documents to view the final PDF.'
                        : _currentRequest?.hasVerifiedBusinessSignature == true
                          ? 'Generate a new link to share this signed-by-business quotation.'
                          : 'Add your business signature to generate a customer signing link.')
                      : 'A protected link is available for approved saved quotes.')),
              softWrap: true, style: _style(12, color: _hint)),
            if (_liveSigning && _secureLinkError != null && !_loadingSecureLink)
              TextButton(onPressed: _refreshSigningRequest, child: const LocalizedUiText('Retry')),
            if (link == null && _canGenerateSecureLink &&
                !_loadingSecureLink) ...[
              const SizedBox(height: 6),
              TextButton(
                key: const Key('send-retry-secure-link'),
                onPressed: () => _ensureSecureLink(force: true),
                child: const LocalizedUiText('Retry secure link'),
              ),
            ],
          ])),
        IconButton(key: const Key('send-copy-link'),
          onPressed: link == null || _loadingSecureLink ? null : _copyLink,
          tooltip: 'Copy secure link',
          icon: _assetIcon('copy', Icons.copy_outlined)),
      ]),
    );
  }

  Widget _content() => Column(crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _methods(),
      const SizedBox(height: 20),
      if (_linkMode)
        _linkBox()
      else ...[
        _customer(),
        const SizedBox(height: 20),
        _message(),
        const SizedBox(height: 20),
        _attachments(),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerRight, child: TextButton(
        key: const Key('send-view-tracking'),
        onPressed: () => Sign2DigitalNavigation.push<void>(context,
          MaterialPageRoute<void>(builder: (_) => SignatureRequestScreen(
            quote: _quote.copy(),
            tracking: widget.tracking?.quoteId == _quote.id
                ? widget.tracking
                : QuoteDocumentTracking(quoteId: _quote.id),
            signingContext: widget.signingContext,
            onSubmitSignature: widget.onSubmitSignature,
            onSubmitVerifiedSignature: widget.onSubmitVerifiedSignature,
          )),
        ),
        child: const LocalizedUiText('View document status'),
      )),
      ],
    ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Column(
        children: [
          Sign2DigitalHeader(
            translateTitle: true, title: 'Send Quote',
            onBack: () {
              _saveSession();
              Navigator.of(context).maybePop();
            },
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, viewport) => SingleChildScrollView(
                key: const Key('send-quote-scroll'),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: viewport.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _content(),
                        if (!_alreadySigned && (!_linkMode || _usableLink == null))
                          Padding(
                            padding: const EdgeInsets.only(top: 20),
                            child: Sign2DigitalPrimaryButton(
                              key: const Key('send-quote-submit'),
                              labelWeight: FontWeight.w600,
                              label: _liveSigning && _linkMode
                                  ? (_currentRequest?.hasVerifiedBusinessSignature == true
                                    ? 'Generate New Link' : 'Generate Signing Link')
                                  : 'Send',
                              loading: _busy,
                              enabled: !_loadingSecureLink && (!_preparing || _linkMode),
                              onPressed: _send,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
