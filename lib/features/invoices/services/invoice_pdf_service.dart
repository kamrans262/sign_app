import 'dart:typed_data';

import '../../quotes/domain/quote_review_models.dart';
import '../domain/invoice_record.dart';
import '../../quotes/services/quote_pdf_locale.dart';
import '../../quotes/services/financial_document_pdf.dart';

/// Local preview only. The official issued invoice remains server-authoritative.
class Sign2DigitalInvoicePdfBuilder {
  const Sign2DigitalInvoicePdfBuilder();

  Future<Uint8List> build(InvoiceRecord invoice) async {
    final lang=QuotePdfLocale.selectedCode();
    String tr(String s)=>QuotePdfLocale.tr(s,lang);
    String money(int? amount)=>quoteMoney(amount,invoice.currency);
    String date(DateTime? d)=>d==null?tr('Not recorded'):QuotePdfLocale.date(d,lang);
    final payment=invoice.payment??(invoice.iban.trim().isNotEmpty?QuotePaymentDetails(iban:invoice.iban):null);
    final qr=invoice.demoOnly?null:payment?.swissQrBillPayload(
      currency:invoice.currency,amountMinor:invoice.amountDueMinor,documentNumber:invoice.number);
    return const FinancialDocumentPdf().build(FinancialPdfData(
      title:tr('Invoice'),number:invoice.number,
      client:[invoice.clientName,invoice.billingAddress,invoice.clientEmail,invoice.clientPhone],
      dates:[(tr('Date:'),date(invoice.date)),(tr('Due Date:'),date(invoice.dueDate))],
      metadata:[(tr('Project:'),invoice.project),(tr('Status:'),tr(invoice.status.label)),
        if(qr==null&&invoice.iban.trim().isNotEmpty)('IBAN:',invoice.iban)],
      items:invoice.items.isEmpty?[[tr('No itemized lines recorded'),'-','-','-']]:
        invoice.items.map((i)=>[i.description,'${i.quantity}',money(i.unitPriceMinor),money(i.totalMinor)]).toList(),
      totals:[(tr('Subtotal'),money(invoice.subtotalMinor),false),
        ('${tr('VAT')} (${quotePercentText(invoice.vatBasisPoints)}%)',money(invoice.vatMinor),false),
        (tr('Total'),invoice.formattedAmount,true),(tr('Deposit paid'),money(invoice.depositPaidMinor),false),
        if(invoice.receivedMinor!=0)(tr('Received via recorded payments'),money(invoice.receivedMinor),false),
        (tr('Amount due'),money(invoice.amountDueMinor),true)],
      photos:invoice.photos.where((p)=>!p.name.toLowerCase().endsWith('.pdf')).map((p)=>p.bytes).toList(),
      terms:invoice.terms,notes:invoice.notes,specialInstructions:invoice.specialInstructions,documentLogo:invoice.documentLogo,qrPayload:qr,
      signaturePng:invoice.customerSignaturePng,
      signatureDate:invoice.customerSignedAt==null?null:date(invoice.customerSignedAt),
      notice:invoice.demoOnly?'LOCAL DEMONSTRATION INVOICE - NOT A VERIFIED DELIVERY':'',
    ),lang);
  }
}
