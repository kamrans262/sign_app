import '../../../quotes/presentation/widgets/document_logo_control.dart';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../../profile/data/document_preferences_repository.dart';
import '../../../profile/presentation/screens/qr_billing_screen.dart';
import '../../../profile/presentation/widgets/document_vat_picker.dart';
import '../../../jobs/data/local_job_photo_source.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_source_card.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_preview.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_shadow_panel.dart';
import '../../../quotes/presentation/widgets/sign2digital_document_text_panel.dart';
import '../../../quotes/data/remote_quote_repository.dart';
import '../../../clients/data/remote_client_repository.dart';
import '../../../clients/domain/client_profile.dart';
import '../../../expenses/domain/expense_record.dart';
import '../../../expenses/data/demo_expense_repository.dart';
import '../../../expenses/data/remote_expense_repository.dart';
import 'invoice_preview_screen.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/widgets/sign2digital_subscription_gate.dart';
import '../../../support/presentation/widgets/support_ai_prompt_hint.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../../core/widgets/sign2digital_styled_bottom_sheet.dart';
import '../../../../core/widgets/sign2digital_confirmation_dialog.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/sign2digital_ai_voice_button.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_selection_field.dart';
import '../../../deposits/data/demo_deposit_repository.dart';
import '../../../deposits/data/remote_deposit_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../deposits/domain/deposit_record.dart';
import '../../../jobs/domain/job_model.dart';
import '../../../jobs/presentation/widgets/ai_voice_flow_dialog.dart';
import '../../../jobs/services/voice_job_extraction_service.dart';
import '../../../jobs/services/voice_recorder_service.dart';
import '../../../labour/data/demo_labour_repository.dart';
import '../../../quotes/domain/quote_review_models.dart';
import '../../../quotes/presentation/screens/document_signed_success_screen.dart';
import '../../../quotes/presentation/widgets/sign2digital_document_items_table.dart';
import '../../data/demo_invoice_repository.dart';
import '../../data/remote_invoice_repository.dart';
import '../../domain/invoice_record.dart';
import '../../services/invoice_voice_extraction_service.dart';

/// Create Invoice uses the same header, fields, audio dialogs and bottom bar
/// as the Labour and Deposit forms, and the shared Quote Preview table.
class AddInvoiceScreen extends StatefulWidget {
  const AddInvoiceScreen({
    super.key,
    this.selectedNavigationIndex = 4,
    this.onNavigationSelected,
    this.repository,
    this.depositRepository,
    this.expenseRepository,
    this.jobs,
    this.initialJob,
    this.initialIban = '',
    this.currency = 'CHF',
    this.vatBasisPoints = 0,
    this.initialItems = const [],
    this.sourceQuote,
    this.onCreated,
    this.initialInvoice,
    this.voiceRecorderFactory,
    this.voiceExtractionService,
    this.datePicker,
    this.photoSource,
  });

  final int selectedNavigationIndex;
  final ValueChanged<int>? onNavigationSelected;
  final InvoiceRepository? repository;
  final DepositRepository? depositRepository;
  final ExpenseRepository? expenseRepository;
  final List<JobModel>? jobs;
  final JobModel? initialJob;
  final String initialIban, currency;
  final int vatBasisPoints;
  final List<InvoiceLineItem> initialItems;
  final QuoteReviewDraft? sourceQuote;
  final Future<void> Function(BuildContext, InvoiceRecord)? onCreated;
  final InvoiceRecord? initialInvoice;

  /// Validate the configuration rather than the invoice amount. QR-IBAN
  /// references are assigned by the server, so use a sample reference only
  /// on a temporary copy (never persist it to the invoice).
  static bool hasConfiguredQrBilling(QuotePaymentDetails? payment) {
    if (payment == null) return false;
    final check = payment.copy();
    final iban = check.iban.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    final iid = iban.length >= 9 ? int.tryParse(iban.substring(4, 9)) ?? 0 : 0;
    check.paymentReference = iid >= 30000 && iid <= 31999
        ? '210000000003139471430009017' : '';
    return check.swissQrBillPayload(currency: 'CHF', amountMinor: 1) != null;
  }
  final VoiceRecorderService Function()? voiceRecorderFactory;
  final InvoiceVoiceExtractionService? voiceExtractionService;
  final Future<DateTime?> Function(BuildContext, DateTime)? datePicker;
  final JobPhotoSource? photoSource;

  @override
  State<AddInvoiceScreen> createState() => _AddInvoiceScreenState();
}

class _AddInvoiceScreenState extends State<AddInvoiceScreen> {
  final _client = TextEditingController();
  final _number = TextEditingController();
  final _iban = TextEditingController();
  QuotePaymentDetails? _payment;
  final _notes = TextEditingController();
  final _items = <InvoiceLineItem>[];
  final _inheritedPhotos = <LocalJobPhotoSelection>[];
  final _itemPhotos = Map<InvoiceLineItem, List<LocalJobPhotoSelection>>.identity();
  late final JobPhotoSource _photoSource;
  bool _photosPending = false;
  static const _maxPhotos = 20;
  List<LocalJobPhotoSelection> get _newPhotos => _items.expand((item) => _itemPhotos[item] ?? const <LocalJobPhotoSelection>[]).toList();
  List<LocalJobPhotoSelection> get _allPhotos => [..._inheritedPhotos, ..._newPhotos];
  late final InvoiceRepository _repository;
  late final int? _openedCompany;
  late final DepositRepository _deposits;
  JobModel? _job;
  ClientProfile? _selectedClient;
  bool _pickingClient = false;
  bool _pickingJob = false;
  int _clientLoadGeneration = 0;
  InvoiceRecord? _persistedInvoice;
  DateTime? _issueDate, _dueDate;
  int _depositPaidMinor = 0;
  List<int> _availableDepositCandidates = [];
  bool _saving = false, _voiceOpen = false;
  bool _leaving = false;
  late final String _draftId;
  late String _invoiceType;
  int? _sourceQuoteId;
  List<int> _sourceAddendaIds=[];
  int? _sourceVatBasisPoints;
  int? _defaultVatBasisPoints;
  int? _manualVatBasisPoints;
  bool _pickingVat = false;
  static const _sampleTerms = DocumentPreferences.invoiceTerms;
  String _invoiceTerms = '', _specialInstructions = '';
  String _logoMode = 'auto';
  String? _documentLogo;
  bool _loadingDefaults = false;
  bool _uploadingCompanyLogo = false;
  bool _defaultsFailed = false;
  bool _qrBillingChecked = false, _openingQrBilling = false;
  String? _error, _voiceJobHint;

  bool get _quoteSourceLocked => _sourceQuoteId != null;
  bool get _standaloneQuoteInvoice => _quoteSourceLocked && _job == null;
  String? get _clientId => _selectedClient?.id ?? _job?.clientId ?? (_quoteSourceLocked ? widget.sourceQuote?.clientId : null) ?? widget.initialInvoice?.clientId;
  List<JobModel> get _jobs => widget.jobs ?? LabourDemoJobs.all;
  int get _vatBasisPoints => _sourceVatBasisPoints ?? _manualVatBasisPoints ??
      widget.initialInvoice?.vatBasisPoints ?? _selectedClient?.vatBasisPoints ??
      _defaultVatBasisPoints ?? widget.vatBasisPoints;
  int? get _subtotalMinor => _items.isEmpty ||
      _items.any((item) => !item.valid || item.totalMinor == null)
      ? null : _items.fold<int>(0, (sum, item) => sum + item.totalMinor!);
  int? get _vatMinor => _subtotalMinor == null ? null
      : percentOfMinor(_subtotalMinor!, _vatBasisPoints);
  int? get _totalMinor => _subtotalMinor == null ? null
      : _subtotalMinor! + _vatMinor!;
  int get _appliedDepositMinor {
    if (_repository is! RemoteInvoiceRepository) return _depositPaidMinor;
    if (_invoiceType!='final') return 0;
    final total=_totalMinor;
    if(total==null) return 0;
    final original=widget.initialInvoice;
    // Already reserved credits belong to this draft; only the exact
    // unchanged total can be displayed until the server recalculates.
    if(original!=null && original.jobId==_job?.id &&
        original.invoiceType=='final' &&
        original.totalMinor==total) {
      return original.depositPaidMinor;
    }
    var remaining=total,applied=0;
    for(final amount in _availableDepositCandidates) {
      if(amount<=remaining) {
        applied+=amount;
        remaining-=amount;
      }
    }
    return applied;
  }
  int? get _dueMinor => _totalMinor == null ? null
      : (_totalMinor! - _appliedDepositMinor).clamp(0, _totalMinor!).toInt();

