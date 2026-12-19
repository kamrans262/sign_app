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

/// A document-only logo override. Picking opens the native gallery directly.
/// Removing an override restores automatic client/company logo selection.
class DocumentLogoControl extends StatefulWidget {
  const DocumentLogoControl({super.key, required this.mode, this.logo,
    required this.onChanged, this.onBusyChanged, this.enabled = true,
    this.logoPicker});
  final String mode;
  final String? logo;
  final bool enabled;
  final void Function(String mode, String? data) onChanged;
  final ValueChanged<bool>? onBusyChanged;
  final Future<String?> Function()? logoPicker;

  @override
  State<DocumentLogoControl> createState() => _DocumentLogoControlState();
}

class _DocumentLogoControlState extends State<DocumentLogoControl> {
  bool _picking = false;

  Future<void> _choose() async {
    if (_picking || !widget.enabled) return;
    final company = ActiveCompanySession.companyId;
    setState(() => _picking = true);
    widget.onBusyChanged?.call(true);
    try {
      final data = await (widget.logoPicker ?? pickDocumentLogo)();
      if (data != null && mounted && company == ActiveCompanySession.companyId) {
        widget.onChanged('custom', data);
      }
    } catch (_) {
      if (mounted && company == ActiveCompanySession.companyId) showLogoError(context);
    } finally {
      if (mounted) {
        setState(() => _picking = false);
        widget.onBusyChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final custom = widget.mode == 'custom';
    final bytes = custom ? decodeDocumentLogo(widget.logo) : null;
    final enabled = widget.enabled && !_picking;
    return Material(
      key: const Key('document-logo-selector'),
      color: AppColors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: AppColors.lightBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        Expanded(child: InkWell(
          key: const Key('document-logo-pick'),
          onTap: enabled ? _choose : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              if (bytes != null)
                Image.memory(bytes, width: 30, height: 28, fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Icon(Icons.image_outlined,
                    size: 22, color: AppColors.primary))
              else
                const Icon(Icons.add_photo_alternate_outlined,
                  size: 22, color: AppColors.primary),
              const SizedBox(width: 10),
              Flexible(child: LocalizedUiText(custom ? 'Replace Logo' : 'Add Logo',
                style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
                  fontWeight: FontWeight.w600, color: AppColors.primary))),
            ]),
          ),
        )),
        if (custom) IconButton(
          key: const Key('document-logo-remove'),
          tooltip: AppStrings.of(context).tr('Remove Logo'),
          icon: const Icon(Icons.close, size: 20, color: AppColors.secondaryText),
          onPressed: enabled ? () => widget.onChanged('auto', null) : null,
        ),
      ]),
    );
  }
}
