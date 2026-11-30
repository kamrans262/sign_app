import 'package:flutter/material.dart';
import 'package:sign2digital/core/localization/localized_ui_text.dart';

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

/// UI-first client creation form. No network call or backend success claim.
class AddClientScreen extends StatefulWidget {
  const AddClientScreen({super.key, this.onSaveClient, this.initialClient,
    this.onDeleteClient});

  /// Optional integration callback; otherwise returns a draft via Navigator.pop.
  final ValueChanged<ClientDraft>? onSaveClient;

  /// Used by Client Details to prefill the existing form in edit mode.
  final ClientProfile? initialClient;
  final Future<void> Function()? onDeleteClient;

  @override
  State<AddClientScreen> createState() => _AddClientScreenState();
}

class _AddClientScreenState extends State<AddClientScreen> {
  final _formKey = GlobalKey<FormState>();
  final String _requestKey = Sign2DigitalRequestKey.create();
  bool _submitted = false;
  bool _deleting = false;
  bool _confirmingDelete = false;
  final _fullName = TextEditingController();
  final _company = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _notes = TextEditingController();
  Sign2DigitalCountry _country = Sign2DigitalCountries.switzerland;

  @override
  void initState() {
    super.initState();
    final existing = widget.initialClient;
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

  void _save() {
    if (_submitted || _deleting || _confirmingDelete) return;
    FocusManager.instance.primaryFocus?.unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    final draft = ClientDraft(
      requestKey: widget.initialClient == null ? _requestKey : null,
      fullName: _fullName.text.trim(),
      companyName: _company.text.trim(),
      address: _address.text.trim(),
      countryIsoCode: _country.isoCode,
      dialingCode: _country.dialCode,
      phoneNumber: _phone.text.trim(),
      email: _email.text.trim(),
      notes: _notes.text.trim(),
    );
    _submitted = true;
    if (widget.onSaveClient != null) {
      widget.onSaveClient!(draft);
    } else {
      Navigator.of(context).pop(draft);
    }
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
    if (!RegExp(r'^[\d\s()\-]+$').hasMatch(value) || digits.length < 6) {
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
    return PopScope(canPop: !_deleting, child: Scaffold(
      backgroundColor: AppColors.white,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Column(
          children: [
            Sign2DigitalHeader(
              title: widget.initialClient == null
                  ? 'Add Client'
                  : 'Edit Client',
              onBack: () { if (!_deleting) Navigator.of(context).maybePop(); },
            ),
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
                              child: Column(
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
                                    inputPrefix: Sign2DigitalCountrySelector(
                                      selected: _country,
                                      onChanged: (value) =>
                                          setState(() => _country = value),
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
                              ),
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
                          label: widget.initialClient == null ? 'Save Client' : 'Save Changes',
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
