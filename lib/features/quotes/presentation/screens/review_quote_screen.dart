import 'dart:convert';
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
import '../widgets/sign2digital_quote_work_item_card.dart';
import 'quote_preview_screen.dart';
import 'send_quote_screen.dart';
import 'create_quote_screen.dart';
import '../../../clients/presentation/screens/add_client_screen.dart';
import '../../../clients/domain/client_draft.dart';

/// UI-only quote review and pricing. No invented AI values or server approval.
class ReviewQuoteScreen extends StatefulWidget {
  const ReviewQuoteScreen({
    super.key, required this.initialDraft,
    this.onSaved, this.onApproved, this.preferInitialDraft = false,
    this.clientRepository, this.simplifiedCreation = false,
  });
  final QuoteReviewDraft initialDraft;
  final ValueChanged<QuoteReviewDraft>? onSaved;
  final ValueChanged<QuoteReviewDraft>? onApproved;
  /// Document Details always supplies a fresh server quote, never a stale
  /// in-memory editing snapshot from another visit.
  final bool preferInitialDraft;
  final ClientRepository? clientRepository;
  final bool simplifiedCreation;

  @override
  State<ReviewQuoteScreen> createState() => _ReviewQuoteScreenState();
}

class _ReviewQuoteScreenState extends State<ReviewQuoteScreen> {
  late QuoteReviewDraft _draft;
  bool _termsExpanded = false;
  int _nextItemNumber = 0;
  bool _savingToServer = false;
  bool _editingDetails = false;
  bool _pickingDirectClient = false;
  bool _generatingAi = false;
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

  @override
  void initState() {
    super.initState();
    _draft = widget.preferInitialDraft
        ? widget.initialDraft.copy()
        : QuoteReviewSessionStore.load(widget.initialDraft.id) ??
            widget.initialDraft.copy();
    _nextItemNumber = _draft.items.length;
    _clientCompany = ActiveCompanySession.companyId;
    final repository = _clientRepository;
    if (repository != null) _clientsFuture = _loadClients(repository);
  }

