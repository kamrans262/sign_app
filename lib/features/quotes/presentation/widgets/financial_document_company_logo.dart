import 'document_logo_control.dart';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../../core/services/active_company_session.dart';
import '../../../../core/localization/localized_ui_text.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/data/mobile_auth_repository.dart';
import '../../../company/data/remote_company_repository.dart';

/// Local draft branding for both quote and invoice previews. Official PDFs
/// keep their original server-rendered branding and are not modified here.
class FinancialDocumentCompanyLogo extends StatefulWidget {
  const FinancialDocumentCompanyLogo({super.key, this.documentCompanyId,
    this.demoOnly = false, this.repository, this.documentLogo});

  final String? documentCompanyId, documentLogo;
  final bool demoOnly;
  final RemoteCompanyRepository? repository;

  @override
  State<FinancialDocumentCompanyLogo> createState() =>
      _FinancialDocumentCompanyLogoState();
}

class _FinancialDocumentCompanyLogoState extends State<FinancialDocumentCompanyLogo> {
  late final int? _company = ActiveCompanySession.companyId;
  late Future<({String name, Uint8List? bytes})?> _branding = _load();

  bool get _allowed => !widget.demoOnly && _company != null &&
      _company == ActiveCompanySession.companyId &&
      (widget.documentCompanyId == null ||
        int.tryParse(widget.documentCompanyId!) == _company) &&
      (widget.repository != null || MobileAuthRepository.shared.isSignedIn);

  Future<({String name, Uint8List? bytes})?> _load() async {
    if (!_allowed) return null;
    final repository = widget.repository ?? RemoteCompanyRepository.shared;
    try {
      final profile = await repository.byId('$_company');
      if (!mounted || !_allowed || profile == null ||
          profile.id != '$_company') return null;
      Uint8List? bytes;
      if (profile.logoFileName?.isNotEmpty == true) {
        try { bytes = await repository.downloadLogo(profile); }
        catch (_) { /* An unavailable logo falls back to the issuer name. */ }
      }
      if (!mounted || !_allowed) return null;
      return (name: profile.companyName, bytes: bytes);
    } catch (_) {
      return null;
    }
  }

  @override
  void didUpdateWidget(covariant FinancialDocumentCompanyLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.documentCompanyId != widget.documentCompanyId ||
        oldWidget.demoOnly != widget.demoOnly ||
        oldWidget.repository != widget.repository) {
      _branding = _load();
    }
  }

  Widget _name(String? name) => name != null && name.trim().isNotEmpty
      ? Text(name, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontFamily: 'Inter', fontSize: 14,
            color: AppColors.dark, fontWeight: FontWeight.w600))
      : const LocalizedUiText('Company logo unavailable',
          style: TextStyle(fontFamily: 'Inter', fontSize: 10,
            color: AppColors.placeholder));

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int?>(
    valueListenable: ActiveCompanySession.selected,
    builder: (context, active, _) {
      if (!_allowed || active != _company) return _name(null);
      final override = decodeDocumentLogo(widget.documentLogo);
      if (override != null) return Image.memory(override, width: 132, height: 43,
        key: const Key('financial-document-company-logo-image'), fit: BoxFit.contain,
        alignment: Alignment.centerLeft, errorBuilder: (_, _, _) => _name(null));
      return FutureBuilder<({String name, Uint8List? bytes})?>(
        future: _branding,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SizedBox(width: 132, height: 43);
          }
          final brand = snapshot.data;
          final bytes = widget.documentLogo == '' ? null : brand?.bytes;
          if (bytes == null) return _name(brand?.name);
          return Image.memory(bytes, width: 132, height: 43,
            key: const Key('financial-document-company-logo-image'),
            fit: BoxFit.contain, alignment: Alignment.centerLeft,
            errorBuilder: (_, _, _) => _name(brand?.name));
        });
    });
}
