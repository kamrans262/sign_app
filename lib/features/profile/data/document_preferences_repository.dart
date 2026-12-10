import 'dart:convert';
import 'dart:typed_data';
import '../../../core/services/active_company_session.dart';
import '../../../core/services/sign_api_client.dart';
import '../../auth/data/mobile_auth_repository.dart';
import '../../quotes/domain/quote_review_models.dart';

class DocumentPreferences {
  const DocumentPreferences({this.vatBasisPoints, this.texts = const {}, this.qrBilling, this.pdfStyle = 'default'});
  final int? vatBasisPoints;
  final Map<String, String> texts;
  final Map<String, dynamic>? qrBilling;
  final String pdfStyle;
  static const pdfStyles = ['default','modern','minimal','executive'];
  QuotePaymentDetails? get qrPayment => qrBilling?['enabled'] == true ? QuotePaymentDetails(
    raastPayload: (qrBilling?['raastPayload'] ?? '').toString(),
    iban: (qrBilling?['iban'] ?? '').toString(), accountHolder: (qrBilling?['accountHolder'] ?? '').toString(),
    street: (qrBilling?['street'] ?? '').toString(), buildingNumber: (qrBilling?['buildingNumber'] ?? '').toString(),
    postalCode: (qrBilling?['postalCode'] ?? '').toString(), city: (qrBilling?['city'] ?? '').toString(), country: (qrBilling?['country'] ?? 'CH').toString(),
  ) : null;

  factory DocumentPreferences.fromJson(Map<String, dynamic> data) {
    final vat = data['vat_basis_points'];
    if (vat != null && (vat is! int || vat < 0 || vat > 10000)) {
      throw const FormatException('Invalid VAT preference');
    }
    final raw = data['texts'];
    if (raw is! Map) throw const FormatException('Invalid default texts');
    final style = data['pdf_style'];
    return DocumentPreferences(vatBasisPoints: vat as int?,
      pdfStyle: style is String && pdfStyles.contains(style) ? style : 'default',
      qrBilling: data['qr_billing'] is Map ? Map<String,dynamic>.from(data['qr_billing'] as Map) : null,
      texts: Map.unmodifiable(raw.map((key, value) =>
        MapEntry(key.toString(), value.toString()))));
  }

  static String render(String text, Map<String, String> values) =>
    text.replaceAllMapped(RegExp(r'\{([^{}]+)\}'), (m) => values[m[1]] ?? '');

  static String date(DateTime? value) => value == null ? '' :
    value.toIso8601String().split('T').first;

  static const quoteTerms = 'This quotation is valid until the stated date. Work begins upon acceptance and receipt of the agreed deposit, where applicable. Additional work requires customer approval and may incur extra charges. Estimated schedules may change due to unforeseen circumstances or material availability. Payment follows the agreed terms. Applicable taxes are shown in the quotation.';
  static const quoteEmail = 'Hi {client},\n\nPlease find your quote attached.\n\nIf you have any questions please let me know.\n\nBest Regards\nSign2Digital';
  static const invoiceTerms = 'Payment is due by the stated due date. Please include the invoice number with your payment. Additional work listed on this invoice is charged as agreed. Contact us if you have any questions regarding this invoice.';
  static const invoiceEmail = 'Hello {client},\n\nPlease find your invoice {number} attached.\n\n{details}\n\nPayment is due by {date}. Please contact us if you have any questions.\n\nBest regards,\n{company}';
  static const quoteShort = 'Hi {client},\n\nPlease find your quote {number} attached.\n\nBest regards,\nSign2Digital';
}

class SavedSignature {
  const SavedSignature({required this.id, required this.png, required this.isDefault});
  final int id;
  final Uint8List png;
  final bool isDefault;

  factory SavedSignature.fromJson(Map<String, dynamic> data) {
    final id = data['id'];
    if (id is! int || id <= 0 || data['is_default'] is! bool || data['png'] is! String) {
      throw const FormatException('Invalid saved signature');
    }
    final bytes = base64Decode(data['png'] as String);
    if (bytes.isEmpty || bytes.length > 1048576) throw const FormatException('Invalid saved signature');
    return SavedSignature(id: id, png: bytes, isDefault: data['is_default'] as bool);
  }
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

  Future<Uint8List> pdfStylePreview(String style, String kind) async {
    final company = ActiveCompanySession.companyId;
    if (!available || !DocumentPreferences.pdfStyles.contains(style) || !const ['quote','invoice'].contains(kind)) {
      throw const SignApiException('Invalid PDF style preview.');
    }
    final bytes = await _api.getPdf('/api/v1/document-preferences/pdf-style-preview',
      companyScoped:true, queryParameters:{'style':style,'kind':kind});
    if (!available || company != ActiveCompanySession.companyId) {
      throw const SignApiException('Company changed while loading settings.');
    }
    return bytes;
  }

  List<SavedSignature> _library(Map<String, dynamic> response) {
    final rows = _data(response)['signatures'];
    if (rows is! List) throw const FormatException('Invalid signature list');
    final result = rows.map((row) => SavedSignature.fromJson(
      Map<String, dynamic>.from(row as Map))).toList(growable: false);
    if (result.map((item) => item.id).toSet().length != result.length ||
        (result.isNotEmpty && result.where((item) => item.isDefault).length != 1)) {
      throw const FormatException('Invalid signature list');
    }
    return result;
  }

  Future<List<SavedSignature>> signatures() async =>
    _library(await _api.get('/api/v1/me/signatures'));

  Future<List<SavedSignature>> addSignature(Uint8List png) async =>
    _library(await _api.post('/api/v1/me/signatures', data: {'png': base64Encode(png)}));

  Future<List<SavedSignature>> makeDefault(int id) async =>
    _library(await _api.request('PATCH', '/api/v1/me/signatures/$id/default'));

  Future<List<SavedSignature>> removeSignature(int id) async =>
    _library(await _api.delete('/api/v1/me/signatures/$id'));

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
