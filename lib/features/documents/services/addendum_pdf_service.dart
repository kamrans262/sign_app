import 'dart:typed_data';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../quotes/domain/quote_review_models.dart' show quoteMoney, parseQuoteMinorUnits;
import '../domain/addendum_draft.dart';
import '../domain/document_record.dart';
import '../../quotes/services/quote_pdf_locale.dart';

/// Produces a standalone *unsigned* addendum PDF; it never modifies, replaces,
/// or forges a signature on the referenced original.
class AddendumPdfService {
  const AddendumPdfService();

  Future<Uint8List> build(AddendumDraft draft, DocumentRecord original) async {
    final language = QuotePdfLocale.selectedCode();
    String tr(String english) => QuotePdfLocale.tr(english, language);
    if (!draft.isCreatedLocally || draft.validationIssues.isNotEmpty ||
        draft.linkedDocumentId != original.id) {
      throw const FormatException('A valid original and created addendum are required.');
    }
    final total = draft.totalMinor;
    final subtotal = draft.subtotalMinor;
    final vat = draft.vatMinor;
    if (total == null || subtotal == null || vat == null) {
      throw const FormatException('Addendum prices have not been verified.');
    }
    // Match the existing quotation font for accented French, German and
    // Italian labels. Keep the document unsigned and its source immutable.
    pw.Font? inter;
    try {
      inter = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Variable.ttf'));
    } catch (_) {
      // Preserve the existing PDF fallback if the font asset is unavailable.
    }
    final pdf = pw.Document(
      theme: inter == null ? null : pw.ThemeData.withFont(base: inter, bold: inter),
    );
    final primary = PdfColor.fromHex('#166282');
    final ink = PdfColor.fromHex('#122536');
    pw.Widget detail(String label, String value) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 5),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.SizedBox(width: 138,
          child: pw.Text(label, style: pw.TextStyle(
            fontWeight: pw.FontWeight.bold, color: ink))),
        pw.Expanded(child: pw.Text(value)),
      ]),
    );
    pdf.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(40),
      build: (_) => [
        pw.Text('Sign2Digital', style: pw.TextStyle(
          color: primary, fontSize: 20, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 24),
        pw.Text('${tr('Addendum').toUpperCase()} ${draft.number}', style: pw.TextStyle(
          fontSize: 21, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 12),
        pw.Text(tr('UNSIGNED - customer approval and signature not confirmed'),
          style: pw.TextStyle(fontSize: 10, color: primary)),
        pw.SizedBox(height: 22),
        detail(tr('Original document'), original.number),
        detail(tr('Original reference'), original.id),
        detail(tr('Addendum reference'), draft.id),
        detail(tr('Client'), original.customer),
        detail(tr('Job'), draft.linkedJobId ?? original.quote?.jobId ??
            original.project),
        if (draft.effectiveDate != null)
          detail(tr('Effective date'),
            '${draft.effectiveDate!.day}/${draft.effectiveDate!.month}/${draft.effectiveDate!.year}'),
        pw.SizedBox(height: 18),
        pw.Text(draft.title, style: pw.TextStyle(
          fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 12),
        pw.Text(tr('Change description'), style: pw.TextStyle(
          fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        pw.Text(draft.description),
        pw.SizedBox(height: 18),
        if (draft.items != null) ...[
          for (final item in draft.items!) ...[
            detail(tr('Description'), '${item.title}\n${item.description}'),
            detail(tr('Quantity'), item.quantity),
            detail(tr('Unit price'), quoteMoney(item.priceMinor, draft.currency)),
          ],
        ] else if (draft.hasPricedWork) ...[
          detail(tr('Additional work'), draft.additionalWork),
          detail(tr('Quantity'), draft.quantity),
          detail(tr('Unit price'), quoteMoney(
            parseQuoteMinorUnits(draft.unitPrice), 'CHF')),
        ],
        detail(tr('Additional work subtotal'), quoteMoney(subtotal, 'CHF')),
        detail('${tr('VAT')} (${(draft.vatBasisPoints / 100).toStringAsFixed(2)}%)',
          quoteMoney(vat, 'CHF')),
        pw.Divider(),
        detail(tr('Addendum total'), quoteMoney(total, 'CHF')),
        if (draft.photos.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text(tr('Attached Photos')),
          for (var start = 0; start < draft.photos.length; start += 3)
            pw.Padding(padding: const pw.EdgeInsets.only(top: 8), child: pw.Row(children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) pw.SizedBox(width: 8),
                pw.Expanded(child: start + i < draft.photos.length
                  ? pw.Image(pw.MemoryImage(base64Decode(draft.photos[start + i])), height: 85, fit: pw.BoxFit.contain)
                  : pw.SizedBox()),
              ],
            ])),
        ],
        pw.SizedBox(height: 40),
        pw.Text('${tr('Customer Signature')}: __________________________'),
        pw.SizedBox(height: 14),
        pw.Text('${tr('Date:')} __________________________'),
      ],
    ));
    return pdf.save();
  }
}
