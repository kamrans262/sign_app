import 'package:flutter/material.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/widgets/sign2digital_form_dialog.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_selection_sheet.dart';
import '../../../quotes/domain/quote_review_models.dart';

/// Shared existing VAT options, including explicit zero and custom rates.
/// A null result means dismissed; a returned record with null rate means inherit.
abstract final class DocumentVatPicker {
  static const rates = <String, int>{
    'Standard rate — 8.1%': 810,
    'Reduced rate — 2.6%': 260,
    'Accommodation rate — 3.8%': 380,
    'No VAT — 0%': 0,
  };

  static String label(int? rate) => rate == null
      ? 'Not set' : '${quotePercentText(rate)}%';

  static Future<({int? rate})?> show(BuildContext context, {
    required int? current,
    bool allowInherited = false,
    int? defaultRate,
  }) async {
    final company = ActiveCompanySession.companyId;
    final inherited = AppStrings.of(context).tr('Use default VAT') +
        (defaultRate == null ? '' : ' (${label(defaultRate)})');
    final choice = await Sign2DigitalSelectionSheet.show(context,
      title: 'VAT %', icon: Icons.percent,
      options: [if (allowInherited) 'inherit', ...rates.keys, 'Custom VAT'],
      selected: current == null && allowInherited ? 'inherit' :
          rates.keys.firstWhere((key) => rates[key] == current, orElse: () => 'Custom VAT'),
      labelForOption: (key) => key == 'inherit' ? inherited : AppStrings.of(context).tr(key),
      translateOptions: false);
    if (!context.mounted || choice == null ||
        company != ActiveCompanySession.companyId) return null;
    if (choice == 'inherit') return (rate: null);
    if (rates.containsKey(choice)) return (rate: rates[choice]);
    if (choice != 'Custom VAT') return null;
    var value = current == null ? '' : quotePercentText(current);
    final ok = await showDialog<bool>(context: context, builder: (dialog) =>
      Sign2DigitalFormDialog(title: const LocalizedUiText('Custom VAT'),
        content: Sign2DigitalInputField(label: 'VAT %', hintText: 'Enter vat %',
          iconAsset: '', leadingIcon: Icons.percent,
          initialValue: value, onChanged: (v) => value = v,
          keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: const LocalizedUiText('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialog, true),
            child: const LocalizedUiText('Apply')),
        ]));
    if (!context.mounted || ok != true ||
        company != ActiveCompanySession.companyId) return null;
    final raw = value.trim().replaceAll(',', '.');
    final rate = RegExp(r'^\d{1,3}(\.\d{1,2})?$').hasMatch(raw)
        ? parseQuoteMinorUnits(raw) : null;
    if (rate == null || rate > 10000) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: LocalizedUiText('Enter a VAT rate between 0 and 100.')));
      return null;
    }
    return (rate: rate);
  }
}
