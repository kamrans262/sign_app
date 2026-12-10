import 'dart:convert';
import '../../../core/services/active_company_session.dart';
import 'quote_draft_input.dart';
import 'quote_extraction_models.dart';

/// All prices are integer minor currency units. No binary floating point money.
int? parseQuoteMinorUnits(String input) {
  final cleaned = input.trim().replaceAll(',', '').replaceAll('£', '')
      .replaceAll(r'$', '').replaceAll('€', '').replaceAll('CHF', '').trim();
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(cleaned)) {
    return null;
  }
  final parts = cleaned.split('.');
  final whole = int.tryParse(parts.first);
  if (whole == null || whole > 10000000000) {
    return null;
  }
  final cents = parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0'));
  return whole * 100 + cents;
}

String quoteMoney(int? minorUnits, String currency) {
  if (minorUnits == null) {
    return '—';
  }
  final symbol = switch (currency) {
    'GBP' => '£', 'EUR' => '€', 'USD' => r'$', 'CHF' => 'CHF ', _ => '$currency ',
  };
  final raw = (minorUnits ~/ 100).toString();
  final buffer = StringBuffer();
  for (var i = 0; i < raw.length; i++) {
    if (i > 0 && (raw.length - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(raw[i]);
  }
  return '$symbol${buffer.toString()}.${(minorUnits % 100).toString().padLeft(2, '0')}';
}

/// Format percentages stored as basis points without rounding away
/// fractional VAT/deposit rates (e.g. 810 => "8.1", 825 => "8.25").
String quotePercentText(int basisPoints) {
  final whole = basisPoints ~/ 100;
  final fraction = (basisPoints % 100).toString().padLeft(2, '0');
  if (basisPoints % 100 == 0) return '$whole';
  if (basisPoints % 10 == 0) return '$whole.${fraction[0]}';
  return '$whole.$fraction';
}

int percentOfMinor(int minorUnits, int basisPoints) =>
    (minorUnits * basisPoints + 5000) ~/ 10000;

class QuoteReviewWorkItem {
  QuoteReviewWorkItem({
    required this.id,
    required this.title,
    required this.description,
    this.quantity = '',
    this.dimensions,
    this.unitPrice = '',
    List<String>? photos,
    Map<String, String>? otherFields,
    Set<String>? unresolvedOtherFields,
  }) : photos = List<String>.of(photos ?? const []),
       otherFields = otherFields ?? <String, String>{},
       unresolvedOtherFields = unresolvedOtherFields ?? <String>{};

  final String id;
  String title;
  String description;
  String quantity;
  String? dimensions; // null means not applicable, empty means missing.
  String unitPrice;
  /// Base64 JPEG/PNG bytes; persisted to private quote storage on save.
  final List<String> photos;
  final Map<String, String> otherFields;
  final Set<String> unresolvedOtherFields;

  int? get validQuantity {
    final amount = int.tryParse(quantity.trim());
    return amount != null && amount > 0 && amount <= 100000 ? amount : null;
  }

  int? get priceMinor => parseQuoteMinorUnits(unitPrice);
  int? get totalMinor {
    final qty = validQuantity;
    final minor = priceMinor;
    if (qty == null || minor == null) {
      return null;
    }
    return minor * qty;
  }

  QuoteReviewWorkItem copy() => QuoteReviewWorkItem(
    id: id, title: title, description: description, quantity: quantity,
    dimensions: dimensions, unitPrice: unitPrice, photos: photos,
    otherFields: Map<String, String>.from(otherFields),
    unresolvedOtherFields: Set<String>.from(unresolvedOtherFields),
  );
}

/// Keep the reviewed work item description and dimensions visible in
/// both the mobile preview and exported customer PDF without adding columns.
String quoteWorkItemDocumentText(QuoteReviewWorkItem item) => [
  item.title.trim().isEmpty ? 'Unspecified item' : item.title.trim(),
  if (item.description.trim().isNotEmpty) item.description.trim(),
  if (item.dimensions?.trim().isNotEmpty ?? false)
    'Dimensions: ${item.dimensions!.trim()}',
].join('\n');

/// Structured payment instructions. The QR is withheld unless every required
/// Swiss QR-bill field is present and valid (no decorative QR codes).
/// SIX Latin repertoire intersected with the current PDF font's WinAnsi
/// coverage. Never silently alter the account holder's legal name.
bool isPrintableSwissPaymentText(String value) =>
    RegExp(r'^[\u0020-\u007e\u00a0-\u00ff\u0152\u0153\u0160\u0161\u0178\u017d\u017e\u20ac]*$').hasMatch(value) &&
    !value.contains('\n') && !value.contains('\r');

class QuotePaymentDetails {
  QuotePaymentDetails({
    this.iban = '', this.accountHolder = '', this.street = '',
    this.buildingNumber = '', this.postalCode = '', this.city = '',
    this.country = 'CH', this.paymentReference = '', this.raastPayload = '', this.debtor,
  });

  String iban;
  String accountHolder;
  String street;
  String buildingNumber;
  String postalCode;
  String city;
  String country;
  String paymentReference;
  String raastPayload;
  final Map<String,String>? debtor;

  QuotePaymentDetails copy() => QuotePaymentDetails(
    iban: iban, accountHolder: accountHolder, street: street,
    buildingNumber: buildingNumber, postalCode: postalCode, city: city,
    country: country, paymentReference: paymentReference, raastPayload: raastPayload,
    debtor: debtor == null ? null : Map<String,String>.unmodifiable(debtor!),
  );

  /// The bank-issued static merchant payload is copied without modification.
  static String raastChecksum(String data) {
    var crc = 0xffff;
    for (final byte in data.codeUnits) {
      crc ^= byte << 8;
      for (var i = 0; i < 8; i++) {
        crc = ((crc << 1) ^ ((crc & 0x8000) != 0 ? 0x1021 : 0)) & 0xffff;
      }
    }
    return crc.toRadixString(16).toUpperCase().padLeft(4, '0');
  }

  static Map<String,String>? raastFields(String payload) {
    if (payload.length > 512 || !RegExp(r'^[\x20-\x7e]+ 0200 with NON or a validated QRR reference.
  /// Validation is intentionally conservative: a partial account is not a QR.
  String? swissQrBillPayload({required String currency, required int? amountMinor, String documentNumber = ''}) {
    if (country == 'PK') return null;
    final account = iban.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (account.length != 21 || !RegExp(r'^(CH|LI)[0-9]{7}[A-Z0-9]{12}$').hasMatch(account)) {
      return null;
    }
    final rearranged = account.substring(4) + account.substring(0, 4);
    var mod = 0;
    for (final rune in rearranged.runes) {
      final n = rune >= 65 && rune <= 90 ? (rune - 55).toString() : String.fromCharCode(rune);
      for (final digit in n.codeUnits) {
        mod = (mod * 10 + (digit - 48)) % 97;
      }
    }
    final iid = int.tryParse(account.substring(4, 9)) ?? 0;
    final qrr = iid >= 30000 && iid <= 31999;
    final reference = qrr ? paymentReference.trim() : '';
    if (qrr) {
      if (currency != 'CHF' || !RegExp(r'^[0-9]{27}$').hasMatch(reference) ||
          reference == List.filled(27, '0').join()) return null;
      const table = [0,9,4,6,8,2,7,1,3,5];
      var carry = 0;
      for (final digit in reference.substring(0,26).codeUnits) {
        carry = table[(carry + digit - 48) % 10];
      }
      if ((10-carry)%10 != int.parse(reference[26])) return null;
    } else if (paymentReference.trim().isNotEmpty) {
      return null;
    }
    final message = String.fromCharCodes(documentNumber.trim()
        .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').runes.take(140));
    if (mod != 1 || (currency != 'CHF' && currency != 'EUR') ||
        amountMinor == null || amountMinor <= 0 || amountMinor > 99999999999 ||
        accountHolder.trim().isEmpty || street.trim().isEmpty ||
        postalCode.trim().isEmpty || city.trim().isEmpty ||
        !RegExp(r'^(CH|LI)$').hasMatch(country.trim().toUpperCase()) ||
        accountHolder.trim().length > 70 || street.trim().length > 70 ||
        buildingNumber.trim().length > 16 || postalCode.trim().length > 16 ||
        city.trim().length > 35) {
      return null;
    }
    if ([accountHolder, street, buildingNumber, postalCode, city, country, message]
        .any((field) => !isPrintableSwissPaymentText(field.trim()))) {
      return null;
    }
    final payer = debtor;
    final payerFields = <String,int>{'name':70,'street':70,'buildingNumber':16,'postalCode':16,'city':35,'country':2};
    final validPayer = payer != null && ['CH','LI'].contains(payer['country']) && payerFields.entries.every((entry) {
      final value = payer[entry.key] ?? '';
      return value.length <= entry.value && isPrintableSwissPaymentText(value) && (entry.key == 'buildingNumber' || value.trim().isNotEmpty);
    });
    final rows = <String>[
      'SPC', '0200', '1', account, 'S', accountHolder.trim(), street.trim(),
      buildingNumber.trim(), postalCode.trim(), city.trim(), country.trim().toUpperCase(),
      '', '', '', '', '', '', '', // ultimate creditor (not used)
      '${amountMinor ~/ 100}.${(amountMinor % 100).toString().padLeft(2, '0')}', currency,
      if (validPayer) ...['S', for(final key in payerFields.keys) payer[key] ?? '']
      else ...['', '', '', '', '', '', ''], // ultimate debtor (optional)
      qrr ? 'QRR' : 'NON', reference, message, 'EPD',
    ];
    final payload = rows.join('\n');
    return utf8.encode(payload).length <= 997 ? payload : null;
  }
}

class QuoteReviewDraft {
  QuoteReviewDraft({
    required this.id,
    this.clientId,
    this.jobId,
    this.companyId,
    this.sourceNoteId,
    this.clientName = '',
    this.quoteNumber = '',
    required this.date,
    this.currency = 'CHF',
    this.vatBasisPoints = 0,
    this.vatConfirmed = true,
    this.depositBasisPoints = 0,
    this.depositFixedMinor,
    required this.items,
    this.terms = '',
    this.billingAddress = '', this.clientEmail = '', this.clientPhone = '',
    this.validUntil, this.payment,
    this.isDemo = false,
    this.approvedLocally = false,
    this.serverId,
    this.serverRevision,
    this.sourceMethod = 'manual',
    this.serverStatus = 'draft',
  });

  final String id;
  String? clientId;
  String? jobId;
  final String? companyId;
  final String? sourceNoteId;
  String clientName;
  String quoteNumber;
  DateTime date;
  String currency;
  int vatBasisPoints;
  bool vatConfirmed;
  int depositBasisPoints;
  int? depositFixedMinor;
  final List<QuoteReviewWorkItem> items;
  String terms;
  String billingAddress;
  String clientEmail;
  String clientPhone;
  DateTime? validUntil;
  QuotePaymentDetails? payment;
  final bool isDemo;
  bool approvedLocally;
  /// Server persistence ID, independent of existing Figma route ID.
  int? serverId;
  int? serverRevision;
  String sourceMethod;
  String serverStatus;

  /// This fixture is explicitly UI-only; its prices/tax are not AI results.
  factory QuoteReviewDraft.figmaDemo() => QuoteReviewDraft(
    id: 'figma-quote-review-demo', clientName: 'John Smith',
    quoteNumber: 'Q-2026-0043', date: DateTime(2026, 4, 24), currency: 'GBP',
    vatBasisPoints: 2000, depositBasisPoints: 3000, isDemo: true,
    items: [
      QuoteReviewWorkItem(id: 'demo-window', title: 'PVC Windows (Standard)',
        description: 'White PVC frames, standard glazing, including removal of old windows and installation',
        quantity: '1', dimensions: '1.2 m + 1.4 m', unitPrice: '765.00'),
      QuoteReviewWorkItem(id: 'demo-additional', title: 'Additional Works',
        description: 'Making good and finishing', quantity: '1'),
    ],
  );

  /// Only maps genuine source fields. Never invents a price, quote number or client name.
  factory QuoteReviewDraft.fromExtraction(
    QuotePreparationSnapshot snapshot, QuoteDraftInput? source,
  ) {
    if (snapshot.isDemo) {
      throw ArgumentError('Demo extraction must not be treated as a genuine quote.');
    }
    if (snapshot.items.isNotEmpty) {
      final location = snapshot.fields.where((f) =>
          f.id == 'ai-location' && f.value.trim().isNotEmpty);
      final notes = snapshot.fields.where((f) =>
          f.id == 'ai-notes' && f.value.trim().isNotEmpty);
      final additional = <String, String>{
        if (location.isNotEmpty) 'Location': location.first.value,
        if (notes.isNotEmpty) 'Notes': notes.first.value,
      };
      return QuoteReviewDraft(
        id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
        clientId: source?.clientId,
        jobId: source?.jobId,
        companyId: source?.companyId,
        sourceNoteId: source?.sourceNoteId,
        sourceMethod: source?.method.name ?? 'manual',
        clientName: source?.clientName ?? '',
        clientEmail: source?.clientEmail ?? '',
        clientPhone: source?.clientPhone ?? '',
        billingAddress: source?.clientAddress ?? '',
        date: DateTime.now(),
        currency: snapshot.currency ?? 'CHF',
        vatBasisPoints: snapshot.vatBasisPoints ?? 0,
        vatConfirmed: snapshot.vatBasisPoints != null,
        depositBasisPoints: snapshot.depositFixedMinor == null ? (snapshot.depositBasisPoints ?? 0) : 0,
        depositFixedMinor: snapshot.depositFixedMinor,
        validUntil: DateTime.now().add(Duration(days: snapshot.validityDays ?? 30)),
        terms: snapshot.terms ?? '',
        items: [
          for (var i = 0; i < snapshot.items.length; i++)
            QuoteReviewWorkItem(
              id: 'extracted-${i + 1}',
              title: snapshot.items[i].title,
              description: snapshot.items[i].description,
              quantity: snapshot.items[i].quantity?.toString() ?? '',
              dimensions: snapshot.items[i].dimensions,
              unitPrice: snapshot.items[i].unitPriceMinor == null ? '' :
                  '${snapshot.items[i].unitPriceMinor! ~/ 100}.${(snapshot.items[i].unitPriceMinor! % 100).toString().padLeft(2, '0')}',
              otherFields: i == 0 ? Map<String, String>.from(additional) : null,
              // Source notes and location are already present, not missing values.
              unresolvedOtherFields: null,
            ),
        ],
      );
    }
    String findField(String label) {
      for (final field in snapshot.fields) {
        if (field.label.toLowerCase() == label.toLowerCase() &&
            field.status == QuoteExtractionStatus.verified) {
          return field.value;
        }
      }
      return '';
    }
    final quantity = findField('Quantity');
    final description = findField('Installation');
    final items = findField('Items');
    final uncertain = <String, String>{};
    for (final field in snapshot.fields) {
      if (field.status == QuoteExtractionStatus.verified) {
        continue;
      }
      var name = field.label;
      if (uncertain.containsKey(name)) {
        name = '${field.label} (${field.id})';
      }
      uncertain[name] = field.value;
    }
    return QuoteReviewDraft(
      id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
      clientId: source?.clientId, jobId: source?.jobId,
      companyId: source?.companyId,
      sourceNoteId: source?.sourceNoteId,
      sourceMethod: source?.method.name ?? 'manual',
      clientName: source?.clientName ?? '',
      clientEmail: source?.clientEmail ?? '',
      clientPhone: source?.clientPhone ?? '',
      billingAddress: source?.clientAddress ?? '',
      date: DateTime.now(),
      items: [QuoteReviewWorkItem(
        id: 'extracted-1', title: items, description: description,
        quantity: quantity, dimensions: findField('Dimensions').isEmpty
            ? null : findField('Dimensions'),
        otherFields: uncertain,
        unresolvedOtherFields: uncertain.keys.toSet(),
      )],
    );
  }

  int get validSubtotalMinor => items.fold<int>(
      0, (sum, item) => sum + (item.totalMinor ?? 0));
  bool get allItemPricesValid => items.isNotEmpty && items.every((item) =>
      item.title.trim().isNotEmpty && item.totalMinor != null &&
      (item.dimensions == null || item.dimensions!.trim().isNotEmpty));
  int? get subtotalMinor => allItemPricesValid ? validSubtotalMinor : null;
  int? get vatMinor => subtotalMinor == null ? null :
      percentOfMinor(subtotalMinor!, vatBasisPoints);
  int? get totalMinor => subtotalMinor == null ? null : subtotalMinor! + vatMinor!;
  /// Deposit is informational, not subtracted from grand total.
  int? get depositMinor => totalMinor == null ? null :
      (depositFixedMinor ?? percentOfMinor(totalMinor!, depositBasisPoints));
  /// Remaining balance after the requested deposit; never changes grand total.
  int? get remainingAfterDepositMinor => totalMinor == null || depositMinor == null
      ? null : totalMinor! - depositMinor!;

  List<String> get approvalIssues {
    final issues = <String>[];
    if (!vatConfirmed) issues.add('Confirm VAT before approval.');
    if (depositFixedMinor != null && totalMinor != null && depositFixedMinor! > totalMinor!) {
      issues.add('Deposit cannot exceed the quotation total.');
    }
    if (clientName.trim().isEmpty) {
      issues.add('Client is required.');
    }
    if (quoteNumber.trim().isEmpty) {
      issues.add('Quote Number is required.');
    }
    if (items.isEmpty) {
      issues.add('Add at least one work item.');
    }
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.title.trim().isEmpty) {
        issues.add('Item ${i + 1}: title is required.');
      }
      if (item.validQuantity == null) {
        issues.add('Item ${i + 1}: valid quantity required.');
      }
      if (item.priceMinor == null) {
        issues.add('Item ${i + 1}: unit price required.');
      }
      if (item.dimensions != null && item.dimensions!.trim().isEmpty) {
        issues.add('Item ${i + 1}: dimensions are missing.');
      }
      if (item.unresolvedOtherFields.isNotEmpty) {
        issues.add('Item ${i + 1}: review extracted information.');
      }
    }
    return issues;
  }

  QuoteReviewDraft copy() => QuoteReviewDraft(
    id: id, clientId: clientId, jobId: jobId,
    companyId: companyId,
    sourceNoteId: sourceNoteId, clientName: clientName,
    quoteNumber: quoteNumber, date: date, currency: currency,
    vatBasisPoints: vatBasisPoints, vatConfirmed: vatConfirmed,
    depositBasisPoints: depositBasisPoints, depositFixedMinor: depositFixedMinor,
    items: items.map((item) => item.copy()).toList(), terms: terms,
    billingAddress: billingAddress, clientEmail: clientEmail,
    clientPhone: clientPhone, validUntil: validUntil, payment: payment?.copy(),
    isDemo: isDemo, approvedLocally: approvedLocally,
    serverId: serverId, serverRevision: serverRevision,
    sourceMethod: sourceMethod,
    serverStatus: serverStatus,
  );
}

/// Session-only local draft state. No server or disk persistence is claimed.
abstract final class QuoteReviewSessionStore {
  static final Map<String, QuoteReviewDraft> _drafts = {};
  static bool _listeningForCompanyChanges = false;

  static void _ensureCompanyIsolation() {
    if (_listeningForCompanyChanges) return;
    _listeningForCompanyChanges = true;
    // Logout and company switching must invalidate app-session drafts.
    // A future user who shares this device must never inherit local notes.
    ActiveCompanySession.selected.addListener(clear);
  }

  static void save(QuoteReviewDraft draft) {
    _ensureCompanyIsolation();
    _drafts[draft.id] = draft.copy();
  }
  static QuoteReviewDraft? load(String id) {
    _ensureCompanyIsolation();
    return _drafts[id]?.copy();
  }
  /// Session-local saved quote snapshots. No server or disk persistence.
  static List<QuoteReviewDraft> get savedDrafts {
    _ensureCompanyIsolation();
    return List<QuoteReviewDraft>.unmodifiable(
      _drafts.values.map((draft) => draft.copy()),
    );
  }
  static void clear() => _drafts.clear();
}
).hasMatch(payload)) return null;
    final fields = <String,String>{};
    var i = 0;
    while (i < payload.length) {
      if (i + 4 > payload.length || !RegExp(r'^\d{4} 0200 with NON or a validated QRR reference.
  /// Validation is intentionally conservative: a partial account is not a QR.
  String? swissQrBillPayload({required String currency, required int? amountMinor, String documentNumber = ''}) {
    final account = iban.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (account.length != 21 || !RegExp(r'^(CH|LI)[0-9]{7}[A-Z0-9]{12}$').hasMatch(account)) {
      return null;
    }
    final rearranged = account.substring(4) + account.substring(0, 4);
    var mod = 0;
    for (final rune in rearranged.runes) {
      final n = rune >= 65 && rune <= 90 ? (rune - 55).toString() : String.fromCharCode(rune);
      for (final digit in n.codeUnits) {
        mod = (mod * 10 + (digit - 48)) % 97;
      }
    }
    final iid = int.tryParse(account.substring(4, 9)) ?? 0;
    final qrr = iid >= 30000 && iid <= 31999;
    final reference = qrr ? paymentReference.trim() : '';
    if (qrr) {
      if (currency != 'CHF' || !RegExp(r'^[0-9]{27}$').hasMatch(reference) ||
          reference == List.filled(27, '0').join()) return null;
      const table = [0,9,4,6,8,2,7,1,3,5];
      var carry = 0;
      for (final digit in reference.substring(0,26).codeUnits) {
        carry = table[(carry + digit - 48) % 10];
      }
      if ((10-carry)%10 != int.parse(reference[26])) return null;
    } else if (paymentReference.trim().isNotEmpty) {
      return null;
    }
    final message = String.fromCharCodes(documentNumber.trim()
        .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').runes.take(140));
    if (mod != 1 || (currency != 'CHF' && currency != 'EUR') ||
        amountMinor == null || amountMinor <= 0 || amountMinor > 99999999999 ||
        accountHolder.trim().isEmpty || street.trim().isEmpty ||
        postalCode.trim().isEmpty || city.trim().isEmpty ||
        !RegExp(r'^(CH|LI)$').hasMatch(country.trim().toUpperCase()) ||
        accountHolder.trim().length > 70 || street.trim().length > 70 ||
        buildingNumber.trim().length > 16 || postalCode.trim().length > 16 ||
        city.trim().length > 35) {
      return null;
    }
    if ([accountHolder, street, buildingNumber, postalCode, city, country, message]
        .any((field) => !isPrintableSwissPaymentText(field.trim()))) {
      return null;
    }
    final payer = debtor;
    final payerFields = <String,int>{'name':70,'street':70,'buildingNumber':16,'postalCode':16,'city':35,'country':2};
    final validPayer = payer != null && ['CH','LI'].contains(payer['country']) && payerFields.entries.every((entry) {
      final value = payer[entry.key] ?? '';
      return value.length <= entry.value && isPrintableSwissPaymentText(value) && (entry.key == 'buildingNumber' || value.trim().isNotEmpty);
    });
    final rows = <String>[
      'SPC', '0200', '1', account, 'S', accountHolder.trim(), street.trim(),
      buildingNumber.trim(), postalCode.trim(), city.trim(), country.trim().toUpperCase(),
      '', '', '', '', '', '', '', // ultimate creditor (not used)
      '${amountMinor ~/ 100}.${(amountMinor % 100).toString().padLeft(2, '0')}', currency,
      if (validPayer) ...['S', for(final key in payerFields.keys) payer[key] ?? '']
      else ...['', '', '', '', '', '', ''], // ultimate debtor (optional)
      qrr ? 'QRR' : 'NON', reference, message, 'EPD',
    ];
    final payload = rows.join('\n');
    return utf8.encode(payload).length <= 997 ? payload : null;
  }
}

class QuoteReviewDraft {
  QuoteReviewDraft({
    required this.id,
    this.clientId,
    this.jobId,
    this.companyId,
    this.sourceNoteId,
    this.clientName = '',
    this.quoteNumber = '',
    required this.date,
    this.currency = 'CHF',
    this.vatBasisPoints = 0,
    this.vatConfirmed = true,
    this.depositBasisPoints = 0,
    this.depositFixedMinor,
    required this.items,
    this.terms = '',
    this.billingAddress = '', this.clientEmail = '', this.clientPhone = '',
    this.validUntil, this.payment,
    this.isDemo = false,
    this.approvedLocally = false,
    this.serverId,
    this.serverRevision,
    this.sourceMethod = 'manual',
    this.serverStatus = 'draft',
  });

  final String id;
  String? clientId;
  String? jobId;
  final String? companyId;
  final String? sourceNoteId;
  String clientName;
  String quoteNumber;
  DateTime date;
  String currency;
  int vatBasisPoints;
  bool vatConfirmed;
  int depositBasisPoints;
  int? depositFixedMinor;
  final List<QuoteReviewWorkItem> items;
  String terms;
  String billingAddress;
  String clientEmail;
  String clientPhone;
  DateTime? validUntil;
  QuotePaymentDetails? payment;
  final bool isDemo;
  bool approvedLocally;
  /// Server persistence ID, independent of existing Figma route ID.
  int? serverId;
  int? serverRevision;
  String sourceMethod;
  String serverStatus;

  /// This fixture is explicitly UI-only; its prices/tax are not AI results.
  factory QuoteReviewDraft.figmaDemo() => QuoteReviewDraft(
    id: 'figma-quote-review-demo', clientName: 'John Smith',
    quoteNumber: 'Q-2026-0043', date: DateTime(2026, 4, 24), currency: 'GBP',
    vatBasisPoints: 2000, depositBasisPoints: 3000, isDemo: true,
    items: [
      QuoteReviewWorkItem(id: 'demo-window', title: 'PVC Windows (Standard)',
        description: 'White PVC frames, standard glazing, including removal of old windows and installation',
        quantity: '1', dimensions: '1.2 m + 1.4 m', unitPrice: '765.00'),
      QuoteReviewWorkItem(id: 'demo-additional', title: 'Additional Works',
        description: 'Making good and finishing', quantity: '1'),
    ],
  );

  /// Only maps genuine source fields. Never invents a price, quote number or client name.
  factory QuoteReviewDraft.fromExtraction(
    QuotePreparationSnapshot snapshot, QuoteDraftInput? source,
  ) {
    if (snapshot.isDemo) {
      throw ArgumentError('Demo extraction must not be treated as a genuine quote.');
    }
    if (snapshot.items.isNotEmpty) {
      final location = snapshot.fields.where((f) =>
          f.id == 'ai-location' && f.value.trim().isNotEmpty);
      final notes = snapshot.fields.where((f) =>
          f.id == 'ai-notes' && f.value.trim().isNotEmpty);
      final additional = <String, String>{
        if (location.isNotEmpty) 'Location': location.first.value,
        if (notes.isNotEmpty) 'Notes': notes.first.value,
      };
      return QuoteReviewDraft(
        id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
        clientId: source?.clientId,
        jobId: source?.jobId,
        companyId: source?.companyId,
        sourceNoteId: source?.sourceNoteId,
        sourceMethod: source?.method.name ?? 'manual',
        clientName: source?.clientName ?? '',
        clientEmail: source?.clientEmail ?? '',
        clientPhone: source?.clientPhone ?? '',
        billingAddress: source?.clientAddress ?? '',
        date: DateTime.now(),
        currency: snapshot.currency ?? 'CHF',
        vatBasisPoints: snapshot.vatBasisPoints ?? 0,
        vatConfirmed: snapshot.vatBasisPoints != null,
        depositBasisPoints: snapshot.depositFixedMinor == null ? (snapshot.depositBasisPoints ?? 0) : 0,
        depositFixedMinor: snapshot.depositFixedMinor,
        validUntil: DateTime.now().add(Duration(days: snapshot.validityDays ?? 30)),
        terms: snapshot.terms ?? '',
        items: [
          for (var i = 0; i < snapshot.items.length; i++)
            QuoteReviewWorkItem(
              id: 'extracted-${i + 1}',
              title: snapshot.items[i].title,
              description: snapshot.items[i].description,
              quantity: snapshot.items[i].quantity?.toString() ?? '',
              dimensions: snapshot.items[i].dimensions,
              unitPrice: snapshot.items[i].unitPriceMinor == null ? '' :
                  '${snapshot.items[i].unitPriceMinor! ~/ 100}.${(snapshot.items[i].unitPriceMinor! % 100).toString().padLeft(2, '0')}',
              otherFields: i == 0 ? Map<String, String>.from(additional) : null,
              // Source notes and location are already present, not missing values.
              unresolvedOtherFields: null,
            ),
        ],
      );
    }
    String findField(String label) {
      for (final field in snapshot.fields) {
        if (field.label.toLowerCase() == label.toLowerCase() &&
            field.status == QuoteExtractionStatus.verified) {
          return field.value;
        }
      }
      return '';
    }
    final quantity = findField('Quantity');
    final description = findField('Installation');
    final items = findField('Items');
    final uncertain = <String, String>{};
    for (final field in snapshot.fields) {
      if (field.status == QuoteExtractionStatus.verified) {
        continue;
      }
      var name = field.label;
      if (uncertain.containsKey(name)) {
        name = '${field.label} (${field.id})';
      }
      uncertain[name] = field.value;
    }
    return QuoteReviewDraft(
      id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
      clientId: source?.clientId, jobId: source?.jobId,
      companyId: source?.companyId,
      sourceNoteId: source?.sourceNoteId,
      sourceMethod: source?.method.name ?? 'manual',
      clientName: source?.clientName ?? '',
      clientEmail: source?.clientEmail ?? '',
      clientPhone: source?.clientPhone ?? '',
      billingAddress: source?.clientAddress ?? '',
      date: DateTime.now(),
      items: [QuoteReviewWorkItem(
        id: 'extracted-1', title: items, description: description,
        quantity: quantity, dimensions: findField('Dimensions').isEmpty
            ? null : findField('Dimensions'),
        otherFields: uncertain,
        unresolvedOtherFields: uncertain.keys.toSet(),
      )],
    );
  }

  int get validSubtotalMinor => items.fold<int>(
      0, (sum, item) => sum + (item.totalMinor ?? 0));
  bool get allItemPricesValid => items.isNotEmpty && items.every((item) =>
      item.title.trim().isNotEmpty && item.totalMinor != null &&
      (item.dimensions == null || item.dimensions!.trim().isNotEmpty));
  int? get subtotalMinor => allItemPricesValid ? validSubtotalMinor : null;
  int? get vatMinor => subtotalMinor == null ? null :
      percentOfMinor(subtotalMinor!, vatBasisPoints);
  int? get totalMinor => subtotalMinor == null ? null : subtotalMinor! + vatMinor!;
  /// Deposit is informational, not subtracted from grand total.
  int? get depositMinor => totalMinor == null ? null :
      (depositFixedMinor ?? percentOfMinor(totalMinor!, depositBasisPoints));
  /// Remaining balance after the requested deposit; never changes grand total.
  int? get remainingAfterDepositMinor => totalMinor == null || depositMinor == null
      ? null : totalMinor! - depositMinor!;

  List<String> get approvalIssues {
    final issues = <String>[];
    if (!vatConfirmed) issues.add('Confirm VAT before approval.');
    if (depositFixedMinor != null && totalMinor != null && depositFixedMinor! > totalMinor!) {
      issues.add('Deposit cannot exceed the quotation total.');
    }
    if (clientName.trim().isEmpty) {
      issues.add('Client is required.');
    }
    if (quoteNumber.trim().isEmpty) {
      issues.add('Quote Number is required.');
    }
    if (items.isEmpty) {
      issues.add('Add at least one work item.');
    }
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.title.trim().isEmpty) {
        issues.add('Item ${i + 1}: title is required.');
      }
      if (item.validQuantity == null) {
        issues.add('Item ${i + 1}: valid quantity required.');
      }
      if (item.priceMinor == null) {
        issues.add('Item ${i + 1}: unit price required.');
      }
      if (item.dimensions != null && item.dimensions!.trim().isEmpty) {
        issues.add('Item ${i + 1}: dimensions are missing.');
      }
      if (item.unresolvedOtherFields.isNotEmpty) {
        issues.add('Item ${i + 1}: review extracted information.');
      }
    }
    return issues;
  }

  QuoteReviewDraft copy() => QuoteReviewDraft(
    id: id, clientId: clientId, jobId: jobId,
    companyId: companyId,
    sourceNoteId: sourceNoteId, clientName: clientName,
    quoteNumber: quoteNumber, date: date, currency: currency,
    vatBasisPoints: vatBasisPoints, vatConfirmed: vatConfirmed,
    depositBasisPoints: depositBasisPoints, depositFixedMinor: depositFixedMinor,
    items: items.map((item) => item.copy()).toList(), terms: terms,
    billingAddress: billingAddress, clientEmail: clientEmail,
    clientPhone: clientPhone, validUntil: validUntil, payment: payment?.copy(),
    isDemo: isDemo, approvedLocally: approvedLocally,
    serverId: serverId, serverRevision: serverRevision,
    sourceMethod: sourceMethod,
    serverStatus: serverStatus,
  );
}

/// Session-only local draft state. No server or disk persistence is claimed.
abstract final class QuoteReviewSessionStore {
  static final Map<String, QuoteReviewDraft> _drafts = {};
  static bool _listeningForCompanyChanges = false;

  static void _ensureCompanyIsolation() {
    if (_listeningForCompanyChanges) return;
    _listeningForCompanyChanges = true;
    // Logout and company switching must invalidate app-session drafts.
    // A future user who shares this device must never inherit local notes.
    ActiveCompanySession.selected.addListener(clear);
  }

  static void save(QuoteReviewDraft draft) {
    _ensureCompanyIsolation();
    _drafts[draft.id] = draft.copy();
  }
  static QuoteReviewDraft? load(String id) {
    _ensureCompanyIsolation();
    return _drafts[id]?.copy();
  }
  /// Session-local saved quote snapshots. No server or disk persistence.
  static List<QuoteReviewDraft> get savedDrafts {
    _ensureCompanyIsolation();
    return List<QuoteReviewDraft>.unmodifiable(
      _drafts.values.map((draft) => draft.copy()),
    );
  }
  static void clear() => _drafts.clear();
}
).hasMatch(payload.substring(i,i+4))) return null;
      final id = payload.substring(i,i+2);
      final size = int.parse(payload.substring(i+2,i+4));
      i += 4;
      if (size == 0 || i+size > payload.length || fields.containsKey(id)) return null;
      fields[id] = payload.substring(i,i+size);
      i += size;
      if (id == '63' && (size != 4 || i != payload.length)) return null;
    }
    final merchant = fields['59'] ?? '', city = fields['60'] ?? '';
    if (!payload.startsWith('000201') || fields['00'] != '01' ||
        (fields['01'] ?? '11') != '11' || fields['53'] != '586' || fields['58'] != 'PK' ||
        !RegExp(r'^\d{4} 0200 with NON or a validated QRR reference.
  /// Validation is intentionally conservative: a partial account is not a QR.
  String? swissQrBillPayload({required String currency, required int? amountMinor, String documentNumber = ''}) {
    final account = iban.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (account.length != 21 || !RegExp(r'^(CH|LI)[0-9]{7}[A-Z0-9]{12}$').hasMatch(account)) {
      return null;
    }
    final rearranged = account.substring(4) + account.substring(0, 4);
    var mod = 0;
    for (final rune in rearranged.runes) {
      final n = rune >= 65 && rune <= 90 ? (rune - 55).toString() : String.fromCharCode(rune);
      for (final digit in n.codeUnits) {
        mod = (mod * 10 + (digit - 48)) % 97;
      }
    }
    final iid = int.tryParse(account.substring(4, 9)) ?? 0;
    final qrr = iid >= 30000 && iid <= 31999;
    final reference = qrr ? paymentReference.trim() : '';
    if (qrr) {
      if (currency != 'CHF' || !RegExp(r'^[0-9]{27}$').hasMatch(reference) ||
          reference == List.filled(27, '0').join()) return null;
      const table = [0,9,4,6,8,2,7,1,3,5];
      var carry = 0;
      for (final digit in reference.substring(0,26).codeUnits) {
        carry = table[(carry + digit - 48) % 10];
      }
      if ((10-carry)%10 != int.parse(reference[26])) return null;
    } else if (paymentReference.trim().isNotEmpty) {
      return null;
    }
    final message = String.fromCharCodes(documentNumber.trim()
        .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').runes.take(140));
    if (mod != 1 || (currency != 'CHF' && currency != 'EUR') ||
        amountMinor == null || amountMinor <= 0 || amountMinor > 99999999999 ||
        accountHolder.trim().isEmpty || street.trim().isEmpty ||
        postalCode.trim().isEmpty || city.trim().isEmpty ||
        !RegExp(r'^(CH|LI)$').hasMatch(country.trim().toUpperCase()) ||
        accountHolder.trim().length > 70 || street.trim().length > 70 ||
        buildingNumber.trim().length > 16 || postalCode.trim().length > 16 ||
        city.trim().length > 35) {
      return null;
    }
    if ([accountHolder, street, buildingNumber, postalCode, city, country, message]
        .any((field) => !isPrintableSwissPaymentText(field.trim()))) {
      return null;
    }
    final payer = debtor;
    final payerFields = <String,int>{'name':70,'street':70,'buildingNumber':16,'postalCode':16,'city':35,'country':2};
    final validPayer = payer != null && ['CH','LI'].contains(payer['country']) && payerFields.entries.every((entry) {
      final value = payer[entry.key] ?? '';
      return value.length <= entry.value && isPrintableSwissPaymentText(value) && (entry.key == 'buildingNumber' || value.trim().isNotEmpty);
    });
    final rows = <String>[
      'SPC', '0200', '1', account, 'S', accountHolder.trim(), street.trim(),
      buildingNumber.trim(), postalCode.trim(), city.trim(), country.trim().toUpperCase(),
      '', '', '', '', '', '', '', // ultimate creditor (not used)
      '${amountMinor ~/ 100}.${(amountMinor % 100).toString().padLeft(2, '0')}', currency,
      if (validPayer) ...['S', for(final key in payerFields.keys) payer[key] ?? '']
      else ...['', '', '', '', '', '', ''], // ultimate debtor (optional)
      qrr ? 'QRR' : 'NON', reference, message, 'EPD',
    ];
    final payload = rows.join('\n');
    return utf8.encode(payload).length <= 997 ? payload : null;
  }
}

class QuoteReviewDraft {
  QuoteReviewDraft({
    required this.id,
    this.clientId,
    this.jobId,
    this.companyId,
    this.sourceNoteId,
    this.clientName = '',
    this.quoteNumber = '',
    required this.date,
    this.currency = 'CHF',
    this.vatBasisPoints = 0,
    this.vatConfirmed = true,
    this.depositBasisPoints = 0,
    this.depositFixedMinor,
    required this.items,
    this.terms = '',
    this.billingAddress = '', this.clientEmail = '', this.clientPhone = '',
    this.validUntil, this.payment,
    this.isDemo = false,
    this.approvedLocally = false,
    this.serverId,
    this.serverRevision,
    this.sourceMethod = 'manual',
    this.serverStatus = 'draft',
  });

  final String id;
  String? clientId;
  String? jobId;
  final String? companyId;
  final String? sourceNoteId;
  String clientName;
  String quoteNumber;
  DateTime date;
  String currency;
  int vatBasisPoints;
  bool vatConfirmed;
  int depositBasisPoints;
  int? depositFixedMinor;
  final List<QuoteReviewWorkItem> items;
  String terms;
  String billingAddress;
  String clientEmail;
  String clientPhone;
  DateTime? validUntil;
  QuotePaymentDetails? payment;
  final bool isDemo;
  bool approvedLocally;
  /// Server persistence ID, independent of existing Figma route ID.
  int? serverId;
  int? serverRevision;
  String sourceMethod;
  String serverStatus;

  /// This fixture is explicitly UI-only; its prices/tax are not AI results.
  factory QuoteReviewDraft.figmaDemo() => QuoteReviewDraft(
    id: 'figma-quote-review-demo', clientName: 'John Smith',
    quoteNumber: 'Q-2026-0043', date: DateTime(2026, 4, 24), currency: 'GBP',
    vatBasisPoints: 2000, depositBasisPoints: 3000, isDemo: true,
    items: [
      QuoteReviewWorkItem(id: 'demo-window', title: 'PVC Windows (Standard)',
        description: 'White PVC frames, standard glazing, including removal of old windows and installation',
        quantity: '1', dimensions: '1.2 m + 1.4 m', unitPrice: '765.00'),
      QuoteReviewWorkItem(id: 'demo-additional', title: 'Additional Works',
        description: 'Making good and finishing', quantity: '1'),
    ],
  );

  /// Only maps genuine source fields. Never invents a price, quote number or client name.
  factory QuoteReviewDraft.fromExtraction(
    QuotePreparationSnapshot snapshot, QuoteDraftInput? source,
  ) {
    if (snapshot.isDemo) {
      throw ArgumentError('Demo extraction must not be treated as a genuine quote.');
    }
    if (snapshot.items.isNotEmpty) {
      final location = snapshot.fields.where((f) =>
          f.id == 'ai-location' && f.value.trim().isNotEmpty);
      final notes = snapshot.fields.where((f) =>
          f.id == 'ai-notes' && f.value.trim().isNotEmpty);
      final additional = <String, String>{
        if (location.isNotEmpty) 'Location': location.first.value,
        if (notes.isNotEmpty) 'Notes': notes.first.value,
      };
      return QuoteReviewDraft(
        id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
        clientId: source?.clientId,
        jobId: source?.jobId,
        companyId: source?.companyId,
        sourceNoteId: source?.sourceNoteId,
        sourceMethod: source?.method.name ?? 'manual',
        clientName: source?.clientName ?? '',
        clientEmail: source?.clientEmail ?? '',
        clientPhone: source?.clientPhone ?? '',
        billingAddress: source?.clientAddress ?? '',
        date: DateTime.now(),
        currency: snapshot.currency ?? 'CHF',
        vatBasisPoints: snapshot.vatBasisPoints ?? 0,
        vatConfirmed: snapshot.vatBasisPoints != null,
        depositBasisPoints: snapshot.depositFixedMinor == null ? (snapshot.depositBasisPoints ?? 0) : 0,
        depositFixedMinor: snapshot.depositFixedMinor,
        validUntil: DateTime.now().add(Duration(days: snapshot.validityDays ?? 30)),
        terms: snapshot.terms ?? '',
        items: [
          for (var i = 0; i < snapshot.items.length; i++)
            QuoteReviewWorkItem(
              id: 'extracted-${i + 1}',
              title: snapshot.items[i].title,
              description: snapshot.items[i].description,
              quantity: snapshot.items[i].quantity?.toString() ?? '',
              dimensions: snapshot.items[i].dimensions,
              unitPrice: snapshot.items[i].unitPriceMinor == null ? '' :
                  '${snapshot.items[i].unitPriceMinor! ~/ 100}.${(snapshot.items[i].unitPriceMinor! % 100).toString().padLeft(2, '0')}',
              otherFields: i == 0 ? Map<String, String>.from(additional) : null,
              // Source notes and location are already present, not missing values.
              unresolvedOtherFields: null,
            ),
        ],
      );
    }
    String findField(String label) {
      for (final field in snapshot.fields) {
        if (field.label.toLowerCase() == label.toLowerCase() &&
            field.status == QuoteExtractionStatus.verified) {
          return field.value;
        }
      }
      return '';
    }
    final quantity = findField('Quantity');
    final description = findField('Installation');
    final items = findField('Items');
    final uncertain = <String, String>{};
    for (final field in snapshot.fields) {
      if (field.status == QuoteExtractionStatus.verified) {
        continue;
      }
      var name = field.label;
      if (uncertain.containsKey(name)) {
        name = '${field.label} (${field.id})';
      }
      uncertain[name] = field.value;
    }
    return QuoteReviewDraft(
      id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
      clientId: source?.clientId, jobId: source?.jobId,
      companyId: source?.companyId,
      sourceNoteId: source?.sourceNoteId,
      sourceMethod: source?.method.name ?? 'manual',
      clientName: source?.clientName ?? '',
      clientEmail: source?.clientEmail ?? '',
      clientPhone: source?.clientPhone ?? '',
      billingAddress: source?.clientAddress ?? '',
      date: DateTime.now(),
      items: [QuoteReviewWorkItem(
        id: 'extracted-1', title: items, description: description,
        quantity: quantity, dimensions: findField('Dimensions').isEmpty
            ? null : findField('Dimensions'),
        otherFields: uncertain,
        unresolvedOtherFields: uncertain.keys.toSet(),
      )],
    );
  }

  int get validSubtotalMinor => items.fold<int>(
      0, (sum, item) => sum + (item.totalMinor ?? 0));
  bool get allItemPricesValid => items.isNotEmpty && items.every((item) =>
      item.title.trim().isNotEmpty && item.totalMinor != null &&
      (item.dimensions == null || item.dimensions!.trim().isNotEmpty));
  int? get subtotalMinor => allItemPricesValid ? validSubtotalMinor : null;
  int? get vatMinor => subtotalMinor == null ? null :
      percentOfMinor(subtotalMinor!, vatBasisPoints);
  int? get totalMinor => subtotalMinor == null ? null : subtotalMinor! + vatMinor!;
  /// Deposit is informational, not subtracted from grand total.
  int? get depositMinor => totalMinor == null ? null :
      (depositFixedMinor ?? percentOfMinor(totalMinor!, depositBasisPoints));
  /// Remaining balance after the requested deposit; never changes grand total.
  int? get remainingAfterDepositMinor => totalMinor == null || depositMinor == null
      ? null : totalMinor! - depositMinor!;

  List<String> get approvalIssues {
    final issues = <String>[];
    if (!vatConfirmed) issues.add('Confirm VAT before approval.');
    if (depositFixedMinor != null && totalMinor != null && depositFixedMinor! > totalMinor!) {
      issues.add('Deposit cannot exceed the quotation total.');
    }
    if (clientName.trim().isEmpty) {
      issues.add('Client is required.');
    }
    if (quoteNumber.trim().isEmpty) {
      issues.add('Quote Number is required.');
    }
    if (items.isEmpty) {
      issues.add('Add at least one work item.');
    }
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.title.trim().isEmpty) {
        issues.add('Item ${i + 1}: title is required.');
      }
      if (item.validQuantity == null) {
        issues.add('Item ${i + 1}: valid quantity required.');
      }
      if (item.priceMinor == null) {
        issues.add('Item ${i + 1}: unit price required.');
      }
      if (item.dimensions != null && item.dimensions!.trim().isEmpty) {
        issues.add('Item ${i + 1}: dimensions are missing.');
      }
      if (item.unresolvedOtherFields.isNotEmpty) {
        issues.add('Item ${i + 1}: review extracted information.');
      }
    }
    return issues;
  }

  QuoteReviewDraft copy() => QuoteReviewDraft(
    id: id, clientId: clientId, jobId: jobId,
    companyId: companyId,
    sourceNoteId: sourceNoteId, clientName: clientName,
    quoteNumber: quoteNumber, date: date, currency: currency,
    vatBasisPoints: vatBasisPoints, vatConfirmed: vatConfirmed,
    depositBasisPoints: depositBasisPoints, depositFixedMinor: depositFixedMinor,
    items: items.map((item) => item.copy()).toList(), terms: terms,
    billingAddress: billingAddress, clientEmail: clientEmail,
    clientPhone: clientPhone, validUntil: validUntil, payment: payment?.copy(),
    isDemo: isDemo, approvedLocally: approvedLocally,
    serverId: serverId, serverRevision: serverRevision,
    sourceMethod: sourceMethod,
    serverStatus: serverStatus,
  );
}

