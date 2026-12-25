import '../presentation/widgets/document_logo_control.dart';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'quote_pdf_locale.dart';
import 'swiss_qr_payment_part.dart';

/// A single presentation model for the financial document family. Amounts
/// and approval state belong to the calling domain model, not this renderer.
class FinancialPdfData {
  const FinancialPdfData({
    required this.title, required this.number, required this.client,
    required this.dates, required this.items, required this.totals,
    required this.terms, this.photos = const [], this.metadata = const [],
    this.notes = '', this.specialInstructions = '', this.notice = '', this.qrPayload, this.raastDetails,
    this.signaturePng, this.signatureDate, this.signatureAnchor = false,
    this.signatureLabel, this.documentLogo,
  });
  final String title, number, terms, notes, specialInstructions, notice;
  final List<String> client;
  final List<(String,String)> dates, metadata;
  final List<List<String>> items;
  final List<(String,String,bool)> totals;
  final List<Uint8List> photos;
  final String? qrPayload, documentLogo;
  final (String,String,String)? raastDetails;
  final Uint8List? signaturePng;
  final String? signatureDate;
  final bool signatureAnchor;
  final String? signatureLabel;
}

/// The quotation's typography, A4 margins, tables, totals, photos, signatures
/// and payment layout are defined here once. No financial or signing mutation.
class FinancialDocumentPdf {
  // Mirror the official customer-preview CSS tokens. Convert pixels to
  // physical PDF points at the standard 96px/72pt ratio.
  static const double titleSize=18, numberSize=12, billToSize=14,
    contactSize=12, sectionSize=15, bodySize=14, tableHeadingSize=12,
    tableBodySize=12, totalSize=12, captionSize=10, signatureDateSize=13;
  static double points(double cssPixels)=>cssPixels*.75;
  static final blue=PdfColor.fromHex('#166282');
  static final ink=PdfColor.fromHex('#122536');
  static final grey=PdfColor.fromHex('#667085');
  static final rule=PdfColor.fromHex('#E4EAF0');

  const FinancialDocumentPdf();

