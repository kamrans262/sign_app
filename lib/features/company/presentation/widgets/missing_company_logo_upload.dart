import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/sign2digital_image_upload.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../data/remote_company_repository.dart';

/// Optional company branding at document creation. Reuses the private company
/// logo upload and never persists a logo on an individual document.
class MissingCompanyLogoUpload extends StatefulWidget {
  const MissingCompanyLogoUpload({super.key, this.documentCompanyId,
    this.onUploadingChanged, this.repository});

  final String? documentCompanyId;
  final ValueChanged<bool>? onUploadingChanged;
  final RemoteCompanyRepository? repository;

  @override
  State<MissingCompanyLogoUpload> createState() => _MissingCompanyLogoUploadState();
}

class _MissingCompanyLogoUploadState extends State<MissingCompanyLogoUpload> {
  final int? _company = ActiveCompanySession.companyId;
  bool _missing = false, _uploading = false, _failed = false;
  PlatformFile? _pending;
  RemoteCompanyRepository get _repository =>
      widget.repository ?? RemoteCompanyRepository.shared;
  bool get _allowed => _company != null && _company == ActiveCompanySession.companyId &&
      (widget.documentCompanyId == null ||
        int.tryParse(widget.documentCompanyId!) == _company) &&
      ActiveCompanySession.access.value?.companyId == _company &&
      const ['owner', 'admin'].contains(ActiveCompanySession.role) &&
      (widget.repository != null || MobileAuthRepository.shared.isSignedIn);

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    if (!_allowed) return;
    try {
      final profile = await _repository.byId('$_company');
      if (!mounted || !_allowed || profile == null || profile.id != '$_company') return;
      setState(() => _missing = const ['owner', 'admin'].contains(profile.role) &&
          (profile.logoFileName?.trim().isEmpty ?? true));
    } catch (_) {
      // Do not assume a logo is missing when the company could not be loaded.
    }
  }

  Future<void> _upload(PlatformFile? file) async {
    if (!_allowed || _uploading || !_missing) return;
    if (file == null) {
      setState(() { _pending = null; _failed = false; });
      return;
    }
    setState(() { _pending = file; _uploading = true; _failed = false; });
    widget.onUploadingChanged?.call(true);
    try {
      // Refresh before writing, so an already configured logo is not
      // intentionally replaced from this missing-logo-only shortcut.
      final profile = await _repository.byId('$_company');
      if (!mounted || !_allowed) return;
      if (profile == null || profile.id != '$_company' ||
          !const ['owner', 'admin'].contains(profile.role)) {
        throw StateError('Company access changed');
      }
      if (profile.logoFileName?.trim().isNotEmpty != true) {
        await _repository.uploadFile('$_company', 'logo', file);
      }
      if (!mounted || !_allowed) return;
      setState(() { _missing = false; _pending = null; });
    } catch (_) {
      if (mounted && _allowed) setState(() => _failed = true);
    } finally {
      if (mounted) {
        setState(() => _uploading = false);
        widget.onUploadingChanged?.call(false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
    valueListenable: ActiveCompanySession.selected,
    builder: (context, _, __) {
      if (!_allowed || !_missing) return const SizedBox.shrink();
      return Padding(
        key: const Key('missing-company-logo-upload'),
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          IgnorePointer(ignoring: _uploading, child: Sign2DigitalImageUpload(
            onChanged: _upload)),
          if (_uploading) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(color: AppColors.primary),
          ],
          if (_failed) ...[
            const SizedBox(height: 8),
            const LocalizedUiText('Unable to save company logo. Please try again.',
              style: TextStyle(fontFamily: 'Inter', fontSize: 13, color: AppColors.dark)),
            if (_pending != null) Align(alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => _upload(_pending),
                child: const LocalizedUiText('Retry'))),
          ],
        ]),
      );
    });
}