/// Session-only local draft state. No server or disk persistence is claimed.
abstract final class QuoteReviewSessionStore {
  static final Map<String, QuoteReviewDraft> _drafts = {};
  static bool _listeningForCompanyChanges = false;

  static void _ensureCompanyIsolation() {
    if (_listeningForCompanyChanges) return;
    _listeningForCompanyChanges = true;
    // Logout and company switching must invalidate app-session drafts.
    // A future user who shares this device must never inherit local notes.
    ActiveCompanySession.selected.addListener(clear);
  }

  static void save(QuoteReviewDraft draft) {
    _ensureCompanyIsolation();
    _drafts[draft.id] = draft.copy();
  }
  static QuoteReviewDraft? load(String id) {
    _ensureCompanyIsolation();
    return _drafts[id]?.copy();
  }
  /// Session-local saved quote snapshots. No server or disk persistence.
  static List<QuoteReviewDraft> get savedDrafts {
    _ensureCompanyIsolation();
    return List<QuoteReviewDraft>.unmodifiable(
      _drafts.values.map((draft) => draft.copy()),
    );
  }
  static void clear() => _drafts.clear();
}
).hasMatch(fields['52'] ?? '') ||
        merchant.trim().isEmpty || merchant.length > 25 || city.trim().isEmpty || city.length > 15 ||
        !RegExp(r'^[0-9A-F]{4} 0200 with NON or a validated QRR reference.
  /// Validation is intentionally conservative: a partial account is not a QR.
  String? swissQrBillPayload({required String currency, required int? amountMinor, String documentNumber = ''}) {
    final account = iban.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (account.length != 21 || !RegExp(r'^(CH|LI)[0-9]{7}[A-Z0-9]{12}$').hasMatch(account)) {
      return null;
    }
    final rearranged = account.substring(4) + account.substring(0, 4);
    var mod = 0;
    for (final rune in rearranged.runes) {
      final n = rune >= 65 && rune <= 90 ? (rune - 55).toString() : String.fromCharCode(rune);
      for (final digit in n.codeUnits) {
        mod = (mod * 10 + (digit - 48)) % 97;
      }
    }
    final iid = int.tryParse(account.substring(4, 9)) ?? 0;
    final qrr = iid >= 30000 && iid <= 31999;
    final reference = qrr ? paymentReference.trim() : '';
    if (qrr) {
      if (currency != 'CHF' || !RegExp(r'^[0-9]{27}$').hasMatch(reference) ||
          reference == List.filled(27, '0').join()) return null;
      const table = [0,9,4,6,8,2,7,1,3,5];
      var carry = 0;
      for (final digit in reference.substring(0,26).codeUnits) {
        carry = table[(carry + digit - 48) % 10];
      }
      if ((10-carry)%10 != int.parse(reference[26])) return null;
    } else if (paymentReference.trim().isNotEmpty) {
      return null;
    }
    final message = String.fromCharCodes(documentNumber.trim()
        .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').runes.take(140));
    if (mod != 1 || (currency != 'CHF' && currency != 'EUR') ||
        amountMinor == null || amountMinor <= 0 || amountMinor > 99999999999 ||
        accountHolder.trim().isEmpty || street.trim().isEmpty ||
        postalCode.trim().isEmpty || city.trim().isEmpty ||
        !RegExp(r'^(CH|LI)$').hasMatch(country.trim().toUpperCase()) ||
        accountHolder.trim().length > 70 || street.trim().length > 70 ||
        buildingNumber.trim().length > 16 || postalCode.trim().length > 16 ||
        city.trim().length > 35) {
      return null;
    }
    if ([accountHolder, street, buildingNumber, postalCode, city, country, message]
        .any((field) => !isPrintableSwissPaymentText(field.trim()))) {
      return null;
    }
    final payer = debtor;
    final payerFields = <String,int>{'name':70,'street':70,'buildingNumber':16,'postalCode':16,'city':35,'country':2};
    final validPayer = payer != null && ['CH','LI'].contains(payer['country']) && payerFields.entries.every((entry) {
      final value = payer[entry.key] ?? '';
      return value.length <= entry.value && isPrintableSwissPaymentText(value) && (entry.key == 'buildingNumber' || value.trim().isNotEmpty);
    });
    final rows = <String>[
      'SPC', '0200', '1', account, 'S', accountHolder.trim(), street.trim(),
      buildingNumber.trim(), postalCode.trim(), city.trim(), country.trim().toUpperCase(),
      '', '', '', '', '', '', '', // ultimate creditor (not used)
      '${amountMinor ~/ 100}.${(amountMinor % 100).toString().padLeft(2, '0')}', currency,
      if (validPayer) ...['S', for(final key in payerFields.keys) payer[key] ?? '']
      else ...['', '', '', '', '', '', ''], // ultimate debtor (optional)
      qrr ? 'QRR' : 'NON', reference, message, 'EPD',
    ];
    final payload = rows.join('\n');
    return utf8.encode(payload).length <= 997 ? payload : null;
  }
}

class QuoteReviewDraft {
  QuoteReviewDraft({
    required this.id,
    this.clientId,
    this.jobId,
    this.companyId,
    this.sourceNoteId,
    this.clientName = '',
    this.quoteNumber = '',
    required this.date,
    this.currency = 'CHF',
    this.vatBasisPoints = 0,
    this.vatConfirmed = true,
    this.depositBasisPoints = 0,
    this.depositFixedMinor,
    required this.items,
    this.terms = '',
    this.billingAddress = '', this.clientEmail = '', this.clientPhone = '',
    this.validUntil, this.payment,
    this.isDemo = false,
    this.approvedLocally = false,
    this.serverId,
    this.serverRevision,
    this.sourceMethod = 'manual',
    this.serverStatus = 'draft',
  });

  final String id;
  String? clientId;
  String? jobId;
  final String? companyId;
  final String? sourceNoteId;
  String clientName;
  String quoteNumber;
  DateTime date;
  String currency;
  int vatBasisPoints;
  bool vatConfirmed;
  int depositBasisPoints;
  int? depositFixedMinor;
  final List<QuoteReviewWorkItem> items;
  String terms;
  String billingAddress;
  String clientEmail;
  String clientPhone;
  DateTime? validUntil;
  QuotePaymentDetails? payment;
  final bool isDemo;
  bool approvedLocally;
  /// Server persistence ID, independent of existing Figma route ID.
  int? serverId;
  int? serverRevision;
  String sourceMethod;
  String serverStatus;

  /// This fixture is explicitly UI-only; its prices/tax are not AI results.
  factory QuoteReviewDraft.figmaDemo() => QuoteReviewDraft(
    id: 'figma-quote-review-demo', clientName: 'John Smith',
    quoteNumber: 'Q-2026-0043', date: DateTime(2026, 4, 24), currency: 'GBP',
    vatBasisPoints: 2000, depositBasisPoints: 3000, isDemo: true,
    items: [
      QuoteReviewWorkItem(id: 'demo-window', title: 'PVC Windows (Standard)',
        description: 'White PVC frames, standard glazing, including removal of old windows and installation',
        quantity: '1', dimensions: '1.2 m + 1.4 m', unitPrice: '765.00'),
      QuoteReviewWorkItem(id: 'demo-additional', title: 'Additional Works',
        description: 'Making good and finishing', quantity: '1'),
    ],
  );

  /// Only maps genuine source fields. Never invents a price, quote number or client name.
  factory QuoteReviewDraft.fromExtraction(
    QuotePreparationSnapshot snapshot, QuoteDraftInput? source,
  ) {
    if (snapshot.isDemo) {
      throw ArgumentError('Demo extraction must not be treated as a genuine quote.');
    }
    if (snapshot.items.isNotEmpty) {
      final location = snapshot.fields.where((f) =>
          f.id == 'ai-location' && f.value.trim().isNotEmpty);
      final notes = snapshot.fields.where((f) =>
          f.id == 'ai-notes' && f.value.trim().isNotEmpty);
      final additional = <String, String>{
        if (location.isNotEmpty) 'Location': location.first.value,
        if (notes.isNotEmpty) 'Notes': notes.first.value,
      };
      return QuoteReviewDraft(
        id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
        clientId: source?.clientId,
        jobId: source?.jobId,
        companyId: source?.companyId,
        sourceNoteId: source?.sourceNoteId,
        sourceMethod: source?.method.name ?? 'manual',
        clientName: source?.clientName ?? '',
        clientEmail: source?.clientEmail ?? '',
        clientPhone: source?.clientPhone ?? '',
        billingAddress: source?.clientAddress ?? '',
        date: DateTime.now(),
        currency: snapshot.currency ?? 'CHF',
        vatBasisPoints: snapshot.vatBasisPoints ?? 0,
        vatConfirmed: snapshot.vatBasisPoints != null,
        depositBasisPoints: snapshot.depositFixedMinor == null ? (snapshot.depositBasisPoints ?? 0) : 0,
        depositFixedMinor: snapshot.depositFixedMinor,
        validUntil: DateTime.now().add(Duration(days: snapshot.validityDays ?? 30)),
        terms: snapshot.terms ?? '',
        items: [
          for (var i = 0; i < snapshot.items.length; i++)
            QuoteReviewWorkItem(
              id: 'extracted-${i + 1}',
              title: snapshot.items[i].title,
              description: snapshot.items[i].description,
              quantity: snapshot.items[i].quantity?.toString() ?? '',
              dimensions: snapshot.items[i].dimensions,
              unitPrice: snapshot.items[i].unitPriceMinor == null ? '' :
                  '${snapshot.items[i].unitPriceMinor! ~/ 100}.${(snapshot.items[i].unitPriceMinor! % 100).toString().padLeft(2, '0')}',
              otherFields: i == 0 ? Map<String, String>.from(additional) : null,
              // Source notes and location are already present, not missing values.
              unresolvedOtherFields: null,
            ),
        ],
      );
    }
    String findField(String label) {
      for (final field in snapshot.fields) {
        if (field.label.toLowerCase() == label.toLowerCase() &&
            field.status == QuoteExtractionStatus.verified) {
          return field.value;
        }
      }
      return '';
    }
    final quantity = findField('Quantity');
    final description = findField('Installation');
    final items = findField('Items');
    final uncertain = <String, String>{};
    for (final field in snapshot.fields) {
      if (field.status == QuoteExtractionStatus.verified) {
        continue;
      }
      var name = field.label;
      if (uncertain.containsKey(name)) {
        name = '${field.label} (${field.id})';
      }
      uncertain[name] = field.value;
    }
    return QuoteReviewDraft(
      id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
      clientId: source?.clientId, jobId: source?.jobId,
      companyId: source?.companyId,
      sourceNoteId: source?.sourceNoteId,
      sourceMethod: source?.method.name ?? 'manual',
      clientName: source?.clientName ?? '',
      clientEmail: source?.clientEmail ?? '',
      clientPhone: source?.clientPhone ?? '',
      billingAddress: source?.clientAddress ?? '',
      date: DateTime.now(),
      items: [QuoteReviewWorkItem(
        id: 'extracted-1', title: items, description: description,
        quantity: quantity, dimensions: findField('Dimensions').isEmpty
            ? null : findField('Dimensions'),
        otherFields: uncertain,
        unresolvedOtherFields: uncertain.keys.toSet(),
      )],
    );
  }

  int get validSubtotalMinor => items.fold<int>(
      0, (sum, item) => sum + (item.totalMinor ?? 0));
  bool get allItemPricesValid => items.isNotEmpty && items.every((item) =>
      item.title.trim().isNotEmpty && item.totalMinor != null &&
      (item.dimensions == null || item.dimensions!.trim().isNotEmpty));
  int? get subtotalMinor => allItemPricesValid ? validSubtotalMinor : null;
  int? get vatMinor => subtotalMinor == null ? null :
      percentOfMinor(subtotalMinor!, vatBasisPoints);
  int? get totalMinor => subtotalMinor == null ? null : subtotalMinor! + vatMinor!;
  /// Deposit is informational, not subtracted from grand total.
  int? get depositMinor => totalMinor == null ? null :
      (depositFixedMinor ?? percentOfMinor(totalMinor!, depositBasisPoints));
  /// Remaining balance after the requested deposit; never changes grand total.
  int? get remainingAfterDepositMinor => totalMinor == null || depositMinor == null
      ? null : totalMinor! - depositMinor!;

  List<String> get approvalIssues {
    final issues = <String>[];
    if (!vatConfirmed) issues.add('Confirm VAT before approval.');
    if (depositFixedMinor != null && totalMinor != null && depositFixedMinor! > totalMinor!) {
      issues.add('Deposit cannot exceed the quotation total.');
    }
    if (clientName.trim().isEmpty) {
      issues.add('Client is required.');
    }
    if (quoteNumber.trim().isEmpty) {
      issues.add('Quote Number is required.');
    }
    if (items.isEmpty) {
      issues.add('Add at least one work item.');
    }
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.title.trim().isEmpty) {
        issues.add('Item ${i + 1}: title is required.');
      }
      if (item.validQuantity == null) {
        issues.add('Item ${i + 1}: valid quantity required.');
      }
      if (item.priceMinor == null) {
        issues.add('Item ${i + 1}: unit price required.');
      }
      if (item.dimensions != null && item.dimensions!.trim().isEmpty) {
        issues.add('Item ${i + 1}: dimensions are missing.');
      }
      if (item.unresolvedOtherFields.isNotEmpty) {
        issues.add('Item ${i + 1}: review extracted information.');
      }
    }
    return issues;
  }

  QuoteReviewDraft copy() => QuoteReviewDraft(
    id: id, clientId: clientId, jobId: jobId,
    companyId: companyId,
    sourceNoteId: sourceNoteId, clientName: clientName,
    quoteNumber: quoteNumber, date: date, currency: currency,
    vatBasisPoints: vatBasisPoints, vatConfirmed: vatConfirmed,
    depositBasisPoints: depositBasisPoints, depositFixedMinor: depositFixedMinor,
    items: items.map((item) => item.copy()).toList(), terms: terms,
    billingAddress: billingAddress, clientEmail: clientEmail,
    clientPhone: clientPhone, validUntil: validUntil, payment: payment?.copy(),
    isDemo: isDemo, approvedLocally: approvedLocally,
    serverId: serverId, serverRevision: serverRevision,
    sourceMethod: sourceMethod,
    serverStatus: serverStatus,
  );
}

