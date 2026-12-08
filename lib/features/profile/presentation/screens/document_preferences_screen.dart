import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../../core/widgets/sign2digital_selection_field.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';
import '../../data/document_preferences_repository.dart';

class DefaultVatField extends StatefulWidget {
  const DefaultVatField({super.key});
  @override
  State<DefaultVatField> createState() => _DefaultVatFieldState();
}

class _DefaultVatFieldState extends State<DefaultVatField> {
  final _repo = DocumentPreferencesRepository.shared;
  static const _rates = <String, int?>{
    'Not set': null, 'Standard rate — 8.1%': 810,
    'Reduced rate — 2.6%': 260, 'Accommodation rate — 3.8%': 380,
    'No VAT — 0%': 0,
  };
  int? _rate;
  bool _busy = true, _failed = false;
  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _busy = true; _failed = false; });
    try {
      final prefs = await _repo.load();
      if (mounted) setState(() => _rate = prefs.vatBasisPoints);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _value {
    for (final entry in _rates.entries) {
      if (entry.value == _rate) return entry.key;
    }
    return '${_rate! / 100}%';
  }

  Future<void> _pick() async {
    if (_busy || !ActiveCompanySession.isOwner) return;
    final company = ActiveCompanySession.companyId;
    final choice = await Sign2DigitalSelectionSheet.show(context,
      title: 'Default VAT', icon: Icons.percent,
      options: [..._rates.keys, 'Custom VAT'], selected: _value,
      translateOptions: true);
    if (!mounted || choice == null || company != ActiveCompanySession.companyId) return;
    int? rate;
    if (choice == 'Custom VAT') {
      var value = _rate == null ? '' : '${_rate! / 100}';
      final ok = await showDialog<bool>(context: context, builder: (dialog) =>
        Sign2DigitalFormDialog(title: const LocalizedUiText('Custom VAT'),
          content: Sign2DigitalInputField(label: 'VAT %', hintText: 'Enter vat %',
            iconAsset: '', leadingIcon: Icons.percent,
            initialValue: value, onChanged: (v) => value = v,
            keyboardType: const TextInputType.numberWithOptions(decimal: true)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog, false), child: const LocalizedUiText('Cancel')),
            TextButton(onPressed: () => Navigator.pop(dialog, true), child: const LocalizedUiText('Apply')),
          ]));
      if (!mounted || ok != true || company != ActiveCompanySession.companyId) return;
      final number = double.tryParse(value.trim().replaceAll(',', '.'));
      if (number == null || !number.isFinite || number < 0 || number > 100 ||
          !RegExp(r'^\d{1,3}([.,]\d{1,2})?$').hasMatch(value.trim())) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:
          Text(AppStrings.of(context).tr('Enter a VAT rate between 0 and 100.'))));
        return;
      }
      rate = (number * 100).round();
    } else {
      if (!_rates.containsKey(choice)) return;
      rate = _rates[choice];
    }
    setState(() => _busy = true);
    try {
      final saved = await _repo.update({'vat_basis_points': rate});
      if (mounted) setState(() => _rate = saved.vatBasisPoints);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:
        Text(AppStrings.of(context).tr('Unable to save this setting. Please try again.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Sign2DigitalSelectionField(label: 'Default VAT', iconAsset: '',
      leadingIcon: Icons.percent, hintText: 'Not set',
      value: _busy ? 'Loading...' : _failed ? 'Tap to retry.' : _value,
      translateValue: true, onTap: _failed ? _load : _pick,
      trailing: const Icon(Icons.keyboard_arrow_down_rounded, color: AppColors.secondaryText)),
    if (!ActiveCompanySession.isOwner) const LocalizedUiText('Only the company owner can change these settings.'),
  ]);
}

class DefaultTextsScreen extends StatefulWidget {
  const DefaultTextsScreen({super.key});
  @override
  State<DefaultTextsScreen> createState() => _DefaultTextsScreenState();
}