  void _updated() {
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

  Future<void> _selectClientDirectly() async {
    if (_pickingDirectClient || _savingToServer || _generatingAi) return;
    final repository = _clientRepository;
    final company = ActiveCompanySession.companyId;
    if (repository == null || company != _clientCompany) return;
    _pickingDirectClient = true;
    try {
      final clients = await _loadClients(repository);
      if (!mounted || ActiveCompanySession.companyId != company) return;
      if (clients == null) {
        _notice('Unable to load clients. Please try again.');
        return;
      }
      final selected = await Sign2DigitalSelectionSheet.showCustom<Object>(
        context: context, title: 'Select Client',
        icon: Icons.person_outline_rounded,
        subtitle: 'Choose the client for this quote',
        builder: (sheet) => ListView(
          shrinkWrap: true,
          children: [
            if (ActiveCompanySession.canWrite('clients'))
              ListTile(
                key: const Key('quote-create-client'),
                leading: const Icon(Icons.person_add_alt_1_outlined, color: AppColors.primary),
                title: const LocalizedUiText('Create Client'),
                onTap: () => Navigator.of(sheet).pop('create'),
              ),
            for (final profile in clients)
              ListTile(
                key: ValueKey('quote-client-${profile.id}'),
                title: Text(profile.companyName),
                subtitle: Text(profile.email.isEmpty ? profile.phone : profile.email),
                selected: profile.id == _draft.clientId,
                trailing: profile.id == _draft.clientId
                    ? const Icon(Icons.check_circle_rounded, color: AppColors.primary) : null,
                onTap: () => Navigator.of(sheet).pop(profile),
              ),
            if (clients.isEmpty && !ActiveCompanySession.canWrite('clients'))
              const Padding(padding: EdgeInsets.all(20),
                child: LocalizedUiText('No clients available')),
          ],
        ),
      );
      if (!mounted || ActiveCompanySession.companyId != company) return;
      ClientProfile? profile;
      if (selected is ClientProfile) {
        profile = selected;
      } else if (selected == 'create' && ActiveCompanySession.canWrite('clients')) {
        final input = await Sign2DigitalNavigation.open<ClientDraft>(
          context, const AddClientScreen());
        if (input == null || !mounted || ActiveCompanySession.companyId != company) return;
        profile = await repository.createClient(input);
        if (!mounted || ActiveCompanySession.companyId != company) return;
        _clientsFuture = _loadClients(repository);
      }
      if (profile == null) return;
      if (_draft.clientId != profile.id) _draft.jobId = null;
      _draft.clientId = profile.id;
      _draft.clientName = profile.companyName;
      _draft.billingAddress = profile.address;
      _draft.clientEmail = profile.email;
      _draft.clientPhone = profile.phone;
      _updated();
    } catch (_) {
      if (mounted) _notice('Unable to save the client.');
    } finally {
      _pickingDirectClient = false;
    }
  }

  Future<void> _selectCurrencyDirectly() async {
    final selected = await Sign2DigitalSelectionSheet.show(context,
      title: 'Currency', options: const ['CHF', 'GBP', 'EUR', 'USD'],
      selected: _draft.currency, icon: Icons.currency_exchange_outlined);
    if (selected != null && mounted) {
      _draft.currency = selected;
      _updated();
    }
  }

  Future<void> _selectDateDirectly() async {
    final selected = await showDatePicker(context: context,
      initialDate: _draft.date, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (selected != null && mounted) {
      _draft.date = selected;
      _updated();
    }
  }

  Future<void> _openAiCreation() async {
    if (_generatingAi || _savingToServer) return;
    _generatingAi = true;
    final company = ActiveCompanySession.companyId;
    try {
      final generated = await Sign2DigitalNavigation.open<QuoteReviewDraft>(context,
        CreateQuoteScreen(
          clientId: _draft.clientId, jobId: _draft.jobId, companyId: _draft.companyId,
          clientName: _draft.clientName, clientEmail: _draft.clientEmail,
          clientPhone: _draft.clientPhone, clientAddress: _draft.billingAddress,
          aiOnly: true, fallbackCurrency: _draft.currency,
        ));
      if (generated == null || !mounted || ActiveCompanySession.companyId != company) return;
      // Preserve real manual work and photographs. Only discard an empty starter row.
      _draft.items.removeWhere((item) =>
        item.title.trim().isEmpty && item.description.trim().isEmpty &&
        item.unitPrice.trim().isEmpty && item.photos.isEmpty &&
        (item.quantity.isEmpty || item.quantity == '1') &&
        (item.dimensions?.trim().isEmpty ?? true) && item.otherFields.isEmpty);
      for (final item in generated.items) {
        _nextItemNumber++;
        _draft.items.add(QuoteReviewWorkItem(
          id: 'ai-${DateTime.now().microsecondsSinceEpoch}-$_nextItemNumber',
          title: item.title, description: item.description,
          quantity: item.quantity, dimensions: item.dimensions,
          unitPrice: item.unitPrice, photos: item.photos,
          otherFields: item.otherFields, unresolvedOtherFields: item.unresolvedOtherFields,
        ));
      }
      _draft.currency = generated.currency;
      if (generated.vatConfirmed) {
        _draft.vatBasisPoints = generated.vatBasisPoints;
        _draft.vatConfirmed = true;
      }
      if (generated.depositFixedMinor != null || generated.depositBasisPoints != 0) {
        _draft.depositFixedMinor = generated.depositFixedMinor;
        _draft.depositBasisPoints = generated.depositBasisPoints;
      }
      if (generated.validUntil != null) _draft.validUntil = generated.validUntil;
      if (generated.terms.trim().isNotEmpty) _draft.terms = generated.terms;
      _draft.sourceMethod = generated.sourceMethod;
      _updated();
    } finally {
      _generatingAi = false;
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
    var iban = _draft.payment?.iban ?? '';
    var accountHolder = _draft.payment?.accountHolder ?? '';
    var street = _draft.payment?.street ?? '';
    var buildingNumber = _draft.payment?.buildingNumber ?? '';
    var postalCode = _draft.payment?.postalCode ?? '';
    var city = _draft.payment?.city ?? '';
    var country = _draft.payment?.country ?? 'CH';
    var vat = _draft.vatConfirmed ? quotePercentText(_draft.vatBasisPoints) : '';
    var deposit = quotePercentText(_draft.depositBasisPoints);
    var fixedDeposit = _draft.depositFixedMinor == null ? '' :
        '${_draft.depositFixedMinor! ~/ 100}.${(_draft.depositFixedMinor! % 100).toString().padLeft(2, '0')}';
    var chosenCurrency = _draft.currency;
    var chosenDate = _draft.date;
    DateTime? validUntil = _draft.validUntil;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => Sign2DigitalFormDialog(
          title: LocalizedUiText(widget.simplifiedCreation ? 'More Info' : 'Edit Quote Details'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!widget.simplifiedCreation) ...[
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
              ],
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
              if (!widget.simplifiedCreation) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: ['CHF', 'GBP', 'EUR', 'USD'].contains(chosenCurrency)
                    ? chosenCurrency : 'CHF',
                decoration: const InputDecoration(labelText: 'Currency',
                  prefixIcon: Icon(Icons.currency_exchange_outlined),
                ),
                items: ['CHF', 'GBP', 'EUR', 'USD'].map((value) =>
                    DropdownMenuItem(value: value, child: Text(value))).toList(),
                onChanged: (value) {
                  if (value != null) {
                    updateDialog(() => chosenCurrency = value);
                  }
                },
              ),
              ],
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
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Deposit %',
                  hintText: 'Enter deposit %',
                  iconAsset: '', leadingIcon: Icons.payments_outlined,
                  initialValue: deposit, onChanged: (value) => deposit = value,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Fixed deposit amount', hintText: 'Leave empty to use percentage',
                  iconAsset: '', leadingIcon: Icons.payments_outlined,
                  initialValue: fixedDeposit, onChanged: (value) => fixedDeposit = value,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                key: const Key('quote-edit-valid-until'),
                onPressed: () async {
                  final selected = await showDatePicker(
                    context: context, initialDate: validUntil ?? chosenDate,
                    firstDate: DateTime(2000), lastDate: DateTime(2100));
                  if (selected != null) {
                    updateDialog(() => validUntil = selected);
                  }
                },
                icon: const Icon(Icons.event_available_outlined),
                label: Text(AppStrings.of(context).format('Valid until: {date}', {'date': validUntil == null ? AppStrings.of(context).tr('Not set') : _dateText(validUntil!)})),
              ),
              const Divider(),
              const LocalizedUiText('Optional payment account (QR only when complete)'),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Swiss IBAN',
                  hintText: 'Enter swiss iban',
                  iconAsset: '', leadingIcon: Icons.account_balance_outlined,
                  initialValue: iban, onChanged: (value) => iban = value,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Account holder',
                  hintText: 'Enter account holder',
                  iconAsset: '', leadingIcon: Icons.person_outline,
                  initialValue: accountHolder, onChanged: (value) => accountHolder = value,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Payee street',
                  hintText: 'Enter payee street',
                  iconAsset: '', leadingIcon: Icons.signpost_outlined,
                  initialValue: street, onChanged: (value) => street = value,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Building number',
                  hintText: 'Enter building number',
                  iconAsset: '', leadingIcon: Icons.home_outlined,
                  initialValue: buildingNumber, onChanged: (value) => buildingNumber = value,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Postal code',
                  hintText: 'Enter postal code',
                  iconAsset: '', leadingIcon: Icons.markunread_mailbox_outlined,
                  initialValue: postalCode, onChanged: (value) => postalCode = value,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Payee city',
                  hintText: 'Enter payee city',
                  iconAsset: '', leadingIcon: Icons.location_city_outlined,
                  initialValue: city, onChanged: (value) => city = value,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Sign2DigitalInputField(
                  label: 'Country (CH/LI)',
                  hintText: 'Enter country (ch/li)',
                  iconAsset: '', leadingIcon: Icons.public_outlined,
                  initialValue: country, onChanged: (value) => country = value,
                ),
              ),
              if (!widget.simplifiedCreation) TextButton.icon(
                key: const Key('quote-edit-date'),
                onPressed: () async {
                  final result = await showDatePicker(
                    context: context,
                    initialDate: chosenDate,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                  );
                  if (result != null) {
                    updateDialog(() => chosenDate = result);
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
    final depositBasisPoints = parseQuoteMinorUnits(deposit.replaceAll(',', '.'));
    final fixedMinor = fixedDeposit.trim().isEmpty ? null : parseQuoteMinorUnits(fixedDeposit.replaceAll(',', '.'));
    if ((vat.trim().isNotEmpty && (vatBasisPoints == null || vatBasisPoints > 10000)) ||
        (fixedMinor == null && (depositBasisPoints == null || depositBasisPoints > 10000))) {
      _notice('Enter VAT and deposit percentages between 0 and 100.');
      return;
    }
    if (fixedDeposit.trim().isNotEmpty && fixedMinor == null) {
      _notice('Enter a valid fixed deposit amount.');
      return;
    }
    _draft.vatBasisPoints = vatBasisPoints ?? 0;
    _draft.vatConfirmed = vat.trim().isNotEmpty;
    _draft.depositBasisPoints = fixedMinor == null ? depositBasisPoints! : 0;
    _draft.depositFixedMinor = fixedMinor;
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
    _draft.payment = iban.trim().isEmpty ? null : QuotePaymentDetails(
      iban: iban.trim(), accountHolder: accountHolder.trim(),
      street: street.trim(), buildingNumber: buildingNumber.trim(),
      postalCode: postalCode.trim(), city: city.trim(),
      country: country.trim(),
    );
    _updated();
  }

  void _addItem() {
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
    if (_savingToServer) return;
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
      try {
        final approved = await RemoteQuoteRepository.shared.approveForSending(_draft);
        if (!mounted) return;
        setState(() => _draft = approved);
      } catch (error) {
        if (mounted && !await Sign2DigitalSubscriptionGate.handle(
            context, error)) {
          _notice('Server approval failed: $error');
        }
        return;
      } finally {
        if (mounted) setState(() => _savingToServer = false);
      }
    } else {
      _draft.approvedLocally = true;
    }
    QuoteReviewSessionStore.save(_draft);
    DocumentActivitySession.approved(_draft);
    final approvedSnapshot = _draft.copy();
    widget.onApproved?.call(approvedSnapshot);
    if (!mounted) return;
    if (_remoteMode) {
      await Sign2DigitalNavigation.push<void>(context, MaterialPageRoute<void>(
        builder: (_) => SendQuoteScreen(quote: approvedSnapshot),
      ));
      return;
    }
    // Retain the existing local/Figma preview flow for unsaved demo quotes.
    Sign2DigitalNavigation.push<void>(context,MaterialPageRoute<void>(
      builder: (_) => QuotePreviewScreen(quote: approvedSnapshot),
    ));
  }

  String _dateText(DateTime date) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return AppDisplayFormats.date(context, date, short: true,
      english: '${date.day} ${months[date.month - 1]} ${date.year}');
  }

  Widget _outlineAction({required String label, required VoidCallback onTap,
      required Key key, IconData? icon}) {
    return OutlinedButton.icon(
      key: key,
      onPressed: onTap,
      icon: Icon(icon ?? Icons.edit_outlined, size: 18),
      label: LocalizedUiText(label, maxLines: 1, style: const TextStyle(fontFamily: 'Inter',
          fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.primary)),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        minimumSize: const Size(0, 40),
        side: const BorderSide(color: AppColors.primary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _panelHeader(String heading, Widget action) => Row(children: [
    Expanded(child: LocalizedUiText(heading, style: const TextStyle(fontFamily: 'Inter',
      fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.dark))),
    const SizedBox(width: 8),
    action,
  ]);

  Widget _detailRow(String label, String value, {bool divider = true, VoidCallback? onTap}) => Column(children: [
    InkWell(onTap: onTap, child:
    Padding(padding: const EdgeInsets.symmetric(vertical: 15), child: Row(children: [
      Expanded(flex: 4, child: LocalizedUiText(label, style: const TextStyle(fontFamily: 'Inter',
          fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.placeholder))),
      const SizedBox(width: 10),
      Expanded(flex: 6, child: Text(value.isEmpty ? 'Not Specified' : value,
          softWrap: true, style: TextStyle(fontFamily: 'Inter', fontSize: 14,
          fontWeight: FontWeight.w500,
          color: value.isEmpty ? const Color(0xFFE6A23C) : AppColors.dark))),
      if (onTap != null) const Icon(Icons.keyboard_arrow_down, color: AppColors.placeholder),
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
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _panelHeader('Quote Details', _outlineAction(
                key: const Key('quote-edit-details'), label: widget.simplifiedCreation ? 'More Info' : 'Edit',
                onTap: _editDetails)),
              const SizedBox(height: 15),
              _detailRow('Client', widget.simplifiedCreation && _draft.clientName.isEmpty
                  ? AppStrings.of(context).tr('Select client') : _draft.clientName,
                  onTap: widget.simplifiedCreation ? _selectClientDirectly : null),
              if (widget.simplifiedCreation)
                _detailRow('Currency', _draft.currency, onTap: _selectCurrencyDirectly)
              else
                _detailRow('Quote Number', _draft.quoteNumber.trim().isEmpty
                  ? 'Assigned automatically on save' : _draft.quoteNumber),
              _detailRow('Date', _dateText(_draft.date), divider: false,
                  onTap: widget.simplifiedCreation ? _selectDateDirectly : null),
            ]),
          ),
          const SizedBox(height: 20),
          Sign2DigitalQuoteShadowPanel(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _panelHeader('Work Items', _outlineAction(
                key: const Key('quote-add-items'), label: 'Add Items',
                icon: Icons.add, onTap: _addItem)),
              const SizedBox(height: 20),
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
                    remainingPhotoCount: 12 - _draft.items.fold<int>(0, (sum, item) => sum + item.photos.length),
                    remainingPhotoBytes: 1500000 - _draft.items.expand((item) => item.photos)
                        .fold<int>(0, (sum, encoded) => sum + base64Decode(encoded).length),
                  ),
                ],
            ]),
          ),
          const SizedBox(height: 20),
          _pricingRow('Subtotal', _draft.subtotalMinor == null
              ? '${quoteMoney(_draft.validSubtotalMinor, _draft.currency)} (partial)'
              : quoteMoney(_draft.subtotalMinor, _draft.currency)),
          _pricingRow(_draft.vatConfirmed ? AppStrings.of(context).format('VAT ({rate}%)', {'rate': quotePercentText(_draft.vatBasisPoints)}) : 'VAT not specified — confirm rate',
              quoteMoney(_draft.vatMinor, _draft.currency)),
          _pricingRow(_draft.depositFixedMinor == null ? AppStrings.of(context).format('Deposit ({rate}%)', {'rate': quotePercentText(_draft.depositBasisPoints)}) : 'Deposit due',
              quoteMoney(_draft.depositMinor, _draft.currency)),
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
          if (!_draft.allItemPricesValid) ...[
            const SizedBox(height: 8),
            const LocalizedUiText('Pricing incomplete — resolve amber fields before approval.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 12,
                  color: Color(0xFFE6A23C))),
          ],
          const SizedBox(height: 25),
          Container(
            decoration: BoxDecoration(
              color: AppColors.white,
              border: Border.all(color: AppColors.lightBorder),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                key: const Key('quote-terms-toggle'),
                onTap: () => setState(() => _termsExpanded = !_termsExpanded),
                child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
                  const Expanded(child: LocalizedUiText('Terms & Conditions', style: TextStyle(
                      fontFamily: 'Inter', fontSize: 14,
                      fontWeight: FontWeight.w500, color: AppColors.dark))),
                  Icon(_termsExpanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                      color: AppColors.dark),
                ])),
              ),
              if (_termsExpanded) Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: TextFormField(
                  key: const Key('quote-terms-edit'),
                  initialValue: _draft.terms,
                  minLines: 3, maxLines: null,
                  onChanged: (value) { _draft.terms = value; _updated(); },
                  style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
                    color: AppColors.dark),
                  decoration: const InputDecoration(
                    hintText: 'No company terms attached. Enter applicable terms here.',
                    border: OutlineInputBorder(),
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
    padding: const EdgeInsets.fromLTRB(20, 36, 20, 24),
    child: Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900),
      child: LayoutBuilder(builder: (context, constraints) {
        final save = SizedBox(height: 48,
          child: OutlinedButton(
            key: const Key('quote-save-draft'),
            onPressed: _saveDraft,
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.primary),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
            child: const LocalizedUiText('Save Draft', textAlign: TextAlign.center,
                style: TextStyle(fontFamily: 'Inter', fontSize: 16,
                fontWeight: FontWeight.w500, color: AppColors.primary)),
          ),
        );
        final approve = Sign2DigitalPrimaryButton(
          key: const Key('quote-approve'), label: 'Approve and Send to Customer', compactLabel: true, onPressed: _approve);
        if (constraints.maxWidth < 680) {
          return Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: double.infinity, child: save),
            const SizedBox(height: 10),
            approve,
          ]);
        }
        return Row(children: [
          Expanded(child: save),
          const SizedBox(width: 10),
          Expanded(child: approve),
        ]);
      }),
    )),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true,
        title: widget.simplifiedCreation ? 'Create Quote' : 'Review Quote',
        trailing: widget.simplifiedCreation ? IconButton(
          key: const Key('quote-create-ai'),
          tooltip: AppStrings.of(context).tr('Generate Draft'),
          icon: const Icon(Icons.auto_awesome, color: AppColors.primary),
          onPressed: _openAiCreation,
        ) : null,
        onBack: () => Navigator.of(context).maybePop()),
      Expanded(child: SingleChildScrollView(
        key: const Key('review-quote-scroll'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _body(),
          _bottomButtons(),
        ]),
      )),
    ])),
  );
}
