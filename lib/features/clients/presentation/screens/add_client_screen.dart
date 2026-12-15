import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';
import 'package:sign2digital/core/localization/app_strings.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../data/device_phone_contact_source.dart';
import '../../models/import_contact_model.dart';
import '../widgets/sign2digital_details_tabs.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/services/sign2digital_request_key.dart';
import '../../../../core/theme/app_spacing.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/sign2digital_country_selector.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_multiline_field.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_outlined_button.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';
import '../../../../core/services/sign_api_client.dart';
import '../../domain/client_draft.dart';
import '../../domain/client_profile.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/widgets/sign2digital_selection_field.dart';
import '../../../profile/data/document_preferences_repository.dart';
import '../../../profile/presentation/widgets/document_vat_picker.dart';

/// UI-first client creation form. No network call or backend success claim.
class AddClientScreen extends StatefulWidget {
  const AddClientScreen({super.key, this.onSaveClient, this.initialClient,
    this.onDeleteClient, this.saveForQuote, this.contactSource});

  /// Optional integration callback; otherwise returns a draft via Navigator.pop.
  final ValueChanged<ClientDraft>? onSaveClient;

  /// Used by Client Details to prefill the existing form in edit mode.
  final ClientProfile? initialClient;
  final Future<void> Function()? onDeleteClient;
  /// Quote entry waits for the real saved client before returning to creation.
  final Future<ClientProfile> Function(ClientDraft)? saveForQuote;
  final PhoneContactSource? contactSource;

  @override
  State<AddClientScreen> createState() => _AddClientScreenState();
}

class _AddClientScreenState extends State<AddClientScreen> {
  final _formKey = GlobalKey<FormState>();
  final String _requestKey = Sign2DigitalRequestKey.create();
  bool _submitted = false;
  bool _deleting = false;
  bool _confirmingDelete = false;
  bool _savingForQuote = false;
  bool _choosingContact = false;
  int _creationMode = 1;
  int? _vatBasisPoints, _defaultVatBasisPoints;
  bool _vatLoading = false, _vatFailed = false, _vatPicking = false;
  bool get _quoteEntry => widget.saveForQuote != null && widget.initialClient == null;
  final _fullName = TextEditingController();
  final _company = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _notes = TextEditingController();
  Sign2DigitalCountry? _country = Sign2DigitalCountries.switzerland;

  @override
  void initState() {
    super.initState();
    final existing = widget.initialClient;
    _vatBasisPoints = existing?.vatBasisPoints;
    if (DocumentPreferencesRepository.shared.available) _loadVatDefault();
    if (existing == null) {
      return;
    }
    _fullName.text = existing.fullName.isNotEmpty
        ? existing.fullName
        : existing.companyName;
    _company.text = existing.companyName;
    _address.text = existing.address;
    _email.text = existing.email;
    _notes.text = existing.notes;
    for (final country in Sign2DigitalCountries.all) {
      if (country.isoCode == existing.countryIsoCode) {
        _country = country;
        break;
      }
    }
    var number = existing.nationalPhoneNumber.isNotEmpty
        ? existing.nationalPhoneNumber
        : existing.phone;
    if (existing.dialingCode.isNotEmpty &&
        number.startsWith(existing.dialingCode)) {
      number = number.substring(existing.dialingCode.length).trim();
    }
    _phone.text = number;
  }

  Future<void> _loadVatDefault() async {
    final company = ActiveCompanySession.companyId;
    setState(() { _vatLoading = true; _vatFailed = false; });
    try {
      final preferences = await DocumentPreferencesRepository.shared.load();
      if (mounted && company == ActiveCompanySession.companyId) {
        setState(() => _defaultVatBasisPoints = preferences.vatBasisPoints);
      }
    } catch (_) {
      if (mounted) setState(() => _vatFailed = true);
    } finally {
      if (mounted) setState(() => _vatLoading = false);
    }
  }

  Future<void> _pickVat() async {
    if (_vatPicking || _savingForQuote || _submitted) return;
    _vatPicking = true;
    try {
      final choice = await DocumentVatPicker.show(context,
        current: _vatBasisPoints, allowInherited: true,
        defaultRate: _defaultVatBasisPoints);
      if (mounted && choice != null) setState(() => _vatBasisPoints = choice.rate);
    } finally { _vatPicking = false; }
  }

