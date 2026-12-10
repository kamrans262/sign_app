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
import '../../../quotes/domain/quote_review_models.dart';

class QrBillingScreen extends StatefulWidget {
  const QrBillingScreen({super.key,this.fromInvoice=false});
  final bool fromInvoice;
  @override
  State<QrBillingScreen> createState() => _QrBillingScreenState();
}
class _QrBillingScreenState extends State<QrBillingScreen> {
  static const _labels = <String,String>{
    'accountHolder':'Account holder', 'iban':'Swiss IBAN / QR-IBAN', 'street':'Payee street',
    'buildingNumber':'Building number', 'postalCode':'Postal code',
    'city':'Payee city', 'country':'Country', 'raastPayload':'Bank-issued Raast QR payload',
  };
  final _controllers = {for (final key in _labels.keys) key: TextEditingController()};
  final _repo = DocumentPreferencesRepository.shared;
  final _company = ActiveCompanySession.companyId;
  bool _loading = true, _saving = false, _failed = false, _enabled = false;
  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { for (final c in _controllers.values) { c.dispose(); } super.dispose(); }
  bool get _pakistan => _controllers['country']!.text == 'PK';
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
  void _validationMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(AppStrings.of(context).tr(message))));
  }
  Future<void> _save() async {
    if (_saving || !_allowed) return;
    if (_enabled) {
      String field(String key) => _controllers[key]!.text.trim();
      if (_pakistan) {
        if (QuotePaymentDetails.raastFields(field('raastPayload')) == null) {
          _validationMessage('Use a valid, bank-issued, amount-free static Raast merchant QR.');
          return;
        }
      } else {
      final iban = field('iban').replaceAll(RegExp(r'\s+'), '').toUpperCase();
      final iid = iban.length >= 9 ? int.tryParse(iban.substring(4,9)) ?? 0 : 0;
      // Validate the QR-IBAN with a known valid reference, not a real payment.
      // Actual document references are assigned only by the server.
      final details = QuotePaymentDetails(iban:iban,accountHolder:field('accountHolder'),
        street:field('street'),buildingNumber:field('buildingNumber'),postalCode:field('postalCode'),
        city:field('city'),country:field('country'),
        paymentReference:iid>=30000 && iid<=31999 ? '210000000003139471430009017' : '');
      if (details.swissQrBillPayload(currency:'CHF',amountMinor:1)==null) {
        _validationMessage('Check the Swiss IBAN, required address fields and supported Latin characters.');
        return;
      }
      }
    }
    setState(() => _saving=true);
    try {
      await _repo.update({'qr_billing': {
        'enabled':_enabled,
        for (final e in _controllers.entries)
          if (e.key != 'raastPayload' || _pakistan) e.key:e.value.text.trim(),
      }});
      if (mounted && _allowed) Navigator.of(context).pop(_enabled && !_pakistan);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
        AppStrings.of(context).tr(_pakistan ? 'Check the bank-issued Raast QR payload.' : 'Check the Swiss IBAN and required address fields.'))));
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
          DropdownButtonFormField<String>(
            initialValue: const ['CH','LI','PK'].contains(_controllers['country']!.text)
              ? _controllers['country']!.text : 'CH',
            decoration: InputDecoration(labelText: AppStrings.of(context).tr('Country'),
              border: OutlineInputBorder(borderRadius:BorderRadius.circular(10))),
            items: const [
              DropdownMenuItem(value:'CH',child:LocalizedUiText('Switzerland')),
              DropdownMenuItem(value:'LI',child:LocalizedUiText('Liechtenstein')),
              DropdownMenuItem(value:'PK',child:LocalizedUiText('Pakistan')),
            ],
            onChanged:_saving?null:(v){if(v!=null)setState(()=>_controllers['country']!.text=v);},
          ),
          const SizedBox(height:20),
          for(final e in _labels.entries.where((e)=>e.key!='country' &&
            (_pakistan ? e.key=='raastPayload' : e.key!='raastPayload'))) ...[
            Sign2DigitalInputField(label:e.value,hintText:e.value,iconAsset:'',
              leadingIcon:e.key=='iban'?Icons.account_balance_outlined:Icons.edit_outlined,
              controller:_controllers[e.key],readOnly:_saving,
              minLines:e.key=='raastPayload'?3:1,maxLines:e.key=='raastPayload'?5:1,
              maxLength:const {'accountHolder':70,'iban':48,'street':70,'buildingNumber':16,'postalCode':16,'city':35,'raastPayload':512}[e.key]),
            const SizedBox(height:20),
          ],
          LocalizedUiText(widget.fromInvoice?'Changes can be applied to this editable draft. Approved invoices retain their original payment details.':'Changes apply to new documents only. Existing documents keep their original payment details.'),
          const SizedBox(height:12),
          if (_pakistan) const LocalizedUiText('Raast static merchant QR for PKR quotation deposits only. Use the exact bank-issued QR text. Customers enter the amount manually. CHF invoices are not supported by this QR.')
          else const LocalizedUiText('Swiss IBAN and QR-IBAN are supported. Confirm any bank-specific QR reference requirements before use.'),
          const SizedBox(height:20),
          Sign2DigitalPrimaryButton(label:'Save Changes',loading:_saving,enabled:!_saving,onPressed:_save),
        ],
      ])),
    ])));
}