/// Session-only local draft state. No server or disk persistence is claimed.
abstract final class QuoteReviewSessionStore {
  static final Map<String, QuoteReviewDraft> _drafts = {};
  static bool _listeningForCompanyChanges = false;

  static void _ensureCompanyIsolation() {
    if (_listeningForCompanyChanges) return;
    _listeningForCompanyChanges = true;
    // Logout and company switching must invalidate app-session drafts.
    // A future user who shares this device must never inherit local notes.
    ActiveCompanySession.selected.addListener(clear);
  }

  static void save(QuoteReviewDraft draft) {
    _ensureCompanyIsolation();
    _drafts[draft.id] = draft.copy();
  }
  static QuoteReviewDraft? load(String id) {
    _ensureCompanyIsolation();
    return _drafts[id]?.copy();
  }
  /// Session-local saved quote snapshots. No server or disk persistence.
  static List<QuoteReviewDraft> get savedDrafts {
    _ensureCompanyIsolation();
    return List<QuoteReviewDraft>.unmodifiable(
      _drafts.values.map((draft) => draft.copy()),
    );
  }
  static void clear() => _drafts.clear();
}
).hasMatch(fields['63'] ?? '') ||
        raastChecksum(payload.substring(0,payload.length-4)) != fields['63']) return null;
    if (!['28','29','30'].any(fields.containsKey) ||
        ['54','55','56','57','82'].any(fields.containsKey)) return null;
    return fields;
  }

  String? raastQrPayload({required String currency, required int? amountMinor}) {
    if (country != 'PK' || currency != 'PKR' || amountMinor == null ||
        amountMinor <= 0 || amountMinor > 99999999999) return null;
    return raastFields(raastPayload) != null ? raastPayload : null;
  }

  /// Swiss QR-bill SPC 0200 with NON or a validated QRR reference.
  /// Validation is intentionally conservative: a partial account is not a QR.
  String? swissQrBillPayload({required String currency, required int? amountMinor, String documentNumber = ''}) {
    final account = iban.replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (account.length != 21 || !RegExp(r'^(CH|LI)[0-9]{7}[A-Z0-9]{12}$').hasMatch(account)) {
      return null;
    }
    final rearranged = account.substring(4) + account.substring(0, 4);
    var mod = 0;
    for (final rune in rearranged.runes) {
      final n = rune >= 65 && rune <= 90 ? (rune - 55).toString() : String.fromCharCode(rune);
      for (final digit in n.codeUnits) {
        mod = (mod * 10 + (digit - 48)) % 97;
      }
    }
    final iid = int.tryParse(account.substring(4, 9)) ?? 0;
    final qrr = iid >= 30000 && iid <= 31999;
    final reference = qrr ? paymentReference.trim() : '';
    if (qrr) {
      if (currency != 'CHF' || !RegExp(r'^[0-9]{27}$').hasMatch(reference) ||
          reference == List.filled(27, '0').join()) return null;
      const table = [0,9,4,6,8,2,7,1,3,5];
      var carry = 0;
      for (final digit in reference.substring(0,26).codeUnits) {
        carry = table[(carry + digit - 48) % 10];
      }
      if ((10-carry)%10 != int.parse(reference[26])) return null;
    } else if (paymentReference.trim().isNotEmpty) {
      return null;
    }
    final message = String.fromCharCodes(documentNumber.trim()
        .replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').runes.take(140));
    if (mod != 1 || (currency != 'CHF' && currency != 'EUR') ||
        amountMinor == null || amountMinor <= 0 || amountMinor > 99999999999 ||
        accountHolder.trim().isEmpty || street.trim().isEmpty ||
        postalCode.trim().isEmpty || city.trim().isEmpty ||
        !RegExp(r'^(CH|LI)$').hasMatch(country.trim().toUpperCase()) ||
        accountHolder.trim().length > 70 || street.trim().length > 70 ||
        buildingNumber.trim().length > 16 || postalCode.trim().length > 16 ||
        city.trim().length > 35) {
      return null;
    }
    if ([accountHolder, street, buildingNumber, postalCode, city, country, message]
        .any((field) => !isPrintableSwissPaymentText(field.trim()))) {
      return null;
    }
    final payer = debtor;
    final payerFields = <String,int>{'name':70,'street':70,'buildingNumber':16,'postalCode':16,'city':35,'country':2};
    final validPayer = payer != null && ['CH','LI'].contains(payer['country']) && payerFields.entries.every((entry) {
      final value = payer[entry.key] ?? '';
      return value.length <= entry.value && isPrintableSwissPaymentText(value) && (entry.key == 'buildingNumber' || value.trim().isNotEmpty);
    });
    final rows = <String>[
      'SPC', '0200', '1', account, 'S', accountHolder.trim(), street.trim(),
      buildingNumber.trim(), postalCode.trim(), city.trim(), country.trim().toUpperCase(),
      '', '', '', '', '', '', '', // ultimate creditor (not used)
      '${amountMinor ~/ 100}.${(amountMinor % 100).toString().padLeft(2, '0')}', currency,
      if (validPayer) ...['S', for(final key in payerFields.keys) payer[key] ?? '']
      else ...['', '', '', '', '', '', ''], // ultimate debtor (optional)
      qrr ? 'QRR' : 'NON', reference, message, 'EPD',
    ];
    final payload = rows.join('\n');
    return utf8.encode(payload).length <= 997 ? payload : null;
  }
}

