import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Full-page overlay. The 210 x 105 mm payment strip stays at the lower
/// edge of A4; callers reserve 115 mm including the payment section heading.
pw.Widget swissQrPaymentOverlay(String payload, String language) {
  final rows = payload.split('\n');
  final labels = const <String,List<String>>{
    'en':['Receipt','Payment part','Account / Payable to','Reference','Additional information','Payable by (name/address)','Currency','Amount','Acceptance point','Separate before paying in'],
    'fr':['Récépissé','Section paiement','Compte / Payable à','Référence','Informations supplémentaires','Payable par (nom/adresse)','Monnaie','Montant','Point de dépôt','A détacher avant le versement'],
    'de':['Empfangsschein','Zahlteil','Konto / Zahlbar an','Referenz','Zusätzliche Informationen','Zahlbar durch (Name/Adresse)','Währung','Betrag','Annahmestelle','Vor der Einzahlung abzutrennen'],
    'it':['Ricevuta','Sezione pagamento','Conto / Pagabile a','Riferimento','Informazioni supplementari','Pagabile da (nome/indirizzo)','Valuta','Importo','Punto di accettazione','Da staccare prima del versamento'],
  };
  final l = labels[language] ?? labels['en']!;
  final mm = PdfPageFormat.mm;
  final normal = pw.Font.helvetica(), bold = pw.Font.helveticaBold();
  pw.TextStyle style(double size, {bool heading=false}) => pw.TextStyle(
    font: heading ? bold : normal, fontSize: size, color: PdfColors.black);
  String group(String s,int size) => [
    for (var i=0;i<s.length;i+=size) s.substring(i, i+size>s.length?s.length:i+size)
  ].join(' ');
  final account = [group(rows[3],4),rows[5],'${rows[6]} ${rows[7]}'.trim(),
    '${rows[8]} ${rows[9]}${rows[10]=='CH'?'':', ${rows[10]}'}'].join('\n');
  final receiptAccount = [group(rows[3],4),rows[5],
    '${rows[8]} ${rows[9]}${rows[10]=='CH'?'':', ${rows[10]}'}'].join('\n');
  final receiptPayer = rows[20]=='S' ? [rows[21],
    '${rows[24]} ${rows[25]}${rows[26]=='CH'?'':', ${rows[26]}'}'].join('\n') : '';
  final payerValue = rows[20]=='S' ? [rows[21],'${rows[22]} ${rows[23]}'.trim(),
    '${rows[24]} ${rows[25]}${rows[26]=='CH'?'':', ${rows[26]}'}'].join('\n') : '';
  final payerLabel = const {'en':'Payable by','fr':'Payable par','de':'Zahlbar durch','it':'Pagabile da'}[language] ?? 'Payable by';
  final ref = rows[27]=='QRR' ? '${rows[28].substring(0,2)} ${group(rows[28].substring(2),5)}' : rows[27]=='SCOR' ? group(rows[28],4) : '';
  final amountParts = rows[18].split('.');
  final digits=amountParts[0];
  final formatted = [for (var i=0;i<digits.length;i++) 
    '${i>0 && (digits.length-i)%3==0?' ':''}${digits[i]}'].join()+'.'+amountParts[1];
  pw.Widget at(double x,double y,double w,pw.Widget child) => pw.Positioned(
    left:x*mm, top:y*mm, child:pw.SizedBox(width:w*mm,child:child));
  pw.Widget text(String value,double size,{bool heading=false}) =>
    pw.Text(value,style:style(size,heading:heading));
  pw.Widget field(String label,String value,double size) => pw.Column(
    crossAxisAlignment:pw.CrossAxisAlignment.start, children:[
      text(label,size < 8 ? 6 : size-2,heading:true),text(value,size),pw.SizedBox(height:1*mm),
    ]);
  pw.Widget line(double width,double height) =>
    pw.Container(width:width*mm,height:height*mm,color:PdfColors.black);
  pw.Widget blank(double w,double h) => pw.SizedBox(width:w*mm,height:h*mm,
    child:pw.Stack(children:[
      for(final x in [0.0,w-3]) for(final y in [0.0,h-3])
        pw.Positioned(left:x*mm,top:(y==0?0:h-.265)*mm,child:line(3,.265)),
      for(final x in [0.0,w-3]) for(final y in [0.0,h-3])
        pw.Positioned(left:(x==0?0:w-.265)*mm,top:y*mm,child:line(.265,3)),
    ]));
  pw.Widget payer(double size,double w,double h) => pw.Column(
    crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
      text(l[5],size < 8 ? 6 : size-2,heading:true),pw.SizedBox(height:1*mm),blank(w,h),
    ]);
  const top=192.0;
  final heading = const {'en':'Payment Details','fr':'Détails du paiement',
    'de':'Zahlungsdetails','it':'Dettagli di pagamento'}[language] ?? 'Payment Details';
  return pw.FullPage(ignoreMargins:true,
    child:pw.SizedBox(width:210*mm,height:297*mm,child:pw.Stack(children:[
      at(13.4,182,183,text(heading,10,heading:true)),
      at(5,top-5,52,text(l[9],6)),
      at(67,top-5,138,text(l[9],8)),
      pw.Positioned(left:0,top:top*mm,child:line(210,.2)),
      pw.Positioned(left:62*mm,top:top*mm,child:line(.2,105)),
      at(5,top+5,52,text(l[0],11,heading:true)),
      at(67,top+5,51,text(l[1],11,heading:true)),
      at(5,top+13,52,pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        field(l[2],receiptAccount,7),
        if(ref.isNotEmpty)field(l[3],ref,7),
        if(receiptPayer.isNotEmpty)field(payerLabel,receiptPayer,7) else payer(8,52,20),
      ])),
      at(5,top+68,20,field(l[6],rows[19],8)),
      at(22,top+68,35,field(l[7],formatted,8)),
      at(5,top+83,52,pw.Align(alignment:pw.Alignment.centerRight,child:text(l[8],6,heading:true))),
      at(67,top+17,46,pw.SizedBox(width:46*mm,height:46*mm,
        child:pw.Stack(alignment:pw.Alignment.center,children:[
          pw.BarcodeWidget(barcode:pw.Barcode.qrCode(errorCorrectLevel:pw.BarcodeQRCorrectionLevel.medium),
            data:payload,width:46*mm,height:46*mm,drawText:false),
          pw.Container(width:7*mm,height:7*mm,color:PdfColors.white,
            alignment:pw.Alignment.center,child:pw.Container(width:6*mm,height:6*mm,
              color:PdfColors.black,alignment:pw.Alignment.center,
              child:pw.Stack(alignment:pw.Alignment.center,children:[
                pw.Container(width:4.2*mm,height:1.4*mm,color:PdfColors.white),
                pw.Container(width:1.4*mm,height:4.2*mm,color:PdfColors.white),
              ]))),
        ]))),
      at(67,top+68,20,field(l[6],rows[19],10)),
      at(80,top+68,33,field(l[7],formatted,10)),
      at(118,top+5,87,pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
        field(l[2],account,10),
        if(ref.isNotEmpty)field(l[3],ref,10),
        if(rows[29].isNotEmpty)field(l[4],rows[29],10),
        if(payerValue.isNotEmpty)field(payerLabel,payerValue,10) else payer(10,65,25),
      ])),
    ])));
}

