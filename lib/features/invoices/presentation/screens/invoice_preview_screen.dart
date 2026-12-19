import 'dart:typed_data';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import 'package:printing/printing.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_bottom_navigation_bar.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_pdf_preview.dart';
import '../../../../core/widgets/sign2digital_outlined_button.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../expenses/presentation/widgets/sign2digital_expense_upload_tile.dart';
import '../../../jobs/data/local_job_photo_source.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_preview.dart';
import '../../../quotes/domain/quote_review_models.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../quotes/presentation/widgets/sign2digital_financial_document_sections.dart';
import '../../domain/invoice_record.dart';
import '../../data/remote_invoice_repository.dart';
import '../../services/invoice_pdf_service.dart';

QuoteReviewDraft invoicePreviewDocument(InvoiceRecord record, {bool includePhotos = true}) {
    return QuoteReviewDraft(
      id: record.id,
      jobId: record.jobId,
      clientName: record.clientName,
      quoteNumber: record.number,
      date: record.date,
      validUntil: record.dueDate,
      currency: record.currency,
      vatBasisPoints: record.vatBasisPoints,
      billingAddress: record.billingAddress,
      clientEmail: record.clientEmail,
      clientPhone: record.clientPhone,
      terms: record.terms, specialInstructions: record.specialInstructions,
      logoMode: record.logoMode, documentLogo: record.documentLogo,
      payment: record.payment ??
          (record.iban.trim().isNotEmpty
              ? QuotePaymentDetails(iban: record.iban)
              : null),
      isDemo: record.demoOnly,
      items: [
        for (var i = 0; i < record.items.length; i++)
          QuoteReviewWorkItem(
            id: 'invoice-line-$i',
            title: record.items[i].description.split('\n').first,
            description: record.items[i].description.split('\n').skip(1).join('\n'),
            photos: i == 0 && includePhotos ? [for (final photo in record.photos) if (!photo.name.toLowerCase().endsWith('.pdf')) base64Encode(photo.bytes)] : null,
            quantity: record.items[i].quantity.toString(),
            unitPrice: record.items[i].unitPriceMinor == null
                ? '' : (record.items[i].unitPriceMinor! / 100)
                    .toStringAsFixed(2),
          ),
      ],
    );
  }

/// Reuse the current quote signature display style for fresh invoice evidence.
Widget invoiceCustomerSignature(BuildContext context, InvoiceRecord record) {
  final signed = record.customerSignedAt;
  if (signed == null) return const SizedBox.shrink();
  final time = signed.toUtc();
  final date = '${time.day.toString().padLeft(2, '0')}/'
      '${time.month.toString().padLeft(2, '0')}/${time.year}';
  final ink = record.customerSignaturePng;
  return Column(
    key: const Key('invoice-customer-signature'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const LocalizedUiText('Customer Signature', style: TextStyle(fontFamily: 'Inter',fontSize: 16,fontWeight: FontWeight.w600,color: AppColors.dark)),
      const SizedBox(height: 10),
      if (ink != null) Image.memory(ink, width: 185, height: 65, fit: BoxFit.contain, alignment: Alignment.centerLeft),
      const SizedBox(height: 8),
      Text('${AppStrings.of(context).tr('Date')}: $date',style: const TextStyle(fontFamily: 'Inter',fontSize: 13,color: AppColors.dark)),
    ],
  );
}

typedef InvoicePreviewPdfAction = Future<void> Function(
    InvoiceRecord invoice, Uint8List pdf);

/// Uses Quote Preview's actual billing, item, payment and terms widgets.
class InvoicePreviewScreen extends StatefulWidget {
  const InvoicePreviewScreen({
    super.key,
    required this.invoice,
    required this.repository,
    this.selectedNavigationIndex = 4,
    this.onNavigationSelected,
    this.photoSource,
    this.onShare,
    this.onDownload,
    this.creationPreview = false,
    this.hasUnsavedChanges = false,
  });

