import 'dart:convert';
import '../../../profile/data/document_preferences_repository.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/widgets/sign2digital_selection_field.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../../clients/data/client_repository.dart';
import '../../../clients/data/remote_client_repository.dart';
import '../../../clients/domain/client_profile.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';
import '../../../../core/navigation/sign2digital_navigation.dart';
import '../../../../core/widgets/sign2digital_subscription_gate.dart';
import '../../../../core/widgets/sign2digital_approved_confirmation.dart';
import '../../../documents/data/remote_document_repository.dart';
import '../../../documents/presentation/screens/document_details_screen.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:sign2digital/core/localization/app_display_formats.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import '../../../documents/data/document_activity_session.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../domain/quote_review_models.dart';
import '../../data/remote_quote_repository.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../widgets/sign2digital_quote_shadow_panel.dart';
import '../../../clients/presentation/widgets/sign2digital_details_tabs.dart';
import '../widgets/sign2digital_quote_work_item_card.dart';
import '../../../jobs/presentation/widgets/sign2digital_photo_source_card.dart';
import 'quote_preview_screen.dart';
import 'add_signature_screen.dart';
import 'document_signed_success_screen.dart';
import '../../data/remote_signature_request_repository.dart';
import '../../domain/quote_document_tracking.dart';
import '../../domain/quote_signature_draft.dart';
import '../../domain/quote_tracking_home_session.dart';
import '../../../../core/services/sign_api_client.dart';
import 'create_quote_screen.dart';
import 'quote_ai_processing_screen.dart';
import '../../domain/quote_draft_input.dart';
import '../../domain/quote_preparation_service.dart';
import '../../services/remote_quote_preparation_service.dart';
import '../../../support/presentation/widgets/support_ai_prompt_hint.dart';

/// UI-only quote review and pricing. No invented AI values or server approval.
class ReviewQuoteScreen extends StatefulWidget {
  const ReviewQuoteScreen({
    super.key, required this.initialDraft,
    this.onSaved, this.onApproved, this.preferInitialDraft = false,
    this.clientRepository,
    this.allowAiCreation = false,
    this.pickPhotoAiImage,
    this.photoAiService,
  });
  final QuoteReviewDraft initialDraft;
  final ValueChanged<QuoteReviewDraft>? onSaved;
  final ValueChanged<QuoteReviewDraft>? onApproved;
  /// Document Details always supplies a fresh server quote, never a stale
  /// in-memory editing snapshot from another visit.
  final bool preferInitialDraft;
  final ClientRepository? clientRepository;
  final bool allowAiCreation;
  final Future<XFile?> Function(ImageSource source)? pickPhotoAiImage;
  final QuotePreparationService? photoAiService;

  @override
  State<ReviewQuoteScreen> createState() => _ReviewQuoteScreenState();
}

class _ReviewQuoteScreenState extends State<ReviewQuoteScreen> {
  late QuoteReviewDraft _draft;
  bool _termsExpanded = false;
  bool _detailsExpanded = true;
  bool _itemsExpanded = true;
  int _nextItemNumber = 0;
  bool _savingToServer = false;
  bool _editingDetails = false;
  bool _aiSelected = false;
  bool _openingPhotoAi = false;
  bool _pickingAttachments = false;
  String? _nextQuoteNumber;
  bool _loadingNumber = false;
  bool _pickingDate = false;
  Future<List<ClientProfile>?>? _clientsFuture;
  int? _clientCompany;
  ClientRepository? get _clientRepository => widget.clientRepository ??
      (_remoteMode ? RemoteClientRepository.shared : null);

  Future<List<ClientProfile>?> _loadClients(ClientRepository repository) async {
    try {
      final clients = await repository.listClients();
      return clients;
    } catch (_) {
      // A failed directory request must never be replaced by demo clients.
      return null;
    }
  }

  bool get _remoteMode => MobileAuthRepository.shared.isSignedIn && !_draft.isDemo;
  bool get _frozenForSending => _remoteMode && _draft.approvedLocally &&
      ['approved', 'sent'].contains(_draft.serverStatus.toLowerCase());

  @override
  void initState() {
    super.initState();
    _draft = widget.preferInitialDraft
        ? widget.initialDraft.copy()
        : QuoteReviewSessionStore.load(widget.initialDraft.id) ??
            widget.initialDraft.copy();
    _draft.flushPendingPhotos();
    _nextItemNumber = _draft.items.length;
    _clientCompany = ActiveCompanySession.companyId;
    final repository = _clientRepository;
    if (repository != null) _clientsFuture = _loadClients(repository);
    if (_remoteMode && _draft.serverId == null && _draft.quoteNumber.isEmpty) {
      _loadNextNumber();
    }
  }