/// Reserve the bottom strip in the document flow; if it cannot fit, MultiPage
/// moves it intact to the next page. Foreground paints it only on that page.
pw.Widget swissQrReservation() => pw.SizedBox(height:115*PdfPageFormat.mm-38);


/// Electronic payment presentation in normal document flow. A standalone
/// paper QR-bill uses the bank-format layout instead.
pw.Widget swissQrInlineDetails(String payload,String language) {
  final r=payload.split('\n');
  final l=const <String,List<String>>{
    'en':['Receipt','Payment part','Account / Payable to','Reference','Additional information','Payable by','Payable by (name/address)','Currency','Amount','Acceptance point'],
    'fr':['Récépissé','Section paiement','Compte / Payable à','Référence','Informations supplémentaires','Payable par','Payable par (nom/adresse)','Monnaie','Montant','Point de dépôt'],
    'de':['Empfangsschein','Zahlteil','Konto / Zahlbar an','Referenz','Zusätzliche Informationen','Zahlbar durch','Zahlbar durch (Name/Adresse)','Währung','Betrag','Annahmestelle'],
    'it':['Ricevuta','Sezione pagamento','Conto / Pagabile a','Riferimento','Informazioni supplementari','Pagabile da','Pagabile da (nome/indirizzo)','Valuta','Importo','Punto di accettazione'],
  }[language]??const ['Receipt','Payment part','Account / Payable to','Reference','Additional information','Payable by','Payable by (name/address)','Currency','Amount','Acceptance point'];
  final mm=PdfPageFormat.mm;
  String group(String s,int n)=>[for(var i=0;i<s.length;i+=n)s.substring(i,i+n>s.length?s.length:i+n)].join(' ');
  final account=group(r[3],4);
  final city='${r[8]} ${r[9]}${r[10]=='CH'?'':', ${r[10]}'}';
  final debtorCity='${r[24]} ${r[25]}${r[26]=='CH'?'':', ${r[26]}'}';
  final hasDebtor=r[20]=='S';
  final ref=r[27]=='QRR'?'${r[28].substring(0,2)} ${group(r[28].substring(2),5)}':r[27]=='SCOR'?group(r[28],4):'';
  pw.Widget text(String s,double size,{bool bold=false})=>pw.Text(s,style:pw.TextStyle(
    font: bold?pw.Font.helveticaBold():pw.Font.helvetica(),fontSize:size*.75,color:PdfColors.black));
  pw.Widget field(String label,String value,{bool receipt=false})=>pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
    text(label,receipt?8.5:10.2,bold:true),if(value.isNotEmpty)text(value,receipt?10:12)
    else pw.Container(height:30,decoration:pw.BoxDecoration(border:pw.Border.all(width:.5))),
    pw.SizedBox(height:3),
  ]);
  pw.Widget money()=>pw.Row(children:[
    pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[text(l[7],10.2,bold:true),text(r[19],12)])),
    pw.Expanded(child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[text(l[8],10.2,bold:true),text(r[18],12)])),
  ]);
  pw.Widget code()=>pw.Container(color:PdfColors.white,padding:pw.EdgeInsets.all(5*mm),child:
    pw.SizedBox(width:46*mm,height:46*mm,child:pw.Stack(alignment:pw.Alignment.center,children:[
      pw.BarcodeWidget(barcode:pw.Barcode.qrCode(errorCorrectLevel:pw.BarcodeQRCorrectionLevel.medium),
        data:payload,width:46*mm,height:46*mm,drawText:false),
      pw.Container(width:7*mm,height:7*mm,color:PdfColors.white,alignment:pw.Alignment.center,
        child:pw.Container(width:6*mm,height:6*mm,color:PdfColors.black,alignment:pw.Alignment.center,
          child:pw.Stack(alignment:pw.Alignment.center,children:[
            pw.Container(width:4.2*mm,height:1.4*mm,color:PdfColors.white),
            pw.Container(width:1.4*mm,height:4.2*mm,color:PdfColors.white),
          ]))),
    ])));
  return pw.Container(decoration:pw.BoxDecoration(border:pw.Border.all(width:.5)),
    child:pw.Table(columnWidths:{0:const pw.FlexColumnWidth(29.524),1:pw.FixedColumnWidth(59*mm),2:const pw.FlexColumnWidth(40)},
      children:[
        pw.TableRow(children:[
          pw.Padding(padding:const pw.EdgeInsets.all(8),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
            text(l[0],15,bold:true),pw.SizedBox(height:5),field(l[2],[account,r[5],city].join('\n'),receipt:true),
            if(ref.isNotEmpty)field(l[3],ref,receipt:true),field(hasDebtor?l[5]:l[6],hasDebtor?[r[21],debtorCity].join('\n'):'',receipt:true),
          ])),
          pw.Padding(padding:const pw.EdgeInsets.only(left:5,top:8),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[text(l[1],15,bold:true),code()])),
          pw.Padding(padding:const pw.EdgeInsets.all(8),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[
            field(l[2],[account,r[5],'${r[6]} ${r[7]}'.trim(),city].join('\n')),
            if(ref.isNotEmpty)field(l[3],ref),if(r[29].isNotEmpty)field(l[4],r[29]),
            field(hasDebtor?l[5]:l[6],hasDebtor?[r[21],'${r[22]} ${r[23]}'.trim(),debtorCity].join('\n'):''),
          ])),
        ]),
        pw.TableRow(children:[
          pw.Padding(padding:const pw.EdgeInsets.all(8),child:money()),
          pw.Padding(padding:const pw.EdgeInsets.all(8),child:money()),pw.SizedBox(),
        ]),
        pw.TableRow(children:[pw.Padding(padding:const pw.EdgeInsets.only(right:8,bottom:5),
          child:pw.Align(alignment:pw.Alignment.centerRight,child:text(l[9],9,bold:true))),pw.SizedBox(),pw.SizedBox()]),
      ]));
}
