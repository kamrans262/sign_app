import '../../../../core/services/sign_api_client.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/widgets/sign2digital_subscription_gate.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_confirmation_dialog.dart';
import '../../../../core/widgets/sign2digital_information_table.dart';
import '../../../../core/widgets/sign2digital_outlined_button.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../clients/presentation/widgets/sign2digital_details_tabs.dart';
import '../../../clients/presentation/widgets/sign2digital_status_badge.dart';
import '../../../documents/presentation/widgets/sign2digital_document_history.dart';
import '../../../quotes/domain/quote_review_models.dart';
import '../../../quotes/presentation/widgets/sign2digital_document_items_table.dart';
import '../../domain/invoice_record.dart';
import '../../data/remote_invoice_repository.dart';
import '../../../jobs/domain/job_model.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../services/invoice_pdf_service.dart';
import 'add_invoice_screen.dart';
import 'invoice_preview_screen.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_summary_card.dart';
import '../../../quotes/presentation/widgets/sign2digital_financial_document_sections.dart';
import '../../../quotes/presentation/screens/document_signed_success_screen.dart';
import '../widgets/mark_invoice_paid_dialog.dart';
import '../../../profile/presentation/screens/qr_billing_screen.dart';

typedef InvoicePdfAction = Future<void> Function(
    InvoiceRecord invoice, Uint8List pdfBytes);

/// Reuses the existing Expenses/Labour details layout and shared data tables.
/// Only actually recorded invoice payments and history are displayed.
class InvoiceDetailsScreen extends StatefulWidget {
  const InvoiceDetailsScreen({
    super.key,
    required this.invoice,
    required this.repository,
    this.onDownload,
    this.onSend,
    this.selectedNavigationIndex = 4,
    this.onNavigationSelected,
    this.fromDocuments = false,
  });

  final bool fromDocuments;
  final InvoiceRecord invoice;
  final InvoiceRepository repository;
  final InvoicePdfAction? onDownload, onSend;
  final int selectedNavigationIndex;
  final ValueChanged<int>? onNavigationSelected;

  @override
  State<InvoiceDetailsScreen> createState() => _InvoiceDetailsScreenState();
}

class _InvoiceDetailsScreenState extends State<InvoiceDetailsScreen> {
  late InvoiceRecord _record;
  int _tab = 0;
  bool _busy = false;
  bool get _quoteStyle => widget.fromDocuments || !_record.demoOnly;

