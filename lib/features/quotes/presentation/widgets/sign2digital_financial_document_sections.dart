import 'dart:convert';
import 'package:intl/intl.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/quote_review_models.dart';
import 'sign2digital_document_items_table.dart';
import 'financial_document_company_logo.dart';

/// Quote Preview document sections reused without a second invoice design.
class Sign2DigitalFinancialDocumentSections {
  const Sign2DigitalFinancialDocumentSections({
    required this.document,
    this.documentTitle = 'Quote',
    this.dateLabel = 'Valid Until:',
    this.showSignature = true,
    this.signatureEvidence,
    this.customerSignature, this.customerSignedDate,
    this.invoiceDepositPaidMinor, this.invoiceReceivedMinor, this.invoiceAmountDueMinor,
  });

  final QuoteReviewDraft document;
  final String documentTitle, dateLabel;
  final bool showSignature;
  final int? invoiceDepositPaidMinor, invoiceReceivedMinor, invoiceAmountDueMinor;
  /// Optional verified signing evidence inside the existing quotation card.
  /// The original Jobs → Quotes layout remains the default unchanged.
  final Widget? signatureEvidence;
  final Widget? customerSignature;
  final String? customerSignedDate;

  String _date(BuildContext context, DateTime? value) {
    if (value == null) return AppStrings.of(context).tr('Not specified');
    return DateFormat('d MMMM yyyy', Localizations.localeOf(context).languageCode).format(value);
  }

  TextStyle _text(double size, {
    Color color = AppColors.dark,
    FontWeight weight = FontWeight.w500,
  }) => TextStyle(
    fontFamily: 'Inter', fontSize: size, fontWeight: weight,
    color: color, letterSpacing: -0.3,
  );

