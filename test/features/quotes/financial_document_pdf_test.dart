import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/invoices/domain/invoice_record.dart';
import 'package:sign2digital/features/invoices/services/invoice_pdf_service.dart';
import 'package:sign2digital/features/quotes/domain/quote_review_models.dart';
import 'package:sign2digital/features/quotes/services/financial_document_pdf.dart';

void main() {
  testWidgets('Shared invoice template renders a real two-item QR invoice', (tester) async {
    final payment=QuotePaymentDetails(iban:'CH9300762011623852957',
      accountHolder:'Example Company',street:'Example Street',buildingNumber:'1',
      postalCode:'1200',city:'Geneva',debtor:{'name':'Example Client','street':'Sample Street',
      'buildingNumber':'25','postalCode':'1201','city':'Geneva','country':'CH'});
    final invoice=InvoiceRecord(id:'fixture',number:'INV-TEST',project:'',
      clientName:'Example Client',amount:14.05,date:DateTime(2026,12,10),
      dueDate:DateTime(2027,1,9),status:InvoiceStatus.draft,demoOnly:false,
      billingAddress:'Sample Street 25, 1201 Geneva, CH',payment:payment,
      vatBasisPoints:810,terms:'Payment is due within 30 days.',
      items:const [InvoiceLineItem(description:'First item',quantity:1,unitPriceMinor:1200),
        InvoiceLineItem(description:'Second item',quantity:1,unitPriceMinor:100)]);
    final bytes=await const Sign2DigitalInvoicePdfBuilder().build(invoice);
    expect(latin1.decode(bytes.take(8).toList()),'%PDF-1.4');
    expect(invoice.amountDueMinor,1405);
    expect(FinancialDocumentPdf.sectionSize,15);
    expect(FinancialDocumentPdf.points(FinancialDocumentPdf.sectionSize),11.25);
    expect(FinancialDocumentPdf.points(FinancialDocumentPdf.tableBodySize),9);
    final dir=Platform.environment['QR_TEST_OUTPUT_DIR'];
    if(dir!=null){
      File('$dir/flutter-invoice.pdf').writeAsBytesSync(bytes);
      File('$dir/flutter-invoice.txt').writeAsStringSync(payment.swissQrBillPayload(
        currency:'CHF',amountMinor:invoice.amountDueMinor,documentNumber:invoice.number)!);
    }
  });
}
