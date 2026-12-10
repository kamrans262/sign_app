import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/quote_review_models.dart';
import 'quote_pdf_locale.dart';
import 'swiss_qr_payment_part.dart';

/// Builds a real A4 document from exactly the same draft used by Quote Preview.
/// No mobile scaffold, device chrome, or action buttons are printed.
class Sign2DigitalQuotePdfBuilder {
  const Sign2DigitalQuotePdfBuilder();

  Future<Uint8List> build(QuoteReviewDraft source) async {
    final quote = source.copy();
    final photos = quote.items.expand((item) => item.photos).toList();
    final language = QuotePdfLocale.selectedCode();
    String tr(String english) => QuotePdfLocale.tr(english, language);
    final logoData = await rootBundle.load('assets/header_logo.png');
    final logo = pw.MemoryImage(logoData.buffer.asUint8List(
      logoData.offsetInBytes, logoData.lengthInBytes));

    pw.Font? inter;
    try {
      inter = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    } catch (_) {
      // Flutter can still export a readable PDF if the bundled variable font
      // is unsupported by a particular pdf package version.
    }
    // M8 signing uses the open-source FPDI parser, which needs normal
    // PDF cross-reference tables rather than PDF 1.5 compressed xref streams.
    // Do not alter an already-approved M7 PDF: its original bytes remain frozen.
    final pdf = pw.Document(
      version: PdfVersion.pdf_1_4,
      theme: inter == null ? null : pw.ThemeData.withFont(base: inter, bold: inter),
    );
    final blue = PdfColor.fromHex('#166282');
    final ink = PdfColor.fromHex('#122536');
    final grey = PdfColor.fromHex('#8A9AA8');
    final rule = PdfColor.fromHex('#E4EAF0');
    String formatDate(DateTime? value) => QuotePdfLocale.date(value, language);
    pw.TextStyle style(double size, {PdfColor? color, bool bold = false}) =>
        pw.TextStyle(fontSize: size, color: color ?? ink,
          fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal);
    // Align both date values against the quote card's right-hand inset,
    // matching the quote number. Keep the label/value gap and original style.
    pw.Widget quoteDateRow(String label, String value) => pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.SizedBox(width: 72, child: pw.Text(label,
          textAlign: pw.TextAlign.right, style: style(11))),
        pw.SizedBox(width: 6),
        pw.Expanded(child: pw.Text(value,
          textAlign: pw.TextAlign.right, style: style(11, color: grey))),
      ],
    );
    final qrPayload = quote.isDemo ? null : quote.payment?.swissQrBillPayload(
      currency: quote.currency, amountMinor: quote.depositMinor, documentNumber: quote.quoteNumber);

    final compact = qrPayload != null;
    pw.Widget lineAmount(String label, String amount, {bool total = false}) {
      return pw.Align(alignment:pw.Alignment.centerRight,child:pw.Container(
        color: total ? blue : PdfColors.white,
        padding: pw.EdgeInsets.symmetric(vertical: compact ? 3 : 7, horizontal: 9),
        child: pw.Row(mainAxisSize:pw.MainAxisSize.min, mainAxisAlignment: pw.MainAxisAlignment.end, children: [
          pw.SizedBox(width: 110, child: pw.Text(label,
              style: style(total ? 12 : 10,
                  color: total ? PdfColors.white : grey, bold: total))),
          pw.SizedBox(width: 100, child: pw.Text(amount,
              textAlign: pw.TextAlign.right,
              style: style(total ? 12 : 10,
                  color: total ? PdfColors.white : ink, bold: total))),
        ]),
      ));
    }

    final raast = quote.isDemo ? null : quote.payment?.raastQrPayload(
      currency: quote.currency, amountMinor: quote.depositMinor);

    pdf.addPage(pw.MultiPage(
      pageTheme: pw.PageTheme(pageFormat:PdfPageFormat.a4,
        margin:const pw.EdgeInsets.all(38),
        buildForeground: qrPayload == null ? null : (context) =>
          context.pageNumber == context.pagesCount
            ? swissQrPaymentOverlay(qrPayload,language) : pw.SizedBox()),
      build: (context) => [
        if (quote.isDemo) pw.Container(
          padding: const pw.EdgeInsets.all(7),
          color: PdfColor.fromHex('#EEF2F5'),
          child: pw.Text('FIGMA DEMONSTRATION - NOT A LIVE CUSTOMER QUOTE',
            style: style(10, color: ink, bold: true)),
        ),
        pw.Container(
          padding: pw.EdgeInsets.all(compact ? 10 : 20),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: rule, width: .7),
            borderRadius: pw.BorderRadius.circular(10),
          ),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Image(logo, width: 132, height: 43, fit: pw.BoxFit.contain),
                  pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(tr('Quote'), style: style(18, bold: true)),
                      pw.SizedBox(height: 6),
                      pw.Text(quote.quoteNumber.isEmpty ? tr('Unnumbered draft')
                          : quote.quoteNumber, style: style(12, color: grey)),
                    ]),
                ]),
              pw.SizedBox(height: compact ? 8 : 20),
              pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(tr('Bill To:'), style: style(14, bold: true)),
                      pw.SizedBox(height: 8),
                      for (final value in <String>[
                        quote.clientName, quote.billingAddress,
                        quote.clientEmail, quote.clientPhone,
                      ]) if (value.trim().isNotEmpty)
                        pw.Padding(padding: const pw.EdgeInsets.only(bottom: 5),
                          child: pw.Text(value, style: style(11, color: grey))),
                    ],
                  )),
                  pw.SizedBox(width: 12),
                  pw.SizedBox(width: 156, child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                    children: [
                      quoteDateRow(tr('Date:'), formatDate(quote.date)),
                      pw.SizedBox(height: 8),
                      quoteDateRow(tr('Valid Until:'), formatDate(quote.validUntil)),
                    ],
                  )),
                ]),
              pw.SizedBox(height: compact ? 5 : 24),
            ]),
        ),
        pw.SizedBox(height: compact ? 5 : 12),
        pw.TableHelper.fromTextArray(
                headers: [tr('Description'), tr('Qty'), tr('Unit Price'), tr('Total')],
                data: quote.items.map((item) => <String>[
                  quoteWorkItemDocumentText(item),
                  item.quantity.isEmpty ? '-' : item.quantity,
                  quoteMoney(item.priceMinor, quote.currency),
                  quoteMoney(item.totalMinor, quote.currency),
                ]).toList(),
                headerDecoration: pw.BoxDecoration(color: blue),
                headerStyle: style(11, color: PdfColors.white, bold: true),
                cellStyle: style(10),
                cellPadding: pw.EdgeInsets.all(compact ? 4 : 9),
                border: pw.TableBorder(
                  horizontalInside: pw.BorderSide(color: rule, width: .6),
                  verticalInside: pw.BorderSide(color: rule, width: .6)),
                columnWidths: {
                  0: const pw.FlexColumnWidth(4),
                  1: const pw.FlexColumnWidth(1),
                  2: const pw.FlexColumnWidth(2.2),
                  3: const pw.FlexColumnWidth(2.2),
                },
              ),
        pw.SizedBox(height: compact ? 4 : 12),
        if (!quote.allItemPricesValid)
                pw.Text(tr('Pricing incomplete - unresolved work item prices.'),
                  style: style(10, color: PdfColor.fromHex('#E6A23C'))),
              lineAmount(tr('Subtotal'), quoteMoney(quote.subtotalMinor, quote.currency)),
              lineAmount('${tr('Tax')} (${quotePercentText(quote.vatBasisPoints)}%)',
                quoteMoney(quote.vatMinor, quote.currency)),
              lineAmount(tr('Total'), quoteMoney(quote.totalMinor, quote.currency), total: true),
              lineAmount(quote.depositFixedMinor == null ? '${tr('Deposit due')} (${quotePercentText(quote.depositBasisPoints)}%)' : tr('Deposit due'),
                quoteMoney(quote.depositMinor, quote.currency)),
              lineAmount(tr('Remaining after deposit'),
                quoteMoney(quote.remainingAfterDepositMinor, quote.currency)),
        if (photos.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text(tr('Attached Photos'), style: style(12, bold: true)),
          pw.SizedBox(height: 8),
          for (var start = 0; start < photos.length; start += 3) ...[
            pw.Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) pw.SizedBox(width: 8),
                pw.Expanded(child: start + i < photos.length
                    ? pw.SizedBox(height: 95, child: pw.Image(pw.MemoryImage(base64Decode(photos[start + i])), fit: pw.BoxFit.contain))
                    : pw.SizedBox(height: 95)),
              ],
            ]),
            pw.SizedBox(height: 8),
          ],
        ],
        // The tiny link annotation marks only the signature row and page.
        // Align it to the left edge of the actual Customer Signature rule.
        // Laravel independently uses the fixed PDF margin for stamp X, so
        // previously approved PDFs with a centered marker also work.
        // Keep marker and both lines together when paginating.
        pw.Container(child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
          pw.SizedBox(height: 65),
          pw.UrlLink(
            destination: 'https://sign2digital.invalid/signature-anchor-v1',
            child: pw.SizedBox(width: 1, height: 1),
          ),
          pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              for (final label in [tr('Customer Signature'), tr('Date')])
                pw.SizedBox(width: 138, child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Container(height: 2, color: grey),
                    pw.SizedBox(height: 6),
                    pw.Text(label, style: style(10, color: grey)),
                  ])),
            ],
          ),
        ])),
        pw.SizedBox(height: compact ? 5 : 20),
        pw.Text(tr('General Terms & Conditions'), style: style(15, bold: true)),
        pw.SizedBox(height: compact ? 4 : 12),
        pw.Text(quote.terms.trim().isEmpty ?
            tr('No terms and conditions have been provided.') : quote.terms,
            style: style(12, color: grey)),
        if (qrPayload != null) swissQrReservation(),
      ],
    ));
    if (raast != null) {
      final fields = QuotePaymentDetails.raastFields(raast)!;
      pdf.addPage(pw.Page(pageFormat:PdfPageFormat.a4, margin:const pw.EdgeInsets.all(38),
        build:(_)=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
          pw.Text('Raast payment details',style:style(18,bold:true)),
          pw.SizedBox(height:16),
          pw.Text('Merchant: ${fields['59']}',style:style(12)),
          pw.Text('Amount to enter: PKR ${(quote.depositMinor! / 100).toStringAsFixed(2)}',style:style(12)),
          pw.Text('Document: ${quote.quoteNumber}',style:style(12)),
          pw.SizedBox(height:12),
          pw.Text('Scan using your banking app, confirm the recipient, and enter the amount manually. This reusable QR does not contain the document amount or reference.',style:style(11)),
          pw.SizedBox(height:12),
          pw.Container(color:PdfColors.white,padding:const pw.EdgeInsets.all(20),
            child:pw.BarcodeWidget(barcode:pw.Barcode.qrCode(errorCorrectLevel:pw.BarcodeQRCorrectionLevel.medium),
              data:raast,width:156,height:156,drawText:false)),
        ])));
    }
    return pdf.save();
  }
}
