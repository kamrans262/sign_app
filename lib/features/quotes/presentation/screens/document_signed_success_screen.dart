import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import 'package:printing/printing.dart';

import '../../domain/quote_signed_display_data.dart';
export '../../domain/quote_signed_display_data.dart' show QuoteSignedDisplayData;

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_outlined_container.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../widgets/sign2digital_animated_success.dart';
import '../widgets/sign2digital_quote_summary_card.dart';

class DocumentSignedSuccessScreen extends StatelessWidget {
  const DocumentSignedSuccessScreen({
    super.key,
    required this.data,
    this.onViewSignedDocument,
    this.onClose,
    this.businessSignaturePending = false,
    this.quotationSent = false,
    this.onPreviewQuote,
  });

  final QuoteSignedDisplayData data;
  final VoidCallback? onViewSignedDocument;
  final VoidCallback? onClose;
  /// The business has signed, but the customer has not yet done so.
  /// Reuses the exact approved success screen rather than claiming completion.
  final bool businessSignaturePending;
  final bool quotationSent;
  final Future<void> Function(BuildContext context)? onPreviewQuote;

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  String get _signedTime {
    final date = data.signedAt.toLocal();
    final hour = date.hour % 12 == 0 ? 12 : date.hour % 12;
    return '${_months[date.month - 1]} ${date.day}, ${date.year} '
        '$hour:${date.minute.toString().padLeft(2, '0')} '
        "${date.hour >= 12 ? 'PM' : 'AM'}";
  }

  static const _valueStyle = TextStyle(
    fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w500,
    letterSpacing: -0.3, color: AppColors.dark,
  );
  static const _labelStyle = TextStyle(
    fontFamily: 'Inter', fontSize: 14, fontWeight: FontWeight.w500,
    letterSpacing: -0.3, color: AppColors.placeholder,
  );

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 110, child: LocalizedUiText(label, style: _labelStyle)),
        const SizedBox(width: 8),
        Expanded(child: Text(value, style: _valueStyle, softWrap: true)),
      ],
    ),
  );

  Widget _detailsCard() => Sign2DigitalOutlinedContainer(
    child: Column(
      children: [
        _detailRow(businessSignaturePending ? 'Business Signed By:' : 'Signed By:',
          data.signerName),
        const Divider(height: 1, thickness: 1, color: AppColors.lightBorder),
        _detailRow('Date and Time:', _signedTime),
        const Divider(height: 1, thickness: 1, color: AppColors.lightBorder),
        _detailRow('IP address:', data.ipAddress?.trim().isNotEmpty == true
            ? data.ipAddress! : 'Not available'),
      ],
    ),
  );

  Widget _quoteCard() => Sign2DigitalQuoteSummaryCard(
    quoteNumber: data.quoteNumber,
    projectName: data.projectName,
  );

  Future<void> _viewDocument(BuildContext context) async {
    if (onViewSignedDocument != null) {
      onViewSignedDocument!();
      return;
    }
    final bytes = data.signedPdfBytes;
    if (bytes != null && bytes.isNotEmpty) {
      try {
        await Printing.sharePdf(
          bytes: bytes,
          filename: 'Sign2Digital_Signed_${data.documentId.replaceAll(
            RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf',
        );
      } catch (_) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: LocalizedUiText('Unable to share the signed PDF.'),
        ));
      }
      return;
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: LocalizedUiText(data.demoOnly
          ? 'UI demo only: no real signed PDF exists.'
          : 'The signing service did not provide a signed PDF.'),
    ));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, viewport) => SingleChildScrollView(
          key: const Key('signed-success-scroll'),
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: 720, minHeight: viewport.maxHeight,
              ),
              child: IntrinsicHeight(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 50, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(child: Sign2DigitalAnimatedSuccess()),
                      const SizedBox(height: 20),
                      LocalizedUiText(quotationSent ? 'Quotation Sent!' : businessSignaturePending
                          ? 'Business Signature Added!' : 'Document Signed!',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: 'Inter', fontSize: 24,
                          fontWeight: FontWeight.w700, color: AppColors.dark)),
                      const SizedBox(height: 10),
                      LocalizedUiText(
                        quotationSent ? 'The quotation has been sent to the customer for signature.' : businessSignaturePending
                          ? 'Your signature has been saved. '
                            'The customer signature is still pending.'
                          : 'Thank you. Your signatures have been successfully added to the document',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontFamily: 'Inter', fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: AppColors.secondaryText),
                      ),
                      if (data.demoOnly) ...[
                        const SizedBox(height: 12),
                        const LocalizedUiText(
                          'UI DEMO ONLY — no document has actually been signed.',
                          key: Key('signed-success-demo-notice'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontFamily: 'Inter', fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary),
                        ),
                      ],
                      const SizedBox(height: 20),
                      _quoteCard(),
                      const SizedBox(height: 20),
                      _detailsCard(),
                      const Spacer(),
                      const SizedBox(height: 40),
                      if (quotationSent)
                        Sign2DigitalPrimaryButton(
                          key: const Key('quotation-sent-done'),
                          label: 'Done',
                          onPressed: onClose ?? () {
                            if (!Sign2DigitalNavigation.selectDashboardTab(context, 0)) {
                              Navigator.of(context).popUntil((route) => route.isFirst);
                            }
                          },
                        )
                      else ...[
                      Sign2DigitalPrimaryButton(
                        label: businessSignaturePending
                            ? 'Preview Quote' : 'View Signed Document',
                        enabled: !businessSignaturePending ||
                            onPreviewQuote != null,
                        onPressed: businessSignaturePending
                            ? () { if (onPreviewQuote != null) onPreviewQuote!(context); }
                            : () => _viewDocument(context),
                      ),
                      const SizedBox(height: 15),
                      SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          onPressed: onClose ?? () {
                            if (businessSignaturePending) {
                              if (!Sign2DigitalNavigation.selectDashboardTab(
                                  context, 0)) {
                                Navigator.of(context).popUntil(
                                    (route) => route.isFirst);
                              }
                            } else {
                              Navigator.of(context).maybePop();
                            }
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.primary,
                            side: const BorderSide(color: AppColors.primary),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: const LocalizedUiText('Close', style: TextStyle(
                            fontFamily: 'Inter', fontSize: 16,
                            fontWeight: FontWeight.w500,
                          )),
                        ),
                      ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
