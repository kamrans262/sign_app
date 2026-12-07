import 'package:file_picker/file_picker.dart';
import '../../quotes/domain/quote_review_models.dart' show parseQuoteMinorUnits, QuoteReviewWorkItem;

/// Local-only Flutter draft. No server delivery, signature, or audit event.
class AddendumDraft {
  const AddendumDraft({
    required this.id,
    this.number = '',
    this.title = '',
    this.description = '',
    this.effectiveDate,
    this.linkedDocumentId,
    this.logo,
    this.photos = const [],
    this.items,
    this.isCreatedLocally = false,
    this.additionalWork = '',
    this.quantity = '',
    this.unitPrice = '',
    this.vatBasisPoints = 0,
    this.linkedDocumentNumber,
    this.linkedJobId,
    this.linkedClientId,
    this.serverId,
    this.serverRevision,
    this.serverStatus = 'draft',
    this.currency = 'CHF',
    this.quoteServerId,
  });

  final String id;
  final String number;
  final String title;
  final String description;
  final DateTime? effectiveDate;
  final String? linkedDocumentId;
  final PlatformFile? logo;
  final List<String> photos;
  /// Null identifies a legacy single-entry addendum; empty is a structured note-only draft.
  final List<QuoteReviewWorkItem>? items;
  final bool isCreatedLocally;
  /// Optional for non-financial changes; fully validated if any work is added.
  final String additionalWork;
  final String quantity;
  final String unitPrice;
  final int vatBasisPoints;
  /// Exact reference captured when created, not inferred from a customer name.
  final String? linkedDocumentNumber;
  final String? linkedJobId;
  final String? linkedClientId;
  /// Authoritative server identity, retained across reconnects.
  final int? serverId;
  final int? serverRevision;
  final String serverStatus;
  final String currency;
  final int? quoteServerId;

  bool get hasPricedWork => items != null ? items!.isNotEmpty :
      additionalWork.trim().isNotEmpty || quantity.trim().isNotEmpty || unitPrice.trim().isNotEmpty;

  int? get subtotalMinor {
    if (items != null) {
      if (items!.any((item) => item.totalMinor == null)) return null;
      return items!.fold<int>(0, (sum, item) => sum + item.totalMinor!);
    }
    if (!hasPricedWork) return 0;
    final count = int.tryParse(quantity.trim());
    final unit = parseQuoteMinorUnits(unitPrice);
    if (additionalWork.trim().isEmpty || count == null ||
        count < 1 || count > 100000 || unit == null || unit <= 0) {
      return null;
    }
    return count * unit;
  }

  int? get vatMinor {
    final subtotal = subtotalMinor;
    if (subtotal == null || vatBasisPoints < 0 || vatBasisPoints > 10000) {
      return null;
    }
    return (subtotal * vatBasisPoints + 5000) ~/ 10000;
  }

  int? get totalMinor {
    final subtotal = subtotalMinor;
    final vat = vatMinor;
    return subtotal == null || vat == null ? null : subtotal + vat;
  }

  AddendumDraft copyWith({
    String? number, String? title, String? description,
    String? additionalWork, String? quantity, String? unitPrice,
    int? vatBasisPoints,
    String? linkedDocumentNumber, String? linkedJobId,
    String? linkedClientId,
    DateTime? effectiveDate, String? linkedDocumentId,
    PlatformFile? logo, List<String>? photos, List<QuoteReviewWorkItem>? items, bool? isCreatedLocally,
    int? serverId, int? serverRevision, String? serverStatus,
    String? currency, int? quoteServerId,
    bool removeLinkedDocument = false, bool removeLogo = false,
  }) => AddendumDraft(
    id: id,
    number: number ?? this.number,
    title: title ?? this.title,
    description: description ?? this.description,
    effectiveDate: effectiveDate ?? this.effectiveDate,
    linkedDocumentId: removeLinkedDocument ? null : linkedDocumentId ?? this.linkedDocumentId,
    logo: removeLogo ? null : logo ?? this.logo,
    photos: List<String>.unmodifiable(photos ?? this.photos),
    items: (items ?? this.items)?.map((item) => item.copy()).toList(growable: false),
    isCreatedLocally: isCreatedLocally ?? this.isCreatedLocally,
    additionalWork: additionalWork ?? this.additionalWork,
    quantity: quantity ?? this.quantity,
    unitPrice: unitPrice ?? this.unitPrice,
    vatBasisPoints: vatBasisPoints ?? this.vatBasisPoints,
    linkedDocumentNumber: linkedDocumentNumber ?? this.linkedDocumentNumber,
    linkedJobId: linkedJobId ?? this.linkedJobId,
    linkedClientId: linkedClientId ?? this.linkedClientId,
    serverId: serverId ?? this.serverId,
    serverRevision: serverRevision ?? this.serverRevision,
    serverStatus: serverStatus ?? this.serverStatus,
    currency: currency ?? this.currency,
    quoteServerId: quoteServerId ?? this.quoteServerId,
  );

