import 'package:flutter/material.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../profile/data/document_preferences_repository.dart';
import '../../data/remote_quote_repository.dart';
import '../../data/remote_signature_request_repository.dart';
import '../../domain/quote_review_models.dart';
import '../../domain/quote_signature_draft.dart';
import '../../domain/quote_tracking_home_session.dart';
import 'add_signature_screen.dart';
import 'document_signed_success_screen.dart';
import 'quote_preview_screen.dart';

/// The single authenticated quote delivery flow, shared by creation,
/// saved documents and quote preview. Demo delivery remains isolated.
abstract final class SimplifiedQuoteSendingFlow {
  static bool hasValidEmail(QuoteReviewDraft quote) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(quote.clientEmail.trim());

  static Future<QuoteReviewDraft> approve(QuoteReviewDraft quote, {
    void Function(QuoteReviewDraft saved)? onDraftSaved,
  }) async {
    if (!hasValidEmail(quote)) {
      throw const SignApiException('Enter a valid customer email before sending.');
    }
    final approvalDraft = quote.copy();
    if (approvalDraft.serverStatus.toLowerCase() == 'draft') {
      approvalDraft.terms = DocumentPreferences.render(approvalDraft.terms, {
        'client': approvalDraft.clientName,
        'date': DocumentPreferences.date(approvalDraft.validUntil),
        'amount': quoteMoney(approvalDraft.totalMinor, approvalDraft.currency),
      });
    }
    return RemoteQuoteRepository.shared.approveForSending(approvalDraft,
      onDraftSaved: onDraftSaved);
  }

  static Future<void> sendApproved(BuildContext context, QuoteReviewDraft quote, int? company) async {
    final service = RemoteSignatureRequestRepository.shared;
    void requireCompany() {
      if (!context.mounted || company == null || company != ActiveCompanySession.companyId ||
          !MobileAuthRepository.shared.isSignedIn) {
        throw const SignApiException('Company changed during signing request.');
      }
    }
    requireCompany();
    final existing = await service.latest(quote);
    requireCompany();
    QuoteTrackingHomeSession.remember(quote);
    if (existing != null) QuoteTrackingHomeSession.rememberVerifiedTracking(existing.tracking);
    if (existing != null && (existing.status == 'signed' ||
        existing.tracking.signed || existing.tracking.completed)) {
      throw const SignApiException('This quote is already signed. Open Documents to view the final PDF.');
    }
    final active = existing != null && ['ready', 'sent', 'viewed'].contains(existing.status) &&
        existing.tracking.requestIsActive;
    bool verified(RemoteSigningRequest request) =>
        request.hasVerifiedBusinessSignature && request.approvedRevision == quote.serverRevision;
    void requireEmail(RemoteSigningRequest request) {
      requireCompany();
      if (!verified(request) || !request.emailConfirmed ||
          !['sent', 'viewed', 'signed'].contains(request.status)) {
        throw const SignApiException('Business signature saved. Email was not confirmed. Tap Confirm Signature again to retry.');
      }
    }

    if (active && existing != null && existing.hasVerifiedBusinessSignature) {
      if (!verified(existing)) {
        throw const SignApiException('The signing request does not match this approved quotation.');
      }
      // Recovery after a prior submission: never require a second signature,
      // and never rotate an already emailed link just to show success.
      final delivered = existing.emailConfirmed ? existing : await service.resend(quote, existing.id);
      if (!delivered.emailConfirmed) {
        throw const SignApiException('Business signature saved. Email was not confirmed. Tap Send to Customer to retry.');
      }
      requireEmail(delivered);
      _showQuoteSent(context, quote, delivered);
      return;
    }

    String? message;
    try {
      final preferences = await DocumentPreferencesRepository.shared.load();
      final template = preferences.texts['quote_email_message'];
      if (template != null) {
        message = DocumentPreferences.render(template, {
          'client': quote.clientName, 'number': quote.quoteNumber,
          'date': DocumentPreferences.date(quote.validUntil),
          'amount': quoteMoney(quote.totalMinor, quote.currency),
        });
      }
    } catch (_) {
      // The backend has a localized default email for an unavailable template.
    }
    requireCompany();
    final signing = await service.prepareBusiness(quote);
    requireCompany();
    RemoteSigningRequest? submitted;
    final result = await Sign2DigitalNavigation.push<QuoteSignatureDraft>(
      context, MaterialPageRoute<QuoteSignatureDraft>(builder: (_) => AddSignatureScreen(
        allowSavedSignature: true,
        isBusinessSigner: true,
        quoteId: signing.quoteId, documentId: signing.documentId,
        requestId: signing.requestId, signerId: signing.signerId,
        documentVersion: signing.documentVersion,
        consentReference: signing.consentReference, termsText: quote.terms,
        onSubmit: (signature) async {
          requireCompany();
          // A failed SMTP attempt may already have persisted the exact ink.
          // Reuse that request on retry; do not capture another server signature.
          final previous = submitted;
          RemoteSigningRequest request;
          if (previous != null) {
            request = await service.show(quote, previous.id);
            requireCompany();
            if (!verified(request) || request.tracking.requestId != signing.requestId) {
              throw const SignApiException('The signing request changed. Reopen the quotation.');
            }
            if (!request.emailConfirmed) request = await service.resend(quote, request.id);
          } else {
            request = await service.create(quote,
              signerName: quote.clientName, signerEmail: quote.clientEmail.trim(),
              delivery: 'email', message: message, attachPdf: true,
              replaceRequestId: active ? existing?.id : null,
              businessContext: signing, businessSignature: signature);
          }
          requireCompany();
          if (!verified(request)) {
            throw const SignApiException('The business signature could not be verified.');
          }
          submitted = request;
          QuoteTrackingHomeSession.rememberVerifiedTracking(request.tracking);
          requireEmail(request);
          return true;
        },
      )),
    );
    if (!context.mounted || result == null || submitted == null) return;
    requireEmail(submitted!);
    _showQuoteSent(context, quote, submitted!);
  }

  static void _showQuoteSent(BuildContext context, QuoteReviewDraft quote, RemoteSigningRequest request) {
    QuoteTrackingHomeSession.rememberVerifiedTracking(request.tracking);
    Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute<void>(
      builder: (_) => DocumentSignedSuccessScreen(
        businessSignaturePending: true, quotationSent: true,
        onPreviewQuote: (successContext) async {
          await Sign2DigitalNavigation.push<void>(successContext, MaterialPageRoute<void>(
            builder: (_) => QuotePreviewScreen(quote: quote, tracking: request.tracking),
          ));
        },
        data: QuoteSignedDisplayData(
          documentId: request.tracking.requestId ?? 'quote-${quote.serverId}',
          quoteNumber: quote.quoteNumber,
          projectName: quote.jobId == null ? 'Not linked to a job' : 'Job #${quote.jobId}',
          signerName: request.businessSignerName, signedAt: request.businessSignedAt!,
          quoteId: quote.id, jobId: quote.jobId,
        ),
      ),
    ));
  }

}