class _DefaultTextsScreenState extends State<DefaultTextsScreen> {
  static const _labels = {
    'quote_terms': 'Default quotation terms',
    'quote_email_message': 'Default quotation email',
    'quote_short_message': 'Short quote message',
    'invoice_terms': 'Default invoice terms',
    'invoice_email_message': 'Default invoice email',
  };
  final _repo = DocumentPreferencesRepository.shared;
  final _controllers = <String, TextEditingController>{};
  final _reset = <String>{};
  bool _busy = true, _failed = false;
  int? _company;
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() {
    for (final c in _controllers.values) { c.dispose(); }
    super.dispose();
  }

  String _default(String key) => switch (key) {
    'quote_terms' => AppStrings.of(context).tr(DocumentPreferences.quoteTerms),
    'quote_email_message' => DocumentPreferences.quoteEmail,
    'quote_short_message' => DocumentPreferences.quoteShort,
    'invoice_terms' => AppStrings.of(context).tr(DocumentPreferences.invoiceTerms),
    'invoice_email_message' => AppStrings.of(context).tr(DocumentPreferences.invoiceEmail),
    _ => '',
  };

  Future<void> _load() async {
    setState(() { _busy = true; _failed = false; });
    _company = ActiveCompanySession.companyId;
    try {
      final result = await _repo.load();
      if (!mounted) return;
      for (final key in _labels.keys) {
        (_controllers[key] ??= TextEditingController()).text = (result.texts[key]?.trim().isNotEmpty ?? false) ? result.texts[key]! : _default(key);
        if (!(result.texts[key]?.trim().isNotEmpty ?? false)) _reset.add(key); else _reset.remove(key);
      }
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (_busy || _company != ActiveCompanySession.companyId || !ActiveCompanySession.isOwner) return;
    setState(() => _busy = true);
    try {
      await _repo.update({'texts': {
        for (final key in _labels.keys) key: _reset.contains(key) ? null : _controllers[key]!.text
      }});
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:
        Text(AppStrings.of(context).tr('Unable to save this setting. Please try again.'))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle: true, title: 'Default Texts',
        onBack: () => Navigator.of(context).maybePop()),
      Expanded(child: ListView(padding: const EdgeInsets.all(20), children: [
        if (_busy) const Center(child: CircularProgressIndicator())
        else if (_failed) TextButton(onPressed: _load, child: const LocalizedUiText('Tap to retry.'))
        else ...[
          for (final entry in _labels.entries) ...[
            Sign2DigitalInputField(label: entry.value, hintText: entry.value, iconAsset: '',
              leadingIcon: Icons.description_outlined, controller: _controllers[entry.key],
              minLines: 3, maxLines: null, maxLength: entry.key.endsWith('_message') ? 2000 : 6000,
              readOnly: !ActiveCompanySession.isOwner, onChanged: (_) => _reset.remove(entry.key)),
            Text(entry.key == 'invoice_email_message'
                ? '{client}  {number}  {date}  {amount}  {company}\n{details}  {quotation}  {job}  {additional_items}  {items}  {amount_due}'
                : entry.key.endsWith('_terms') ? '{client}  {date}  {amount}' : '{client}  {number}  {date}  {amount}',
              style: const TextStyle(fontFamily: 'Inter', fontSize: 12, color: AppColors.secondaryText)),
            if (ActiveCompanySession.isOwner) Align(alignment: Alignment.centerRight,
              child: TextButton(onPressed: () {
                _controllers[entry.key]!.text = _default(entry.key);
                _reset.add(entry.key);
              }, child: const LocalizedUiText('Reset to Default'))),
            const SizedBox(height: 20),
          ],
          if (ActiveCompanySession.isOwner) Sign2DigitalPrimaryButton(label: 'Save Changes', onPressed: _save),
        ],
      ])),
    ])));
}