class QuoteReviewDraft {
  QuoteReviewDraft({
    required this.id,
    this.clientId,
    this.jobId,
    this.companyId,
    this.sourceNoteId,
    this.clientName = '',
    this.quoteNumber = '',
    required this.date,
    this.currency = 'CHF',
    this.vatBasisPoints = 0,
    this.vatConfirmed = true,
    this.depositBasisPoints = 0,
    this.depositFixedMinor,
    required this.items,
    this.terms = '',
    this.billingAddress = '', this.clientEmail = '', this.clientPhone = '',
    this.validUntil, this.payment,
    this.isDemo = false,
    this.approvedLocally = false,
    this.serverId,
    this.serverRevision,
    this.sourceMethod = 'manual',
    this.serverStatus = 'draft',
  });

  final String id;
  String? clientId;
  String? jobId;
  final String? companyId;
  final String? sourceNoteId;
  String clientName;
  String quoteNumber;
  DateTime date;
  String currency;
  int vatBasisPoints;
  bool vatConfirmed;
  int depositBasisPoints;
  int? depositFixedMinor;
  final List<QuoteReviewWorkItem> items;
  String terms;
  String billingAddress;
  String clientEmail;
  String clientPhone;
  DateTime? validUntil;
  QuotePaymentDetails? payment;
  final bool isDemo;
  bool approvedLocally;
  /// Server persistence ID, independent of existing Figma route ID.
  int? serverId;
  int? serverRevision;
  String sourceMethod;
  String serverStatus;

