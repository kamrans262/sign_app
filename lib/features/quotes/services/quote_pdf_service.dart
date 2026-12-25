import 'dart:convert';
import 'dart:typed_data';

import '../domain/quote_review_models.dart';
import 'quote_pdf_locale.dart';
import 'financial_document_pdf.dart';

class Sign2DigitalQuotePdfBuilder {
  const Sign2DigitalQuotePdfBuilder();

  Future<Uint8List> build(QuoteReviewDraft source) async {
    final quote=source.copy();
    final lang=QuotePdfLocale.selectedCode();
    String tr(String s)=>QuotePdfLocale.tr(s,lang);
    String money(int? amount)=>quoteMoney(amount,quote.currency);
    final qr=quote.isDemo?null:quote.payment?.swissQrBillPayload(
      currency:quote.currency,amountMinor:quote.depositMinor,documentNumber:quote.quoteNumber);
    final raast=quote.isDemo?null:quote.payment?.raastQrPayload(currency:quote.currency,amountMinor:quote.depositMinor);
    return const FinancialDocumentPdf().build(FinancialPdfData(
      title:tr('Quote'),number:quote.quoteNumber.isEmpty?tr('Unnumbered draft'):quote.quoteNumber,
      client:[quote.clientName,quote.billingAddress,quote.clientEmail,quote.clientPhone],
      dates:[(tr('Date:'),QuotePdfLocale.date(quote.date,lang)),
        (tr('Valid Until:'),QuotePdfLocale.date(quote.validUntil,lang))],
      items:quote.items.map((i)=>[quoteWorkItemDocumentText(i),i.quantity.isEmpty?'-':i.quantity,
        money(i.priceMinor),money(i.totalMinor)]).toList(),
      totals:[(tr('Subtotal'),money(quote.subtotalMinor),false),
        ('${tr('Tax')} (${quotePercentText(quote.vatBasisPoints)}%)',money(quote.vatMinor),false),
        (tr('Total'),money(quote.totalMinor),true),
        (quote.depositFixedMinor==null?'${tr('Deposit due')} (${quotePercentText(quote.depositBasisPoints)}%)':tr('Deposit due'),money(quote.depositMinor),false),
        (tr('Remaining after deposit'),money(quote.remainingAfterDepositMinor),false)],
      photos:quote.items.expand((i)=>i.photos).map(base64Decode).toList(),
      terms:quote.terms,specialInstructions:quote.specialInstructions,documentLogo:quote.documentLogo,qrPayload:qr,
      raastDetails:raast==null?null:(raast,QuotePaymentDetails.raastFields(raast)!['59']!,money(quote.depositMinor)),
      signatureAnchor:true,
      signatureLabel:quote.isDemo ? tr('Customer Signature') : tr('Business Signature'),
      notice:[if(quote.isDemo)'FIGMA DEMONSTRATION - NOT A LIVE CUSTOMER QUOTE',
        if(!quote.allItemPricesValid)tr('Pricing incomplete - unresolved work item prices.')].join('\n'),
    ),lang);
  }
}