  @override
  void initState() {
    super.initState();
    _record = widget.invoice;
    if (!_record.demoOnly && widget.repository is RemoteInvoiceRepository) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _refreshSignature(); });
    }
  }

  @override
  void didUpdateWidget(covariant InvoiceDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.invoice.id != widget.invoice.id) {
      _record = widget.invoice;
      _tab = 0;
    }
  }

  static const _months = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  String _date(DateTime value) => AppDisplayFormats.date(context, value,
      english: '${value.day} ${_months[value.month - 1]} ${value.year}');

  String _timestamp(DateTime value) {
    final local = value.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final time = AppDisplayFormats.time(context, TimeOfDay.fromDateTime(local), english: '$hour:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'AM' : 'PM'}');
    return '${_date(local)}, $time';
  }

  String _money(int? minor) => AppDisplayFormats.money(context, minor,
      _record.currency, english: quoteMoney(minor, _record.currency));
  String get _filename =>
      'Sign2Digital_Invoice_${_record.number.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf';

  void _notice(String message) {
    if (!mounted) { return; }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr(message))));
  }

  bool get _canLinkJob => !_record.demoOnly && _record.jobId == null && _record.clientId != null &&
      const ['draft','approved','sent'].contains(_record.lifecycleStatus) &&
      ActiveCompanySession.canRead('jobs') && ActiveCompanySession.canWrite('invoices') && widget.repository is RemoteInvoiceRepository;

  Future<void> _linkJob() async {
    if (_busy || !_canLinkJob) return;
    final company = ActiveCompanySession.companyId;
    final repo = widget.repository as RemoteInvoiceRepository;
    setState(() => _busy = true);
    try {
      final jobs = (await repo.jobs()).where((j) => j.clientId == _record.clientId && j.category != JobCategory.archived).toList();
      if (!mounted || company != ActiveCompanySession.companyId) return;
      final job = await Sign2DigitalSelectionSheet.showCustom<JobModel>(context: context,
        title: 'Select Job', subtitle: 'Choose a job for this invoice', icon: Icons.work_outline,
        builder: (sheet) => jobs.isEmpty ? const Padding(padding: EdgeInsets.all(20),
          child: LocalizedUiText('No jobs available for this client.')) : ListView.separated(
          shrinkWrap: true, padding: const EdgeInsets.fromLTRB(14,10,14,14),
          itemCount: jobs.length, separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) => ListTile(title: Text(jobs[i].title), subtitle: Text(jobs[i].referenceNumber),
            onTap: () => Navigator.of(sheet).pop(jobs[i])),
        ));
      if (job == null || !mounted || company != ActiveCompanySession.companyId) return;
      final updated = await repo.linkJob(_record.id, job.id);
      if (!mounted || company != ActiveCompanySession.companyId) return;
      setState(() => _record = updated);
      _notice('Job linked successfully.');
    } catch (_) { if (mounted) _notice('Unable to link job. Please try again.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Widget _summary() => _quoteStyle ? Sign2DigitalQuoteSummaryCard(
    key: const Key('invoice-document-summary'), quoteNumber: _record.number,
    titleOverride: '${AppStrings.of(context).tr('Invoice')} # ${_record.number}',
    projectName: _record.project.isEmpty ? 'Not linked to a job' : _record.project,
    onProjectTap: _canLinkJob && !_busy ? _linkJob : null,
    customerName: _record.clientName, documentDate: _record.date,
    status: _record.awaitingCustomerSignature ? 'Awaiting Signature' : _record.status.label, detailsStyle: true,
  ) : Row(
    key: const Key('invoice-detail-summary'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      CircleAvatar(
        radius: 20,
        backgroundColor: const Color(0xFFE3ECF0),
        child: const Icon(Icons.account_balance_outlined,
          size: 24, color: AppColors.primary),
      ),
      const SizedBox(width: 10),
      Expanded(child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('${AppStrings.of(context).tr('Invoice')} # ${_record.number}',
            maxLines: 2, overflow: TextOverflow.ellipsis,
            key: const Key('invoice-details-project'),
            style: const TextStyle(fontFamily: 'Inter',
              fontSize: 18, fontWeight: FontWeight.w600,
              color: AppColors.dark)),
          const SizedBox(height: 5),
          Text(AppStrings.of(context).format('Client: {name}', {'name': _record.clientName}),
            maxLines: 2, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
              color: AppColors.placeholder)),
          const SizedBox(height: 3),
          Text(_date(_record.date), style: const TextStyle(
            fontFamily: 'Inter', fontSize: 14,
            color: AppColors.placeholder)),
        ],
      )),
      const SizedBox(width: 8),
      Sign2DigitalStatusBadge(status: _record.status.label),
    ],
  );

  Widget _amount() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(AppDisplayFormats.money(context, (_record.amount * 100).round(), _record.currency, english: _record.formattedAmount),
        key: const Key('invoice-details-amount'),
        style: const TextStyle(fontFamily: 'Inter', fontSize: 22,
          fontWeight: FontWeight.w700, color: AppColors.dark)),
      const SizedBox(height: 5),
      Text(_date(_record.date),
        style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
          fontWeight: FontWeight.w500, color: AppColors.placeholder)),
    ],
  );

  Future<void> _copyJob() async {
    await Clipboard.setData(ClipboardData(text: _record.project));
    _notice('Job copied to clipboard.');
  }

  Widget _details() {
    final invoice = _record;
    final payments = invoice.payments;
    final rows = <Sign2DigitalInformationRow>[
      if (invoice.jobId != null && invoice.project.isNotEmpty)
        Sign2DigitalInformationRow('Job', invoice.project, onCopy: _copyJob),
      if (!_quoteStyle) Sign2DigitalInformationRow('Date', _date(invoice.date)),
      Sign2DigitalInformationRow('Client', invoice.clientName),
      Sign2DigitalInformationRow('Issue Date', _date(invoice.date)),
      Sign2DigitalInformationRow('Due Date',
        invoice.dueDate == null ? AppStrings.of(context).tr('Not recorded') : _date(invoice.dueDate!)),
      Sign2DigitalInformationRow('Invoice Number', invoice.number),
      Sign2DigitalInformationRow('Subtotal', _money(invoice.subtotalMinor)),
      Sign2DigitalInformationRow(
        AppStrings.of(context).format('VAT {rate}%', {'rate': AppDisplayFormats.decimal(context, invoice.vatBasisPoints / 100)}),
        _money(invoice.vatMinor)),
      Sign2DigitalInformationRow('Total', AppDisplayFormats.money(context, (invoice.amount * 100).round(), invoice.currency, english: invoice.formattedAmount)),
      Sign2DigitalInformationRow('Amount Received',
        payments.isEmpty ? AppStrings.of(context).tr('Not recorded') : _money(invoice.receivedMinor)),
      Sign2DigitalInformationRow('Amount Due',
        _money(invoice.amountDueMinor)),
      Sign2DigitalInformationRow('Status', invoice.status.label,
        isStatus: true),
      if (!invoice.demoOnly) Sign2DigitalInformationRow('Customer Signature',
        AppStrings.of(context).tr(invoice.customerSigned ? 'Signed' : 'Awaiting Signature')),
      if (invoice.customerSignedAt != null) Sign2DigitalInformationRow('Signed Date', _timestamp(invoice.customerSignedAt!)),
      if (invoice.sentAt != null)
        Sign2DigitalInformationRow('Sent Date',
          _timestamp(invoice.sentAt!)),
      if (invoice.manuallyPaidAt != null)
        Sign2DigitalInformationRow('Paid Date',
          _timestamp(invoice.manuallyPaidAt!)),
      Sign2DigitalInformationRow('Payment History',
        payments.isEmpty ? 'No payment is recorded yet'
            : '${payments.length} recorded payment(s)'),
    ];
    return Sign2DigitalInformationTable(
      key: const Key('invoice-details-table'),
      rightAlignValues: true,
      rows: rows);
  }

  Widget _items() {
    final rows = _record.items;
    if (rows.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: LocalizedUiText('No invoice items recorded.',
          key: Key('invoice-details-items-empty'),
          style: TextStyle(fontFamily: 'Inter', fontSize: 14,
            color: AppColors.placeholder)),
      );
    }
    return Column(
      key: const Key('invoice-details-items'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Sign2DigitalDocumentItemsTable(
          items: [
            for (final item in rows)
              Sign2DigitalDocumentTableLine(
                description: item.description,
                quantity: '${item.quantity}',
                unitPrice: _money(item.unitPriceMinor),
                total: _money(item.totalMinor),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Align(alignment: Alignment.centerRight,
          child: FractionallySizedBox(
            widthFactor: .75,
            child: Column(children: [
              Sign2DigitalDocumentAmountRow(
                label: 'Subtotal', value: _money(_record.subtotalMinor)),
              Sign2DigitalDocumentAmountRow(
                label: AppStrings.of(context).format('VAT {rate}%', {'rate': AppDisplayFormats.decimal(context, _record.vatBasisPoints / 100)}),
                value: _money(_record.vatMinor)),
              Sign2DigitalDocumentAmountRow(
                label: 'Total', value: AppDisplayFormats.money(context, (_record.amount * 100).round(), _record.currency, english: _record.formattedAmount),
                highlight: true),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _payments() {
    final payments = _record.payments;
    if (payments.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: LocalizedUiText('No payment is recorded yet.',
          key: Key('invoice-details-payments-empty'),
          style: TextStyle(fontFamily: 'Inter', fontSize: 14,
            color: AppColors.placeholder)),
      );
    }
    return Column(
      key: const Key('invoice-details-payments'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final payment in payments) ...[
          Sign2DigitalInformationTable(
            key: Key('invoice-payment-${payment.id}'),
            rightAlignValues: true,
            rows: [
              Sign2DigitalInformationRow('Amount',
                _money(payment.amountMinor)),
              Sign2DigitalInformationRow('Payment Method', payment.method),
              Sign2DigitalInformationRow('Date', _timestamp(payment.paidAt)),
              if (payment.referenceNumber?.trim().isNotEmpty == true)
                Sign2DigitalInformationRow('Reference Number',
                  payment.referenceNumber!),
              Sign2DigitalInformationRow('Status', payment.status,
                isStatus: true),
            ],
          ),
          const SizedBox(height: 15),
        ],
        Sign2DigitalInformationTable(rightAlignValues: true, rows: [
          Sign2DigitalInformationRow('Amount Received',
            _money(_record.receivedMinor)),
          Sign2DigitalInformationRow('Amount Due',
            _money(_record.amountDueMinor)),
        ]),
      ],
    );
  }

  Widget _history() {
    final events = _record.history.toList()
      ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
    if (events.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 20),
        child: LocalizedUiText('No recorded invoice history is available.',
          key: Key('invoice-details-history-empty'),
          style: TextStyle(fontFamily: 'Inter', fontSize: 14,
            color: AppColors.placeholder)),
      );
    }
    return Column(
      key: const Key('invoice-details-history'),
      children: [
        for (final event in events) ...[
          Sign2DigitalTrackingRow(
            key: Key('invoice-history-${event.id}'),
            title: event.title,
            historyStyle: true,
            historyIcon: Icons.history_rounded,
            dateText: _timestamp(event.occurredAt),
            actorText: event.description,
          ),
          const SizedBox(height: 20),
        ],
      ],
    );
  }

  Future<void> _approve() async {
    if(_busy||_record.demoOnly||_record.lifecycleStatus!='draft')return;
    final confirmed = await Sign2DigitalConfirmationDialog.show(
      context,
      title: 'Approve Invoice?',
      message: AppStrings.of(context).format('Approve and lock invoice {number}? No payment will be charged and no customer email will be sent.', {'number': _record.number}),
      confirmLabel: 'Approve Invoice',
      confirmKey: const Key('invoice-approve-confirm'),
      icon: Icons.fact_check_outlined,
    );
    if(confirmed!=true||!mounted)return;
    setState(()=>_busy=true);
    try{
      final approved=await widget.repository.approveInvoice(_record.id);
      if(!mounted)return;
      if(approved.id!=_record.id||approved.lifecycleStatus!='approved'){
        throw StateError('Invoice approval was not verified.');
      }
      setState(()=>_record=approved);
      _notice('Invoice approved. Delivery is a separate action.');
    }catch(error){
      if(mounted && !await Sign2DigitalSubscriptionGate.handle(
          context, error)) {
        _notice('Unable to approve. Refresh invoice and try again.');
      }
    }finally{
      if(mounted)setState(()=>_busy=false);
    }
  }

  Future<void> _refreshSignature() async {
    final repository = widget.repository;
    if (repository is! RemoteInvoiceRepository || _busy) return;
    final company = ActiveCompanySession.companyId, id = _record.id;
    try {
      final updated = await repository.invoiceDetail(id, includeAttachments: false);
      if (mounted && company == ActiveCompanySession.companyId && _record.id == id) {
        setState(() => _record = updated.withPhotos(_record.photos));
      }
    } catch (_) { if (mounted) _notice('Unable to refresh invoice details.'); }
  }

  Future<void> _signInPerson() async {
    final repository = widget.repository;
    if (_busy || _record.customerSigned || repository is! RemoteInvoiceRepository || !ActiveCompanySession.canWrite('invoices')) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _busy = true);
    try {
      if (_record.lifecycleStatus == 'draft') {
        final approved = await repository.approveInvoice(_record.id);
        if (!mounted || company != ActiveCompanySession.companyId) return;
        setState(() => _record = approved.withPhotos(_record.photos));
      }
      final link = await repository.customerLink(_record.id);
      if (!mounted || company != ActiveCompanySession.companyId) return;
      if (!await launchUrl(Uri.parse(link), mode: LaunchMode.inAppBrowserView)) {
        _notice('Unable to open signing link.');
      }
    } catch (_) { if (mounted) _notice('Unable to open signing link.'); }
    finally { if (mounted) setState(() => _busy = false); }
    if (mounted) await _refreshSignature();
  }

  Future<void> _markPaid() async {
    if (_busy || !_record.canRecordPayment) { return; }
    final updated = await MarkInvoicePaidDialog.show(
      context, invoice: _record, repository: widget.repository);
    if (!mounted || updated == null) { return; }
    setState(() => _record = updated);
    _notice('Manual payment recorded; no bank transaction initiated.');
  }


  // Live documents must be approved. Local sample records with non-draft
  // statuses retain their existing demo controls for UI regression checks.
  bool get _canDeliver => const ['approved', 'sent']
      .contains(_record.lifecycleStatus) ||
      (_record.demoOnly && _record.status != InvoiceStatus.draft);
  bool get _isDraft => _record.lifecycleStatus == 'draft' &&
      (!_record.demoOnly || _record.status == InvoiceStatus.draft);

  String? _deliveryMessage;

  Future<bool> _confirmLiveSend() async {
    _deliveryMessage = null;
    if (_record.clientEmail.trim().isEmpty) {
      _notice('Add a customer email address before sending the invoice.');
      return false;
    }
    final company = ActiveCompanySession.companyId;
    final repository = widget.repository;
    if (repository is! RemoteInvoiceRepository) return false;
    final preview = await repository.invoiceEmailPreview(_record.id);
    if (!mounted || company != ActiveCompanySession.companyId) return false;
    return await showSign2DigitalBottomSheet<bool>(
      context:context,showDragHandle:true,isScrollControlled:true,
      builder:(sheetContext)=>SafeArea(child:SingleChildScrollView(child:Padding(
        padding:EdgeInsets.fromLTRB(20,20,20,20 + MediaQuery.viewInsetsOf(sheetContext).bottom),
        child:Column(mainAxisSize:MainAxisSize.min,
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const LocalizedUiText('Send Invoice',style:TextStyle(
            fontFamily:'Inter',fontSize:20,fontWeight:FontWeight.w600,
            color:AppColors.dark)),
          const SizedBox(height:12),
          Text(AppStrings.of(context).format('Send the verified issued invoice PDF to {email}?', {'email': _record.clientEmail}),
            style:const TextStyle(fontFamily:'Inter',fontSize:14,
              color:AppColors.dark)),
          const SizedBox(height:20),
          Sign2DigitalInputField(label: 'Message', hintText: 'Message', iconAsset: '',
            leadingIcon: Icons.email_outlined, initialValue: preview,
            minLines: 2, maxLines: 4, maxLength: 8000, onChanged: (v) => _deliveryMessage = v == preview ? null : v),
          const SizedBox(height:20),
          Sign2DigitalPrimaryButton(label:'Confirm Send',
            onPressed:()=>Navigator.of(sheetContext).pop(company == ActiveCompanySession.companyId)),
          const SizedBox(height:8),
        ]),
      ))),
    )??false;
  }

  Future<void> _pdf({required bool share}) async {
    if (_busy) { return; }
    if (!_canDeliver) {
      _notice('Approve the invoice before sending or downloading its PDF.');
      return;
    }
    if (!_record.demoOnly && share) {
      try { if (!await _confirmLiveSend() || !mounted) return; }
      catch (_) { _notice('Unable to load default texts.'); return; }
    }
    setState(() => _busy = true);
    try {
      final invoice = _record;
      if (!invoice.demoOnly) {
        if(widget.repository is! RemoteInvoiceRepository){
          throw StateError('Official invoice API unavailable.');
        }
        final remote=widget.repository as RemoteInvoiceRepository;
        if(share){
          await remote.sendIssuedInvoice(invoice.id,
            recipientEmail:invoice.clientEmail,mode:'pdf',message:_deliveryMessage);
          final updated=await remote.invoiceDetail(invoice.id);
          if(mounted)setState(()=>_record=updated);
          _notice('Invoice email delivery confirmed.');
          return;
        }
        final verified=await remote.issuedPdf(invoice.id);
        if(widget.onDownload!=null){
          await widget.onDownload!(invoice,verified);
        }else{
          final opened=await Printing.layoutPdf(
            name:_filename,onLayout:(_) async=>verified);
          if(!opened)throw StateError('PDF print/save cancelled');
        }
        _notice('Verified issued invoice PDF opened.');
        return;
      }
      final bytes=await const Sign2DigitalInvoicePdfBuilder().build(invoice);
      if(bytes.isEmpty)throw StateError('PDF generation failed');
      if(share){
        if(widget.onSend!=null){
          await widget.onSend!(invoice,bytes);
        }else{
          await Printing.sharePdf(bytes:bytes,filename:_filename);
        }
        _notice('Share sheet opened; invoice delivery is not confirmed.');
      }else{
        if(widget.onDownload!=null){
          await widget.onDownload!(invoice,bytes);
        }else{
          final opened=await Printing.layoutPdf(
            name:_filename,onLayout:(_) async=>bytes);
          if(!opened)throw StateError('PDF print/save cancelled');
        }
        _notice('PDF print/save workflow opened.');
      }
    }catch(_){
      _notice('Invoice action failed. Check delivery history before retrying.');
    }finally{
      if(mounted)setState(()=>_busy=false);
    }
  }

  Future<void> _edit() async {
    if (_busy) { return; }
    if (_record.status == InvoiceStatus.paid ||
        (!_record.demoOnly&&_record.lifecycleStatus!='draft')) {
      _notice('Approved invoices cannot be edited.');
      return;
    }
    List<JobModel>? jobs;
    var initial = _record;
    final company = ActiveCompanySession.companyId;
    if(widget.repository is RemoteInvoiceRepository){
      try{
        final remote = widget.repository as RemoteInvoiceRepository;
        jobs = await remote.jobs();
        initial = await remote.invoiceDetail(_record.id);
      }catch(_){
        if (mounted) _notice('Could not open document details.');
        return;
      }
    }
    if (!mounted || company != ActiveCompanySession.companyId) return;
    if (initial.status != InvoiceStatus.draft || initial.lifecycleStatus != 'draft') {
      setState(() => _record = initial);
      _notice('Approved invoices cannot be edited.');
      return;
    }
    final updated = await Sign2DigitalNavigation.push<InvoiceRecord>(context,
      MaterialPageRoute<InvoiceRecord>(
        builder: (_) => AddInvoiceScreen(
          initialInvoice: initial,
          jobs:jobs,
          repository: widget.repository,
        ),
      ),
    );
    if (!mounted || company != ActiveCompanySession.companyId || updated == null) { return; }
    if (updated.id != _record.id) {
      _notice('Invoice identifier changed. No changes were applied.');
      return;
    }
    setState(() => _record = updated);
    _notice('Invoice draft updated.');
  }

  Future<void> _preview() async {
    if (_busy) { return; }
    await Sign2DigitalNavigation.push<void>(context,
      MaterialPageRoute<void>(
        builder: (_) => InvoicePreviewScreen(
          invoice: _record,
          repository: widget.repository,
          creationPreview: _quoteStyle && _isDraft,
          selectedNavigationIndex: widget.selectedNavigationIndex,
          onNavigationSelected: widget.onNavigationSelected,
        ),
      ),
    );
    if (!mounted) { return; }
    try {
      if(widget.repository is RemoteInvoiceRepository){
        final verified=await (widget.repository as RemoteInvoiceRepository).invoiceDetail(_record.id, includeAttachments: false);
        if(mounted)setState(()=>_record=verified.withPhotos(_record.photos));
        return;
      }
      final records = await widget.repository.listInvoices();
      for (final record in records) {
        if (record.id == _record.id) {
          setState(() => _record = record);
          break;
        }
      }
    } catch (_) {
      _notice('Unable to refresh invoice details.');
    }
  }

  Widget _documentPreview() {
    final sections = Sign2DigitalFinancialDocumentSections(document: invoicePreviewDocument(_record),
      documentTitle: 'Invoice', dateLabel: 'Due Date:', showSignature: false,
      invoiceDepositPaidMinor: _record.depositPaidMinor, invoiceReceivedMinor: _record.receivedMinor,
      invoiceAmountDueMinor: _record.amountDueMinor);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sections.invoiceOrQuoteDocument(),
      if (sections.paymentPayload != null) ...[
        const SizedBox(height: 20), sections.paymentDetails(),
      ],
      const SizedBox(height: 20), sections.terms(),
      if (_record.customerSigned) ...[
        const SizedBox(height: 20), invoiceCustomerSignature(context, _record),
      ],
    ]);
  }

  Future<void> _sendDraftFromDocuments() async {
    if (_busy || _record.customerSigned || _record.status == InvoiceStatus.paid || !const ['draft','approved','sent'].contains(_record.lifecycleStatus) || _record.demoOnly || !ActiveCompanySession.canWrite('invoices')) return;
    final repository = widget.repository;
    if (repository is! RemoteInvoiceRepository) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _busy = true);
    bool active() => mounted && company == ActiveCompanySession.companyId;
    try {
      if (_record.clientEmail.trim().isEmpty) { _notice('Add a customer email address before sending the invoice.'); return; }
      _deliveryMessage = null;
      if (!active()) return;
      final approved = _record.lifecycleStatus == 'draft' ? await repository.approveInvoice(_record.id) : _record;
      if (!active()) return;
      setState(() => _record = approved.withPhotos(_record.photos));
      await repository.sendIssuedInvoice(approved.id, recipientEmail: approved.clientEmail, mode: 'pdf', message: _deliveryMessage);
      if (!active()) return;
      final sent = (await repository.invoiceDetail(approved.id, includeAttachments: false)).withPhotos(_record.photos);
      if (!active()) return;
      setState(() => _record = sent);
      if (!sent.deliveryConfirmed) throw StateError('Invoice delivery not verified.');
      await Sign2DigitalNavigation.open<void>(context, DocumentSignedSuccessScreen.created(
        title: 'Invoice Created!', documentLabel: 'Invoice', number: sent.number,
        projectName: sent.clientName, sent: true, createdAt: sent.createdAt ?? sent.sentAt, createdBy: sent.createdBy,
        onPreviewQuote: (successContext) async {
          await Sign2DigitalNavigation.open<void>(successContext, InvoicePreviewScreen(
            invoice: sent, repository: repository, creationPreview: true));
        },
      ));
    } catch (error) {
      if (active()) {
        try { final latest = await repository.invoiceDetail(_record.id, includeAttachments: false); if (active()) setState(() => _record = latest.withPhotos(_record.photos)); } catch (_) {}
        if (active() && !await Sign2DigitalSubscriptionGate.handle(context, error)) {
          _notice(error is SignApiException ? error.message : 'Unable to confirm invoice delivery.');
        }
      }
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Widget _documentSecondary(String label, String key, VoidCallback action, {bool enabled = true}) =>
    SizedBox(height: 48, child: OutlinedButton(key: Key(key),
      onPressed: !_busy && enabled ? action : null,
      style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8),
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      child: FittedBox(fit: BoxFit.scaleDown, child: LocalizedUiText(label, maxLines: 1, softWrap: false,
        style: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.primary)))));

  Widget _documentPrimary(String label, String key, VoidCallback action, {bool enabled = true}) =>
    Sign2DigitalPrimaryButton(key: Key(key), label: label, height: 48,
      labelWeight: FontWeight.w600, enabled: !_busy && enabled, onPressed: action);

  Widget _documentRow(Widget left, Widget right) => Row(children: [
    Expanded(child: left), const SizedBox(width: 10), Expanded(child: right),
  ]);

  Widget _documentActions() {
    final canWrite = ActiveCompanySession.canWrite('invoices');
    final paid = _record.status == InvoiceStatus.paid;
    final sent = _record.deliveryConfirmed;
    final preview = _documentSecondary('Preview', 'invoice-details-preview', _preview);
    final download = _documentSecondary('Download', 'invoice-details-download', () => _pdf(share: false), enabled: _canDeliver);
    final markPaid = _documentPrimary('Mark as Paid', 'invoice-details-mark-paid', _markPaid, enabled: canWrite);
    if (_tab == 3) return const SizedBox.shrink();
    if (_tab == 2) return !paid && canWrite && _record.canRecordPayment && sent ? markPaid : const SizedBox.shrink();
    if (paid || _record.status == InvoiceStatus.voided) return _documentRow(download,
      _documentPrimary('Preview', 'invoice-details-preview', _preview));
    if (sent && (_record.demoOnly || _record.customerSigned)) return canWrite && _record.canRecordPayment
      ? _documentRow(preview, markPaid) : _documentRow(download, preview);
    final send = _documentPrimary('Send to Customer', 'invoice-details-send-draft', _sendDraftFromDocuments, enabled: canWrite && !_record.demoOnly);
    final inPerson = _documentSecondary('In-person signing', 'invoice-details-sign-in-person', _signInPerson, enabled: canWrite && !_record.demoOnly);
    if (_record.awaitingCustomerSignature) return Column(mainAxisSize: MainAxisSize.min, children: [
      _documentRow(inPerson, _documentSecondary('Refresh', 'invoice-details-refresh-signature', _refreshSignature)),
      const SizedBox(height: 10), send,
    ]);
    if (_isDraft) return Column(mainAxisSize: MainAxisSize.min, children: [
      _documentRow(_documentSecondary('Edit', 'invoice-details-edit', _edit, enabled: canWrite), preview),
      const SizedBox(height: 10), send,
      if (!_record.demoOnly) ...[const SizedBox(height: 10), inPerson],
    ]);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _documentRow(preview, inPerson), const SizedBox(height: 10), send,
    ]);
  }

  bool get _canSendBill => !_record.demoOnly && _canDeliver &&
      _record.status != InvoiceStatus.paid && _record.status != InvoiceStatus.voided &&
      ActiveCompanySession.canWrite('invoices') &&
      widget.repository is RemoteInvoiceRepository &&
      _record.clientEmail.trim().isNotEmpty &&
      _record.payment?.swissQrBillPayload(currency:_record.currency,
        amountMinor:_record.amountDueMinor,documentNumber:_record.number)!=null;

  Future<void> _sendBill() async {
    if(_busy || !_canSendBill) return;
    final company=ActiveCompanySession.companyId;
    final invoice=_record;
    final confirmed=await Sign2DigitalConfirmationDialog.show(context,
      title:'Send Bill',
      message:AppStrings.of(context).format('Send only the QR-bill to {email}?',{'email':invoice.clientEmail}),
      confirmLabel:'Confirm Send',confirmKey:const Key('invoice-send-bill-confirm'),
      icon:Icons.receipt_long_outlined);
    if(confirmed!=true || !mounted || _busy || company!=ActiveCompanySession.companyId || invoice.id!=_record.id) return;
    setState(()=>_busy=true);
    try{
      final repo=widget.repository as RemoteInvoiceRepository;
      await repo.sendBill(invoice.id,recipientEmail:invoice.clientEmail);
      if(!mounted || company!=ActiveCompanySession.companyId)return;
      _notice('QR-bill email sent.');
      try{
        final latest=await repo.invoiceDetail(invoice.id,includeAttachments:false);
        if(mounted && company==ActiveCompanySession.companyId && _record.id==invoice.id)
          setState(()=>_record=latest.withPhotos(_record.photos));
      }catch(_){ /* Delivery was already confirmed. */ }
    }catch(error){
      if(mounted && company==ActiveCompanySession.companyId)
        _notice(error is SignApiException?error.message:'QR-bill email delivery was not confirmed.');
    }finally{if(mounted)setState(()=>_busy=false);}
  }

  bool get _canEnableQr => !_record.demoOnly && _record.payment==null &&
      ActiveCompanySession.isOwner && ActiveCompanySession.canWrite('invoices') &&
      widget.repository is RemoteInvoiceRepository &&
      _record.status!=InvoiceStatus.voided && _record.status!=InvoiceStatus.paid;

  Future<void> _enableQr() async {
    final company=ActiveCompanySession.companyId;
    final id=_record.id;
    final saved=await Sign2DigitalNavigation.push<bool>(context,
      MaterialPageRoute<bool>(builder:(_)=>const QrBillingScreen(fromInvoice:true)));
    if(saved!=true || !mounted || company!=ActiveCompanySession.companyId || _record.id!=id)return;
    if(!_isDraft){
      _notice('QR billing enabled for new invoices. Approved invoices retain their original payment details.');
      return;
    }
    setState(()=>_busy=true);
    try{
      final record=await (widget.repository as RemoteInvoiceRepository).applyQrBilling(_record);
      if(mounted && company==ActiveCompanySession.companyId && _record.id==id)
        setState(()=>_record=record.withPhotos(_record.photos));
    }catch(error){
      if(mounted)_notice(error is SignApiException?error.message:'Unable to apply QR billing to this invoice.');
    }finally{if(mounted)setState(()=>_busy=false);}
  }

  Future<void> _more() async {
    if(_busy || (!_canSendBill && !_canEnableQr))return;
    final selected=await showSign2DigitalBottomSheet<String>(
      context:context,builder:(sheet)=>SafeArea(child:Column(
        mainAxisSize:MainAxisSize.min,children:[
          if(_canSendBill)ListTile(key:const Key('invoice-more-send-bill'),
            leading:const Icon(Icons.receipt_long_outlined,color:AppColors.primary),
            title:const LocalizedUiText('Send Bill'),
            onTap:()=>Navigator.of(sheet).pop('send')),
          if(_canEnableQr)ListTile(key:const Key('invoice-more-enable-qr'),
            leading:const Icon(Icons.qr_code_outlined,color:AppColors.primary),
            title:const LocalizedUiText('Enable QR-Billing'),
            onTap:()=>Navigator.of(sheet).pop('enable')),
        ])));
    if(!mounted)return;
    if(selected=='send')await _sendBill();
    if(selected=='enable')await _enableQr();
  }

  Widget _actions() {
    if (_quoteStyle) {
      final existing=_documentActions();
      if(_tab>=2 || (!_canSendBill && !_canEnableQr))return existing;
      return Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          existing,const SizedBox(height:10),
          _documentSecondary('More','invoice-details-more',_more),
        ]);
    }
    // Only the Items tab exposes document output, and only after approval
    // can the customer-facing issued PDF be downloaded.
    if (_tab == 1) {
      return IntrinsicHeight(child: Row(
        key: const Key('invoice-details-actions'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: Sign2DigitalOutlinedButton(
            key: const Key('invoice-details-download'),
            label: 'Download',
            primaryOutline: true,
            enabled: !_busy && _canDeliver,
            onPressed: () => _pdf(share: false))),
          const SizedBox(width: 10),
          Expanded(child: Sign2DigitalOutlinedButton(
            key: const Key('invoice-details-preview'),
            label: 'Preview Invoice',
            primaryOutline: true,
            enabled: !_busy,
            onPressed: _preview)),
        ],
      ));
    }

    if (!ActiveCompanySession.canWrite('invoices')) {
      return const SizedBox.shrink();
    }

    // The Details tab controls the workflow. Payments and History have no
    // actions: they display recorded transactions and events only.
    return Column(
      key: const Key('invoice-details-actions'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_isDraft) ...[
          Sign2DigitalPrimaryButton(
            key: const Key('invoice-details-edit'),
            label: 'Edit',
            enabled: !_busy,
            onPressed: _edit),
          if (!_record.demoOnly) ...[
            const SizedBox(height: 15),
            Sign2DigitalPrimaryButton(
              key: const Key('invoice-details-approve'),
              label: 'Approve Invoice',
              enabled: !_busy,
              onPressed: _approve),
          ],
        ],
        if (_canDeliver) ...[
          Sign2DigitalOutlinedButton(
            key: const Key('invoice-details-send'),
            label: 'Send',
            primaryOutline: true,
            enabled: !_busy,
            onPressed: () => _pdf(share: true)),
          if (_record.canRecordPayment) ...[
            const SizedBox(height: 15),
            Sign2DigitalPrimaryButton(
              key: const Key('invoice-details-mark-paid'),
              label: 'Mark as Paid',
              enabled: !_busy,
              onPressed: _markPaid),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(
        translateTitle: true, title: _quoteStyle ? 'Invoice Details' : 'Invoices',
        onBack: () => Navigator.of(context).maybePop(),
      ),
      Expanded(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          key: const Key('invoice-details-scroll'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 25),
          children: [
            _summary(),
            const SizedBox(height: 20),
            _amount(),
            const SizedBox(height: 20),
            Stack(children: [
              const Positioned(
                left: 0, right: 0, bottom: 0,
                child: Divider(height: 1, thickness: 1,
                  color: AppColors.lightBorder),
              ),
              Sign2DigitalDetailsTabs(
                labels: _quoteStyle ? const ['Details', 'Preview', 'Payments', 'History'] : const ['Details', 'Items', 'Payments', 'History'],
                selectedIndex: _tab,
                onSelected: (value) => setState(() => _tab = value),
              ),
            ]),
            const SizedBox(height: 20),
            if (_tab == 0) _details()
            else if (_tab == 1) _quoteStyle ? _documentPreview() : _items()
            else if (_tab == 2) _payments()
            else _history(),
          ],
        ),
      ))),
      if (_tab < 2 || (_quoteStyle && _tab == 2 && _record.canRecordPayment))
        Center(child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            key: const Key('invoice-details-sticky-actions'),
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: _actions(),
          ),
        )),
    ])),
  );
}