  /// This fixture is explicitly UI-only; its prices/tax are not AI results.
  factory QuoteReviewDraft.figmaDemo() => QuoteReviewDraft(
    id: 'figma-quote-review-demo', clientName: 'John Smith',
    quoteNumber: 'Q-2026-0043', date: DateTime(2026, 4, 24), currency: 'GBP',
    vatBasisPoints: 2000, depositBasisPoints: 3000, isDemo: true,
    items: [
      QuoteReviewWorkItem(id: 'demo-window', title: 'PVC Windows (Standard)',
        description: 'White PVC frames, standard glazing, including removal of old windows and installation',
        quantity: '1', dimensions: '1.2 m + 1.4 m', unitPrice: '765.00'),
      QuoteReviewWorkItem(id: 'demo-additional', title: 'Additional Works',
        description: 'Making good and finishing', quantity: '1'),
    ],
  );

  /// Only maps genuine source fields. Never invents a price, quote number or client name.
  factory QuoteReviewDraft.fromExtraction(
    QuotePreparationSnapshot snapshot, QuoteDraftInput? source,
  ) {
    if (snapshot.isDemo) {
      throw ArgumentError('Demo extraction must not be treated as a genuine quote.');
    }
    if (snapshot.items.isNotEmpty) {
      final location = snapshot.fields.where((f) =>
          f.id == 'ai-location' && f.value.trim().isNotEmpty);
      final notes = snapshot.fields.where((f) =>
          f.id == 'ai-notes' && f.value.trim().isNotEmpty);
      final additional = <String, String>{
        if (location.isNotEmpty) 'Location': location.first.value,
        if (notes.isNotEmpty) 'Notes': notes.first.value,
      };
      return QuoteReviewDraft(
        id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
        clientId: source?.clientId,
        jobId: source?.jobId,
        companyId: source?.companyId,
        sourceNoteId: source?.sourceNoteId,
        sourceMethod: source?.method.name ?? 'manual',
        clientName: source?.clientName ?? '',
        clientEmail: source?.clientEmail ?? '',
        clientPhone: source?.clientPhone ?? '',
        billingAddress: source?.clientAddress ?? '',
        date: DateTime.now(),
        currency: snapshot.currency ?? 'CHF',
        vatBasisPoints: snapshot.vatBasisPoints ?? 0,
        vatConfirmed: snapshot.vatBasisPoints != null,
        depositBasisPoints: snapshot.depositFixedMinor == null ? (snapshot.depositBasisPoints ?? 0) : 0,
        depositFixedMinor: snapshot.depositFixedMinor,
        validUntil: DateTime.now().add(Duration(days: snapshot.validityDays ?? 30)),
        terms: snapshot.terms ?? '',
        items: [
          for (var i = 0; i < snapshot.items.length; i++)
            QuoteReviewWorkItem(
              id: 'extracted-${i + 1}',
              title: snapshot.items[i].title,
              description: snapshot.items[i].description,
              quantity: snapshot.items[i].quantity?.toString() ?? '',
              dimensions: snapshot.items[i].dimensions,
              unitPrice: snapshot.items[i].unitPriceMinor == null ? '' :
                  '${snapshot.items[i].unitPriceMinor! ~/ 100}.${(snapshot.items[i].unitPriceMinor! % 100).toString().padLeft(2, '0')}',
              otherFields: i == 0 ? Map<String, String>.from(additional) : null,
              // Source notes and location are already present, not missing values.
              unresolvedOtherFields: null,
            ),
        ],
      );
    }
    String findField(String label) {
      for (final field in snapshot.fields) {
        if (field.label.toLowerCase() == label.toLowerCase() &&
            field.status == QuoteExtractionStatus.verified) {
          return field.value;
        }
      }
      return '';
    }
    final quantity = findField('Quantity');
    final description = findField('Installation');
    final items = findField('Items');
    final uncertain = <String, String>{};
    for (final field in snapshot.fields) {
      if (field.status == QuoteExtractionStatus.verified) {
        continue;
      }
      var name = field.label;
      if (uncertain.containsKey(name)) {
        name = '${field.label} (${field.id})';
      }
      uncertain[name] = field.value;
    }
    return QuoteReviewDraft(
      id: 'quote-${DateTime.now().microsecondsSinceEpoch}',
      clientId: source?.clientId, jobId: source?.jobId,
      companyId: source?.companyId,
      sourceNoteId: source?.sourceNoteId,
      sourceMethod: source?.method.name ?? 'manual',
      clientName: source?.clientName ?? '',
      clientEmail: source?.clientEmail ?? '',
      clientPhone: source?.clientPhone ?? '',
      billingAddress: source?.clientAddress ?? '',
      date: DateTime.now(),
      items: [QuoteReviewWorkItem(
        id: 'extracted-1', title: items, description: description,
        quantity: quantity, dimensions: findField('Dimensions').isEmpty
            ? null : findField('Dimensions'),
        otherFields: uncertain,
        unresolvedOtherFields: uncertain.keys.toSet(),
      )],
    );
  }

