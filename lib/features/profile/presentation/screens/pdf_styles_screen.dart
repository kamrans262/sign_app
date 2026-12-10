import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_outlined_button.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_shadow_panel.dart';
import '../../data/document_preferences_repository.dart';

class PdfStylesScreen extends StatefulWidget {
  const PdfStylesScreen({super.key, this.repository = DocumentPreferencesRepository.shared});
  final DocumentPreferencesRepository repository;
  @override
  State<PdfStylesScreen> createState() => _PdfStylesScreenState();
}
class _PdfStylesScreenState extends State<PdfStylesScreen> {
  static const _styles = <(String,String,String,Color)>[
    ('default','Default','Original Sign2Digital layout',Color(0xFF166282)),
    ('modern','Modern','Navy header, structured table and highlighted totals',Color(0xFF1D467C)),
    ('minimal','Minimal','Clean lines, soft green accents and airy layout',Color(0xFF15645B)),
    ('executive','Executive','Charcoal table, gold accents and refined headings',Color(0xFF815D28)),
  ];
  final _company = ActiveCompanySession.companyId;
  String _selected = 'default', _saved = 'default';
  bool _loading = true, _failed = false, _saving = false;
  bool get _active => mounted && _company != null && _company == ActiveCompanySession.companyId;
  bool get _canSave => _active && ActiveCompanySession.isOwner;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading=true; _failed=false; });
    try {
      final prefs = await widget.repository.load();
      if (!_active) return;
      setState(() { _selected=prefs.pdfStyle; _saved=prefs.pdfStyle; });
    } catch (_) { if(mounted)setState(()=>_failed=true); }
    finally { if(mounted)setState(()=>_loading=false); }
  }

  Future<void> _save() async {
    if (!_canSave || _saving || _selected==_saved) return;
    setState(()=>_saving=true);
    try {
      final prefs=await widget.repository.update({'pdf_style':_selected});
      if(!mounted || !_active)return;
      setState(() { _selected=prefs.pdfStyle; _saved=prefs.pdfStyle; });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content:Text(AppStrings.of(context).tr('PDF style saved.'))));
    } catch (_) {
      if(mounted && _active) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:Text(AppStrings.of(context).tr('Unable to save PDF style.'))));
      }
    } finally { if(mounted)setState(()=>_saving=false); }
  }

  void _preview((String,String,String,Color) style) {
    if(!_active)return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>
      _PdfStylePreview(repository:widget.repository,style:style.$1,title:style.$2)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor:AppColors.white,
    body:SafeArea(child:Column(children:[
      Sign2DigitalHeader(translateTitle:true,title:'PDF Styles',onBack:()=>Navigator.of(context).maybePop()),
      Expanded(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:720),
        child:ListView(padding:const EdgeInsets.all(20),children:[
          if(_loading)const Center(child:CircularProgressIndicator())
          else if(_failed || !_active)TextButton(onPressed:_load,child:const LocalizedUiText('Tap to retry.'))
          else ...[
            const LocalizedUiText('Choose a style for new quotations and invoices. Existing issued PDFs stay unchanged.',
              style:TextStyle(fontFamily:'Inter',fontSize:14,color:AppColors.secondaryText)),
            const SizedBox(height:20),
            for(final style in _styles)...[
              Sign2DigitalQuoteShadowPanel(child:Padding(padding:const EdgeInsets.all(14),
                child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                  InkWell(key:Key('pdf-style-${style.$1}'),
                    onTap:!_canSave||_saving?null:()=>setState(()=>_selected=style.$1),
                    child:Row(children:[
                      SizedBox(width:64,height:88,child:DecoratedBox(
                        decoration:BoxDecoration(color:Colors.white,border:Border.all(color:AppColors.lightBorder),borderRadius:BorderRadius.circular(5)),
                        child:Padding(padding:const EdgeInsets.all(7),child:Column(
                          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                          Container(height:style.$1=='minimal'?2:5,color:style.$4),
                          const SizedBox(height:6),
                          Container(height:3,width:30,color:AppColors.dark),
                          const SizedBox(height:4),
                          Container(height:2,color:AppColors.lightBorder),
                          const SizedBox(height:6),
                          Container(height:7,color:style.$4),
                          for(var i=0;i<3;i++)...[
                            const SizedBox(height:3),Container(height:2,color:AppColors.lightBorder),
                          ],
                          const Spacer(),
                          Align(alignment:Alignment.centerRight,child:Container(width:24,height:7,color:style.$4)),
                        ])))),
                      const SizedBox(width:14),
                      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                        LocalizedUiText(style.$2,style:const TextStyle(fontFamily:'Inter',fontSize:16,fontWeight:FontWeight.w600,color:AppColors.dark)),
                        const SizedBox(height:5),
                        LocalizedUiText(style.$3,style:const TextStyle(fontFamily:'Inter',fontSize:12,color:AppColors.secondaryText)),
                      ])),
                      Icon(_selected==style.$1?Icons.radio_button_checked:Icons.radio_button_unchecked,
                        color:_selected==style.$1?AppColors.primary:AppColors.placeholder),
                    ])),
                  const SizedBox(height:12),
                  Sign2DigitalOutlinedButton(label:'Preview',primaryOutline:true,
                    onPressed:()=>_preview(style)),
                ]))),
              const SizedBox(height:16),
            ],
            if(!_canSave)const LocalizedUiText('Only the company owner can change the PDF style.'),
            Sign2DigitalPrimaryButton(label:'Save Changes',loading:_saving,
              enabled:_canSave&&!_saving&&_selected!=_saved,onPressed:_save),
          ],
        ])))),
    ])));
}

