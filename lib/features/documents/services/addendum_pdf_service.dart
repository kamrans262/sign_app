import 'dart:typed_data';
import 'dart:convert';

import '../../quotes/domain/quote_review_models.dart' show quoteMoney, parseQuoteMinorUnits, quotePercentText;
import '../domain/addendum_draft.dart';
import '../domain/document_record.dart';
import '../../quotes/services/quote_pdf_locale.dart';
import '../../quotes/services/financial_document_pdf.dart';

/// Unsigned preview; never mutates the source signed quotation.
class AddendumPdfService {
  const AddendumPdfService();
  Future<Uint8List> build(AddendumDraft draft, DocumentRecord original) async {
    final lang=QuotePdfLocale.selectedCode();
    String tr(String s)=>QuotePdfLocale.tr(s,lang);
    if(!draft.isCreatedLocally||draft.validationIssues.isNotEmpty||draft.linkedDocumentId!=original.id)
      throw const FormatException('A valid original and created addendum are required.');
    final total=draft.totalMinor,subtotal=draft.subtotalMinor,vat=draft.vatMinor;
    if(total==null||subtotal==null||vat==null)throw const FormatException('Addendum prices have not been verified.');
    String money(int? n)=>quoteMoney(n,draft.currency);
    final qty=int.tryParse(draft.quantity.trim());
    final unit=parseQuoteMinorUnits(draft.unitPrice);
    return const FinancialDocumentPdf().build(FinancialPdfData(
      title:tr('Addendum'),number:draft.number,client:[original.customer,original.quote?.billingAddress??''],
      dates:[if(draft.effectiveDate!=null)(tr('Effective date'),QuotePdfLocale.date(draft.effectiveDate,lang))],
      metadata:[(tr('Original document'),original.number),(tr('Original reference'),original.id),
        (tr('Addendum reference'),draft.id),(tr('Job'),draft.linkedJobId??original.quote?.jobId??original.project)],
      items:draft.items!=null?draft.items!.map((i)=>['${i.title}\n${i.description}',i.quantity,money(i.priceMinor),money(i.totalMinor)]).toList():
        draft.hasPricedWork?[[draft.additionalWork,draft.quantity,money(unit),money(qty==null||unit==null?null:qty*unit)]]:const <List<String>>[],
      totals:[(tr('Additional work subtotal'),money(subtotal),false),
        ('${tr('VAT')} (${quotePercentText(draft.vatBasisPoints)}%)',money(vat),false),
        (tr('Addendum total'),money(total),true)],
      photos:draft.photos.map(base64Decode).toList(),
      notes:'${draft.title}\n${draft.description}',
      terms:tr('The original signed quote remains unchanged. This separate addendum is not accepted until signed by the customer.'),
      notice:tr('UNSIGNED - customer approval and signature not confirmed'),
    ),lang);
  }
}