  int get validSubtotalMinor => items.fold<int>(
      0, (sum, item) => sum + (item.totalMinor ?? 0));
  bool get allItemPricesValid => items.isNotEmpty && items.every((item) =>
      item.title.trim().isNotEmpty && item.totalMinor != null &&
      (item.dimensions == null || item.dimensions!.trim().isNotEmpty));
  int? get subtotalMinor => allItemPricesValid ? validSubtotalMinor : null;
  int? get vatMinor => subtotalMinor == null ? null :
      percentOfMinor(subtotalMinor!, vatBasisPoints);
  int? get totalMinor => subtotalMinor == null ? null : subtotalMinor! + vatMinor!;
  /// Deposit is informational, not subtracted from grand total.
  int? get depositMinor => totalMinor == null ? null :
      (depositFixedMinor ?? percentOfMinor(totalMinor!, depositBasisPoints));
  /// Remaining balance after the requested deposit; never changes grand total.
  int? get remainingAfterDepositMinor => totalMinor == null || depositMinor == null
      ? null : totalMinor! - depositMinor!;

  List<String> get approvalIssues {
    final issues = <String>[];
    if (!vatConfirmed) issues.add('Confirm VAT before approval.');
    if (depositFixedMinor != null && totalMinor != null && depositFixedMinor! > totalMinor!) {
      issues.add('Deposit cannot exceed the quotation total.');
    }
    if (clientName.trim().isEmpty) {
      issues.add('Client is required.');
    }
    if (quoteNumber.trim().isEmpty) {
      issues.add('Quote Number is required.');
    }
    if (items.isEmpty) {
      issues.add('Add at least one work item.');
    }
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.title.trim().isEmpty) {
        issues.add('Item ${i + 1}: title is required.');
      }
      if (item.validQuantity == null) {
        issues.add('Item ${i + 1}: valid quantity required.');
      }
      if (item.priceMinor == null) {
        issues.add('Item ${i + 1}: unit price required.');
      }
      if (item.dimensions != null && item.dimensions!.trim().isEmpty) {
        issues.add('Item ${i + 1}: dimensions are missing.');
      }
      if (item.unresolvedOtherFields.isNotEmpty) {
        issues.add('Item ${i + 1}: review extracted information.');
      }
    }
    return issues;
  }

  QuoteReviewDraft copy() => QuoteReviewDraft(
    id: id, clientId: clientId, jobId: jobId,
    companyId: companyId,
    sourceNoteId: sourceNoteId, clientName: clientName,
    quoteNumber: quoteNumber, date: date, currency: currency,
    vatBasisPoints: vatBasisPoints, vatConfirmed: vatConfirmed,
    depositBasisPoints: depositBasisPoints, depositFixedMinor: depositFixedMinor,
    items: items.map((item) => item.copy()).toList(), terms: terms,
    billingAddress: billingAddress, clientEmail: clientEmail,
    clientPhone: clientPhone, validUntil: validUntil, payment: payment?.copy(),
    isDemo: isDemo, approvedLocally: approvedLocally,
    serverId: serverId, serverRevision: serverRevision,
    sourceMethod: sourceMethod,
    serverStatus: serverStatus,
  );
}

/// Session-only local draft state. No server or disk persistence is claimed.
abstract final class QuoteReviewSessionStore {
  static final Map<String, QuoteReviewDraft> _drafts = {};
  static bool _listeningForCompanyChanges = false;

  static void _ensureCompanyIsolation() {
    if (_listeningForCompanyChanges) return;
    _listeningForCompanyChanges = true;
    // Logout and company switching must invalidate app-session drafts.
    // A future user who shares this device must never inherit local notes.
    ActiveCompanySession.selected.addListener(clear);
  }

  static void save(QuoteReviewDraft draft) {
    _ensureCompanyIsolation();
    _drafts[draft.id] = draft.copy();
  }
  static QuoteReviewDraft? load(String id) {
    _ensureCompanyIsolation();
    return _drafts[id]?.copy();
  }
  /// Session-local saved quote snapshots. No server or disk persistence.
  static List<QuoteReviewDraft> get savedDrafts {
    _ensureCompanyIsolation();
    return List<QuoteReviewDraft>.unmodifiable(
      _drafts.values.map((draft) => draft.copy()),
    );
  }
  static void clear() => _drafts.clear();
}