  @override
  void initState() {
    super.initState();
    _openedCompany = ActiveCompanySession.companyId;
    _repository = widget.repository ??
        (!MobileAuthRepository.shared.isSignedIn &&
            ActiveCompanySession.companyId==null
        ? const DemoInvoiceRepository():RemoteInvoiceRepository.shared);
    _deposits = widget.depositRepository ??
        (_repository is RemoteInvoiceRepository
            ? RemoteDepositRepository.shared:const DemoDepositRepository());
    final initial = widget.initialInvoice;
    _photoSource = widget.photoSource ?? DeviceJobPhotoSource();
    _inheritedPhotos.addAll(initial?.photos ?? _sourcePhotos(widget.sourceQuote));
    _invoiceTerms = initial?.terms ?? _sampleTerms;
    _specialInstructions = initial?.specialInstructions ?? '';
    _logoMode = initial?.logoMode ?? 'auto';
    _documentLogo = initial?.documentLogo;
    if (initial == null && DocumentPreferencesRepository.shared.available) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadDefaults();
      });
    }
    _draftId=initial?.id ??
        'local-invoice-${DateTime.now().microsecondsSinceEpoch}';
    _invoiceType=initial?.invoiceType??'final';
    _sourceQuoteId=initial?.sourceQuoteId ?? widget.sourceQuote?.serverId;
    _sourceVatBasisPoints=widget.sourceQuote?.vatBasisPoints;
    if (widget.sourceQuote != null) _client.text = widget.sourceQuote!.clientName;
    if (initial == null && (_repository is RemoteInvoiceRepository || widget.sourceQuote != null)) {
      final now = DateTime.now();
      _issueDate = DateTime(now.year, now.month, now.day);
      _dueDate = _issueDate!.add(const Duration(days: 30));
    }
    _sourceAddendaIds=[...?initial?.sourceAddendaIds];
    _payment = initial?.payment?.copy();
    _iban.text = initial?.iban ?? '';
    _items.addAll(initial?.items ?? widget.initialItems);
    _number.text = initial?.number ??
        (_repository is RemoteInvoiceRepository
          ? '' : 'INV-${DateTime.now().microsecondsSinceEpoch}');
    if (initial == null && widget.initialJob != null) {
      _job = widget.initialJob;
      _client.text = widget.sourceQuote?.clientName ?? _job!.clientName;
      if (widget.sourceQuote == null && _notes.text.isEmpty) _notes.text = _job!.description;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _job != null) _refreshDeposits(_job!.id);
      });
    }
    if (initial != null) {
      _client.text = initial.clientName;
      _notes.text = initial.notes;
      _issueDate = initial.date;
      _dueDate = initial.dueDate;
      _depositPaidMinor = initial.depositPaidMinor;
      for (final candidate in _jobs) {
        if (initial.jobId != null && candidate.id == initial.jobId ||
            (initial.demoOnly && initial.jobId == null && candidate.title == initial.project)) {
          _job = candidate;
          break;
        }
      }
      if (_job == null) { _voiceJobHint = initial.project; }
    }
    if (_repository is RemoteInvoiceRepository && _clientId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _loadClientDetails(); });
    }
  }

  Future<void> _loadClientDetails() async {
    final id = int.tryParse(_clientId ?? '');
    final company = ActiveCompanySession.companyId;
    if (id == null || !ActiveCompanySession.canRead('clients')) return;
    final generation = ++_clientLoadGeneration;
    try {
      final client = await RemoteClientRepository.shared.getClient(id);
      if (!mounted || generation != _clientLoadGeneration || company != ActiveCompanySession.companyId || _clientId != client.id) return;
      setState(() { _selectedClient = client; if (_client.text.trim().isEmpty) _client.text = client.companyName.isEmpty ? client.fullName : client.companyName; });
    } catch (_) { /* Existing verified source snapshots remain usable. */ }
  }

  bool get _showQrBillingNotice => widget.initialInvoice == null &&
      _persistedInvoice == null && _repository is RemoteInvoiceRepository &&
      _qrBillingChecked && !_loadingDefaults && !_defaultsFailed &&
      DocumentPreferencesRepository.shared.available &&
      !AddInvoiceScreen.hasConfiguredQrBilling(_payment);

  Future<void> _openQrBilling() async {
    if (_openingQrBilling || _saving || !_showQrBillingNotice ||
        !ActiveCompanySession.isOwner) return;
    final company = ActiveCompanySession.companyId;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _openingQrBilling = true);
    try {
      final saved = await Sign2DigitalNavigation.open<bool>(context,
        const QrBillingScreen(fromInvoice: true));
      if (!mounted || company != ActiveCompanySession.companyId ||
          saved == null) return;
      // Refresh payment information only. Do not reload default terms, VAT,
      // client, job, dates, work items or any other current draft values.
      final preferences = await DocumentPreferencesRepository.shared.load();
      if (!mounted || company != ActiveCompanySession.companyId) return;
      setState(() {
        _payment = preferences.qrPayment;
        _iban.text = _payment?.iban ?? '';
        _qrBillingChecked = true;
      });
    } catch (_) {
      if (mounted && company == ActiveCompanySession.companyId) {
        _notice('Unable to refresh QR-Billing. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _openingQrBilling = false);
    }
  }

  Widget _qrBillingNotice() => Container(
    key: const Key('invoice-qr-billing-notice'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: AppColors.primary.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
      const Icon(Icons.info_outline, size: 20, color: AppColors.primary),
      const SizedBox(width: 8),
      Expanded(child: LocalizedUiText('QR-Billing not set up',
        style: const TextStyle(fontFamily: 'Inter', fontSize: 13,
          color: AppColors.dark))),
      if (ActiveCompanySession.isOwner)
        TextButton(
          key: const Key('invoice-qr-billing-setup'),
          onPressed: _openingQrBilling ? null : _openQrBilling,
          child: LocalizedUiText('Set up',
            style: const TextStyle(fontFamily: 'Inter',
              color: AppColors.primary, fontWeight: FontWeight.w600)),
        )
      else
        Flexible(child: LocalizedUiText('Ask your company owner',
          style: const TextStyle(fontFamily: 'Inter', fontSize: 12,
            color: AppColors.secondaryText))),
    ]),
  );

  Future<void> _loadDefaults() async {
    if (_loadingDefaults) return;
    setState(() { _loadingDefaults = true; _defaultsFailed = false; });
    try {
      final company = ActiveCompanySession.companyId;
      final prefs = await DocumentPreferencesRepository.shared.load();
      if (!mounted || company != ActiveCompanySession.companyId) return;
      setState(() {
        _defaultVatBasisPoints = prefs.vatBasisPoints;
        final terms = prefs.texts['invoice_terms'];
        _invoiceTerms = terms == null || terms.trim().isEmpty
            ? AppStrings.of(context).tr(_sampleTerms) : terms;
      });
      if (widget.initialInvoice == null) setState(() {
        _payment = prefs.qrPayment;
        _iban.text = _payment?.iban ?? '';
        _qrBillingChecked = true;
      });
    } catch (_) {
      if (mounted) setState(() => _defaultsFailed = true);
    } finally {
      if (mounted) setState(() => _loadingDefaults = false);
    }
  }

  @override
  void dispose() {
    _client.dispose();
    _number.dispose();
    _iban.dispose();
    _notes.dispose();
    super.dispose();
  }

  String _dateLabel(DateTime day) =>
      AppDisplayFormats.longDate(context, day);

  String _money(int? minor) => AppDisplayFormats.money(context, minor,
      widget.currency, english: quoteMoney(minor, widget.currency));

  void _notice(String value) {
    if (!mounted) { return; }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppStrings.of(context).tr(value))));
  }

  Future<void> _chooseInvoiceItemAction() async {
    final selected=await Sign2DigitalSelectionSheet.showCustom<String>(
      title:'Invoice Items',
      subtitle:'Add an item or import verified work.',
      icon:Icons.receipt_long_outlined,
      context:context,
      builder:(sheet)=>SafeArea(child:Column(
        mainAxisSize:MainAxisSize.min,
        children:[
          ListTile(
            key:const Key('invoice-item-action-manual'),
            title:const LocalizedUiText('Add Invoice Item'),
            onTap:()=>Navigator.of(sheet).pop('manual'),
          ),
          ListTile(
            key:const Key('invoice-item-action-import'),
            title:const LocalizedUiText('Import Approved Work'),
            onTap:()=>Navigator.of(sheet).pop('import'),
          ),
          ListTile(
            key:const Key('invoice-item-action-type'),
            title:Text(_invoiceType=='final'
                ?'Type: Final Invoice':'Type: Deposit Invoice'),
            onTap:()=>Navigator.of(sheet).pop('type'),
          ),
        ],
      )),
    );
    if(!mounted)return;
    if(selected=='manual')await _editItem();
    if(selected=='import')await _chooseInvoiceSource();
    if(selected=='type')await _chooseInvoiceType();
  }

  Future<void> _chooseInvoiceType() async {
    final chosen=await Sign2DigitalSelectionSheet.showCustom<String>(
      title:'Invoice Type',
      subtitle:'Choose the appropriate billing document.',
      icon:Icons.receipt_long_outlined,
      context:context,
      builder:(sheet)=>SafeArea(child:Column(
        mainAxisSize:MainAxisSize.min,
        children:[
          for(final type in const ['final','deposit'])
            ListTile(
              key:Key('invoice-type-$type'),
              title: Text(AppStrings.of(sheet).tr(type == 'final' ? 'Final Invoice' : 'Deposit Invoice')),
              trailing:_invoiceType==type?
                const Icon(Icons.check_circle_rounded,color:AppColors.primary)
                :null,
              onTap:()=>Navigator.of(sheet).pop(type),
            ),
        ],
      )),
    );
    if(chosen!=null&&mounted){
      setState((){
        _invoiceType=chosen;
        if(chosen=='deposit'){
          _depositPaidMinor=0;
          _sourceAddendaIds=[];
        }
      });
      final job=_job;
      if(job!=null&&chosen=='final')await _refreshDeposits(job.id);
    }
  }

  Future<void> _chooseInvoiceSource() async {
    final job=_job;
    final remote=_repository;
    if(job==null||remote is! RemoteInvoiceRepository){
      _notice('Select a saved job to import verified work items.');
      return;
    }
    final id=int.tryParse(job.id);
    if(id==null)return;
    Map<String,dynamic> result;
    try{
      result=await remote.sources(id);
    }catch(_){
      _notice('Unable to load approved invoice sources.');
      return;
    }
    if(!mounted||_job?.id!=job.id)return;
    final options=<Map<String,dynamic>>[];
    for(final item in result['quotes'] as List){
      if(item is Map)options.add(Map<String,dynamic>.from(item));
    }
    for(final item in result['addenda'] as List){
      if(item is Map&&item['already_invoiced']!=true){
        options.add(Map<String,dynamic>.from(item));
      }
    }
    for(final item in result['completed_work'] as List){
      if(item is Map){
        final m=Map<String,dynamic>.from(item);
        m['kind']='completed_work';
        m['items']=[{
          'description':m['description'],'quantity':0,
          'unit_price_minor':null,
        }];
        options.add(m);
      }
    }
    if(options.isEmpty){
      _notice('No approved quotes, signed addenda or accepted work found.');
      return;
    }
    final selected=await Sign2DigitalSelectionSheet.showCustom<Map<String,dynamic>>(
      title:'Import Approved Work',
      subtitle:'Only verified source descriptions and prices are offered.',
      icon:Icons.receipt_long_outlined,
      context:context,
      isScrollControlled:true,
      builder:(sheet)=>SafeArea(child:SizedBox(
        height:MediaQuery.sizeOf(sheet).height*.55,
        child:ListView(children:[
          for(final item in options)
            ListTile(
              title:Text((item['number']??'Source').toString()),
              subtitle:Text(item['kind']=='approved_quote'
                  ?'Approved quote':item['kind']=='signed_addendum'
                  ?'Signed addendum':'Completed work (price not provided)'),
              onTap:()=>Navigator.of(sheet).pop(item),
            ),
        ]),
      )),
    );
    if(selected==null||!mounted||_job?.id!=job.id)return;
    if(_items.isNotEmpty){
      final replace = await Sign2DigitalConfirmationDialog.show(
        context,
        title: 'Replace Invoice Items?',
        message: 'Current invoice line items will be replaced. '
          'Review all amounts after importing.',
        confirmLabel: 'Replace Items',
        confirmKey: const Key('invoice-import-confirm-replace'),
        icon: Icons.receipt_long_outlined,
      );
      if(replace!=true||!mounted)return;
    }
    final lines=<InvoiceLineItem>[];
    final raw=selected['items'];
    if(raw is List){
      for(final item in raw){
        if(item is! Map)continue;
        final description=(item['description']??'').toString().trim();
        final qty=item['quantity'] is int?item['quantity'] as int:0;
        final price=item['unit_price_minor'];
        if(description.isNotEmpty){
          lines.add(InvoiceLineItem(
            description:description.length>1000
                ?description.substring(0,1000):description,
            quantity:qty>0&&qty<=100000?qty:0,
            unitPriceMinor:price is int&&price>=0?price:null,
          ));
        }
      }
    }
    if(lines.isEmpty){
      _notice('Source has no priced work items. Add invoice items manually.');
      return;
    }
    final company = ActiveCompanySession.companyId;
    final importedPhotos = <LocalJobPhotoSelection>[];
    if (selected['kind'] == 'approved_quote') {
      try {
        final quote = await RemoteQuoteRepository.shared.getQuote(selected['id'] as int);
        if (!mounted || company != ActiveCompanySession.companyId || _job?.id != job.id) return;
        if (quote.clientId != job.clientId || !quote.approvedLocally) return;
        importedPhotos.addAll(_sourcePhotos(quote));
      } catch (_) { if (mounted) _notice('Unable to load approved invoice sources.'); return; }
    }
    setState((){
      _itemPhotos.clear();
      if (widget.initialInvoice == null) _inheritedPhotos..clear()..addAll(importedPhotos);
      _items..clear()..addAll(lines);
      final kind=selected['kind'];
      _sourceQuoteId=kind=='approved_quote'?selected['id'] as int:null;
      _sourceAddendaIds=kind=='signed_addendum'
          ?[selected['id'] as int]:[];
      final vat=selected['vat_basis_points'];
      _sourceVatBasisPoints=vat is int?vat:null;
      _error=null;
    });
    if(lines.any((x)=>x.unitPriceMinor==null||x.quantity<=0)){
      _notice('Source price or quantity is missing. Enter it before saving.');
    }
  }

  Future<void> _chooseClient() async {
    if (_pickingClient || _saving || _persistedInvoice != null) return;
    _pickingClient = true;
    final company = ActiveCompanySession.companyId;
    try {
      final clients = await RemoteClientRepository.shared.listClients();
      if (!mounted || company != ActiveCompanySession.companyId) return;
      final client = await Sign2DigitalSelectionSheet.showCustom<ClientProfile>(context: context,
        title: 'Select Client', subtitle: 'Choose the client for this invoice', icon: Icons.person_outline_rounded,
        builder: (sheet) => clients.isEmpty ? const Padding(padding: EdgeInsets.all(20), child: LocalizedUiText('No clients available')) : ListView.builder(
          shrinkWrap: true, itemCount: clients.length, itemBuilder: (_, i) => ListTile(
            title: Text(clients[i].companyName), subtitle: Text(clients[i].email.isEmpty ? clients[i].phone : clients[i].email),
            selected: clients[i].id == _clientId, onTap: () => Navigator.of(sheet).pop(clients[i]))));
      if (client == null || !mounted || company != ActiveCompanySession.companyId) return;
      final changing = _clientId != null && _clientId != client.id;
      if (changing && widget.initialInvoice != null && (_quoteSourceLocked || _job != null || _inheritedPhotos.isNotEmpty)) {
        _notice('The client of a linked invoice cannot be changed.'); return;
      }
      if (changing && (_quoteSourceLocked || _job != null)) {
        final confirmed = await Sign2DigitalConfirmationDialog.show(context,
          title: 'Change Client?', message: 'Changing the client removes the linked quote or job and imported work. Add the work for the new client.',
          confirmLabel: 'Change Client');
        if (!confirmed || !mounted || company != ActiveCompanySession.companyId) return;
        setState(() { _job = null; _sourceQuoteId = null; _sourceAddendaIds = []; _sourceVatBasisPoints = null;
          _items.clear(); _itemPhotos.clear(); _inheritedPhotos.clear(); _availableDepositCandidates = []; _depositPaidMinor = 0; _notes.clear(); });
      }
      setState(() {
        // Clear locally added photos only on an actual client change.
        if (changing && !_quoteSourceLocked && _job == null) {
          _itemPhotos.clear();
        }
        if (changing) { _manualVatBasisPoints = null; _specialInstructions = ''; _logoMode = 'auto'; _documentLogo = null; }
        _selectedClient = client;
        _client.text = client.companyName.isEmpty ? client.fullName : client.companyName;
        _error = null;
      });
    } catch (_) { if (mounted) _notice('Unable to load clients. Please try again.'); }
    finally { _pickingClient = false; }
  }

  Future<void> _chooseJob() async {
    if (_pickingJob || _saving || _persistedInvoice != null) return;
    _pickingJob = true;
    final company = ActiveCompanySession.companyId;
    final fixedJobId = widget.initialInvoice?.jobId ?? (_quoteSourceLocked ? (widget.sourceQuote?.jobId ?? (widget.sourceQuote == null ? _job?.id : null)) : null);
    final search = TextEditingController();
    try {
      final job = await Sign2DigitalSelectionSheet.showCustom<JobModel>(
        title: 'Select Job / Project',
        icon: Icons.work_outline_rounded,
        subtitle: 'Search jobs for your invoice',
        context: context, isScrollControlled: true,
        builder: (sheet) => StatefulBuilder(
          builder: (sheet, update) => SafeArea(child: SizedBox(
            height: MediaQuery.sizeOf(sheet).height * .65,
            child: Column(children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
                child: TextField(
                  key: const Key('invoice-job-search'),
                  controller: search,
                  onChanged: (_) => update(() {}),
                  decoration: const InputDecoration(hintText: 'Search jobs'),
                )),
              Expanded(child: ListView(children: [
                for (final item in _jobs.where((j) => j.category != JobCategory.archived && j.matches(search.text) &&
                    (fixedJobId == null || j.id == fixedJobId) &&
                    (!_quoteSourceLocked || j.clientId == _clientId) &&
                    (widget.initialInvoice == null || j.id == widget.initialInvoice!.jobId)))
                  ListTile(
                    key: Key('invoice-pick-job-${item.id}'),
                    selected: _job?.id == item.id,
                    trailing: _job?.id == item.id
                        ? const Icon(Icons.check_circle_rounded,
                            color: AppColors.primary) : null,
                    title: Text(item.title), subtitle: Text(item.referenceNumber),
                    onTap: () => Navigator.of(sheet).pop(item),
                  ),
              ])),
            ]),
          )),
        ),
      );
      if (job != null && mounted && company == ActiveCompanySession.companyId && job.id != _job?.id) {
        final changingClient = _clientId != null && _clientId != job.clientId;
        final changingSourceJob = _sourceAddendaIds.isNotEmpty && _job?.id != job.id;
        if (changingClient || changingSourceJob) {
          final confirmed = await Sign2DigitalConfirmationDialog.show(context,
            title: 'Change Client?', message: 'Changing the client removes the linked quote or job and imported work. Add the work for the new client.',
            confirmLabel: 'Change Client');
          if (!confirmed || !mounted || company != ActiveCompanySession.companyId) return;
        }
        setState(() {
          if (changingClient) { _specialInstructions = ''; _logoMode = 'auto'; _documentLogo = null; }
          if (changingClient || changingSourceJob) {
            _items.clear(); _itemPhotos.clear(); _inheritedPhotos.clear(); _notes.clear(); _sourceQuoteId = null;
            _sourceAddendaIds = []; _sourceVatBasisPoints = null;
          }
          if (_selectedClient?.id != job.clientId) {
            _selectedClient = null;
            _manualVatBasisPoints = null;
          }
          _job = job;
          _client.text = job.clientName;
          if (!_quoteSourceLocked && _notes.text.trim().isEmpty) _notes.text = job.description;
          _voiceJobHint = null; _error = null; _depositPaidMinor = 0;
          _availableDepositCandidates = [];
        });
        await _loadClientDetails();
        if (mounted && company == ActiveCompanySession.companyId && _job?.id == job.id) await _refreshDeposits(job.id);
      }
    } finally {
      _pickingJob = false;
      search.dispose();
    }
  }

  Future<void> _refreshDeposits(String jobId) async {
    try {
      if(_repository is RemoteInvoiceRepository){
        final id=int.tryParse(jobId);
        if(id==null||id<1){
          throw StateError('Saved job reference is required.');
        }
        if(_invoiceType=='deposit'){
          if(mounted && _job?.id==jobId){
            setState((){
              _depositPaidMinor=0;
              _availableDepositCandidates=[];
            });
          }
          return;
        }
        final saved=widget.initialInvoice;
        // An existing draft's allocations are reserved by its own invoice;
        // they are excluded from the general available-deposit endpoint.
        if(saved!=null && saved.jobId==jobId &&
            saved.sourceQuoteId==widget.initialInvoice?.sourceQuoteId){
          if(mounted&&_job?.id==jobId){
            setState(()=>_depositPaidMinor=saved.depositPaidMinor);
          }
          return;
        }
        final candidates=await _repository.availableDepositCandidates(id);
        if(mounted&&_job?.id==jobId){
          setState((){
            _availableDepositCandidates=candidates;
            _depositPaidMinor=0;
          });
        }
        return;
      }
      final data = await _deposits.listDeposits();
      final amount = data.where((deposit) =>
          deposit.jobId == jobId &&
          deposit.status == DepositStatus.received &&
          deposit.amount.isFinite && deposit.amount > 0)
          .fold<int>(0, (sum, deposit) =>
              sum + (deposit.amount * 100).round());
      if (mounted && _job?.id == jobId) {
        setState(() => _depositPaidMinor = amount);
      }
    } catch (_) {
      if (mounted && _job?.id == jobId) {
        setState(() => _depositPaidMinor = 0);
        _notice('Recorded deposits could not be loaded.');
      }
    }
  }

  Future<void> _pickDate({required bool issue}) async {
    final initial = (issue ? _issueDate : _dueDate) ?? DateTime.now();
    final date = await (widget.datePicker?.call(context, initial) ??
        showDatePicker(
          context: context,
          initialDate: initial,
          firstDate: DateTime(2000),
          lastDate: DateTime(2100),
        ));
    if (date != null && mounted) {
      setState(() {
        if (issue) { _issueDate = date; } else { _dueDate = date; }
        _error = null;
      });
    }
  }

  // Recorded expenses are CHF; copy billable data, not private receipts.
  bool get _canImportExpense => widget.currency.toUpperCase() == 'CHF' &&
      ActiveCompanySession.canRead('expenses');

  Future<ExpenseRecord?> _chooseExpense(BuildContext origin) async {
    final repository = widget.expenseRepository ??
        (MobileAuthRepository.shared.isSignedIn
            ? RemoteExpenseRepository.shared : const DemoExpenseRepository());
    final company = ActiveCompanySession.companyId;
    final job = _job;
    final records = await repository.listExpenses();
    if (!mounted || !origin.mounted || company != ActiveCompanySession.companyId ||
        job?.id != _job?.id || !_canImportExpense) return null;
    final choices = records.where((expense) =>
      expense.amount.isFinite && expense.amount > 0 &&
      (job == null || expense.jobId == job.id)
    ).toList()..sort((a, b) => b.date.compareTo(a.date));
    return Sign2DigitalSelectionSheet.showCustom<ExpenseRecord>(
      context: origin, title: 'Select Expense', icon: Icons.receipt_outlined,
      subtitle: 'Choose an existing expense',
      builder: (sheet) => choices.isEmpty
          ? const Padding(padding: EdgeInsets.all(20),
              child: LocalizedUiText('No matching expenses found.'))
          : ListView.separated(
              shrinkWrap: true,
              itemCount: choices.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final expense = choices[i];
                return ListTile(
                  key: Key('invoice-expense-${expense.id}'),
                  leading: const Icon(Icons.receipt_outlined, color: AppColors.primary),
                  title: Text(expense.title),
                  subtitle: Text([
                    if (expense.job.trim().isNotEmpty) expense.job,
                    AppDisplayFormats.longDate(sheet, expense.date),
                  ].join(' • ')),
                  trailing: Text(_money((expense.amount * 100).round())),
                  onTap: () => Navigator.of(sheet).pop(expense),
                );
              },
            ),
    );
  }

  Future<void> _editItem([int? index]) async {
    final previous = index == null ? null : _items[index];
    // Let FormFields own their editing controllers until the sheet route
    // finishes its exit animation. Disposing temporary controllers when the
    // Navigator.pop future completes can rebuild still-visible TextFields
    // against disposed controllers on iOS.
    final parts = (previous?.description ?? '').split('\n');
    var title = parts.first;
    final existingDescription = parts.skip(1).join('\n');
    final selectedPhotos = <LocalJobPhotoSelection>[...?_itemPhotos[previous]];
    var picking = false;
    var expenseLoaded = false;
    var fieldRevision = 0;
    final company = ActiveCompanySession.companyId;
    var quantity = previous?.quantity.toString() ?? '1';
    var price = previous?.unitPriceMinor == null ? ''
        : (previous!.unitPriceMinor! / 100).toStringAsFixed(2);
    String? error;
    Future<void> pick(BuildContext sheet, StateSetter update, {required bool camera}) async {
      if (picking) return;
      update(() { picking = true; error = null; });
      try {
        final List<LocalJobPhotoSelection> picked;
        if (camera) {
          final photo = await _photoSource.camera();
          picked = photo == null ? [] : [photo];
        } else { picked = await _photoSource.upload(); }
        if (!mounted || !sheet.mounted || company != ActiveCompanySession.companyId) return;
        final next = [...selectedPhotos];
        final other = [..._inheritedPhotos, ..._items.where((item) => !identical(item, previous)).expand((item) => _itemPhotos[item] ?? const <LocalJobPhotoSelection>[])];
        final seen = [...other, ...next].map((p) => sha256.convert(p.bytes).toString()).toSet();
        for (final photo in picked) {
          DeviceJobPhotoSource.validate(photo.name, photo.bytes);
          if (photo.bytes.length > 10 * 1024 * 1024) throw const FormatException('Invoice attachment exceeds 10 MB.');
          if (!seen.add(sha256.convert(photo.bytes).toString())) continue;
          if (other.length + next.length >= _maxPhotos) throw const FormatException('Maximum 20 attachments.');
          next.add(photo);
        }
        update(() => selectedPhotos..clear()..addAll(next));
      } catch (e) {
        if (sheet.mounted) update(() => error = e is FormatException ? e.message : 'Photo could not be saved. Try again or check permissions.');
      } finally { if (sheet.mounted) update(() => picking = false); }
    }
    await showSign2DigitalBottomSheet<void>(
        context: context, isScrollControlled: true, allowExpandedHeight: true,
        builder: (sheet) => StatefulBuilder(
          builder: (sheet, update) => SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 20, 20,
                MediaQuery.viewInsetsOf(sheet).bottom + 20),
              child: SingleChildScrollView(primary: false, child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: Text(
                        AppStrings.of(sheet).tr(index == null ? 'Add Additional Item' : 'Edit invoice item'),
                        key: const Key('invoice-item-editor-title'),
                        style: const TextStyle(fontFamily: 'Inter',
                          fontSize: 18, color: AppColors.dark,
                          fontWeight: FontWeight.w600),
                      )),
                      if (index == null && _canImportExpense) ...[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: (MediaQuery.sizeOf(sheet).width - 40) * .46,
                          ),
                          child: TextButton.icon(
                      key: const Key('invoice-add-expense'),
                      style: TextButton.styleFrom(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.fromLTRB(4, 8, 0, 8),
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: picking ? null : () async {
                        update(() { picking = true; error = null; });
                        try {
                          final expense = await _chooseExpense(sheet);
                          if (expense == null || !mounted || !sheet.mounted ||
                              company != ActiveCompanySession.companyId ||
                              !_canImportExpense) return;
                          final description = expense.description.trim().isNotEmpty
                              ? expense.description.trim() : expense.title.trim();
                          final amount = (expense.amount * 100).round();
                          if (_items.any((item) => item.description == description &&
                              item.quantity == 1 && item.unitPriceMinor == amount)) {
                            update(() => error = 'This expense is already in the invoice.');
                            return;
                          }
                          update(() {
                            title = description;
                            quantity = '1';
                            price = expense.amount.toStringAsFixed(2);
                            expenseLoaded = true;
                            fieldRevision++;
                          });
                        } catch (_) {
                          if (sheet.mounted) update(() => error = 'Unable to load expenses.');
                        } finally {
                          if (sheet.mounted) update(() => picking = false);
                        }
                      },
                      icon: const Icon(Icons.receipt_outlined, color: AppColors.primary, size: 18),
                      label: const LocalizedUiText('Add Expense',
                        style: TextStyle(color: AppColors.primary,
                          fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600)),
                    )
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 15),
                  if (expenseLoaded) ...[
                    const LocalizedUiText('Review the expense amount and invoice VAT before adding.',
                      style: TextStyle(fontFamily: 'Inter', fontSize: 12,
                        color: AppColors.secondaryText)),
                    const SizedBox(height: 12),
                  ],
                  KeyedSubtree(key: ValueKey(fieldRevision), child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Sign2DigitalInputField(inputKey: const Key('invoice-item-description'),
                    label: 'Title', hintText: 'Title', iconAsset: '',
                    leadingIcon: Icons.description_outlined, initialValue: title,
                    onChanged: (value) => title = value),
                  const SizedBox(height: 15),
                  Sign2DigitalInputField(inputKey: const Key('invoice-item-quantity'),
                    label: 'Quantity', hintText: '1', iconAsset: '',
                    leadingIcon: Icons.numbers, initialValue: quantity,
                    keyboardType: TextInputType.number, onChanged: (value) => quantity = value),
                  const SizedBox(height: 15),
                  Sign2DigitalInputField(inputKey: const Key('invoice-item-unit-price'),
                    label: AppStrings.of(sheet).format('Unit Price ({currency})', {'currency': widget.currency}),
                    hintText: 'Leave blank if not priced', iconAsset: '', leadingIcon: Icons.payments_outlined,
                    initialValue: price, keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (value) => price = value),
                    ],
                  )),
                  const SizedBox(height: 15),
                  _photoGrid(selectedPhotos, onRemove: picking ? null : (i) => update(() => selectedPhotos.removeAt(i))),
                  if (selectedPhotos.isNotEmpty) const SizedBox(height: 12),
                  IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(child: Sign2DigitalPhotoSourceCard(key: const Key('invoice-item-upload'),
                      decoration: Sign2DigitalQuoteShadowPanel.decoration, title: 'Upload', description: 'Choose existing photos',
                      iconAsset: 'assets/icons/cloud-upload-outlined.svg', enabled: !picking, onTap: () => pick(sheet, update, camera: false))),
                    const SizedBox(width: 16),
                    Expanded(child: Sign2DigitalPhotoSourceCard(key: const Key('invoice-item-camera'),
                      decoration: Sign2DigitalQuoteShadowPanel.decoration, title: 'Camera', description: 'Take a photo',
                      iconAsset: 'assets/icons/camera-outlined.svg', enabled: !picking, onTap: () => pick(sheet, update, camera: true))),
                  ])),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(AppStrings.of(sheet).tr(error!), style:
                      const TextStyle(color: Color(0xFFB42318))),
                  ],
                  const SizedBox(height: 15),
                  Row(children: [
                    if (index != null) ...[
                      TextButton(
                        key: const Key('invoice-item-remove'),
                        onPressed: () {
                          if (picking) return;
                          setState(() { _itemPhotos.remove(_items[index]); _items.removeAt(index); });
                          Navigator.of(sheet).pop();
                        }, child: const LocalizedUiText('Remove')),
                      const Spacer(),
                    ],
                    Expanded(child: Sign2DigitalPrimaryButton(
                      key: const Key('invoice-item-apply'),
                      label: index == null ? 'Add Additional Item' : 'Update item',
                      labelWeight: FontWeight.w600,
                      enabled: !picking,
                      onPressed: () {
                        final qty = int.tryParse(quantity.trim());
                        final unit = price.trim().isEmpty
                            ? null : parseQuoteMinorUnits(price.trim());
                        if (title.trim().isEmpty ||
                            qty == null || qty <= 0 || qty > 100000 ||
                            (price.trim().isNotEmpty && unit == null)) {
                          update(() => error =
                            'Enter a title, valid quantity and price.');
                          return;
                        }
                        final value = InvoiceLineItem(
                          description: [title.trim(), if (existingDescription.trim().isNotEmpty) existingDescription.trim()].join('\n'),
                          quantity: qty, unitPriceMinor: unit);
                        setState(() {
                          if (index == null) { _items.add(value); }
                          else { _itemPhotos.remove(_items[index]); _items[index] = value; }
                          _itemPhotos[value] = List.of(selectedPhotos);
                          _error = null;
                        });
                        Navigator.of(sheet).pop();
                      },
                    )),
                  ]),
                ],
              )),
            ),
          ),
        ),
      );
  }

  Future<void> _applyVoice(InvoiceVoiceSuggestion result) async {
    if (!mounted) { return; }
    final company = ActiveCompanySession.companyId;
    // A verified source controls identity and pricing context. Voice adds work, not a replacement quotation.
    if (_quoteSourceLocked || _sourceAddendaIds.isNotEmpty) {
      setState(() {
        _items.addAll(result.items.map((line) => InvoiceLineItem(description: line.description,
          quantity: line.quantity, unitPriceMinor: line.unitPriceMinor)));
        if (result.notes?.trim().isNotEmpty == true) {
          _notes.text = [_notes.text.trim(), result.notes!.trim()].where((s) => s.isNotEmpty).join('\n');
        }
        _error = null;
      });
      return;
    }
    JobModel? matched;
    final reference = result.jobReference?.toLowerCase();
    if (reference != null) {
      for (final job in _jobs) {
        if (job.id.toLowerCase() == reference ||
            job.title.toLowerCase() == reference ||
            job.referenceNumber.toLowerCase() == reference) {
          matched = job;
          break;
        }
      }
    }
    // Do not allow dictated names to silently overwrite a verified customer or job.
    if (_repository is RemoteInvoiceRepository) {
      if (matched != null && (_clientId != null && _clientId != matched.clientId || _job != null && _job!.id != matched.id || widget.initialInvoice != null && widget.initialInvoice!.jobId != matched.id)) matched = null;
    }
    final matchedJob = matched;
    ClientProfile? suggestedClient;
    if (_repository is RemoteInvoiceRepository && _clientId == null && matchedJob == null && result.clientName?.trim().isNotEmpty == true && ActiveCompanySession.canRead('clients')) {
      try {
        final name = result.clientName!.trim().toLowerCase();
        final matches = (await RemoteClientRepository.shared.listClients()).where((client) =>
          client.companyName.trim().toLowerCase() == name || client.fullName.trim().toLowerCase() == name).toList();
        if (matches.length == 1) suggestedClient = matches.single;
      } catch (_) { /* An unmatched name must be selected explicitly. */ }
      if (!mounted || company != ActiveCompanySession.companyId) return;
    }
    final matchedClient = suggestedClient;
    final conflicts = <bool>[
      matched != null && _job != null && _job!.id != matched.id,
      _repository is! RemoteInvoiceRepository && result.clientName != null && _client.text.trim().isNotEmpty &&
          _client.text.trim() != result.clientName,
      result.iban != null && _iban.text.trim().isNotEmpty &&
          _iban.text.trim() != result.iban,
      result.issueDate != null && _issueDate != null &&
          _issueDate != result.issueDate,
      result.dueDate != null && _dueDate != null &&
          _dueDate != result.dueDate,
      result.notes != null && _notes.text.trim().isNotEmpty &&
          _notes.text.trim() != result.notes,
      result.items.isNotEmpty && _items.isNotEmpty,
    ].contains(true);
    var replace = false;
    if (conflicts) {
      replace = await Sign2DigitalConfirmationDialog.show(
        context,
        title: 'Replace Entered Values?',
        message: 'AI found different details. Keep your existing values '
          'or replace them with the recording.',
        cancelLabel: 'Keep Existing',
        confirmLabel: 'Replace',
        icon: Icons.mic_outlined,
        cancelKey: const Key('invoice-ai-keep'),
        confirmKey: const Key('invoice-ai-replace'),
      );
    }
    if (!mounted || company != ActiveCompanySession.companyId) return;
    setState(() {
      if (matchedClient != null && _clientId == null) {
        _selectedClient = matchedClient;
        _client.text = matchedClient.companyName.isEmpty ? matchedClient.fullName : matchedClient.companyName;
      }
      if (matchedJob != null && (replace || _job == null)) {
        _job = matchedJob;
        if (_repository is RemoteInvoiceRepository) {
          _client.text = matchedJob.clientName;
          if (_selectedClient?.id != matchedJob.clientId) _selectedClient = null;
          if (_notes.text.trim().isEmpty) _notes.text = matchedJob.description;
        }
        _depositPaidMinor = 0;
        _availableDepositCandidates = [];
      }
      if (_repository is! RemoteInvoiceRepository && result.clientName != null &&
          (replace || _client.text.trim().isEmpty)) {
        _client.text = result.clientName!;
      }
      // Banking instructions are configured centrally, never by AI.
      if (result.issueDate != null && (replace || _issueDate == null)) {
        _issueDate = result.issueDate;
      }
      if (result.dueDate != null && (replace || _dueDate == null)) {
        _dueDate = result.dueDate;
      }
      if (result.notes != null &&
          (replace || _notes.text.trim().isEmpty)) {
        _notes.text = result.notes!;
      }
      if (result.items.isNotEmpty && (replace || _items.isEmpty)) {
        _itemPhotos.clear();
        _items
          ..clear()
          ..addAll(result.items.map((line) => InvoiceLineItem(
            description: line.description,
            quantity: line.quantity,
            unitPriceMinor: line.unitPriceMinor)));
      }
      _error = null;
      _voiceJobHint = matched == null ? result.jobReference : null;
    });
    if (matchedJob != null && _job?.id == matchedJob.id) {
      await _loadClientDetails();
      if (mounted && company == ActiveCompanySession.companyId && _job?.id == matchedJob.id) await _refreshDeposits(matchedJob.id);
    }
    if (reference != null && matched == null) {
      _notice('Select the matching job for ${result.jobReference}.');
    }
  }

  Future<void> _voice() async {
    if (_voiceOpen || _saving) { return; }
    _voiceOpen = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: const Color(0x80000000),
        builder: (_) => AiVoiceFlowDialog(
          recorder: widget.voiceRecorderFactory?.call() ??
              LocalVoiceRecorderService(),
          extraction: OpenAiVoiceJobExtractionService(),
          recordingTitle: 'Record Invoice Details',
          onAudioProcessed: (path) async {
            // Production requests OpenAI via authenticated Laravel.
            // No temporary API key is requested or handled by the app.
            final result = await (widget.voiceExtractionService ??
                RemoteInvoiceVoiceExtractionService()).extract(path);
            await _applyVoice(result);
          },
        ),
      );
    } finally {
      _voiceOpen = false;
    }
  }

  bool get _dirty => _job != null || _client.text.trim().isNotEmpty ||
      _iban.text.trim().isNotEmpty || _issueDate != null ||
      _dueDate != null || _items.isNotEmpty || _notes.text.trim().isNotEmpty || _specialInstructions.trim().isNotEmpty;

  Future<bool> _confirmDiscard() async {
    if (_saving) { return false; }
    if (!_dirty) { return true; }
    return Sign2DigitalConfirmationDialog.show(
      context,
      matchDocumentActions: true,
      title: 'Discard Invoice?',
      message: 'Unsaved invoice details will be lost.',
      cancelLabel: 'Keep Editing',
      confirmLabel: 'Discard',
      icon: Icons.delete_outline,
      confirmKey: const Key('invoice-discard-confirm'),
    );
  }

  Future<void> _cancel() async {
    if (_leaving || _saving || _uploadingCompanyLogo || _loadingDefaults ||
        _openingQrBilling || _pickingJob || _pickingClient || _pickingVat || _voiceOpen) return;
    _leaving = true;
    try {
      if (_persistedInvoice != null && !_photosPending) {
        Navigator.of(context).pop(_persistedInvoice);
        return;
      }
      if (_repository is RemoteInvoiceRepository &&
          (_items.isNotEmpty || _photosPending)) {
        // Reuse the exact validated create/update and existing request key.
        // On success _save pops with the authoritative draft. On failure
        // retain the editor and require explicit confirmation before leaving.
        await _save();
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      }
      if (await _confirmDiscard() && mounted) {
        Navigator.of(context).pop(_persistedInvoice);
      }
    } finally {
      _leaving = false;
    }
  }

  List<LocalJobPhotoSelection> _sourcePhotos(QuoteReviewDraft? quote) {
    final photos = <LocalJobPhotoSelection>[];
    final seen = <String>{};
    for (final item in quote?.items ?? <QuoteReviewWorkItem>[]) {
      for (final encoded in item.photos) {
        final bytes = base64Decode(encoded);
        if (!seen.add(sha256.convert(bytes).toString())) continue;
        final png = bytes.length > 3 && bytes[0] == 137 && bytes[1] == 80;
        final index = photos.length + 1;
        photos.add(LocalJobPhotoSelection(name: 'quote-photo-$index.${png ? 'png' : 'jpg'}',
          bytes: bytes, sourceKey: 'quote-photo-$index'));
      }
    }
    return photos;
  }

  InvoiceRecord? _draft({ClientProfile? client}) {
    final job = _job, issued = _issueDate, due = _dueDate;
    final subtotal = _subtotalMinor;
    final total = _totalMinor;
    if ((job == null && !_standaloneQuoteInvoice && (_repository is! RemoteInvoiceRepository || _clientId == null)) || _client.text.trim().isEmpty) {
      setState(() => _error = 'Select a client and a job if required.');
      return null;
    }
    if (issued == null || due == null || due.isBefore(issued)) {
      setState(() => _error = 'Select valid dates (due date not before issue date).');
      return null;
    }
    if (_iban.text.trim().isNotEmpty && !isValidInvoiceIban(_iban.text)) {
      setState(() => _error = 'Enter a valid IBAN or leave it blank.');
      return null;
    }
    if ((_repository is! RemoteInvoiceRepository && _number.text.trim().isEmpty) ||
        _vatBasisPoints < 0 || _vatBasisPoints > 10000 ||
        subtotal == null || total == null || total <= 0 ||
        _items.any((item) => !item.valid)) {
      setState(() => _error = 'Price every line item and check the invoice totals.');
      return null;
    }
      final initial = widget.initialInvoice;
      return InvoiceRecord(
        id: _draftId,
        number: _number.text.trim(),
        project: job?.title ?? initial?.project ?? '', jobId: job?.id,
        clientId: _clientId,
        clientName: _client.text.trim(),
        amount: total / 100,
        date: issued, dueDate: due,
        status: initial?.status ?? InvoiceStatus.draft,
        manuallyPaidAt: initial?.manuallyPaidAt,
        sentAt: initial?.sentAt,
        history: initial?.history ?? const [],
        payments: initial?.payments ?? const [],
        demoOnly: initial?.demoOnly ??
            (_repository is! RemoteInvoiceRepository),
        iban: _iban.text.trim(), payment: _payment?.copy(),
        notes: _notes.text.trim(),
        specialInstructions: _specialInstructions.trim(),
        logoMode: _logoMode, documentLogo: _documentLogo,
         terms: DocumentPreferences.render(_invoiceTerms == _sampleTerms ? AppStrings.of(context).tr(_sampleTerms) : _invoiceTerms, {
           'client': _client.text.trim(), 'date': DocumentPreferences.date(due),
           'amount': quoteMoney(total, widget.currency),
         }),
        currency: widget.currency,
        vatBasisPoints: _vatBasisPoints,
        depositPaidMinor: _appliedDepositMinor,
        items: List<InvoiceLineItem>.unmodifiable(_items),
        invoiceType:_invoiceType,
        lockVersion:initial?.lockVersion??0,
        lifecycleStatus:initial?.lifecycleStatus??'draft',
        sourceQuoteId:_sourceQuoteId,

        sourceAddendaIds:_sourceAddendaIds,
        billingAddress: _selectedClient?.address ?? (_quoteSourceLocked ? widget.sourceQuote?.billingAddress : null) ?? initial?.billingAddress ?? client?.address ?? '',
        clientEmail: _selectedClient?.email ?? (_quoteSourceLocked ? widget.sourceQuote?.clientEmail : null) ?? initial?.clientEmail ?? client?.email ?? '',
        clientPhone: _selectedClient?.phone ?? (_quoteSourceLocked ? widget.sourceQuote?.clientPhone : null) ?? initial?.clientPhone ?? client?.phone ?? '',
        photos: List.unmodifiable(_allPhotos),
      );
  }

  Future<void> _previewDraft() async {
    if (_saving || _loadingDefaults || _openingQrBilling || _uploadingCompanyLogo) return;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      if (_persistedInvoice != null && _repository is RemoteInvoiceRepository) {
        final saved = await _repository.invoiceDetail(_persistedInvoice!.id, includeAttachments: !_photosPending);
        if (!mounted) return;
        await Sign2DigitalNavigation.open<void>(context, InvoicePreviewScreen(invoice: _photosPending ? saved.withPhotos(_allPhotos) : saved, repository: _repository, creationPreview: true, hasUnsavedChanges: _photosPending));
        return;
      }
      ClientProfile? client;
      final company = ActiveCompanySession.companyId;
      final jobId = _job?.id;
      if (_repository is RemoteInvoiceRepository && widget.sourceQuote == null && widget.initialInvoice == null && ActiveCompanySession.canRead('clients')) {
        final id = int.tryParse(_job?.clientId ?? '');
        if (id != null) {
          setState(() => _saving = true);
          try { client = await RemoteClientRepository.shared.getClient(id); }
          finally { if (mounted) setState(() => _saving = false); }
          if (!mounted || company != ActiveCompanySession.companyId || jobId != _job?.id) return;
        }
      }
      if (client != null && _selectedClient == null) setState(() => _selectedClient = client);
      if (_repository is RemoteInvoiceRepository) {
        final selectedId = _clientId;
        final resolved = await resolveDraftDocumentLogo(_logoMode, _documentLogo, selectedId);
        if (!mounted || company != ActiveCompanySession.companyId || selectedId != _clientId) return;
        _documentLogo = resolved;
      }
      final draft = _draft(client: client);
      if (draft == null) return;
      setState(() => _error = null);
      await Sign2DigitalNavigation.open<void>(context, InvoicePreviewScreen(
        invoice: draft, repository: _repository, creationPreview: true, hasUnsavedChanges: true));
    } catch (_) {
      if (mounted) _notice('Could not open invoice preview.');
    }
  }

  Future<void> _save({bool send = false}) async {
    if (_saving || _loadingDefaults || _openingQrBilling || _uploadingCompanyLogo) return;
    if (_repository is RemoteInvoiceRepository &&
        (_openedCompany == null || _openedCompany != ActiveCompanySession.companyId)) {
      if (mounted) setState(() => _error = 'Company changed while saving the invoice.');
      return;
    }
    if (_defaultsFailed) { await _loadDefaults(); if (!mounted) return; }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() { _saving = true; _error = null; });
    final company = ActiveCompanySession.companyId;
    InvoiceRecord? persisted = _persistedInvoice;
    var stage = 'Save Draft';
    bool active() => mounted && company == ActiveCompanySession.companyId;
    try {
      if (_repository is RemoteInvoiceRepository && widget.initialInvoice == null &&
          !_quoteSourceLocked && _selectedClient == null && _clientId != null &&
          ActiveCompanySession.canRead('clients')) {
        await _loadClientDetails();
        if (!active()) return;
        if (_selectedClient == null) {
          _notice('Unable to load clients. Please try again.');
          return;
        }
      }
      final draft = _draft();
      if (draft == null) return;
      final remote = _repository;
      if (remote is! RemoteInvoiceRepository) {
        if (send) { _notice('Customer delivery requires a connected company.'); return; }
        if (widget.initialInvoice == null) {
          await remote.saveDraft(draft);
          persisted = draft;
        } else {
          persisted = await remote.updateInvoice(draft);
        }
        if (active()) Navigator.of(context).pop(persisted);
        return;
      }
      final saved = _persistedInvoice ?? (widget.initialInvoice == null
          ? await remote.createInvoice(draft, copyQuotePhotos: _quoteSourceLocked)
          : await remote.updateInvoice(draft));
      _persistedInvoice = saved;
      persisted = saved;
      if (!active()) return;
      if (_newPhotos.isNotEmpty && saved.lifecycleStatus == 'draft') {
        stage = 'Attached Photos';
        _photosPending = true;
        await remote.appendPhotos(saved.id, _newPhotos);
        if (!active()) return;
        _photosPending = false;
      }
      if (!send) {
        // Return the authoritative saved photos (including any copied quote images).
        var result = saved;
        if (_allPhotos.isNotEmpty) {
          try { result = await remote.invoiceDetail(saved.id); } catch (_) { /* Draft is already saved; refresh on next open. */ }
        }
        if (!active()) return;
        _notice('Invoice draft saved.');
        Navigator.of(context).pop(result);
        return;
      }
      stage = 'Load invoice';
      var current = await remote.invoiceDetail(saved.id, includeAttachments: false);
      persisted = current;
      if (!active()) return;
      if (current.clientEmail.trim().isEmpty) {
        setState(() => _error = 'Add a customer email address before sending the invoice.');
        return;
      } else {
        // Send to Customer is the explicit delivery action. No extra invoice screen.
        // Laravel renders the saved invoice and company email template at delivery.
          stage = 'Approve Invoice';
          if (current.lifecycleStatus == 'draft') current = await remote.approveInvoice(current.id);
          persisted = current;
          _persistedInvoice = current;
          if (!active()) return;
          stage = 'Send to Customer';
          if (!current.deliveryConfirmed) await remote.sendIssuedInvoice(current.id, recipientEmail: current.clientEmail,
            mode: 'pdf');
          if (!active()) return;
          stage = 'Verify invoice delivery';
          current = await remote.invoiceDetail(current.id, includeAttachments: false);
          persisted = current;
          _persistedInvoice = current;
          if (!active()) return;
          if (!current.deliveryConfirmed) throw StateError('Invoice delivery status not verified.');
          final delivered = current;
          await Sign2DigitalNavigation.open<void>(context, DocumentSignedSuccessScreen.created(
            title: 'Invoice Created!', documentLabel: 'Invoice',
            number: delivered.number, projectName: delivered.clientName,
            sent: true, createdAt: delivered.createdAt ?? delivered.sentAt,
            createdBy: delivered.createdBy,
            onClose: () {
              if (!Sign2DigitalNavigation.selectDashboardTab(context, 0)) {
                Navigator.of(context).pop();
              }
            },
            onPreviewQuote: (successContext) async {
              final detail = await remote.invoiceDetail(delivered.id);
              if (!successContext.mounted) return;
              await Sign2DigitalNavigation.open<void>(successContext, InvoicePreviewScreen(
                invoice: detail, repository: remote, creationPreview: true));
            },
          ));
          if (active() && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.of(context).pop(delivered);
          }
          return;
      }
    } catch (error) {
      if (!active()) return;
      if (persisted != null) {
        // Never resubmit the creation request after a successful save.
        _persistedInvoice = persisted;
        if (!await Sign2DigitalSubscriptionGate.handle(context, error) && active()) {
          if (error is SignApiException && error.statusCode == 429) {
            setState(() => _error = 'Invoice saved. Please wait a minute, then tap Send to Customer again.');
            return;
          }
          final reason = error is SignApiException ? error.message : AppStrings.of(context).tr('Unable to confirm invoice delivery.');
          final status = error is SignApiException && error.statusCode != null ? ' (HTTP ${error.statusCode})' : '';
          setState(() => _error = '${AppStrings.of(context).tr(stage)}: $reason$status');
        }
      } else if (!await Sign2DigitalSubscriptionGate.handle(context, error) && active()) {
        setState(() => _error = 'Could not save the invoice. Review the details and try again.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _photoGrid(List<LocalJobPhotoSelection> photos, {
    void Function(int)? onRemove,
    bool Function(LocalJobPhotoSelection)? canRemove,
  }) {
    final images = photos.where((p) => !p.name.toLowerCase().endsWith('.pdf')).toList();
    if (images.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, bounds) {
      final width = (bounds.maxWidth - 16) / 3;
      return Wrap(spacing: 8, runSpacing: 8, children: [
        for (final photo in images) SizedBox(width: width, child: Sign2DigitalPhotoPreview(
          key: ValueKey('invoice-photo-${photo.sourceKey}'),
          bytes: photo.bytes, showDemo: false, compactTile: true,
          showRemove: onRemove != null && (canRemove?.call(photo) ?? true),
          onRemove: () => onRemove?.call(photos.indexOf(photo)))),
      ]);
    });
  }

  Widget _invoicePhotos() {
    final photos = _allPhotos;
    return Column(key: const Key('invoice-create-photo-gallery'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const LocalizedUiText('Attached Photos', style: TextStyle(fontFamily: 'Inter', fontSize: 16,
        fontWeight: FontWeight.w600, color: AppColors.dark)),
      const SizedBox(height: 10),
      _photoGrid(photos,
        canRemove: (photo) => _persistedInvoice == null && !_saving && _newPhotos.contains(photo),
        onRemove: (index) {
          if (_persistedInvoice != null || _saving) return;
          final photo = photos[index];
          setState(() {
            for (final attached in _itemPhotos.values) {
              attached.remove(photo);
            }
          });
        }),
    ]);
  }

  Widget _itemsTable() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Sign2DigitalDocumentItemsTable(
        key: const Key('invoice-items-table'),
        // A new invoice is genuinely empty. Never display sample items.
        // Preserve explicit existing or imported line items when supplied.
        items: [
          for (final item in _items)
            Sign2DigitalDocumentTableLine(
              description: item.description,
              quantity: item.quantity.toString(),
              unitPrice: _money(item.unitPriceMinor),
              total: _money(item.totalMinor),
            ),
        ],
        onItemTap: _items.isEmpty ? null : (index) => _editItem(index),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (_repository is RemoteInvoiceRepository && !_quoteSourceLocked)
            Flexible(child: TextButton(
              key: const Key('invoice-item-options'),
              onPressed: _chooseInvoiceItemAction,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
              ),
              child: const LocalizedUiText('Import / Type',
                style: TextStyle(fontFamily: 'Inter',
                  color: AppColors.primary, fontSize: 14)),
            )),
          Flexible(child: TextButton.icon(
            key: const Key('invoice-add-item'),
            onPressed: () => _editItem(),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primary,
            ),
            icon: const Icon(Icons.add, color: AppColors.primary),
            label: LocalizedUiText(_items.isEmpty && !_quoteSourceLocked ? 'Add item' : 'Add Additional Item',
              style: TextStyle(fontFamily: 'Inter', fontSize: 14,
                fontWeight: FontWeight.w600, color: AppColors.primary)),
          )),
        ],
      ),
      if (_items.isEmpty)
        const LocalizedUiText('No invoice items added yet.',
          key: Key('invoice-no-items'),
          style: TextStyle(fontFamily: 'Inter', fontSize: 12,
            color: AppColors.secondaryText)),
      if (_items.any((item) => item.totalMinor == null))
        const LocalizedUiText('Unpriced items must be completed before creating.',
          key: Key('invoice-unpriced-notice'),
          style: TextStyle(fontFamily: 'Inter', fontSize: 12,
            color: AppColors.placeholder)),
    ],
  );

  Future<void> _pickInvoiceVat() async {
    if (_pickingVat || _saving || _persistedInvoice != null ||
        _quoteSourceLocked || _sourceVatBasisPoints != null) return;
    _pickingVat = true;
    try {
      final choice = await DocumentVatPicker.show(context, current: _vatBasisPoints);
      if (mounted && choice?.rate != null) {
        setState(() => _manualVatBasisPoints = choice!.rate);
      }
    } finally { _pickingVat = false; }
  }

  Widget _summary() => Align(
    alignment: Alignment.centerRight,
    child: FractionallySizedBox(
      widthFactor: .75,
      child: Column(
        key: const Key('invoice-financial-summary'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Sign2DigitalDocumentAmountRow(
            label: 'Subtotal', value: _money(_subtotalMinor)),
          const SizedBox(height: 15),
          if (_quoteSourceLocked || _sourceVatBasisPoints != null)
            Sign2DigitalDocumentAmountRow(
              label: '${AppStrings.of(context).tr('VAT')} (${quotePercentText(_vatBasisPoints)}%)',
              value: _money(_vatMinor))
          else
            InkWell(
              key: const Key('invoice-edit-vat'),
              onTap: _pickInvoiceVat,
              child: Row(children: [
                const Icon(Icons.edit_outlined, size: 16, color: AppColors.primary),
                const SizedBox(width: 5),
                Expanded(child: Sign2DigitalDocumentAmountRow(
                  label: '${AppStrings.of(context).tr('VAT')} (${quotePercentText(_vatBasisPoints)}%)',
                  value: _money(_vatMinor))),
              ]),
            ),
          const SizedBox(height: 15),
          Sign2DigitalDocumentAmountRow(
            label: 'Total', value: _money(_totalMinor), highlight: true),
          const SizedBox(height: 15),
          Sign2DigitalDocumentAmountRow(
            label: 'Deposit Paid', value: _money(_appliedDepositMinor)),
          const SizedBox(height: 15),
          Sign2DigitalDocumentAmountRow(
            label: 'Amount Due', value: _money(_dueMinor),
            highlight: true),
        ],
      ),
    ),
  );

  Widget _draftAction(String label, Key key, VoidCallback action) => SizedBox(
    height: 48,
    child: OutlinedButton(key: key, onPressed: _saving || _uploadingCompanyLogo ? null : action,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      child: FittedBox(fit: BoxFit.scaleDown, child: LocalizedUiText(label,
        maxLines: 1, softWrap: false,
        style: const TextStyle(fontFamily: 'Inter', fontSize: 16,
          fontWeight: FontWeight.w600, color: AppColors.primary)))),
  );

  Widget _bottomButtons() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
    child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (_error != null) ...[
          LocalizedUiText(_error!, key: const Key('invoice-create-error'),
            style: const TextStyle(fontFamily: 'Inter', color: Color(0xFFB42318))),
          const SizedBox(height: 8),
        ],
        Row(children: [
          Expanded(child: _draftAction(_persistedInvoice == null || _photosPending ? 'Save Draft' : 'Done', const Key('invoice-create-save'), () { if (_persistedInvoice != null && !_photosPending) { Navigator.of(context).pop(_persistedInvoice); } else { _save(); } })),
          const SizedBox(width: 10),
          Expanded(child: _draftAction('Preview', const Key('invoice-create-preview'), _previewDraft)),
        ]),
        const SizedBox(height: 10),
        Sign2DigitalPrimaryButton(key: const Key('invoice-create-send'),
          label: 'Send to Customer', labelWeight: FontWeight.w600,
          loading: _saving, enabled: !_saving && !_loadingDefaults && !_openingQrBilling && !_uploadingCompanyLogo,
          onPressed: () => _save(send: true)),
      ]),
    )),
  );

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.light,
    child: PopScope<Object?>(
      canPop: _repository is! RemoteInvoiceRepository,
      onPopInvokedWithResult: (didPop, _) { if (!didPop && _repository is RemoteInvoiceRepository) _cancel(); },
      child: Scaffold(
    backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: widget.initialInvoice == null ? 'Create Invoice' : 'Edit Invoice', onBack: () { if (!_saving && !_uploadingCompanyLogo) _cancel(); },
        trailing: widget.initialInvoice == null ?
            const SupportAiPromptHint(module: 'invoices') : null),
      Expanded(child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: IgnorePointer(ignoring: _saving || _persistedInvoice != null, child: ListView(
          key: const Key('invoice-create-scroll'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Sign2DigitalAiVoiceButton(onPressed: _voice),
            const SizedBox(height: 20),
            if (_showQrBillingNotice) ...[
              _qrBillingNotice(),
              const SizedBox(height: 20),
            ],
            if (widget.sourceQuote != null && _quoteSourceLocked) ...[
              Text('${AppStrings.of(context).tr('Quote')} # ${widget.sourceQuote!.quoteNumber}',
                style: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, color: AppColors.primary)),
              const SizedBox(height: 20),
            ],
            if (_repository is RemoteInvoiceRepository) ...[
              DocumentLogoControl(mode: _logoMode, logo: _documentLogo,
                enabled: !_saving && !_uploadingCompanyLogo,
                onBusyChanged: (busy) { if (mounted) setState(() => _uploadingCompanyLogo = busy); },
                onChanged: (mode, logo) => setState(() { _logoMode = mode; _documentLogo = logo; })),
              const SizedBox(height: 20),
            ],
            Sign2DigitalSelectionField(
              key: const Key('invoice-create-job'),
              label: 'Job / Project',
              hintText: _voiceJobHint ?? 'e.g, Site renovation',
              iconAsset: 'assets/icons/description.svg',
              value: _job?.title, onTap: _chooseJob,
              trailing: const Icon(Icons.keyboard_arrow_down_rounded,
                color: AppColors.secondaryText)),
            const SizedBox(height: 20),
            if (_repository is RemoteInvoiceRepository) Sign2DigitalSelectionField(
              key: const Key('invoice-create-client'), label: 'Client', hintText: 'Select client', iconAsset: '',
              leadingIcon: Icons.person_outline, value: _client.text.isEmpty ? null : _client.text,
              trailing: const Icon(Icons.keyboard_arrow_down, color: AppColors.placeholder), onTap: _chooseClient,
            ) else Sign2DigitalInputField(
              key: const Key('invoice-create-client'),
              label: 'Client',
              hintText: 'e.g, Marc dupont',
              iconAsset: 'assets/icons/user.svg', controller: _client,
              readOnly: _quoteSourceLocked,
              textCapitalization: TextCapitalization.words),
            const SizedBox(height: 20),
            Text(widget.initialInvoice == null && _persistedInvoice == null
                ? '${AppStrings.of(context).tr('Invoice Number')}: ${AppStrings.of(context).tr('Assigned automatically on save')}'
                : '${AppStrings.of(context).tr('Invoice Number')}: ${(_persistedInvoice ?? widget.initialInvoice)!.number}',
              key: const Key('invoice-auto-number-label'),
              style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
                color: AppColors.secondaryText)),
            const SizedBox(height: 20),
            Sign2DigitalSelectionField(
              key: const Key('invoice-create-date'),
              label: 'Issue Date', hintText: 'August 25, 2026',
              iconAsset: 'assets/icons/calendar-outlined.svg',
              value: _issueDate == null ? null : _dateLabel(_issueDate!),
              onTap: () => _pickDate(issue: true)),
            const SizedBox(height: 20),
            Sign2DigitalSelectionField(
              key: const Key('invoice-create-due-date'),
              label: 'Due Date', hintText: 'August 25, 2026',
              iconAsset: 'assets/icons/calendar-outlined.svg',
              value: _dueDate == null ? null : _dateLabel(_dueDate!),
              onTap: () => _pickDate(issue: false)),
            const SizedBox(height: 20),
            _itemsTable(),
            const SizedBox(height: 10),
            _summary(),
            if (_allPhotos.any((p) => !p.name.toLowerCase().endsWith('.pdf'))) ...[
              const SizedBox(height: 20), _invoicePhotos(),
            ],
            const SizedBox(height: 20),
            // Preserve existing stored notes in the model without exposing
            // a separate notes editor in the simplified invoice flow.
             if (_loadingDefaults) const Center(child: CircularProgressIndicator())
             else if (_defaultsFailed) TextButton(onPressed: _loadDefaults, child: const LocalizedUiText('Tap to retry.'))
             else Sign2DigitalDocumentTextPanel(
               title: 'Terms & Conditions', value: _invoiceTerms,
               toggleKey: const Key('invoice-terms-toggle'), inputKey: const Key('invoice-terms'),
               hint: 'No company terms attached. Enter applicable terms here.',
               onChanged: (value) => _invoiceTerms = value,
             ),
            const SizedBox(height: 15),
            Sign2DigitalSpecialInstructionsPanel(
              keyPrefix: 'invoice', value: _specialInstructions, clientId: _clientId,
              repository: _repository is RemoteInvoiceRepository ? RemoteClientRepository.shared : null,
              onChanged: (value) => setState(() => _specialInstructions = value),
            ),

          ],
        ),
      )))),
      _bottomButtons(),
    ])),
  )));
}