class _PdfStylePreview extends StatefulWidget {
  const _PdfStylePreview({required this.repository,required this.style,required this.title});
  final DocumentPreferencesRepository repository;
  final String style,title;
  @override
  State<_PdfStylePreview> createState()=>_PdfStylePreviewState();
}
class _PdfStylePreviewState extends State<_PdfStylePreview> {
  String _kind='invoice';
  late Future<Uint8List> _bytes;
  @override
  void initState(){super.initState();_load();}
  void _load(){_bytes=widget.repository.pdfStylePreview(widget.style,_kind);}
  @override
  Widget build(BuildContext context)=>Scaffold(backgroundColor:AppColors.white,
    body:SafeArea(child:Column(children:[
      Sign2DigitalHeader(translateTitle:true,title:widget.title,onBack:()=>Navigator.of(context).maybePop()),
      Padding(padding:const EdgeInsets.symmetric(horizontal:20),child:Row(children:[
        for(final kind in ['quote','invoice'])...[
          if(kind=='invoice')const SizedBox(width:10),
          Expanded(child:kind==_kind?Sign2DigitalPrimaryButton(label:kind=='quote'?'Quote':'Invoice',onPressed:(){}):
            Sign2DigitalOutlinedButton(label:kind=='quote'?'Quote':'Invoice',primaryOutline:true,onPressed:(){
              setState((){_kind=kind;_load();});
            })),
        ],
      ])),
      const SizedBox(height:12),
      Expanded(child:FutureBuilder<Uint8List>(future:_bytes,builder:(context,snapshot){
        if(snapshot.connectionState!=ConnectionState.done)return const Center(child:CircularProgressIndicator());
        if(snapshot.hasError||!snapshot.hasData) {
          return Center(child:TextButton(onPressed:()=>setState(_load),
            child:const LocalizedUiText('Tap to retry.')));
        }
        final bytes=snapshot.data!;
        return PdfPreview(key:ValueKey(_kind),build:(_)=>bytes,initialPageFormat:PdfPageFormat.a4,
          allowPrinting:false,allowSharing:false,canChangePageFormat:false,canChangeOrientation:false,canDebug:false);
      })),
    ])));
}