  List<String> get validationIssues => [
    if (serverId != null && number.trim().isEmpty)
      'Saved addendum number is unavailable.',
    if (title.trim().isEmpty) 'Title is required.',
    if (description.trim().isEmpty) 'Description is required.',
    if (effectiveDate == null) 'Effective date is required.',
    if (linkedDocumentId == null || linkedDocumentId!.isEmpty)
      'Select a linked document.',
    if (vatBasisPoints < 0 || vatBasisPoints > 10000)
      'VAT must be between 0% and 100%.',
    if (items != null && items!.length > 50) 'Maximum 50 work items.',
    if (items != null && items!.any((item) => item.title.trim().isEmpty))
      'Item title is required.',
    if (items != null && items!.any((item) => item.validQuantity == null || item.priceMinor == null))
      'Pricing incomplete — resolve amber fields before approval.',
    if ((subtotalMinor ?? 0) > 10000000000000) 'Addendum total exceeds the supported range.',
    if (items == null && hasPricedWork && additionalWork.trim().isEmpty)
      'Describe the additional work.',
    if (items == null && hasPricedWork && (int.tryParse(quantity.trim()) == null ||
        int.parse(quantity.trim()) < 1 || int.parse(quantity.trim()) > 100000))
      'Quantity must be a whole number between 1 and 100000.',
    if (items == null && hasPricedWork && (parseQuoteMinorUnits(unitPrice) == null ||
        parseQuoteMinorUnits(unitPrice)! <= 0))
      'Enter a valid positive unit price.',
  ];
}

class AddendumDraftSession {
  AddendumDraftSession._();

  static final Map<String, AddendumDraft> _drafts = {};
  static final Map<String, AddendumDraft> _created = {};
  static final Set<String> _locked = <String>{};

  static AddendumDraft? load(String id) => _drafts[id] ?? _created[id];
  static Iterable<AddendumDraft> get created => _created.values;
  static Iterable<AddendumDraft> get savedDrafts => _drafts.values;

  static void save(AddendumDraft draft) {
    if (_locked.contains(draft.id)) {
      throw StateError('An addendum with an issued signing link cannot be edited.');
    }
    _drafts[draft.id] = draft;
  }

  /// Server-owned records can be rediscovered after app restart.
  /// This cache only supports the existing UI; Laravel is authoritative.
  static void rememberRemote(AddendumDraft draft) {
    if (draft.serverId == null || draft.serverRevision == null ||
        draft.linkedDocumentId == null || draft.validationIssues.isNotEmpty) {
      throw const FormatException('Invalid server-backed addendum.');
    }
    final stored = draft.copyWith(isCreatedLocally: true);
    _created[stored.id] = stored;
    _drafts.remove(stored.id);
    if (stored.serverStatus != 'draft') {
      _locked.add(stored.id);
    }
  }

  static void lockForSignature(String id) {
    if (!_created.containsKey(id)) {
      throw StateError('Create the addendum before requesting a signature.');
    }
    _locked.add(id);
  }

  static bool isLocked(String id) => _locked.contains(id);

  static String nextLocalNumber() {
    var maximum = 0;
    for (final draft in [..._created.values, ..._drafts.values]) {
      final match = RegExp(r'^ADD-([0-9]+)$').firstMatch(draft.number);
      if (match != null) {
        maximum = maximum < (int.tryParse(match.group(1)!) ?? 0)
            ? int.parse(match.group(1)!) : maximum;
      }
    }
    return 'ADD-${(maximum + 1).toString().padLeft(3, '0')}';
  }

  static bool isNumberUsed(String number, {String? exceptId}) =>
      _created.values.any((item) => item.id != exceptId &&
          item.number.toLowerCase() == number.trim().toLowerCase());

  static void create(AddendumDraft draft) {
    if (_locked.contains(draft.id)) {
      throw StateError('This addendum was already issued for signature.');
    }
    if (draft.validationIssues.isNotEmpty) {
      throw StateError(draft.validationIssues.first);
    }
    if (isNumberUsed(draft.number, exceptId: draft.id)) {
      throw StateError('This addendum number is already used.');
    }
    _created[draft.id] = draft.copyWith(isCreatedLocally: true);
    _drafts.remove(draft.id);
  }

  static void clear() {
    _drafts.clear(); _created.clear(); _locked.clear();
  }
}
