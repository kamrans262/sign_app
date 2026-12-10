import 'package:flutter/material.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_header.dart';
import '../../../../core/widgets/sign2digital_input_field.dart';
import '../../../../core/widgets/sign2digital_primary_button.dart';
import '../../../quotes/presentation/widgets/sign2digital_quote_shadow_panel.dart';
import '../../data/document_preferences_repository.dart';

class QrBillingScreen extends StatefulWidget {
  const QrBillingScreen({super.key});
  @override
  State<QrBillingScreen> createState() => _QrBillingScreenState();
}
class _QrBillingScreenState extends State<QrBillingScreen> {
  static const _labels = <String,String>{
    'accountHolder':'Account holder', 'iban':'Swiss IBAN', 'street':'Payee street',
    'buildingNumber':'Building number', 'postalCode':'Postal code',
    'city':'Payee city', 'country':'Country (CH/LI)',
  };
  final _controllers = {for (final key in _labels.keys) key: TextEditingController()};
  final _repo = DocumentPreferencesRepository.shared;
  final _company = ActiveCompanySession.companyId;
  bool _loading = true, _saving = false, _failed = false, _enabled = false;
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { for (final c in _controllers.values) { c.dispose(); } super.dispose(); }
  bool get _allowed => _company != null && _company == ActiveCompanySession.companyId && ActiveCompanySession.isOwner;
  Future<void> _load() async {
    if (!_allowed) { setState(() { _loading=false; _failed=true; }); return; }
    setState(() { _loading=true; _failed=false; });
    try {
      final prefs=await _repo.load();
      if (!mounted || !_allowed) return;
      final data=prefs.qrBilling;
      for (final e in _controllers.entries) {
        e.value.text=(data?[e.key] ?? (e.key=='country'?'CH':'')).toString();
      }
      setState(() => _enabled=data?['enabled']==true);
    } catch (_) { if (mounted) setState(() => _failed=true); }
    finally { if (mounted) setState(() => _loading=false); }
  }
  Future<void> _save() async {
    if (_saving || !_allowed) return;
    setState(() => _saving=true);
    try {
      await _repo.update({'qr_billing': {
        'enabled':_enabled,
        for (final e in _controllers.entries) e.key:e.value.text.trim(),
      }});
      if (mounted && _allowed) Navigator.of(context).pop();
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        AppStrings.of(context).tr('Check the Swiss IBAN and required address fields.'))));
    } finally { if (mounted) setState(() => _saving=false); }
  }
  @override
  Widget build(BuildContext context) => Scaffold(backgroundColor: AppColors.white,
    body: SafeArea(child: Column(children: [
      Sign2DigitalHeader(translateTitle:true,title:'QR-Billing',onBack:()=>Navigator.of(context).maybePop()),
      Expanded(child: ListView(padding:const EdgeInsets.all(20),children:[
        if (_loading) const Center(child:CircularProgressIndicator())
        else if (_failed || !_allowed) TextButton(onPressed:_load,child:const LocalizedUiText('Tap to retry.'))
        else ...[
          Sign2DigitalQuoteShadowPanel(child: Padding(padding:const EdgeInsets.all(15),
            child: SwitchListTile(contentPadding:EdgeInsets.zero,activeThumbColor:AppColors.primary,
              title:const LocalizedUiText('Enable QR-Billing'),
              subtitle:const LocalizedUiText('Manage payment QR details'),
              value:_enabled,onChanged:_saving?null:(v)=>setState(()=>_enabled=v)))),
          const SizedBox(height:20),
          for(final e in _labels.entries) ...[
            Sign2DigitalInputField(label:e.value,hintText:e.value,iconAsset:'',
              leadingIcon:e.key=='iban'?Icons.account_balance_outlined:Icons.edit_outlined,
              controller:_controllers[e.key],readOnly:_saving,
              maxLength:const {'accountHolder':70,'iban':48,'street':70,'buildingNumber':16,'postalCode':16,'city':35,'country':2}[e.key]),
            const SizedBox(height:20),
          ],
          const LocalizedUiText('Swiss IBAN and QR-IBAN are supported. Confirm any bank-specific QR reference requirements before use.'),
          const SizedBox(height:20),
          Sign2DigitalPrimaryButton(label:'Save Changes',loading:_saving,enabled:!_saving,onPressed:_save),
        ],
      ])),
    ])));
}