  Future<Uint8List> build(FinancialPdfData data, String language) async {
    String tr(String s)=>QuotePdfLocale.tr(s,language);
    pw.Font? inter;
    try { inter=pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Variable.ttf')); }
    catch (_) { /* Retain existing readable core-font fallback. */ }
    final pdf=pw.Document(version:PdfVersion.pdf_1_4,
      theme:pw.ThemeData.withFont(base:pw.Font.helvetica(),bold:pw.Font.helveticaBold(),
        fontFallback:inter==null?const <pw.Font>[]:<pw.Font>[inter]));
    pw.MemoryImage? logo;
    try {
      final bytes = decodeDocumentLogo(data.documentLogo);
      if (bytes != null) {
        logo = pw.MemoryImage(bytes);
      } else if (data.documentLogo == null) {
        final asset=await rootBundle.load('assets/header_logo.png');
        logo=pw.MemoryImage(asset.buffer.asUint8List(asset.offsetInBytes,asset.lengthInBytes));
      }
    } catch (_) { /* Brand text fallback. */ }
    pw.TextStyle style(double size,{bool bold=false,PdfColor? color}) =>
      pw.TextStyle(fontSize:points(size),color:color??ink,
        fontWeight:bold?pw.FontWeight.bold:pw.FontWeight.normal);
    final compact=data.qrPayload!=null || data.raastDetails!=null;
    pw.Widget heading(String title)=>pw.Text(title,style:style(sectionSize,bold:true));
    pw.Widget total((String,String,bool) entry)=>pw.Align(alignment:pw.Alignment.centerRight,
      child:pw.Container(color:entry.$3?blue:PdfColors.white,
        padding:pw.EdgeInsets.fromLTRB(9,compact?2:5,compact?4:9,compact?2:5),
        child:pw.Row(mainAxisSize:pw.MainAxisSize.min,children:[
          pw.SizedBox(width:125,child:pw.Text(entry.$1,textAlign:pw.TextAlign.right,
            style:style(entry.$3?totalSize:tableBodySize,bold:false,
              color:entry.$3?PdfColors.white:grey))),
          pw.SizedBox(width:100,child:pw.Text(entry.$2,textAlign:pw.TextAlign.right,
            style:style(entry.$3?totalSize:tableBodySize,bold:false,
              color:entry.$3?PdfColors.white:ink))),
        ])));
    pw.Widget signature()=>pw.Container(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      pw.SizedBox(height:compact?52:65,child:pw.Row(
        mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment:pw.CrossAxisAlignment.end,children:[
          pw.SizedBox(width:138,child:data.signaturePng==null?pw.SizedBox():
            pw.Image(pw.MemoryImage(data.signaturePng!),height:45,fit:pw.BoxFit.contain)),
          pw.SizedBox(width:138,child:pw.Text(data.signatureDate??'',style:style(signatureDateSize))),
        ])),
      if(data.signatureAnchor)pw.UrlLink(destination:'https://sign2digital.invalid/signature-anchor-v1',
        child:pw.SizedBox(width:1,height:1)),
      pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,children:[
        for(final label in [data.signatureLabel ?? tr('Customer Signature'),tr('Date')])
          pw.SizedBox(width:138,child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
            pw.Container(height:2,color:grey),pw.SizedBox(height:5),
            pw.Text(label,style:style(captionSize,color:grey)),
          ])),
      ]),
    ]));
    pdf.addPage(pw.MultiPage(pageFormat:PdfPageFormat.a4,margin:const pw.EdgeInsets.all(38),
      build:(_)=>[
        if(data.notice.isNotEmpty)pw.Container(padding:const pw.EdgeInsets.all(7),
          color:PdfColor.fromHex('#EEF2F5'),child:pw.Text(data.notice,style:style(captionSize,bold:true))),
        pw.Container(padding:pw.EdgeInsets.all(compact?10:20),
          decoration:pw.BoxDecoration(border:pw.Border.all(color:rule,width:.7),
            borderRadius:pw.BorderRadius.circular(10)),
          child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.stretch,children:[
            pw.Row(mainAxisAlignment:pw.MainAxisAlignment.spaceBetween,crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
              if(logo!=null)pw.Image(logo,width:132,height:43,fit:pw.BoxFit.contain)
              else pw.Text('Sign2Digital',style:style(titleSize,bold:true)),
              pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.end,children:[
                pw.Text(data.title,style:style(titleSize,bold:true)),
                pw.SizedBox(height:6),pw.Text(data.number,style:style(numberSize,color:grey)),
              ]),
            ]),
            pw.SizedBox(height:compact?6:20),
            pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
              pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
                pw.Text(tr('Bill To:'),style:style(billToSize,bold:true)),
                pw.SizedBox(height:compact?4:8),
                for(final value in data.client.where((v)=>v.trim().isNotEmpty))
                  pw.Padding(padding:pw.EdgeInsets.only(bottom:compact?2:5),
                    child:pw.Text(value,style:style(contactSize,color:grey))),
              ])),
              pw.SizedBox(width:12),
              pw.SizedBox(width:180,child:pw.Column(children:[
                for(final entry in data.dates) ...[
                  pw.Row(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
                    pw.SizedBox(width:87,child:pw.Text(entry.$1,textAlign:pw.TextAlign.right,style:style(contactSize,bold:true))),
                    pw.SizedBox(width:6),pw.Expanded(child:pw.Text(entry.$2,textAlign:pw.TextAlign.right,style:style(contactSize,color:grey))),
                  ]),
                  pw.SizedBox(height:compact?3:8),
                ],
              ])),
            ]),
            for(final entry in data.metadata.where((e)=>e.$2.trim().isNotEmpty))
              pw.Padding(padding:const pw.EdgeInsets.only(top:3),
                child:pw.Text('${entry.$1} ${entry.$2}',style:style(bodySize))),
          ])),
        pw.SizedBox(height:compact?5:12),
        if(data.items.isNotEmpty)pw.TableHelper.fromTextArray(headers:[tr('Description'),tr('Qty'),tr('Unit Price'),tr('Total')],
          data:data.items,headerDecoration:pw.BoxDecoration(color:blue),
          headerStyle:style(tableHeadingSize,color:PdfColors.white),
          cellStyle:style(tableBodySize),cellPadding:pw.EdgeInsets.all(compact?4:9),
          cellAlignments:{0:pw.Alignment.centerLeft,1:pw.Alignment.center,2:pw.Alignment.centerRight,3:pw.Alignment.centerRight},
          headerAlignments:{0:pw.Alignment.centerLeft,1:pw.Alignment.center,2:pw.Alignment.centerRight,3:pw.Alignment.centerRight},
          border:pw.TableBorder(horizontalInside:pw.BorderSide(color:rule,width:.6),
            verticalInside:pw.BorderSide(color:rule,width:.6)),
          columnWidths:{0:const pw.FlexColumnWidth(4),1:const pw.FlexColumnWidth(.888888889),
            2:const pw.FlexColumnWidth(2.222222222),3:const pw.FlexColumnWidth(2.222222222)}),
        pw.SizedBox(height:compact?4:12),
        for(final entry in data.totals)total(entry),
        signature(),
        if(data.photos.isNotEmpty)...[
          pw.SizedBox(height:compact?5:12),heading(tr('Attached Photos')),pw.SizedBox(height:5),
          for(var start=0;start<data.photos.length;start+=3)...[
            pw.Row(children:[
              for(var i=0;i<3;i++)...[
                if(i>0)pw.SizedBox(width:8),
                pw.Expanded(child:start+i<data.photos.length?
                  pw.SizedBox(height:compact?65:95,child:pw.Image(pw.MemoryImage(data.photos[start+i]),fit:pw.BoxFit.contain)):
                  pw.SizedBox(height:compact?65:95)),
              ],
            ]),pw.SizedBox(height:5),
          ],
        ],
        if(data.notes.trim().isNotEmpty)...[
          pw.SizedBox(height:5),heading(tr('Notes')),pw.SizedBox(height:4),
          pw.Text(data.notes,style:style(bodySize,color:ink)),
        ],
        if(data.qrPayload!=null)...[
          pw.SizedBox(height:5),
          pw.Container(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
            heading(tr('Payment Details')),pw.SizedBox(height:4),
            swissQrInlineDetails(data.qrPayload!,language),
          ])),
        ],
        if(data.raastDetails!=null)...[
          pw.SizedBox(height:5),heading('Raast payment details'),
          pw.Text('Merchant: ${data.raastDetails!.$2}',style:style(bodySize)),
          pw.Text('Amount to enter: ${data.raastDetails!.$3}',style:style(bodySize)),
          pw.Text('Scan using your banking app, confirm the recipient, and enter the amount manually. This reusable QR does not contain the document amount or reference.',style:style(bodySize)),
          pw.Container(color:PdfColors.white,padding:const pw.EdgeInsets.all(20),
            child:pw.BarcodeWidget(barcode:pw.Barcode.qrCode(errorCorrectLevel:pw.BarcodeQRCorrectionLevel.medium),
              data:data.raastDetails!.$1,width:156,height:156,drawText:false)),
        ],
        pw.SizedBox(height:compact?5:20),heading(tr('General Terms & Conditions')),pw.SizedBox(height:4),
        pw.Text(data.terms.trim().isEmpty?tr('No terms and conditions have been provided.'):data.terms,
          style:style(bodySize,color:ink)),
        if(data.specialInstructions.trim().isNotEmpty)...[
          pw.SizedBox(height:compact?5:20),heading(tr('Special Instructions')),pw.SizedBox(height:4),
          pw.Text(data.specialInstructions,style:style(bodySize,color:ink)),
        ],
      ]));
    return pdf.save();
  }
}