  final InvoiceRecord invoice;
  final InvoiceRepository repository;
  final int selectedNavigationIndex;
  final ValueChanged<int>? onNavigationSelected;
  final JobPhotoSource? photoSource;
  final InvoicePreviewPdfAction? onShare, onDownload;
  final bool creationPreview;
  /// A creation/edit snapshot may have a server ID but not yet be persisted.
  final bool hasUnsavedChanges;

  @override
  State<InvoicePreviewScreen> createState() => _InvoicePreviewScreenState();
}

class _InvoicePreviewScreenState extends State<InvoicePreviewScreen> {
  late InvoiceRecord _record;
  bool _busy = false;


  @override
  void initState() {
    super.initState();
    _record = widget.invoice;

  }

  @override
  void didUpdateWidget(covariant InvoicePreviewScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.invoice != oldWidget.invoice || widget.repository != oldWidget.repository ||
        widget.hasUnsavedChanges != oldWidget.hasUnsavedChanges) {
      _record = widget.invoice;
      _serverPdf = null;
      _pdfKey = null;
    }
  }

  String get _filename =>
      'Sign2Digital_Invoice_${_record.number.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf';

  bool get _live => !_record.demoOnly && widget.repository is RemoteInvoiceRepository;
  bool get _useServerPdf => _live && !widget.hasUnsavedChanges &&
      RegExp(r'^invoice-[1-9]\d*$').hasMatch(_record.id);

  Future<Uint8List>? _serverPdf;
  String? _pdfKey;
  Future<Uint8List> _previewBytes(){
    final key='${_record.id}:${_record.lockVersion}:${_record.customerSigned}';
    if(_pdfKey!=key || _serverPdf==null){
      _pdfKey=key;
      _serverPdf=(widget.repository as RemoteInvoiceRepository).previewPdf(_record);
    }
    return _serverPdf!;
  }

  void _retryPreview() => setState(() { _serverPdf = null; _pdfKey = null; });

  Widget _officialPreview() => FutureBuilder<Uint8List>(
    future: _previewBytes(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
        return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const LocalizedUiText('Could not open invoice preview.',
            style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.dark)),
          const SizedBox(height: 12),
          TextButton(onPressed: _retryPreview, child: const LocalizedUiText('Retry')),
        ]));
      }
      final bytes = snapshot.data!;
      return Sign2DigitalPdfPreview(
        key: ValueKey('invoice-server-pdf-${_record.id}-${_record.lockVersion}-${_record.customerSigned}'),
        bytes: bytes, onRetry: _retryPreview,
      );
    },
  );

  QuoteReviewDraft get _document => invoicePreviewDocument(_record, includePhotos: widget.creationPreview && !_useServerPdf);

  void _notice(String text) {
    if (!mounted) { return; }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: LocalizedUiText(text)));
  }

  Future<void> _addPhoto({BuildContext? sheetContext}) async {
    if (_busy) { return; }
    final source = widget.photoSource ?? DeviceJobPhotoSource();
    final selection = await showSign2DigitalBottomSheet<String>(
      context: sheetContext ?? context,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: LocalizedUiText('Add Invoice Photo')),
          ListTile(
            key: const Key('invoice-preview-gallery'),
            leading: const Icon(Icons.photo_library_outlined),
            title: const LocalizedUiText('Choose from gallery'),
            onTap: () => Navigator.pop(sheet, 'gallery')),
          ListTile(
            key: const Key('invoice-preview-camera'),
            leading: const Icon(Icons.camera_alt_outlined),
            title: const LocalizedUiText('Take a photo'),
            onTap: () => Navigator.pop(sheet, 'camera')),
        ]),
      ),
    );
    if (selection == null || !mounted) { return; }
    setState(() => _busy = true);
    try {
      final selected = selection == 'gallery'
          ? await source.upload()
          : [?await source.camera()];
      final next = [..._record.photos];
      final keys = next.map((photo) => photo.sourceKey).toSet();
      for (final photo in selected) {
        DeviceJobPhotoSource.validate(photo.name, photo.bytes);
        if (keys.add(photo.sourceKey)) { next.add(photo); }
      }
      if (next.length == _record.photos.length) { return; }
      final saved = await widget.repository.updateAttachments(_record.id, next);
      if (!mounted) { return; }
      setState(() { _record = saved; _serverPdf = null; _pdfKey = null; });
    } catch (_) {
      _notice('Photo could not be saved. Try again or check permissions.');
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  Future<void> _removePhoto(int index) async {
    if (_busy) { return; }
    setState(() => _busy = true);
    try {
      final next = [..._record.photos]..removeAt(index);
      final saved = await widget.repository.updateAttachments(_record.id, next);
      if (mounted) { setState(() { _record = saved; _serverPdf = null; _pdfKey = null; }); }
    } catch (_) {
      _notice('Could not remove the photo.');
    } finally {
      if (mounted) { setState(() => _busy = false); }
    }
  }

  bool get _editableAttachments =>
      !widget.creationPreview && (_record.demoOnly || _record.lifecycleStatus=='draft');

  Widget _photos({BuildContext? sheetContext, VoidCallback? onChanged}) => LayoutBuilder(
    builder: (context, bounds) => GridView.builder(
      key: const Key('invoice-preview-photo-grid'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 15,
        crossAxisSpacing: 15,
        mainAxisExtent: 120,
      ),
      itemCount: _record.photos.length + (_editableAttachments ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _record.photos.length) {
          return Sign2DigitalExpenseUploadTile(
            key: const Key('invoice-preview-add-photo'),
            enabled: !_busy, onTap: () async {
              await _addPhoto(sheetContext: sheetContext);
              onChanged?.call();
            });
        }
        final file=_record.photos[index];
        if(file.name.toLowerCase().endsWith('.pdf')){
          return SizedBox(
            key:Key('invoice-preview-photo-$index'),
            height:120,
            child:Center(child:Icon(Icons.picture_as_pdf_outlined,
              size:40,color:AppColors.primary)),
          );
        }
        return Sign2DigitalPhotoPreview(
          key: Key('invoice-preview-photo-$index'),
          bytes: file.bytes,
          showDemo: false,
          compactTile: true,
          showRemove: _editableAttachments,
          onRemove: () async {
            await _removePhoto(index);
            onChanged?.call();
          },
        );
      },
    ),
  );


  Future<void> _pdf({required bool share}) async {
    if(_busy)return;
    setState(()=>_busy=true);
    try{
      final record=_record;
      final bytes=record.demoOnly
          ? await const Sign2DigitalInvoicePdfBuilder().build(record)
          : await (widget.repository is RemoteInvoiceRepository
              ? (widget.repository as RemoteInvoiceRepository).issuedPdf(record.id)
              : Future<Uint8List>.error(
                  StateError('Official invoice API unavailable')));
      if(bytes.isEmpty)throw StateError('PDF is empty');
      if(share){
        if(widget.onShare!=null){
          await widget.onShare!(record,bytes);
        }else{
          await Printing.sharePdf(bytes:bytes,filename:_filename);
        }
        _notice('Share sheet opened; email delivery is not confirmed.');
      }else{
        if(widget.onDownload!=null){
          await widget.onDownload!(record,bytes);
        }else{
          final path=await FilePicker.saveFile(
            dialogTitle:'Save Invoice PDF',fileName:_filename,
            type:FileType.custom,allowedExtensions:['pdf'],bytes:bytes);
          if(path==null)return;
        }
        _notice('Invoice PDF saved.');
      }
    }catch(_){
      _notice('Could not ${share ? 'share' : 'save'} invoice PDF.');
    }finally{
      if(mounted)setState(()=>_busy=false);
    }
  }

  void _navigate(int index) {
    if (index == widget.selectedNavigationIndex) { return; }
    final callback = widget.onNavigationSelected;
    if (callback == null) {
      Navigator.of(context).maybePop();
    } else {
      Navigator.of(context).pop();
      callback(index);
    }
  }

  Future<void> _managePhotos() async {
    await showSign2DigitalBottomSheet<void>(
      context: context,
      builder: (_) => StatefulBuilder(builder: (sheet, refresh) =>
        SafeArea(child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const LocalizedUiText('Attached Photos',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            _photos(sheetContext: sheet, onChanged: () {
              if (sheet.mounted) refresh(() {});
            }),
          ]),
        )),
      ),
    );
  }

  Widget _actions() => Row(children: [
    Expanded(child: Sign2DigitalOutlinedButton(
      key: const Key('invoice-preview-share'),
      label: 'Share', primaryOutline: true,
      enabled: !_busy && (_record.demoOnly ||
        const ['approved','sent'].contains(_record.lifecycleStatus)),
      onPressed: () => _pdf(share: true))),
    const SizedBox(width: 10),
    Expanded(child: Sign2DigitalPrimaryButton(
      key: const Key('invoice-preview-download'),
      label: 'Download PDF',
      enabled: !_busy && (_record.demoOnly ||
        const ['approved','sent'].contains(_record.lifecycleStatus)),
      onPressed: () => _pdf(share: false))),
  ]);

  @override
  Widget build(BuildContext context) {
    final sections = Sign2DigitalFinancialDocumentSections(
      document: _document,
      documentTitle: 'Invoice',
      dateLabel: 'Due Date:',
      showSignature: false,
      invoiceDepositPaidMinor: _record.depositPaidMinor,
      invoiceReceivedMinor: _record.receivedMinor,
      invoiceAmountDueMinor: _record.amountDueMinor,
    );
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(bottom: false, child: Column(children: [
        Sign2DigitalHeader(
          translateTitle: true, title: 'Invoice Preview',
          height: _useServerPdf ? 76 : 109,
          trailing: _useServerPdf && !widget.creationPreview && _editableAttachments
            ? IconButton(
                key: const Key('invoice-preview-manage-photos'),
                tooltip: AppStrings.of(context).tr('Attached Photos'),
                icon: const Icon(Icons.photo_library_outlined, color: AppColors.primary),
                onPressed: _busy ? null : _managePhotos,
              ) : null,
          onBack: () => Navigator.of(context).maybePop()),
        if (_useServerPdf) ...[
          Expanded(child: _officialPreview()),
          if (!widget.creationPreview) Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: _actions(),
          ),
        ] else Expanded(child: SingleChildScrollView(
          key: const Key('invoice-preview-scroll'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Center(child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_live) const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: LocalizedUiText('Draft — not approved or sent',
                    key: Key('invoice-local-draft-preview'),
                    style: TextStyle(fontFamily: 'Inter', fontSize: 14, color: AppColors.secondaryText))),
                sections.invoiceOrQuoteDocument(),
                if (!widget.creationPreview && (_editableAttachments || _record.photos.isNotEmpty)) ...[
                  const SizedBox(height: 20), _photos(),
                ],
                if (sections.paymentPayload != null) ...[
                  const SizedBox(height: 20),
                  sections.paymentDetails(),
                ],
                const SizedBox(height: 20),
                sections.terms(),
                if (_record.customerSigned) ...[
                  const SizedBox(height: 20),
                  invoiceCustomerSignature(context, _record),
                ],
                const SizedBox(height: 20),
                const SizedBox(height: 25),
                if (!widget.creationPreview) _actions(),
              ],
            ),
          )),
        )),
      ])),
      bottomNavigationBar: widget.creationPreview ? null : Sign2DigitalBottomNavigationBar(
        selectedIndex: widget.selectedNavigationIndex,
        onSelected: _navigate),
    );
  }
}
