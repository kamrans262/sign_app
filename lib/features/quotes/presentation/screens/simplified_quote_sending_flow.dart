import 'package:flutter/material.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../profile/data/document_preferences_repository.dart';
import '../../data/remote_quote_repository.dart';
import '../../domain/quote_review_models.dart';
import '../../domain/quote_tracking_home_session.dart';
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

  /// Deliver the immutable business-signed PDF without customer signing.
  static Future<void> sendApproved(
      BuildContext context, QuoteReviewDraft quote, int? company) async {
    void ensureCompany() {
      if (!context.mounted || company == null ||
          ActiveCompanySession.companyId != company ||
          !MobileAuthRepository.shared.isSignedIn) {
        throw const SignApiException('Company changed while sending quotation.');
      }
    }
    ensureCompany();
    String message = '';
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
      // The backend provides a localized default message.
    }
    ensureCompany();
    await RemoteQuoteRepository.shared.sendApprovedPdf(quote, message: message);
    ensureCompany();
    // The delivery endpoint has already confirmed SMTP and the approved PDF
    // hash. Avoid another network request that could misreport a sent email
    // as failed and cause a duplicate resend.
    final delivered = quote.copy()..serverStatus = 'sent';
    QuoteTrackingHomeSession.remember(delivered);
    Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute<void>(
      builder: (_) => DocumentSignedSuccessScreen.created(
        title: 'Quote Created!', documentLabel: 'Quote',
        number: delivered.quoteNumber,
        projectName: delivered.jobId == null
            ? 'Not linked to a job' : 'Job #' + delivered.jobId!,
        sent: true, createdAt: delivered.date,
        onPreviewQuote: (successContext) async {
          await Sign2DigitalNavigation.push<void>(successContext,
            MaterialPageRoute<void>(
              builder: (_) => QuotePreviewScreen(quote: delivered),
            ));
        },
      ),
    ));
  }
}