  Widget _card({required Widget child, EdgeInsets padding = EdgeInsets.zero}) =>
      Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: AppColors.lightBorder),
          borderRadius: BorderRadius.circular(10),
        ),
        padding: padding,
        child: child,
      );

  Widget _dateLine(String label, String value, double labelWidth) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(width: labelWidth, child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: LocalizedUiText(label, textAlign: TextAlign.right,
          maxLines: 1, softWrap: false,
          style: _text(12, weight: FontWeight.w600)),
      )),
      const SizedBox(width: 6),
      Expanded(child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(value, maxLines: 1, softWrap: false,
          style: _text(12, color: AppColors.placeholder)),
      )),
    ],
  );

  Widget _billingSection() => LayoutBuilder(
    builder: (context, constraints) {
      final heading = LocalizedUiText('Bill To:',
        style: _text(14, weight: FontWeight.w600));
      final client = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final value in [
            document.clientName, document.billingAddress,
            document.clientEmail, document.clientPhone,
          ]) if (value.trim().isNotEmpty) ...[
            Text(value, style: _text(12, color: AppColors.placeholder)),
            const SizedBox(height: 5),
          ],
        ],
      );
      final narrow = constraints.maxWidth < 320;
      final dateWidth = narrow ? constraints.maxWidth
          : constraints.maxWidth < 420 ? constraints.maxWidth * .56 : 225.0;
      final labelWidth = (dateWidth * .48).clamp(72.0, 108.0).toDouble();
      final dates = SizedBox(
        key: const Key('quote-preview-date-block'),
        width: dateWidth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _dateLine('Date:', _date(context, document.date), labelWidth),
            const SizedBox(height: 9),
            _dateLine(dateLabel, _date(context, document.validUntil), labelWidth),
          ],
        ),
      );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        heading,
        const SizedBox(height: 9),
        if (narrow) ...[
          client, const SizedBox(height: 15), dates,
        ] else Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: client),
          const SizedBox(width: 12),
          dates,
        ]),
      ]);
    },
  );

  Widget invoiceOrQuoteDocument() => _card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 25, 20, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(child: FinancialDocumentCompanyLogo(
                key: const Key('quote-preview-logo'),
                documentCompanyId: document.companyId,
                documentLogo: document.documentLogo,
                demoOnly: document.isDemo,
              )),
              const SizedBox(width: 8),
              Flexible(child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  LocalizedUiText(documentTitle,
                    key: const Key('quote-preview-document-title'),
                    style: _text(18, weight: FontWeight.bold)),
                  const SizedBox(height: 9),
                  Builder(builder: (context) => Text(document.quoteNumber.isEmpty
                      ? AppStrings.of(context).tr('Unnumbered draft') : document.quoteNumber,
                    textAlign: TextAlign.right,
                    style: _text(12, color: AppColors.placeholder))),
                ],
              )),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          child: _billingSection(),
        ),
        Sign2DigitalDocumentItemsTable(
          key: const Key('quote-preview-items-table'),
          items: [
            for (final item in document.items)
              Sign2DigitalDocumentTableLine(
                description: quoteWorkItemDocumentText(item),
                quantity: item.quantity.isEmpty ? '—' : item.quantity,
                unitPrice: quoteMoney(item.priceMinor, document.currency),
                total: quoteMoney(item.totalMinor, document.currency),
              ),
          ],
        ),
        if (!document.allItemPricesValid)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: LocalizedUiText('Pricing incomplete — missing values are not zero.',
              style: _text(11, color: const Color(0xFFE6A23C))),
          ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(right: 20),
          child: Align(
            alignment: Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: .75,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Sign2DigitalDocumentAmountRow(
                    label: 'Subtotal',
                    value: quoteMoney(document.subtotalMinor, document.currency)),
                  Builder(builder: (context) => Sign2DigitalDocumentAmountRow(
                    label: '${Localizations.localeOf(context).languageCode == 'en' && invoiceDepositPaidMinor == null ? 'Tax' : AppStrings.of(context).tr('VAT')} (${quotePercentText(document.vatBasisPoints)}%)',
                    value: quoteMoney(document.vatMinor, document.currency))),
                  Sign2DigitalDocumentAmountRow(
                    label: 'Total',
                    value: quoteMoney(document.totalMinor, document.currency),
                    highlight: true),
                  if (invoiceDepositPaidMinor != null) ...[
                    if (invoiceDepositPaidMinor! > 0) Sign2DigitalDocumentAmountRow(
                      label: 'Deposit Paid', value: quoteMoney(invoiceDepositPaidMinor, document.currency)),
                    if ((invoiceReceivedMinor ?? 0) > 0) Sign2DigitalDocumentAmountRow(
                      label: 'Amount Received', value: quoteMoney(invoiceReceivedMinor, document.currency)),
                    if (invoiceAmountDueMinor != null) Sign2DigitalDocumentAmountRow(
                      label: 'Amount Due', value: quoteMoney(invoiceAmountDueMinor, document.currency)),
                  ] else ...[
                    Sign2DigitalDocumentAmountRow(
                      label: document.depositFixedMinor == null ? 'Deposit due (${quotePercentText(document.depositBasisPoints)}%)' : 'Deposit due',
                      value: quoteMoney(document.depositMinor, document.currency)),
                    Sign2DigitalDocumentAmountRow(
                      label: 'Remaining after deposit',
                      value: quoteMoney(document.remainingAfterDepositMinor, document.currency)),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (document.items.any((item) => item.photos.isNotEmpty))
          Padding(padding: const EdgeInsets.all(20), child: Builder(builder: (context) {
            final photos = document.items.expand((item) => item.photos).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LocalizedUiText('Attached Photos', style: _text(14, weight: FontWeight.w600)),
              const SizedBox(height: 10),
              for (var start = 0; start < photos.length; start += 3) ...[
                Row(children: [
                  for (var i = 0; i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(child: start + i < photos.length
                        ? Image.memory(base64Decode(photos[start + i]), height: 100, fit: BoxFit.contain)
                        : const SizedBox.shrink()),
                  ],
                ]),
                const SizedBox(height: 8),
              ],
            ]);
          })),
        if (!showSignature)
          const SizedBox(height: 25)
        else ...[
          if (customerSignature == null) const SizedBox(height: 80)
          else const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 25),
            child: Row(
              children: [
                for (var i = 0; i < 2; i++) ...[
                  if (i > 0) const SizedBox(width: 20),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (customerSignature != null)
                        SizedBox(height: 70, child: Align(alignment: Alignment.bottomLeft,
                          child: i == 0 ? customerSignature! : Text(customerSignedDate ?? '',
                            style: _text(12, color: AppColors.dark)))),
                      Container(height: 2, color: AppColors.placeholder),
                      const SizedBox(height: 7),
                      LocalizedUiText(i == 0 ? 'Customer Signature' : 'Date',
                        style: _text(10, color: AppColors.placeholder)),
                    ],
                  )),
                ],
              ],
            ),
          ),
          if (signatureEvidence != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 25),
              child: signatureEvidence!,
            ),
        ],
      ],
    ),
  );

  Widget _paymentField(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LocalizedUiText(label, style: _text(10)),
        Text(value, softWrap: true,
          style: _text(10, color: AppColors.placeholder)),
      ],
    ),
  );

  int? get paymentAmountMinor => documentTitle == 'Invoice'
      ? invoiceAmountDueMinor : document.depositMinor;
  String? get paymentPayload => document.isDemo ? null : document.payment?.swissQrBillPayload(
      currency: document.currency, amountMinor: paymentAmountMinor,
      documentNumber: document.quoteNumber);
  Widget paymentDetails() {
    final payload = paymentPayload;
    if (payload == null) return const SizedBox.shrink();
    final rows = payload.split('\n');
    return _card(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LocalizedUiText('Payment Details',
            style: _text(14, weight: FontWeight.w600)),
          const SizedBox(height: 5),
          const LocalizedUiText('Scan to Pay'),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 140, height: 140,
                color: Colors.white,
                child: Stack(alignment: Alignment.center, children: [
                  QrImageView(data: payload, size: 140, version: QrVersions.auto,
                    padding: const EdgeInsets.all(12),
                    errorCorrectionLevel: QrErrorCorrectLevel.M, backgroundColor: Colors.white),
                  Container(width: 17.65, height: 17.65, color: Colors.white,
                    alignment: Alignment.center, child: Container(width: 15.13,height: 15.13,
                      color: Colors.black, child: Stack(alignment: Alignment.center, children: [
                        Container(width: 10.6,height: 3.53,color: Colors.white),
                        Container(width: 3.53,height: 10.6,color: Colors.white),
                      ]))),
                ]),
              ),
              const SizedBox(width: 14),
              Expanded(child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _paymentField('Account / payable to',
                    '${rows[3]}\n${rows[5]}\n${rows[6]} ${rows[7]}\n${rows[8]} ${rows[9]}, ${rows[10]}'),
                  if (rows[28].isNotEmpty) _paymentField('Reference:', rows[28]),
                  if (rows[29].isNotEmpty) _paymentField('Additional information', rows[29]),
                  if (rows[20] == 'S') _paymentField('Payable by',
                    '${rows[21]}\n${rows[22]} ${rows[23]}\n${rows[24]} ${rows[25]}, ${rows[26]}'),
                  _paymentField('Payable amount', '${rows[19]} ${rows[18]}'),
                ],
              )),
            ],
          ),
          const SizedBox(height: 12),
          const LocalizedUiText('Use the on-screen QR for electronic banking only. Print the full QR-bill at actual size for paper payment.'),
        ],
      ),
    );
  }

  Widget terms() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LocalizedUiText('General Terms & Conditions',
        style: _text(15, weight: FontWeight.w600)),
      const SizedBox(height: 15),
      Builder(builder: (context) => Text(document.terms.trim().isEmpty
            ? AppStrings.of(context).tr('No terms and conditions have been provided.')
            : document.terms,
        style: _text(14, color: AppColors.placeholder))),
      if (document.specialInstructions.trim().isNotEmpty) ...[
        const SizedBox(height: 20),
        LocalizedUiText('Special Instructions', style: _text(15, weight: FontWeight.w600)),
        const SizedBox(height: 15),
        Text(document.specialInstructions, style: _text(14, color: AppColors.placeholder)),
      ],
    ],
  );
}