  String get _vatLabel {
    final rate = _vatBasisPoints;
    if (rate != null) return DocumentVatPicker.label(rate);
    final inherited = AppStrings.of(context).tr('Use default VAT');
    if (_vatLoading) return '$inherited — ${AppStrings.of(context).tr('Loading...')}';
    if (_vatFailed) return inherited;
    final fallback = _defaultVatBasisPoints;
    return fallback == null ? inherited : '$inherited (${DocumentVatPicker.label(fallback)})';
  }

  @override
  void dispose() {
    _fullName.dispose();
    _company.dispose();
    _address.dispose();
    _phone.dispose();
    _email.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_submitted || _deleting || _confirmingDelete || _savingForQuote || _choosingContact) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final draft = ClientDraft(
      requestKey: widget.initialClient == null ? _requestKey : null,
      fullName: _fullName.text.trim(),
      companyName: _company.text.trim(),
      address: _address.text.trim(),
      countryIsoCode: _country?.isoCode ?? '',
      dialingCode: _country?.dialCode ?? '',
      phoneNumber: _phone.text.trim(),
      email: _email.text.trim(),
      notes: _notes.text.trim(),
      vatBasisPoints: _vatBasisPoints,
    );
    if (_quoteEntry) {
      setState(() => _savingForQuote = true);
      try {
        final saved = await widget.saveForQuote!(draft);
        if (!mounted) return;
        _submitted = true;
        Navigator.of(context).pop(saved);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: LocalizedUiText(
          error is SignApiException ? error.message : 'Unable to save client. Please try again.')));
      } finally {
        if (mounted) setState(() => _savingForQuote = false);
      }
      return;
    }
    _submitted = true;
    if (widget.onSaveClient != null) {
      widget.onSaveClient!(draft);
    } else {
      Navigator.of(context).pop(draft);
    }
  }

  Future<void> _selectCreationMode(int index) async {
    if (_savingForQuote || _choosingContact) return;
    if (index == 1) {
      setState(() => _creationMode = 1);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final previousMode = _creationMode;
    setState(() { _creationMode = 0; _choosingContact = true; });
    ImportContactModel? selected;
    try {
      final contacts = await (widget.contactSource ?? const DevicePhoneContactSource()).load();
      if (!mounted) return;
      if (contacts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: LocalizedUiText('No phone contacts available.')));
        return;
      }
      selected = await Sign2DigitalSelectionSheet.showCustom<ImportContactModel>(
        context: context, title: 'Select Contact', icon: Icons.contacts_outlined,
        subtitle: 'Choose a contact for this client',
        builder: (sheet) {
          var query = '';
          return StatefulBuilder(builder: (context, update) {
            final filtered = contacts.where((contact) => [
              contact.fullName, contact.phoneNumber, contact.email,
            ].any((value) => value.toLowerCase().contains(query.trim().toLowerCase()))).toList();
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Padding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: TextField(
                  key: const Key('quote-contact-search'),
                  onChanged: (value) => update(() => query = value),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: AppStrings.of(context).tr('Search contacts'),
                  ),
                )),
              Flexible(child: ListView.separated(
                shrinkWrap: true, itemCount: filtered.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final contact = filtered[i];
                  final detail = [contact.phoneNumber, contact.email]
                      .where((value) => value.isNotEmpty).join(' · ');
                  return ListTile(
                    key: ValueKey('quote-contact-${contact.id}'),
                    title: Text(contact.fullName),
                    subtitle: detail.isEmpty ? null : Text(detail),
                    onTap: () => Navigator.of(sheet).pop(contact),
                  );
                },
              )),
              if (filtered.isEmpty) const Padding(padding: EdgeInsets.all(16),
                child: LocalizedUiText('No phone contacts available.')),
            ]);
          });
        },
      );
      if (!mounted || selected == null) return;
      final contact = selected;
      setState(() {
        _fullName.text = contact.fullName;
        _email.text = contact.email;
        final raw = contact.phoneNumber.trim();
        // Only infer a calling code from an explicit international prefix.
        // Keep ambiguous/local numbers unchanged and let the user choose a country.
        final international = raw.startsWith('00') ? '+${raw.substring(2)}' : raw;
        final compact = international.replaceAll(RegExp(r'[\s()\-]'), '');
        final matches = Sign2DigitalCountries.all.where((country) =>
            compact.startsWith(country.dialCode)).toList()
          ..sort((a, b) => b.dialCode.length.compareTo(a.dialCode.length));
        final longest = matches.isEmpty ? <Sign2DigitalCountry>[] : matches.where(
          (country) => country.dialCode.length == matches.first.dialCode.length).toList();
        _country = longest.length == 1 ? longest.first : null;
        _phone.text = _country == null ? raw : compact.substring(_country!.dialCode.length);
      });
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('Unable to access contacts. Check your device permissions or add clients manually.')));
    } finally {
      if (mounted) setState(() {
        _choosingContact = false;
        if (selected == null) _creationMode = previousMode;
      });
    }
  }

  Future<void> _chooseUnknownCountry() async {
    final selected = await Sign2DigitalSelectionSheet.showCustom<Sign2DigitalCountry>(
      context: context, title: 'Select Country', icon: Icons.public_outlined,
      builder: (sheet) => ListView.builder(
        shrinkWrap: true, itemCount: Sign2DigitalCountries.all.length,
        itemBuilder: (_, index) {
          final country = Sign2DigitalCountries.all[index];
          return ListTile(title: Text(country.displayName),
            onTap: () => Navigator.of(sheet).pop(country));
        },
      ),
    );
    if (!mounted || selected == null) return;
    setState(() {
      final value = _phone.text.trim().replaceAll(RegExp(r'[\s()\-]'), '');
      final international = value.startsWith('00') ? '+${value.substring(2)}' : value;
      if (international.startsWith(selected.dialCode)) {
        _phone.text = international.substring(selected.dialCode.length);
      }
      _country = selected;
    });
  }

  Future<void> _delete() async {
    final action = widget.onDeleteClient;
    if (widget.initialClient == null || action == null ||
        _submitted || _deleting || _confirmingDelete) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _confirmingDelete = true;
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => Sign2DigitalFormDialog(
          title: const LocalizedUiText('Delete Client'),
          content: const LocalizedUiText(
            'Remove this client from the client list? Existing linked records will be retained.'),
          actions: [
            Sign2DigitalOutlinedButton(label: 'Cancel', primaryOutline: true,
              onPressed: () => Navigator.of(dialog).pop(false)),
            Sign2DigitalOutlinedButton(
              key: const Key('confirm-delete-client'), label: 'Delete', destructive: true,
              onPressed: () => Navigator.of(dialog).pop(true)),
          ],
        ),
      );
    } finally {
      _confirmingDelete = false;
    }
    if (!mounted || confirmed != true) return;
    setState(() => _deleting = true);
    try {
      await action();
      if (!mounted) return;
      _submitted = true;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: LocalizedUiText(error is SignApiException
            ? error.message : 'Unable to delete client. Please try again.'),
      ));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  String? _validatePhone(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) {
      return null; // Phone requirement not yet specified.
    }
    final digits = value.replaceAll(RegExp(r'\D'), '');
    final pattern = _country == null ? RegExp(r'^\+?[\d\s()\-]+$') : RegExp(r'^[\d\s()\-]+$');
    if (!pattern.hasMatch(value) || digits.length < 6) {
      return 'Enter a valid phone number';
    }
    return null;
  }

  String? _validateEmail(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) {
      return null; // Optional until product rules are confirmed.
    }
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value)
        ? null
        : 'Enter a valid email address';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(canPop: !_deleting && !_savingForQuote, child: Scaffold(
      backgroundColor: AppColors.white,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Sign2DigitalHeader(
              translateTitle: _quoteEntry,
              title: widget.initialClient == null
                  ? (_quoteEntry ? 'Create Client' : 'Add Client')
                  : 'Edit Client',
              onBack: () { if (!_deleting && !_savingForQuote) Navigator.of(context).maybePop(); },
            ),
            if (_quoteEntry)
              Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Center(child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Sign2DigitalDetailsTabs(
                    key: const Key('quote-client-creation-mode'),
                    labels: const ['Import from Contacts', 'Add Client Manually'],
                    selectedIndex: _creationMode, expandToWidth: true, filledSelection: true,
                    onSelected: _selectCreationMode,
                  ),
                ))),
            if (_choosingContact) const LinearProgressIndicator(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, viewport) => SingleChildScrollView(
                  key: const Key('add-client-scroll'),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth:
                        MediaQuery.orientationOf(context) == Orientation.landscape
                            ? double.infinity : 560),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.screenHorizontal,
                          20,
                          AppSpacing.screenHorizontal,
                          24,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (viewport.maxHeight - 44)
                                .clamp(0.0, double.infinity)
                                .toDouble(),
                          ),
                          child: IntrinsicHeight(
                            child: Form(
                              key: _formKey,
                              child: AbsorbPointer(absorbing: _savingForQuote || _choosingContact, child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Sign2DigitalInputField(
                                    label: 'Full Name',
                                    hintText: 'e.g. Marc Dupont',
                                    iconAsset: 'assets/icons/user.svg',
                                    controller: _fullName,
                                    keyboardType: TextInputType.name,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    textInputAction: TextInputAction.next,
                                    validator: (value) =>
                                        (value?.trim().isEmpty ?? true)
                                        ? 'Enter the client’s full name'
                                        : null,
                                  ),
                                  const SizedBox(height: 20),
                                  Sign2DigitalInputField(
                                    label: 'Company Name',
                                    hintText: 'e.g. Dupont Construction SA',
                                    iconAsset: 'assets/icons/company.svg',
                                    controller: _company,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    textInputAction: TextInputAction.next,
                                  ),
                                  const SizedBox(height: 20),
                                  Sign2DigitalInputField(
                                    label: 'Address',
                                    hintText: 'e.g. Rue de Lausanne 12, Geneva',
                                    iconAsset: 'assets/icons/address.svg',
                                    controller: _address,
                                    keyboardType: TextInputType.streetAddress,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    textInputAction: TextInputAction.next,
                                  ),
                                  const SizedBox(height: 20),
                                  Sign2DigitalInputField(
                                    label: 'Phone',
                                    hintText: 'e.g. 21 123 45 67',
                                    iconAsset: 'assets/icons/phone.svg',
                                    controller: _phone,
                                    keyboardType: TextInputType.phone,
                                    textInputAction: TextInputAction.next,
                                    inputPrefix: _country == null
                                      ? TextButton(onPressed: _chooseUnknownCountry,
                                          child: const LocalizedUiText('Select Country'))
                                      : Sign2DigitalCountrySelector(
                                          selected: _country!,
                                          onChanged: (value) => setState(() => _country = value),
                                        ),
                                    validator: _validatePhone,
                                  ),
                                  const SizedBox(height: 20),
                                  Sign2DigitalInputField(
                                    label: 'E-mail',
                                    hintText: 'e.g. marc@company.ch',
                                    iconAsset: 'assets/icons/email.svg',
                                    controller: _email,
                                    keyboardType: TextInputType.emailAddress,
                                    textInputAction: TextInputAction.next,
                                    validator: _validateEmail,
                                  ),
                                  const SizedBox(height: 20),
                                  Sign2DigitalSelectionField(
                                    key: const Key('client-vat-rate'),
                                    label: 'VAT %', iconAsset: '',
                                    hintText: 'Use default VAT', value: _vatLabel,
                                    leadingIcon: Icons.percent,
                                    trailing: const Icon(Icons.keyboard_arrow_down_rounded,
                                      color: AppColors.secondaryText),
                                    onTap: _pickVat,
                                  ),
                                  const SizedBox(height: 20),
                                  const LocalizedUiText(
                                    'Additional Information',
                                    style: AppTextStyles.fieldLabel,
                                  ),
                                  const SizedBox(height: 10),
                                  Sign2DigitalMultilineField(
                                    controller: _notes,
                                    iconAsset: 'assets/icons/doc_numbering.svg',
                                    hintText: "Add notes about this client's preferences or any other relevant information",
                                  ),
                                ],
                              )),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.screenHorizontal,
                8,
                AppSpacing.screenHorizontal,
                24,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth:
                    MediaQuery.orientationOf(context) == Orientation.landscape
                        ? double.infinity : 520),
                  child: widget.initialClient != null && widget.onDeleteClient != null
                      ? Row(children: [
                          Expanded(child: Sign2DigitalPrimaryButton(
                            key: const Key('save-client-button'),
                            label: 'Save Changes', height: 52, compactLabel: true,
                            enabled: !_deleting, onPressed: _save,
                          )),
                          const SizedBox(width: 15),
                          Expanded(child: Sign2DigitalOutlinedButton(
                            key: const Key('delete-client-button'),
                            label: 'Delete', destructive: true,
                            enabled: !_deleting, onPressed: _delete,
                          )),
                        ])
                      : Sign2DigitalPrimaryButton(
                          key: const Key('save-client-button'),
                          label: _quoteEntry ? 'Save' : widget.initialClient == null ? 'Save Client' : 'Save Changes',
                          enabled: !_savingForQuote && !_choosingContact,
                          loading: _savingForQuote,
                          onPressed: _save,
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    ));
  }
}
