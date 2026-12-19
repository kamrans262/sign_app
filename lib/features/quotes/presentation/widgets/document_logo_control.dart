import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/localization/app_strings.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../clients/data/remote_client_repository.dart';
import '../../../company/data/remote_company_repository.dart';

/// Only raster logos are accepted. The backend independently checks format,
/// dimensions and byte size. Never fetch arbitrary remote URLs from logo data.
Uint8List? decodeDocumentLogo(String? data) {
  if (data == null || data.isEmpty || data.length > 2800000) return null;
  final prefix = RegExp(r'^data:image/(png|jpeg);base64,').firstMatch(data);
  if (prefix == null) return null;
  try { return base64Decode(data.substring(prefix.end)); }
  on FormatException { return null; }
}

Future<String?> pickDocumentLogo() async {
  final file = await ImagePicker().pickImage(source: ImageSource.gallery,
    maxWidth: 900, maxHeight: 900, imageQuality: 85);
  if (file == null) return null;
  if (await file.length() > 390000) throw const FormatException('Logo file is too large');
  final bytes = await file.readAsBytes();
  final png = bytes.length >= 8 && bytes[0] == 137 && bytes[1] == 80 &&
      bytes[2] == 78 && bytes[3] == 71;
  final jpeg = bytes.length >= 3 && bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255;
  if (!png && !jpeg) throw const FormatException('Choose a PNG or JPEG logo');
  return 'data:image/${png ? 'png' : 'jpeg'};base64,${base64Encode(bytes)}';
}

/// Used only for an unsaved preview. Saved and issued documents use the
/// server's captured image, including an explicit empty image.
Future<String?> resolveDraftDocumentLogo(String mode, String? custom,
    String? clientId, {RemoteClientRepository? clients}) async {
  if (mode == 'custom') return custom;
  final company = ActiveCompanySession.companyId;
  if (company == null) return null;
  if (mode == 'auto' && int.tryParse(clientId ?? '') != null && ActiveCompanySession.canRead('clients')) {
    final profile = await (clients ?? RemoteClientRepository.shared)
        .getClient(int.parse(clientId!));
    if (company != ActiveCompanySession.companyId) throw StateError('Company changed');
    if (decodeDocumentLogo(profile.logoData) != null) return profile.logoData;
  }
  final repository = RemoteCompanyRepository.shared;
  final profile = await repository.byId('$company');
  if (company != ActiveCompanySession.companyId) throw StateError('Company changed');
  if (profile == null || profile.logoFileName?.isNotEmpty != true) return '';
  final bytes = await repository.downloadLogo(profile);
  if (company != ActiveCompanySession.companyId) throw StateError('Company changed');
  final png = bytes.length >= 4 && bytes[0] == 137 && bytes[1] == 80 && bytes[2] == 78 && bytes[3] == 71;
  return 'data:image/${png ? 'png' : 'jpeg'};base64,${base64Encode(bytes)}';
}

void showLogoError(BuildContext context) => ScaffoldMessenger.of(context).showSnackBar(
  SnackBar(content: Text(AppStrings.of(context).tr('Unable to save logo. Use a PNG or JPEG under 380 KB.'))));

/// One compact row. Choices are explicit and scoped to this document, never
/// uploaded to company settings or to another client.
class DocumentLogoControl extends StatelessWidget {
  const DocumentLogoControl({super.key, required this.mode, this.logo,
    required this.onChanged, this.onBusyChanged, this.enabled = true});
  final String mode;
  final String? logo;
  final bool enabled;
  final void Function(String mode, String? data) onChanged;
  final ValueChanged<bool>? onBusyChanged;

  Future<void> _choose(BuildContext context) async {
    final company = ActiveCompanySession.companyId;
    final choice = await showModalBottomSheet<String>(context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (sheet) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Padding(padding: EdgeInsets.fromLTRB(20, 18, 20, 6),
          child: LocalizedUiText('Document Logo', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600))),
        for (final item in const [('auto','Client logo if available'), ('company','Company logo'), ('custom','Upload custom logo')])
          ListTile(leading: Icon(item.$1 == 'custom' ? Icons.add_photo_alternate_outlined : Icons.image_outlined,
            color: AppColors.primary),
            title: LocalizedUiText(item.$2),
            trailing: item.$1 == mode ? const Icon(Icons.check, color: AppColors.primary) : null,
            onTap: () => Navigator.pop(sheet, item.$1)),
      ])));
    if (choice == null || !context.mounted || company != ActiveCompanySession.companyId) return;
    if (choice != 'custom') { onChanged(choice, null); return; }
    onBusyChanged?.call(true);
    try {
      final data = await pickDocumentLogo();
      if (data != null && context.mounted && company == ActiveCompanySession.companyId) {
        onChanged('custom', data);
      }
    } catch (_) {
      if (context.mounted) showLogoError(context);
    } finally {
      if (context.mounted) onBusyChanged?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bytes = decodeDocumentLogo(logo);
    return ListTile(
      key: const Key('document-logo-selector'),
      contentPadding: EdgeInsets.zero,
      leading: bytes == null ? const Icon(Icons.image_outlined, color: AppColors.primary)
        : Image.memory(bytes, width: 42, height: 38, fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(Icons.image_outlined)),
      title: const LocalizedUiText('Document Logo'),
      subtitle: LocalizedUiText(mode == 'custom' ? 'Custom logo'
        : mode == 'company' ? 'Company logo' : 'Client logo if available'),
      trailing: const Icon(Icons.keyboard_arrow_down, color: AppColors.placeholder),
      onTap: enabled ? () => _choose(context) : null,
    );
  }
}