  Future<void> _loadNextNumber() async {
    if (_loadingNumber || !_remoteMode || _draft.serverId != null) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _loadingNumber = true);
    try {
      final number = await RemoteQuoteRepository.shared.nextNumberPreview();
      if (mounted && _remoteMode && company == ActiveCompanySession.companyId &&
          _draft.serverId == null) setState(() => _nextQuoteNumber = number);
    } catch (_) {
      // A preview is optional; never invent or reserve a document number.
    } finally {
      if (mounted) setState(() => _loadingNumber = false);
    }
  }

  DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);

  DateTime _pickerInitial(DateTime value, DateTime first, DateTime last) {
    final day = _day(value);
    return day.isBefore(first) ? first : day.isAfter(last) ? last : day;
  }

  Future<({DateTime date, DateTime validUntil})?> _selectQuoteDates(
    BuildContext pickerContext, DateTime date, DateTime? validUntil,
  ) async {
    final first = DateTime(2000);
    final last = DateTime(2100, 12, 31);
    final selected = await showDatePicker(
      context: pickerContext,
      helpText: AppStrings.of(pickerContext).tr('Select quote date'),
      initialDate: _pickerInitial(date, first, last),
      firstDate: first, lastDate: last,
    );
    if (!mounted || !pickerContext.mounted || selected == null) return null;
    final suggested = validUntil != null && !_day(validUntil).isBefore(selected)
        ? validUntil : DateTime(selected.year, selected.month, selected.day + 30);
    final validity = await showDatePicker(
      context: pickerContext,
      helpText: AppStrings.of(pickerContext).tr('Select validity date'),
      initialDate: _pickerInitial(suggested, selected, last),
      firstDate: selected, lastDate: last,
    );
    if (!mounted || !pickerContext.mounted || validity == null) return null;
    return (date: selected, validUntil: validity);
  }

  Future<void> _pickQuoteDate() async {
    if (_pickingDate || _savingToServer || _editingDetails) return;
    _pickingDate = true;
    final company = ActiveCompanySession.companyId;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final dates = await _selectQuoteDates(context, _draft.date, _draft.validUntil);
      if (!mounted || dates == null || company != ActiveCompanySession.companyId ||
          _savingToServer) return;
      _draft.date = dates.date;
      _draft.validUntil = dates.validUntil;
      _updated();
    } finally {
      _pickingDate = false;
    }
  }

  void _updated() {
    _draft.flushPendingPhotos();
    setState(() => _draft.approvedLocally = false);
    QuoteReviewSessionStore.save(_draft);
  }

  void _notice(String message) {
    if (!mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    messenger.removeCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(AppStrings.of(context).tr(message))));
  }

  /// Dialog fields manage their own TextFormField controllers. Avoid disposing
  /// externally-owned controllers before the closing route animation finishes.
  Future<void> _editDetails() async {
    if (_editingDetails || _savingToServer) return;
    _editingDetails = true;
    try {
      await _editDetailsDialog();
    } finally {
      _editingDetails = false;
    }
  }

  Future<void> _editDetailsDialog() async {
    final repository = _clientRepository;
    final company = ActiveCompanySession.companyId;
    if (repository != null && _clientCompany != company) {
      _notice('Company changed while loading clients.');
      return;
    }
    var clients = repository == null ? null : await (_clientsFuture ??= _loadClients(repository));
    if (!mounted || (repository != null && ActiveCompanySession.companyId != company)) return;
    var selectedClientId = _draft.clientId;
    var clientFieldsRevision = 0;
    var pickingClient = false;
    String? clientError;
    var client = _draft.clientName;
    var address = _draft.billingAddress;
    var email = _draft.clientEmail;
    var phone = _draft.clientPhone;
    // Preserve saved customer details, but hydrate missing values for an already-linked client.
    final initialClients = clients;
    if (initialClients != null && selectedClientId != null) {
      for (final profile in initialClients) {
        if (profile.id != selectedClientId) continue;
        if (client.trim().isEmpty) client = profile.companyName;
        if (address.trim().isEmpty) address = profile.address;
        if (email.trim().isEmpty) email = profile.email;
        if (phone.trim().isEmpty) phone = profile.phone;
        break;
      }
    }
    var vat = _draft.vatConfirmed ? quotePercentText(_draft.vatBasisPoints) : '';
    var chosenCurrency = _draft.currency;
    var chosenDate = _draft.date;
    DateTime? validUntil = _draft.validUntil;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => Sign2DigitalFormDialog(
          title: const LocalizedUiText('Edit Quote Details'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: repository == null
                    ? Sign2DigitalInputField(
                        key: const Key('quote-edit-client'), label: 'Client',
                        hintText: 'Enter client',
                        iconAsset: '', leadingIcon: Icons.person_outline,
                        initialValue: client, onChanged: (value) => client = value,
                      )
                    : Sign2DigitalSelectionField(
                        key: const Key('quote-edit-client'), label: 'Client',
                        hintText: 'Select client', iconAsset: '',
                        leadingIcon: Icons.person_outline,
                        trailing: const Icon(Icons.keyboard_arrow_down, color: AppColors.placeholder),
                        value: client, errorText: clientError,
                        onTap: () async {
                          if (pickingClient) return;
                          pickingClient = true;
                          try {
                          FocusManager.instance.primaryFocus?.unfocus();
                          if (clients == null || clients!.isEmpty) {
                            _clientsFuture = _loadClients(repository);
                            clients = await _clientsFuture;
                          }
                          if (!context.mounted || !mounted ||
                              ActiveCompanySession.companyId != company) return;
                          final options = clients;
                          if (options == null) {
                            if (context.mounted) {
                              updateDialog(() => clientError = 'Unable to load clients. Please try again.');
                            }
                            return;
                          }
                          final selected = await Sign2DigitalSelectionSheet.showCustom<ClientProfile>(
                            context: context, title: 'Select Client',
                            icon: Icons.person_outline_rounded,
                            subtitle: 'Choose the client for this quote',
                            builder: (sheet) => options.isEmpty
                              ? const Padding(padding: EdgeInsets.all(20),
                                  child: LocalizedUiText('No clients available'))
                              : ListView.builder(
                                  shrinkWrap: true, itemCount: options.length,
                                  itemBuilder: (context, index) {
                                    final profile = options[index];
                                    return ListTile(
                                      key: ValueKey('quote-client-${profile.id}'),
                                      title: Text(profile.companyName),
                                      subtitle: Text(profile.email.isEmpty ? profile.phone : profile.email),
                                      selected: profile.id == selectedClientId,
                                      trailing: profile.id == selectedClientId
                                          ? const Icon(Icons.check_circle_rounded, color: AppColors.primary) : null,
                                      onTap: () => Navigator.of(sheet).pop(profile),
                                    );
                                  },
                                ),
                          );
                          if (selected == null || !context.mounted || !mounted ||
                              ActiveCompanySession.companyId != company) return;
                          updateDialog(() {
                            selectedClientId = selected.id;
                            client = selected.companyName;
                            address = selected.address;
                            email = selected.email;
                            phone = selected.phone;
                            clientFieldsRevision++;
                            clientError = null;
                          });
                          } finally {
                            pickingClient = false;
                          }
                        },
                      ),
              ),
              if (repository != null) Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  key: ValueKey('quote-client-name-$clientFieldsRevision'),
                  label: 'Client Name', hintText: 'Enter client',
                  iconAsset: '', leadingIcon: Icons.person_outline,
                  initialValue: client, onChanged: (value) => client = value)),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  key: ValueKey('quote-client-address-$clientFieldsRevision'),
                  label: 'Billing Address',
                  hintText: 'Enter billing address',
                  iconAsset: '', leadingIcon: Icons.location_on_outlined,
                  initialValue: address, onChanged: (value) => address = value,
                  maxLines: 2,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  key: ValueKey('quote-client-email-$clientFieldsRevision'),
                  label: 'Client Email',
                  hintText: 'Enter client email',
                  iconAsset: '', leadingIcon: Icons.email_outlined,
                  initialValue: email, onChanged: (value) => email = value,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  key: ValueKey('quote-client-phone-$clientFieldsRevision'),
                  label: 'Client Phone',
                  hintText: 'Enter client phone',
                  iconAsset: '', leadingIcon: Icons.phone_outlined,
                  initialValue: phone, onChanged: (value) => phone = value,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: ['CHF', 'GBP', 'EUR', 'USD', 'PKR'].contains(chosenCurrency)
                    ? chosenCurrency : 'CHF',
                decoration: InputDecoration(labelText: AppStrings.of(context).tr('Currency'),
                  prefixIcon: const Icon(Icons.currency_exchange_outlined),
                ),
                items: ['CHF', 'GBP', 'EUR', 'USD', 'PKR'].map((value) =>
                    DropdownMenuItem(value: value, child: Text(value))).toList(),
                onChanged: (value) {
                  if (value != null) {
                    updateDialog(() => chosenCurrency = value);
                  }
                },
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'VAT %',
                  hintText: 'Enter vat %',
                  iconAsset: '', leadingIcon: Icons.percent_outlined,
                  initialValue: vat, onChanged: (value) => vat = value,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
              TextButton.icon(
                key: const Key('quote-edit-date'),
                onPressed: () async {
                  if (_pickingDate) return;
                  _pickingDate = true;
                  try {
                    final dates = await _selectQuoteDates(context, chosenDate, validUntil);
                    if (!mounted || !context.mounted || dates == null ||
                        company != ActiveCompanySession.companyId) return;
                    updateDialog(() {
                      chosenDate = dates.date;
                      validUntil = dates.validUntil;
                    });
                  } finally {
                    _pickingDate = false;
                  }
                },
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(_dateText(chosenDate)),
              ),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false),
                child: const LocalizedUiText('Cancel')),
            TextButton(key: const Key('quote-details-apply'),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const LocalizedUiText('Apply')),
          ],
        ),
      ),
    );
    if (saved != true || !mounted ||
        (repository != null && ActiveCompanySession.companyId != company)) {
      return;
    }
    final vatBasisPoints = parseQuoteMinorUnits(vat.replaceAll(',', '.'));
    if (vat.trim().isNotEmpty && (vatBasisPoints == null || vatBasisPoints > 10000)) {
      _notice('Enter VAT percentage between 0 and 100.');
      return;
    }
    _draft.vatBasisPoints = vatBasisPoints ?? 0;
    _draft.vatConfirmed = vat.trim().isNotEmpty;
    _draft.currency = chosenCurrency;
    if (repository != null) {
      // Keep an existing job association only for its original client ID.
      if (selectedClientId != _draft.clientId) _draft.jobId = null;
      _draft.clientId = selectedClientId;
    } else if (client.trim() != _draft.clientName.trim()) {
      _draft.clientId = null;
      _draft.jobId = null;
    }
    _draft.clientName = client.trim();
    _draft.date = chosenDate;
    _draft.validUntil = validUntil;
    _draft.billingAddress = address.trim();
    _draft.clientEmail = email.trim();
    _draft.clientPhone = phone.trim();
    _updated();
  }

  void _selectCreationMode(int index) {
    if (_savingToServer || _aiSelected == (index == 1)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _aiSelected = index == 1);
  }

  void _applyAiDraft(QuoteReviewDraft generated) {
    if (!mounted || !_aiSelected || _savingToServer ||
        _clientCompany != ActiveCompanySession.companyId) return;
    _appendAiItems(generated);
      if (generated.vatConfirmed) {
        _draft.vatBasisPoints = generated.vatBasisPoints;
        _draft.vatConfirmed = true;
      }
      if (generated.validUntil != null) _draft.validUntil = generated.validUntil;
      if (generated.terms.trim().isNotEmpty) _draft.terms = generated.terms;
      _draft.sourceMethod = generated.sourceMethod;
      _itemsExpanded = true;
      _updated();
    setState(() => _aiSelected = false);
  }

  // Shared item merge; the section shortcut leaves existing financial and
  // customer details untouched and never replaces populated work items.
  void _appendAiItems(QuoteReviewDraft generated) {
      _draft.items.removeWhere((item) => item.title.trim().isEmpty &&
        item.description.trim().isEmpty && item.unitPrice.trim().isEmpty &&
        item.photos.isEmpty && item.otherFields.isEmpty &&
        (item.dimensions?.trim().isEmpty ?? true) &&
        (item.quantity == '1' || item.quantity.isEmpty));
      for (final item in generated.items) {
        _nextItemNumber++;
        _draft.items.add(QuoteReviewWorkItem(
          id: 'ai-${DateTime.now().microsecondsSinceEpoch}-$_nextItemNumber',
          title: item.title, description: item.description, quantity: item.quantity,
          dimensions: item.dimensions, unitPrice: item.unitPrice, photos: item.photos,
          otherFields: item.otherFields, unresolvedOtherFields: item.unresolvedOtherFields));
      }
      if (generated.pendingPhotos.isNotEmpty) _draft.addAttachedPhotos(generated.pendingPhotos);
  }

  Future<void> _openWorkItemsPhotoAi() async {
    if (_openingPhotoAi || _savingToServer || _editingDetails || _frozenForSending || _draft.isDemo) return;
    if (_clientCompany != ActiveCompanySession.companyId) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final company = ActiveCompanySession.companyId;
    final currency = _draft.currency;
    _openingPhotoAi = true;
    try {
      final selected = await CreateQuoteScreen.readSourcePhoto(ImageSource.camera, pickImage: widget.pickPhotoAiImage);
      if (selected == null || !mounted || company != ActiveCompanySession.companyId ||
          _draft.currency != currency || _savingToServer || _frozenForSending) return;
      final generated = await Sign2DigitalNavigation.push<QuoteReviewDraft>(
        context, MaterialPageRoute<QuoteReviewDraft>(
          builder: (_) => QuoteAiProcessingScreen(
            input: QuoteDraftInput(method: QuoteInputMethod.handwrittenPhoto,
              createdAt: DateTime.now(), photoEstimate: true, photoCurrency: currency,
              photoPath: selected.path, clientId: _draft.clientId, jobId: _draft.jobId,
              companyId: _draft.companyId, clientName: _draft.clientName,
              clientEmail: _draft.clientEmail, clientPhone: _draft.clientPhone,
              clientAddress: _draft.billingAddress),
            service: widget.photoAiService ?? RemoteQuotePreparationService(),
            returnDraft: true, directPhoto: true, sourcePhotoBytes: selected.bytes,
          ),
        ),
      );
      if (!mounted || generated == null || generated.isDemo ||
          (generated.items.isEmpty && generated.attachedPhotos.isEmpty) || _savingToServer || _frozenForSending ||
          company != ActiveCompanySession.companyId || _draft.currency != currency ||
          generated.currency != currency) return;
      _appendAiItems(generated);
      _itemsExpanded = true;
      _updated();
    } on FormatException catch (error) {
      _notice(error.message);
    } catch (_) {
      _notice('Unable to select photo. Please try again.');
    } finally {
      _openingPhotoAi = false;
    }
  }

  void _removeItem(String id) {
    if (_savingToServer || _frozenForSending ||
        _clientCompany != ActiveCompanySession.companyId) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (_draft.removeWorkItem(id)) _updated();
  }

  void _addItem() {
    _itemsExpanded = true;
    _nextItemNumber++;
    _draft.items.add(QuoteReviewWorkItem(
      id: 'manual-${DateTime.now().microsecondsSinceEpoch}-$_nextItemNumber',
      title: '', description: '', quantity: '1', unitPrice: '',
    ));
    _updated();
  }

  /// Use the approved two-button modal. The app never claims a local/demo
  /// draft was persisted in Laravel or navigates to a fictional document ID.
  Future<void> _showSavedDocumentConfirmation({
    required QuoteReviewDraft saved,
    required bool approved,
  }) async {
    final id = saved.serverId;
    if (id == null || id <= 0 || !_remoteMode) return;
    final goToDocument = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Sign2DigitalApprovedConfirmation(
        title: LocalizedUiText(approved ? 'Quote Approved!' : 'Draft Saved!'),
        content: LocalizedUiText(approved
            ? 'Your approved quotation is saved in Documents.'
            : 'Your draft quotation is saved in Documents. '
              'You can edit or approve it there.'),
        icon: approved ? Icons.check_circle_outline : Icons.description_outlined,
        actions: [
          TextButton(
            key: const Key('quote-document-confirm-close'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const LocalizedUiText('Close'),
          ),
          TextButton(
            key: const Key('quote-take-me-to-document'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const LocalizedUiText('Take Me to Document'),
          ),
        ],
      ),
    );
    if (!mounted || goToDocument != true) return;
    try {
      final documentId = 'quote-$id';
      final record = await RemoteDocumentRepository.shared.details(documentId);
      if (record.id != documentId || record.quote?.serverId != id) {
        throw const FormatException('Saved quotation is unavailable.');
      }
      if (!mounted) return;
      await Sign2DigitalNavigation.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => DocumentDetailsScreen(
            documentId: documentId,
            document: record,
            loadDocument: RemoteDocumentRepository.shared.details,
            loadSignedPdf: RemoteDocumentRepository.shared.downloadPdf,
          ),
        ),
      );
    } catch (error) {
      _notice('Could not open saved document: $error');
    }
  }

  Future<void> _viewDraft() async {
    if (_savingToServer || _editingDetails) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final snapshot = _draft.copy()..approvedLocally = false;
    if (_remoteMode && DocumentPreferencesRepository.shared.available) {
      try {
        final prefs = await DocumentPreferencesRepository.shared.load();
        if (snapshot.serverId == null && prefs.qrBilling != null) {
          snapshot.payment = prefs.qrPayment;
          final repository = _clientRepository;
          ClientProfile? payer;
          if (snapshot.clientId != null && repository != null) {
            final clients = await (_clientsFuture ??= _loadClients(repository));
            for (final profile in clients ?? <ClientProfile>[]) {
              if (profile.id == snapshot.clientId.toString()) { payer = profile; break; }
            }
          }
          final name = snapshot.clientName.trim();
          final billedName = payer != null && (name.isEmpty ||
            name.toLowerCase() == payer.fullName.trim().toLowerCase())
              ? payer.companyName : name;
          snapshot.payment = snapshot.payment?.withSwissDebtor(billedName,
            snapshot.billingAddress.trim().isEmpty ? payer?.address ?? '' : snapshot.billingAddress,
            payer?.countryIsoCode ?? '');
        }
      } catch (_) { if (mounted) _notice('Unable to load payment settings.'); return; }
    }
    if (!mounted) return;
    await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
      builder: (_) => QuotePreviewScreen(quote: snapshot, draftPreview: true),
    ));
  }

  Future<void> _saveDraft() async {
    if (_savingToServer) return;
    if (_remoteMode) {
      setState(() => _savingToServer = true);
      try {
        final saved = await RemoteQuoteRepository.shared.saveDraft(_draft);
        if (!mounted) return;
        setState(() => _draft = saved);
        QuoteReviewSessionStore.save(_draft);
        DocumentActivitySession.saved(_draft);
        widget.onSaved?.call(_draft.copy());
        await _showSavedDocumentConfirmation(
          saved: _draft.copy(), approved: false);
      } catch (error) {
        if (mounted) _notice('Could not save quote: $error');
      } finally {
        if (mounted) setState(() => _savingToServer = false);
      }
      return;
    }
    QuoteReviewSessionStore.save(_draft);
    DocumentActivitySession.saved(_draft);
    widget.onSaved?.call(_draft.copy());
    _notice(_draft.isDemo
        ? 'Demo draft kept in this app session (not saved to a server).'
        : 'Draft saved in this app session only (not uploaded).');
  }

  Future<void> _approve() async {
    if (_savingToServer || _editingDetails || _pickingDate) return;
    if (_remoteMode && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(_draft.clientEmail.trim())) {
      _notice('Enter a valid customer email before sending.');
      return;
    }
    // A live quote obtains its number from the server on first save.
    final issues = _draft.approvalIssues.where(
      (issue) => !_remoteMode || issue != 'Quote Number is required.',
    ).toList();
    if (issues.isNotEmpty) {
      _notice('Cannot approve: ${issues.first}');
      return;
    }
    if (_draft.terms.trim().isEmpty) {
      _notice('Enter the applicable Terms & Conditions before approval.');
      return;
    }
    if (_remoteMode) {
      setState(() => _savingToServer = true);
      final company = ActiveCompanySession.companyId;
      try {
        final approvalDraft = _draft.copy();
        approvalDraft.terms = DocumentPreferences.render(approvalDraft.terms, {
          'client': approvalDraft.clientName,
          'date': DocumentPreferences.date(approvalDraft.validUntil),
          'amount': quoteMoney(approvalDraft.totalMinor, approvalDraft.currency),
        });
        final approved = await RemoteQuoteRepository.shared.approveForSending(approvalDraft);
        if (!mounted || company != ActiveCompanySession.companyId) return;
        setState(() => _draft = approved);
        QuoteReviewSessionStore.save(_draft);
        DocumentActivitySession.approved(_draft);
        widget.onApproved?.call(_draft.copy());
        if (!mounted) return;
        await _sendApprovedQuote(_draft.copy(), company);
      } catch (error) {
        if (mounted && !await Sign2DigitalSubscriptionGate.handle(
            context, error)) {
          _notice(error is SignApiException ? error.message : 'Could not send quotation. Please retry.');
        }
        return;
      } finally {
        if (mounted) setState(() => _savingToServer = false);
      }
      return;
    }
    _draft.approvedLocally = true;
    QuoteReviewSessionStore.save(_draft);
    DocumentActivitySession.approved(_draft);
    final approvedSnapshot = _draft.copy();
    widget.onApproved?.call(approvedSnapshot);
    if (!mounted) return;
    // Retain the existing local/Figma preview flow for unsaved demo quotes.
    Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
      builder: (_) => QuotePreviewScreen(quote: approvedSnapshot),
    ));
  }

  Future<void> _sendApprovedQuote(QuoteReviewDraft quote, int? company) async {
    final service = RemoteSignatureRequestRepository.shared;
    void requireCompany() {
      if (!mounted || company == null || company != ActiveCompanySession.companyId ||
          !MobileAuthRepository.shared.isSignedIn) {
        throw const SignApiException('Company changed during signing request.');
      }
    }
    requireCompany();
    final existing = await service.latest(quote);
    requireCompany();
    QuoteTrackingHomeSession.remember(quote);
    if (existing != null) QuoteTrackingHomeSession.rememberVerifiedTracking(existing.tracking);
    if (existing != null && (existing.status == 'signed' ||
        existing.tracking.signed || existing.tracking.completed)) {
      throw const SignApiException('This quote is already signed. Open Documents to view the final PDF.');
    }
    final active = existing != null && ['ready', 'sent', 'viewed'].contains(existing.status) &&
        existing.tracking.requestIsActive;
    bool verified(RemoteSigningRequest request) =>
        request.hasVerifiedBusinessSignature && request.approvedRevision == quote.serverRevision;
    void requireEmail(RemoteSigningRequest request) {
      requireCompany();
      if (!verified(request) || !request.emailConfirmed ||
          !['sent', 'viewed', 'signed'].contains(request.status)) {
        throw const SignApiException('Business signature saved. Email was not confirmed. Tap Confirm Signature again to retry.');
      }
    }

    if (active && existing != null && existing.hasVerifiedBusinessSignature) {
      if (!verified(existing)) {
        throw const SignApiException('The signing request does not match this approved quotation.');
      }
      // Recovery after a prior submission: never require a second signature,
      // and never rotate an already emailed link just to show success.
      final delivered = existing.emailConfirmed ? existing : await service.resend(quote, existing.id);
      if (!delivered.emailConfirmed) {
        throw const SignApiException('Business signature saved. Email was not confirmed. Tap Send to Customer to retry.');
      }
      requireEmail(delivered);
      _showQuoteSent(quote, delivered);
      return;
    }

    String? message;
    try {
      final preferences = await DocumentPreferencesRepository.shared.load();
      final template = preferences.texts['quote_email_message'];
      if (template != null) {
        message = DocumentPreferences.render(template, {
          'client': quote.clientName, 'number': quote.quoteNumber,
          'date': DocumentPreferences.date(quote.validUntil),
          'amount': quoteMoney(quote.totalMinor, quote.currency),
        });
      }
    } catch (_) {
      // The backend has a localized default email for an unavailable template.
    }
    requireCompany();
    final signing = await service.prepareBusiness(quote);
    requireCompany();
    RemoteSigningRequest? submitted;
    final result = await Sign2DigitalNavigation.push<QuoteSignatureDraft>(
      context, MaterialPageRoute<QuoteSignatureDraft>(builder: (_) => AddSignatureScreen(
        allowSavedSignature: true,
        isBusinessSigner: true,
        quoteId: signing.quoteId, documentId: signing.documentId,
        requestId: signing.requestId, signerId: signing.signerId,
        documentVersion: signing.documentVersion,
        consentReference: signing.consentReference, termsText: quote.terms,
        onSubmit: (signature) async {
          requireCompany();
          // A failed SMTP attempt may already have persisted the exact ink.
          // Reuse that request on retry; do not capture another server signature.
          final previous = submitted;
          RemoteSigningRequest request;
          if (previous != null) {
            request = await service.show(quote, previous.id);
            requireCompany();
            if (!verified(request) || request.tracking.requestId != signing.requestId) {
              throw const SignApiException('The signing request changed. Reopen the quotation.');
            }
            if (!request.emailConfirmed) request = await service.resend(quote, request.id);
          } else {
            request = await service.create(quote,
              signerName: quote.clientName, signerEmail: quote.clientEmail.trim(),
              delivery: 'email', message: message, attachPdf: true,
              replaceRequestId: active ? existing?.id : null,
              businessContext: signing, businessSignature: signature);
          }
          requireCompany();
          if (!verified(request)) {
            throw const SignApiException('The business signature could not be verified.');
          }
          submitted = request;
          QuoteTrackingHomeSession.rememberVerifiedTracking(request.tracking);
          requireEmail(request);
          return true;
        },
      )),
    );
    if (!mounted || result == null || submitted == null) return;
    requireEmail(submitted!);
    _showQuoteSent(quote, submitted!);
  }

  void _showQuoteSent(QuoteReviewDraft quote, RemoteSigningRequest request) {
    QuoteTrackingHomeSession.rememberVerifiedTracking(request.tracking);
    Navigator.of(context).pushReplacement<void, void>(MaterialPageRoute<void>(
      builder: (_) => DocumentSignedSuccessScreen(
        businessSignaturePending: true, quotationSent: true,
        onPreviewQuote: (successContext) async {
          await Sign2DigitalNavigation.push<void>(successContext, MaterialPageRoute<void>(
            builder: (_) => QuotePreviewScreen(quote: quote, tracking: request.tracking),
          ));
        },
        data: QuoteSignedDisplayData(
          documentId: request.tracking.requestId ?? 'quote-${quote.serverId}',
          quoteNumber: quote.quoteNumber,
          projectName: quote.jobId == null ? 'Not linked to a job' : 'Job #${quote.jobId}',
          signerName: request.businessSignerName, signedAt: request.businessSignedAt!,
          quoteId: quote.id, jobId: quote.jobId,
        ),
      ),
    ));
  }

  String _dateText(DateTime date) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return AppDisplayFormats.date(context, date, short: true,
      english: '${date.day} ${months[date.month - 1]} ${date.year}');
  }

  Widget _editDetailsAction() => IconButton(
    key: const Key('quote-edit-details'),
    tooltip: AppStrings.of(context).tr('Edit Quote Details'),
    onPressed: _savingToServer ? null : _editDetails,
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
    icon: const Icon(Icons.edit_outlined, size: 18, color: AppColors.primary),
  );

  Widget _workItemsPhotoAiAction() => IconButton(
    key: const Key('quote-work-items-photo-ai'),
    tooltip: AppStrings.of(context).tr('Photo AI'),
    onPressed: _savingToServer || _frozenForSending || _draft.isDemo
        ? null : _openWorkItemsPhotoAi,
    visualDensity: VisualDensity.compact,
    padding: EdgeInsets.zero,
    constraints: const BoxConstraints(minWidth: 40, minHeight: 44),
    icon: const Icon(Icons.camera_alt_outlined, size: 18, color: AppColors.primary),
  );

  Future<void> _pickQuotationPhotos({required bool camera}) async {
    if (_pickingAttachments || _savingToServer || _frozenForSending) return;
    final target = _draft;
    final company = ActiveCompanySession.companyId;
    final existing = target.attachedPhotos;
    final countLeft = 12 - existing.length;
    var bytesLeft = 1500000 - existing.fold<int>(0, (sum, encoded) => sum + base64Decode(encoded).length);
    if (countLeft <= 0 || bytesLeft <= 0) {
      _notice('A quotation supports up to 12 photos and 1.5 MB of images.');
      return;
    }
    setState(() => _pickingAttachments = true);
    bool valid() => mounted && identical(_draft, target) &&
        company == ActiveCompanySession.companyId && !_savingToServer && !_frozenForSending;
    try {
      final picker = ImagePicker();
      final List<XFile> files;
      if (camera) {
        final photo = await picker.pickImage(source: ImageSource.camera,
          maxWidth: 900, maxHeight: 900, imageQuality: 55);
        files = photo == null ? [] : [photo];
      } else {
        files = await picker.pickMultiImage(maxWidth: 900, maxHeight: 900, imageQuality: 55);
      }
      if (!valid()) return;
      final added = <String>[];
      for (final file in files) {
        final bytes = await file.readAsBytes();
        if (!valid()) return;
        final jpeg = bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255;
        final png = bytes.length >= 8 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71;
        if ((!jpeg && !png) || bytes.length > 256000) {
          _notice('Use JPEG or PNG photos under 250 KB.');
          continue;
        }
        if (added.length >= countLeft || bytes.length > bytesLeft) {
          _notice('A quotation supports up to 12 photos and 1.5 MB of images.');
          break;
        }
        added.add(base64Encode(bytes));
        bytesLeft -= bytes.length;
      }
      if (added.isNotEmpty && valid()) {
        target.addAttachedPhotos(added);
        _updated();
      }
    } catch (_) {
      if (valid()) _notice(camera ? 'Unable to open the camera. Check camera permission.' : 'Unable to select images. Please try again.');
    } finally {
      if (mounted) setState(() => _pickingAttachments = false);
    }
  }

  Future<void> _previewQuotationPhoto(List<String> bucket, int index) async {
    final target = _draft;
    final company = ActiveCompanySession.companyId;
    final encoded = bucket[index];
    final remove = await showDialog<bool>(context: context, builder: (dialogContext) => Sign2DigitalFormDialog(
      title: const LocalizedUiText('Attached Photos'),
      content: InteractiveViewer(child: Image.memory(base64Decode(encoded), fit: BoxFit.contain)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const LocalizedUiText('Delete photo')),
        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const LocalizedUiText('Close')),
      ],
    ));
    if (remove == true && mounted && identical(_draft, target) &&
        company == ActiveCompanySession.companyId && !_savingToServer && !_frozenForSending &&
        target.photoBuckets.any((photos) => identical(photos, bucket)) &&
        index < bucket.length && bucket[index] == encoded) {
      bucket.removeAt(index);
      _updated();
    }
  }

  Widget _quotationPhotoAttachments() {
    final photos = [
      for (final bucket in _draft.photoBuckets)
        for (var index = 0; index < bucket.length; index++) (bucket: bucket, index: index),
    ];
    return Sign2DigitalQuoteShadowPanel(
      key: const Key('quote-attached-photos'),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const LocalizedUiText('Attached Photos', style: TextStyle(fontFamily: 'Inter',
          fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.dark)),
        const SizedBox(height: 15),
        for (var start = 0; start < photos.length; start += 3) ...[
          Row(children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(child: start + i < photos.length
                ? InkWell(
                    key: ValueKey('quote-attached-photo-${start + i}'),
                    onTap: () => _previewQuotationPhoto(photos[start + i].bucket, photos[start + i].index),
                    child: ClipRRect(borderRadius: BorderRadius.circular(10),
                      child: Image.memory(base64Decode(photos[start + i].bucket[photos[start + i].index]),
                        height: 80, fit: BoxFit.contain)))
                : const SizedBox.shrink()),
            ],
          ]),
          const SizedBox(height: 10),
        ],
        IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: Sign2DigitalPhotoSourceCard(
            key: const Key('quote-attachments-upload'),
            decoration: Sign2DigitalQuoteShadowPanel.decoration,
            title: 'Upload', description: 'Choose existing photos',
            iconAsset: 'assets/icons/cloud-upload-outlined.svg',
            enabled: !_pickingAttachments && !_savingToServer && !_frozenForSending,
            onTap: () => _pickQuotationPhotos(camera: false),
          )),
          const SizedBox(width: 16),
          Expanded(child: Sign2DigitalPhotoSourceCard(
            key: const Key('quote-attachments-camera'),
            decoration: Sign2DigitalQuoteShadowPanel.decoration,
            title: 'Camera', description: 'Take a photo',
            iconAsset: 'assets/icons/camera-outlined.svg',
            enabled: !_pickingAttachments && !_savingToServer && !_frozenForSending,
            onTap: () => _pickQuotationPhotos(camera: true),
          )),
        ])),
      ]),
    );
  }

  Widget _addItemAction() => SizedBox(
    width: double.infinity,
    height: 48,
    child: OutlinedButton.icon(
      key: const Key('quote-add-items'),
      onPressed: _savingToServer ? null : _addItem,
      icon: const Icon(Icons.add, size: 22, color: AppColors.primary),
      label: const LocalizedUiText('Add Item', style: TextStyle(
        fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w600,
        color: AppColors.primary)),
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );

  Widget _panelHeader(String heading, Widget? action, {
    required bool expanded, required VoidCallback onToggle, Key? toggleKey,
  }) => Row(children: [
    Expanded(child: Row(children: [
      Flexible(child: InkWell(
        key: toggleKey, onTap: onToggle, borderRadius: BorderRadius.circular(10),
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 12),
          child: LocalizedUiText(heading, style: const TextStyle(fontFamily: 'Inter',
            fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.dark))),
      )),
      if (action != null) ...[const SizedBox(width: 4), action],
    ])),
    const SizedBox(width: 4),
    IconButton(
      tooltip: AppStrings.of(context).tr(expanded ? 'Collapse' : 'Expand'),
      onPressed: onToggle,
      icon: AnimatedRotation(turns: expanded ? 0.5 : 0, duration: const Duration(milliseconds: 180),
        child: const Icon(Icons.keyboard_arrow_down_rounded, size: 24, color: AppColors.secondaryText)),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
    ),
  ]);

  Widget _detailRow(String label, String value, {bool divider = true,
    VoidCallback? onTap, Key? rowKey, bool provisional = false,
  }) => Column(children: [
    InkWell(key: rowKey, onTap: onTap, borderRadius: BorderRadius.circular(10),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Row(children: [
      Expanded(flex: 4, child: LocalizedUiText(label, style: const TextStyle(fontFamily: 'Inter',
          fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.placeholder))),
      const SizedBox(width: 10),
      Expanded(flex: 6, child: Column(crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value.isEmpty ? AppStrings.of(context).tr('Not Specified') : value,
            softWrap: true, style: TextStyle(fontFamily: 'Inter', fontSize: 14,
            fontWeight: FontWeight.w500,
            color: onTap != null ? AppColors.primary :
              value.isEmpty ? const Color(0xFFE6A23C) : AppColors.dark)),
          if (provisional) const LocalizedUiText('Provisional', style: TextStyle(
            fontFamily: 'Inter', fontSize: 11, color: AppColors.placeholder)),
        ])),
      if (onTap != null) ...[
        const SizedBox(width: 6),
        const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.primary),
      ],
    ]))),
    if (divider) const Divider(height: 1, thickness: 1, color: AppColors.lightBorder),
  ]);

  Widget _pricingRow(String label, String amount) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 0, 10, 20),
    child: Row(children: [
      Expanded(child: LocalizedUiText(label, style: const TextStyle(fontFamily: 'Inter',
          fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.placeholder))),
      const SizedBox(width: 16),
      Expanded(child: Text(amount, textAlign: TextAlign.right,
        style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
        fontWeight: FontWeight.w500, color: AppColors.dark))),
    ]),
  );

  Widget _body() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_frozenForSending) ...[
            const LocalizedUiText('Quotation approved. Tap Send to Customer to continue signing or retry email.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.secondaryText)),
            const SizedBox(height: 12),
          ],
          if (_draft.isDemo) ...[
            Container(key: const Key('quote-review-demo-banner'),
              margin: const EdgeInsets.only(bottom: 20),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.placeholder.withAlpha(22),
                borderRadius: BorderRadius.circular(10)),
              child: const Text('FIGMA DEMO — sample content only. Not an AI-generated quote.',
                  style: TextStyle(fontFamily: 'Inter', color: AppColors.dark))),
          ],
          Sign2DigitalQuoteShadowPanel(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _panelHeader('Quote Details', _editDetailsAction(),
                expanded: _detailsExpanded,
                toggleKey: const Key('quote-details-toggle'),
                onToggle: () { FocusManager.instance.primaryFocus?.unfocus(); setState(() => _detailsExpanded = !_detailsExpanded); }),
              if (_detailsExpanded) ...[
                const Divider(height: 16, thickness: 1, color: AppColors.lightBorder),
                _detailRow('Client', _draft.clientName),
                _detailRow('Quote Number', _draft.quoteNumber.trim().isNotEmpty
                    ? _draft.quoteNumber : _nextQuoteNumber ?? AppStrings.of(context).tr(
                        _loadingNumber ? 'Loading...' : 'Not yet assigned'),
                    provisional: _draft.quoteNumber.trim().isEmpty && _nextQuoteNumber != null),
                _detailRow('Date', _dateText(_draft.date),
                  divider: false, rowKey: const Key('quote-inline-date'),
                  onTap: _pickQuoteDate),
              ],
            ]),
          ),
          const SizedBox(height: 20),
          Sign2DigitalQuoteShadowPanel(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _panelHeader('Work Items', _workItemsPhotoAiAction(), expanded: _itemsExpanded,
                toggleKey: const Key('quote-items-toggle'),
                onToggle: () { FocusManager.instance.primaryFocus?.unfocus(); setState(() => _itemsExpanded = !_itemsExpanded); }),
              if (!_itemsExpanded)
                Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [
                  Expanded(child: Text('${_draft.items.length} ${AppStrings.of(context).tr('Work Items')}',
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.secondaryText))),
                  Text(quoteMoney(_draft.validSubtotalMinor, _draft.currency),
                    style: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.dark)),
                ])),
              Offstage(offstage: !_itemsExpanded, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Divider(height: 16, thickness: 1, color: AppColors.lightBorder),
              const SizedBox(height: 4),
              if (_draft.items.isEmpty)
                const LocalizedUiText('No work items yet. Add an item to continue.',
                  style: TextStyle(color: AppColors.placeholder))
              else
                for (var i = 0; i < _draft.items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 20),
                  Sign2DigitalQuoteWorkItemCard(
                    key: ValueKey(_draft.items[i].id),
                    item: _draft.items[i], number: i + 1,
                    currency: _draft.currency, onChanged: _updated,
                    showPhotoAttachments: false,
                    onRemove: _savingToServer || _frozenForSending ? null : () => _removeItem(_draft.items[i].id),
                  ),
                ],
              const SizedBox(height: 16),
              _addItemAction(),
              ])),
            ]),
          ),
          const SizedBox(height: 20),
          _quotationPhotoAttachments(),
          const SizedBox(height: 20),
          _pricingRow('Subtotal', _draft.subtotalMinor == null
              ? (_draft.items.isEmpty ? quoteMoney(0, _draft.currency) : AppStrings.of(context).format('{amount} (partial)', {'amount': quoteMoney(_draft.validSubtotalMinor, _draft.currency)}))
              : quoteMoney(_draft.subtotalMinor, _draft.currency)),
          _pricingRow(_draft.vatConfirmed ? AppStrings.of(context).format('VAT ({rate}%)', {'rate': quotePercentText(_draft.vatBasisPoints)}) : 'VAT not specified — confirm rate',
              quoteMoney(_draft.vatMinor, _draft.currency)),
          Container(
            key: const Key('quote-grand-total'),
            color: const Color(0xFFEAF4FF),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
            child: Row(children: [
              const Expanded(child: LocalizedUiText('Total', style: TextStyle(
                fontFamily: 'Inter', fontSize: 18, fontWeight: FontWeight.w600,
                color: AppColors.dark))),
              const SizedBox(width: 16),
              Expanded(child: Text(quoteMoney(_draft.totalMinor, _draft.currency),
                textAlign: TextAlign.right,
                style: const TextStyle(fontFamily: 'Inter', fontSize: 18,
                  fontWeight: FontWeight.w600, color: AppColors.dark))),
            ]),
          ),
          if (_draft.items.isNotEmpty && !_draft.allItemPricesValid) ...[
            const SizedBox(height: 8),
            const LocalizedUiText('Pricing incomplete — resolve amber fields before approval.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 12,
                  color: Color(0xFFE6A23C))),
          ],
          const SizedBox(height: 25),
          Sign2DigitalQuoteShadowPanel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _panelHeader('Terms & Conditions', null, expanded: _termsExpanded,
                toggleKey: const Key('quote-terms-toggle'),
                onToggle: () { FocusManager.instance.primaryFocus?.unfocus(); setState(() => _termsExpanded = !_termsExpanded); }),
              if (_termsExpanded) Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  key: const Key('quote-terms-edit'),
                  initialValue: _draft.terms,
                  minLines: 3, maxLines: null,
                  onChanged: (value) { _draft.terms = value; _updated(); },
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
                    color: AppColors.dark),
                  decoration: InputDecoration(
                    hintText: AppStrings.of(context).tr('No company terms attached. Enter applicable terms here.'),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    ),
  );

  Widget _bottomButtons() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
    child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: _draftAction('Save Draft',
            const Key('quote-save-draft'), _saveDraft)),
          const SizedBox(width: 10),
          Expanded(child: _draftAction('Preview',
            const Key('quote-view-draft'), _viewDraft)),
        ]),
        const SizedBox(height: 10),
        Sign2DigitalPrimaryButton(
          key: const Key('quote-approve'), label: 'Send to Customer',
          labelWeight: FontWeight.w600, loading: _savingToServer, enabled: !_savingToServer, onPressed: _approve),
      ]),
    )),
  );

  Widget _draftAction(String label, Key key, VoidCallback action) => SizedBox(
    height: 48,
    child: OutlinedButton(
      key: key,
      onPressed: _savingToServer || (_frozenForSending && label == 'Save Draft') ? null : action,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      child: FittedBox(fit: BoxFit.scaleDown,
        child: LocalizedUiText(label, maxLines: 1, softWrap: false,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 16,
            fontWeight: FontWeight.w600, color: AppColors.primary))),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: 'Create Quote',
        trailing: widget.allowAiCreation && _aiSelected
          ? const SupportAiPromptHint(module: 'quotes') : null,
        onBack: () { if (!_savingToServer) Navigator.of(context).maybePop(); }),
      if (widget.allowAiCreation && !_frozenForSending)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Center(child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Sign2DigitalDetailsTabs(key: const Key('quote-creation-mode'),
              labels: const ['Manual', 'Dictate AI'], selectedIndex: _aiSelected ? 1 : 0,
              expandToWidth: true, filledSelection: true, onSelected: _selectCreationMode),
          )),
        ),
      Expanded(child: Stack(fit: StackFit.expand, children: [
        Offstage(offstage: _aiSelected, child: TickerMode(enabled: !_aiSelected,
          child: ExcludeFocus(excluding: _aiSelected, child: SingleChildScrollView(
            key: const Key('review-quote-scroll'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.only(bottom: 12),
            child: AbsorbPointer(absorbing: _frozenForSending || _savingToServer, child: _body()),
          )),
        )),
        if (_aiSelected)
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Center(child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 900),
              child: CreateQuoteScreen(key: const Key('quote-inline-ai'), embedded: true,
                returnToReview: true, onDraftReady: _applyAiDraft,
                clientId: _draft.clientId, jobId: _draft.jobId, companyId: _draft.companyId,
                clientName: _draft.clientName, clientEmail: _draft.clientEmail,
                clientPhone: _draft.clientPhone, clientAddress: _draft.billingAddress,
                photoEstimateCurrency: _draft.currency),
            )),
          ),
      ])),
      if (!_aiSelected) _bottomButtons(),
    ])),
  );
}
