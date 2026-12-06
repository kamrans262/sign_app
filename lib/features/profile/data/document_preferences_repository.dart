import 'dart:convert';
import 'dart:typed_data';
import '../../../core/services/active_company_session.dart';
import '../../../core/services/sign_api_client.dart';
import '../../auth/data/mobile_auth_repository.dart';

class DocumentPreferences {
  const DocumentPreferences({this.vatBasisPoints, this.texts = const {}});
  final int? vatBasisPoints;
  final Map<String, String> texts;

  factory DocumentPreferences.fromJson(Map<String, dynamic> data) {
    final vat = data['vat_basis_points'];
    if (vat != null && (vat is! int || vat < 0 || vat > 10000)) {
      throw const FormatException('Invalid VAT preference');
    }
    final raw = data['texts'];
    if (raw is! Map) throw const FormatException('Invalid default texts');
    return DocumentPreferences(vatBasisPoints: vat as int?,
      texts: Map.unmodifiable(raw.map((key, value) =>
        MapEntry(key.toString(), value.toString()))));
  }

  static String render(String text, Map<String, String> values) =>
    text.replaceAllMapped(RegExp(r'\{([^{}]+)\}'), (m) => values[m[1]] ?? '');

  static String date(DateTime? value) => value == null ? '' :
    value.toIso8601String().split('T').first;

  static const quoteTerms = 'This quotation is valid until the stated date. Work begins upon acceptance and receipt of the agreed deposit, where applicable. Additional work requires customer approval and may incur extra charges. Estimated schedules may change due to unforeseen circumstances or material availability. Payment follows the agreed terms. Applicable taxes are shown in the quotation.';
  static const quoteEmail = 'Hi {client},\n\nPlease find your quote attached.\n\nIf you have any questions please let me know.\n\nBest Regards\nSign2Digital';
  static const quoteShort = 'Hi {client},\n\nPlease find your quote {number} attached.\n\nBest regards,\nSign2Digital';
}

class DocumentPreferencesRepository {
  const DocumentPreferencesRepository();
  static const shared = DocumentPreferencesRepository();
  SignApiClient get _api => MobileAuthRepository.shared.api;
  bool get available => MobileAuthRepository.shared.isSignedIn && ActiveCompanySession.companyId != null;

  Map<String, dynamic> _data(Map<String, dynamic> response) {
    final data = response['data'];
    if (data is! Map<String, dynamic>) throw const FormatException('Invalid settings response');
    return data;
  }

  Future<DocumentPreferences> load() async {
    final company = ActiveCompanySession.companyId;
    if (!available) return const DocumentPreferences();
    final result = _data(await _api.get('/api/v1/document-preferences', companyScoped: true));
    if (!available || company != ActiveCompanySession.companyId) {
      throw const SignApiException('Company changed while loading settings.');
    }
    return DocumentPreferences.fromJson(result);
  }

  Future<DocumentPreferences> update(Map<String, dynamic> changes) async {
    final company = ActiveCompanySession.companyId;
    if (!available || !ActiveCompanySession.isOwner) {
      throw const SignApiException('Only the company owner can change these settings.');
    }
    final result = _data(await _api.request('PATCH', '/api/v1/document-preferences',
      companyScoped: true, data: changes));
    if (!available || company != ActiveCompanySession.companyId) {
      throw const SignApiException('Company changed while saving settings.');
    }
    return DocumentPreferences.fromJson(result);
  }

  Uint8List? _signature(Map<String, dynamic> response) {
    final png = _data(response)['png'];
    return png == null ? null : base64Decode(png as String);
  }

  Future<Uint8List?> signature() async =>
    _signature(await _api.get('/api/v1/me/saved-signature'));

  Future<Uint8List?> saveSignature(Uint8List png) async =>
    _signature(await _api.put('/api/v1/me/saved-signature', data: {'png': base64Encode(png)}));

  Future<void> deleteSignature() async {
    await _api.delete('/api/v1/me/saved-signature');
  }
}
