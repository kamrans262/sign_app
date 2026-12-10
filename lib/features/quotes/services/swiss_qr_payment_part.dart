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
  final ref = rows[27]=='QRR' ? '${rows[28].substring(0,2)} ${group(rows[28].substring(2),5)}' : '';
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

