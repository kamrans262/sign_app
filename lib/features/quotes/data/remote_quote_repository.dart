import 'dart:typed_data';
import '../../../core/services/active_company_session.dart';
import '../../../core/services/sign_api_client.dart';
import '../../auth/data/mobile_auth_repository.dart';
import '../domain/quote_review_models.dart';
import '../services/quote_pdf_locale.dart';

/// Real M6 quote persistence. Server verifies tenant, RBAC, money and approval.
class RemoteQuoteRepository {
  RemoteQuoteRepository({
    SignApiClient? api,
    Future<Uint8List> Function(QuoteReviewDraft)? approvedPdfBuilder,
  }) : _api = api ?? MobileAuthRepository.shared.api,
       _approvedPdfBuilder = approvedPdfBuilder;

  static final RemoteQuoteRepository shared = RemoteQuoteRepository();
  final SignApiClient _api;
  final Future<Uint8List> Function(QuoteReviewDraft)? _approvedPdfBuilder;

  int _company() {
    final id = ActiveCompanySession.companyId;
    if (id == null || id <= 0) {
      throw const SignApiException('Select a company before creating a quote.');
    }
    return id;
  }
  void _check(int initial) {
    if (ActiveCompanySession.companyId != initial) {
      throw const SignApiException('Company changed while saving the quote.');
    }
  }
  static Map<String, dynamic> _data(Map<String,dynamic> response) {
    final data=response['data'];
    if (data is! Map<String,dynamic>) {
      throw const SignApiException('Invalid quote server response.');
    }
    return data;
  }
  static int _id(Object? x) => x is int ? x : int.tryParse('$x') ?? 0;
  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4,'0')}-'
      '${d.month.toString().padLeft(2,'0')}-'
      '${d.day.toString().padLeft(2,'0')}';

  Map<String,dynamic> _body(QuoteReviewDraft q) => {
    'client_id':int.tryParse(q.clientId ?? ''),
    if (int.tryParse(q.jobId ?? '') case final int id when id > 0)
      'job_id':id,
    'client_name':q.clientName.trim(),
    'client_email':q.clientEmail.trim().isEmpty ? null : q.clientEmail.trim(),
    'client_phone':q.clientPhone.trim().isEmpty ? null : q.clientPhone.trim(),
    'billing_address':q.billingAddress.trim(),
    'quote_date':_date(q.date),
    'valid_until':q.validUntil == null ? null : _date(q.validUntil!),
    'currency':q.currency,
    'vat_basis_points':q.vatBasisPoints,
    'vat_confirmed':q.vatConfirmed,
    'deposit_basis_points':q.depositBasisPoints,
    'deposit_fixed_minor':q.depositFixedMinor,
    'terms':q.terms,
    'special_instructions':q.specialInstructions.trim(),
    'logo_mode':q.logoMode,
    if(q.logoMode == 'custom') 'document_logo':q.documentLogo,
    'source_method':q.sourceMethod,
    if(q.serverId != null && q.serverRevision != null)
      'expected_revision':q.serverRevision,
    'payment_details':q.payment == null ? null : {
      'iban':q.payment!.iban,
      'accountHolder':q.payment!.accountHolder,
      'street':q.payment!.street,
      'buildingNumber':q.payment!.buildingNumber,
      'postalCode':q.payment!.postalCode,
      'city':q.payment!.city,
      'country':q.payment!.country,
      'paymentReference':q.payment!.paymentReference,
      if(q.payment!.country == 'PK') 'raastPayload':q.payment!.raastPayload,
    },
    'items': [
      for(final item in q.items) {
        'title':item.title.trim(),
        'description':item.description.trim(),
        'quantity':item.validQuantity,
        'dimensions':item.dimensions,
        'unit_price_minor':item.priceMinor,
        'photos':List<String>.of(item.photos),
        'other_fields':Map<String,String>.from(item.otherFields),
        'unresolved_fields':item.unresolvedOtherFields.toList(),
      },
    ],
  };

  QuoteReviewDraft _applied(QuoteReviewDraft draft,
      Map<String,dynamic> response,int company) {
    final raw=_data(response)['quote'];
    if (raw is! Map<String,dynamic> ||
        _id(raw['company_id']) != company || _id(raw['id']) <= 0) {
      throw const SignApiException('Invalid or cross-company quote response.');
    }
    if (draft.serverId != null && draft.serverId != _id(raw['id'])) {
      throw const SignApiException('Saved quote identity changed.');
    }
    final copy=draft.copy();
    if (raw.containsKey('document_logo')) copy.documentLogo = (raw['document_logo'] ?? '').toString();
    if (raw.containsKey('logo_mode')) copy.logoMode = raw['logo_mode'].toString();
    if (draft.logoMode != 'auto' && (copy.logoMode != draft.logoMode || !raw.containsKey('logo_mode') ||
        (draft.logoMode == 'custom' && copy.documentLogo != draft.documentLogo))) {
      throw const SignApiException('Document logo was not confirmed.');
    }
    if (raw.containsKey('special_instructions')) {
      copy.specialInstructions = (raw['special_instructions'] ?? '').toString();
      if (copy.specialInstructions != draft.specialInstructions.trim()) {
        throw const SignApiException('Special instructions were not confirmed.');
      }
    } else if (draft.specialInstructions.trim().isNotEmpty) {
      throw const SignApiException('Special instructions were not confirmed.');
    }
    if (raw.containsKey('payment_details')) {
      final payment = raw['payment_details'];
      copy.payment = payment is Map ? QuotePaymentDetails(
        iban:(payment['iban']??'').toString(), accountHolder:(payment['accountHolder']??'').toString(),
        street:(payment['street']??'').toString(), buildingNumber:(payment['buildingNumber']??'').toString(),
        postalCode:(payment['postalCode']??'').toString(), city:(payment['city']??'').toString(),
        country:(payment['country']??'CH').toString(), paymentReference:(payment['paymentReference']??'').toString(),
        raastPayload:(payment['raastPayload']??'').toString(),
        debtor:payment['debtor'] is Map ? Map<String,String>.from(payment['debtor'] as Map) : null,
      ) : null;
    }
    copy.serverId=_id(raw['id']);
    if (_id(raw['revision']) > 0) {
      copy.serverRevision=_id(raw['revision']);
    }
    copy.quoteNumber=(raw['quote_number'] ?? raw['reference_number'] ?? '').toString();
    copy.serverStatus=(raw['status'] ?? 'draft').toString();
    copy.approvedLocally=
        raw['status']=='approved' || raw['status']=='sent';
    return copy;
  }

  Future<String> nextNumberPreview() async {
    final company = _company();
    final result = _data(await _api.get('/api/v1/quotes/next-number', companyScoped: true));
    _check(company);
    final number = result['number'];
    if (_id(result['company_id']) != company || result['provisional'] != true ||
        number is! String || !RegExp(r'^Q-[0-9]+$').hasMatch(number)) {
      throw const SignApiException('Invalid quotation number preview.');
    }
    return number;
  }

  Future<QuoteReviewDraft> saveDraft(QuoteReviewDraft quote) async {
    if (quote.isDemo) {
      throw const SignApiException('Demo quote cannot be saved to the server.');
    }
    final company=_company();
    final id=quote.serverId;
    final result=id == null
        ? await _api.post('/api/v1/quotes',
            data:_body(quote),companyScoped:true)
        : await _api.request('PATCH','/api/v1/quotes/$id',
            data:_body(quote),companyScoped:true);
    _check(company);
    return _applied(quote,result,company);
  }

  /// Send is an explicit approval action for a complete draft. An already
  /// approved/sent quote must keep its original server revision and PDF.
  Future<QuoteReviewDraft> approveForSending(QuoteReviewDraft quote, {
    void Function(QuoteReviewDraft saved)? onDraftSaved,
  }) async {
    final company = _company();
    if (quote.isDemo ||
        (quote.companyId != null && int.tryParse(quote.companyId!) != company)) {
      throw const SignApiException('Select a quotation from the active company.');
    }
    final status = quote.serverStatus.toLowerCase();
    if (status == 'approved' || status == 'sent') {
      if (quote.serverId == null || !quote.approvedLocally) {
        throw const SignApiException('Quote approval was not confirmed by the server.');
      }
      // Refresh, but never PATCH or re-approve an immutable quotation.
      final latest = await getQuote(quote.serverId!);
      if (!latest.approvedLocally ||
          !['approved', 'sent'].contains(latest.serverStatus.toLowerCase())) {
        throw const SignApiException('Quotation status changed. Reopen the document.');
      }
      return latest;
    }
    if (status != 'draft') {
      throw const SignApiException('Quotation status changed. Reopen the document.');
    }
    return approve(quote, onDraftSaved: onDraftSaved);
  }

  /// The official quote and invoice now use one Laravel renderer.
  /// Never silently fall back to a different local PDF during approval.
  Future<Uint8List> fetchReviewPdf(QuoteReviewDraft quote) async {
    final company=_company();
    if(quote.isDemo || quote.serverId==null || quote.serverRevision==null ||
        int.tryParse(quote.companyId??'$company')!=company) {
      throw const SignApiException('Save and review the quotation first.');
    }
    final bytes=await _api.getPdf(
      '/api/v1/quotes/${quote.serverId}/review-pdf',
      companyScoped:true,queryParameters:{
        'revision':'${quote.serverRevision}',
        'lang':QuotePdfLocale.selectedCode(),
      });
    _check(company);
    return bytes;
  }

  Future<QuoteReviewDraft> approve(QuoteReviewDraft quote, {
    void Function(QuoteReviewDraft saved)? onDraftSaved,
  }) async {
    if (quote.isDemo || quote.terms.trim().isEmpty ||
        quote.approvalIssues.any(
          (issue) => issue != 'Quote Number is required.',
        )) {
      throw const SignApiException('Review all fields, pricing and terms first.');
    }
    // The server allocates the immutable real quote number on first save.
    final saved=await saveDraft(quote);
    // Capture server identity/revision immediately, including when PDF
    // rendering or approval fails later. A retry must update the same draft.
    onDraftSaved?.call(saved.copy());
    if (saved.approvalIssues.isNotEmpty) {
      throw const SignApiException('Resolve all quote fields before approval.');
    }
    final company=_company();
    // Generate the customer document from the server-numbered, reviewed
    // draft *at approval time*. Laravel freezes these exact bytes privately
    // and can later email only that approved, revision-bound artifact.
    final builder=_approvedPdfBuilder;
    final approvedPdf=builder!=null?await builder(saved):await fetchReviewPdf(saved);
    _check(company);
    final response=await _api.postMultipart(
      '/api/v1/quotes/${saved.serverId}/approve',
      filename:'Sign2Digital_Approved_Quote.pdf',
      bytes:approvedPdf,
      maxBytes:5*1024*1024,
      companyScoped:true,
      fields:{
        'confirmed':'1',
        'business_signature_only':'1',
        if (saved.serverRevision != null)
          'expected_revision':'${saved.serverRevision}',
      },
    );
    _check(company);
    final approved=_applied(saved,response,company);
    if(!approved.approvedLocally) {
      throw const SignApiException('Quote approval was not confirmed by the server.');
    }
    return approved;
  }

  Future<Map<String,dynamic>> share(QuoteReviewDraft quote, {
    required String method, String? email, String? message,
  }) async {
    final company=_company();
    if (quote.serverId == null || !quote.approvedLocally) {
      throw const SignApiException('Save and approve this quote before sending.');
    }
    if (method != 'email' && method != 'secure_link') {
      throw const SignApiException('Unsupported quote delivery method.');
    }
    final response=await _api.post(
      '/api/v1/quotes/${quote.serverId}/share',
      companyScoped:true,
      data:{'method':method,'recipient_email':email,'message':message},
    );
    _check(company);
    return _data(response);
  }

  /// Directly email the server-approved business-signed PDF without a signing link.
  Future<void> sendApprovedPdf(QuoteReviewDraft quote, {required String message}) async {
    final company=_company();
    if (quote.isDemo || quote.serverId == null || !quote.approvedLocally ||
        int.tryParse(quote.companyId ?? '$company') != company) {
      throw const SignApiException('Approve the quotation before sending.');
    }
    final email=quote.clientEmail.trim();
    if (email.isEmpty || !email.contains('@')) {
      throw const SignApiException('Enter a valid customer email before sending.');
    }
    final response=_data(await _api.post(
      '/api/v1/quotes/' + quote.serverId.toString() + '/share-email-pdf',
      companyScoped:true,
      data:{'recipient_email':email,'message':message.trim()},
    ));
    _check(company);
    if (response['delivered']!=true || response['pdf_attached']!=true ||
        response['approved_pdf_sha256'] is! String) {
      throw const SignApiException('Quotation PDF delivery was not confirmed.');
    }
  }

  /// Sends the immutable approved PDF by email; no customer signature requested.
  /// alongside the server's independently verifiable quote-view link.
  /// Authoritative file approved by the authenticated company user.
  /// Never generate a second, potentially different PDF for delivery.
  Future<Uint8List> fetchApprovedPdf(QuoteReviewDraft quote) async {
    final company=_company();
    if (quote.isDemo || quote.serverId == null || !quote.approvedLocally ||
        int.tryParse(quote.companyId ?? '$company') != company) {
      throw const SignApiException(
        'A server-approved quote from the active company is required.');
    }
    final bytes=await _api.getPdf(
      '/api/v1/quotes/${quote.serverId}/approved-pdf',
      companyScoped:true,
    );
    _check(company);
    return bytes;
  }

  Future<Map<String,dynamic>> shareEmailWithPdf(
    QuoteReviewDraft quote, {
    required String email,
    required String message,
    required Uint8List pdfBytes,
  }) async {
    final company=_company();
    if (quote.serverId == null || !quote.approvedLocally || quote.isDemo) {
      throw const SignApiException('Approve this quote before attaching a PDF.');
    }
    if (pdfBytes.length < 8 || pdfBytes.length > 5 * 1024 * 1024 ||
        pdfBytes[0] != 37 || pdfBytes[1] != 80 ||
        pdfBytes[2] != 68 || pdfBytes[3] != 70 || pdfBytes[4] != 45) {
      throw const SignApiException('Generate a valid PDF under 5 MB to send.');
    }
    final response=await _api.postMultipart(
      '/api/v1/quotes/${quote.serverId}/share-email-pdf',
      filename:'Sign2Digital_Quote.pdf',
      bytes:pdfBytes,
      maxBytes:5 * 1024 * 1024,
      companyScoped:true,
      fields:{'recipient_email':email.trim(),'message':message.trim()},
    );
    _check(company);
    return _data(response);
  }

  /// Exact server quote payload mapping is shared by the list and ID lookup.
  /// Draft previews are never treated as approved PDF artifacts.
  static QuoteReviewDraft _readServerQuote(Map<String,dynamic> item, int company) {
    if (_id(item['company_id']) != company || _id(item['id']) <= 0) {
      throw const SignApiException('Cross-company quote response.');
    }
        final lines=item['items'];
        if (lines is! List) throw const SignApiException('Missing quote items.');
        String fromMinor(Object? minor) {
          final n=int.tryParse('$minor');
          if(n == null) return '';
          return '${n ~/ 100}.${(n % 100).toString().padLeft(2,'0')}';
        }
        return QuoteReviewDraft(
          id:'server-quote-${item['id']}',
          serverId:_id(item['id']),
          serverRevision:_id(item['revision']) > 0
              ? _id(item['revision']) : null,
          clientId:item['client_id']?.toString(),
          jobId:item['job_id']?.toString(),
          companyId:'$company',
          clientName:(item['client_name'] ?? '').toString(),
          clientEmail:(item['client_email'] ?? '').toString(),
          clientPhone:(item['client_phone'] ?? '').toString(),
          billingAddress:(item['billing_address'] ?? '').toString(),
          quoteNumber:(item['quote_number'] ?? item['reference_number'] ?? '').toString(),
          date:DateTime.tryParse('${item['quote_date']}') ?? DateTime.now(),
          validUntil:DateTime.tryParse('${item['valid_until']}'),
          currency:(item['currency'] ?? 'CHF').toString(),
          vatBasisPoints:_id(item['vat_basis_points']),
          vatConfirmed:item['vat_confirmed'] != false,
          depositBasisPoints:_id(item['deposit_basis_points']),
          depositFixedMinor:int.tryParse('${item['deposit_fixed_minor']}'),
          terms:(item['terms'] ?? '').toString(),
      specialInstructions:(item['special_instructions'] ?? '').toString(),
          logoMode:(item['logo_mode'] ?? 'auto').toString(),
          documentLogo:item.containsKey('document_logo') ? (item['document_logo'] ?? '').toString() : null,
          sourceMethod:(item['source_method'] ?? 'manual').toString(),
          payment:item['payment_details'] is Map ? QuotePaymentDetails(
            iban: (item['payment_details']['iban'] ?? '').toString(),
            accountHolder: (item['payment_details']['accountHolder'] ?? '').toString(),
            street: (item['payment_details']['street'] ?? '').toString(),
            buildingNumber: (item['payment_details']['buildingNumber'] ?? '').toString(),
            postalCode: (item['payment_details']['postalCode'] ?? '').toString(),
            city: (item['payment_details']['city'] ?? '').toString(),
            country: (item['payment_details']['country'] ?? 'CH').toString(),
            paymentReference: (item['payment_details']['paymentReference'] ?? '').toString(),
            raastPayload:(item['payment_details']['raastPayload']??'').toString(),
            debtor:item['payment_details']['debtor'] is Map ? Map<String,String>.from(item['payment_details']['debtor'] as Map) : null,
          ) : null,
          approvedLocally:item['status']=='approved' || item['status']=='sent',
          serverStatus:(item['status'] ?? 'draft').toString(),
          items:[
            for (final line in lines)
              if(line is Map<String,dynamic>)
                QuoteReviewWorkItem(
                  id:'${line['id']}',
                  title:(line['title'] ?? '').toString(),
                  description:(line['description'] ?? '').toString(),
                  quantity:line['quantity']?.toString() ?? '',
                  unitPrice:fromMinor(line['unit_price_minor']),
                  photos:line['photos'] is List
                      ? (line['photos'] as List).whereType<String>().toList() : null,
                  dimensions:line['dimensions']?.toString(),
                  otherFields:line['other_fields'] is Map
                      ? (line['other_fields'] as Map)
                          .map((k,v)=>MapEntry('$k','$v')) : null,
                  unresolvedOtherFields:line['unresolved_fields'] is List
                      ? (line['unresolved_fields'] as List)
                          .map((v)=>'$v').toSet() : null,
                ),
          ],
        );
  }

  Future<QuoteReviewDraft> getQuote(int id) async {
    if (id <= 0) {
      throw const SignApiException('Invalid saved quote identity.');
    }
    final company = _company();
    final response = _data(await _api.get(
      '/api/v1/quotes/$id', companyScoped: true,
    ));
    _check(company);
    final raw = response['quote'];
    if (raw is! Map<String,dynamic> || _id(raw['id']) != id) {
      throw const SignApiException('Saved quote details are invalid.');
    }
    return _readServerQuote(raw, company);
  }

  Future<List<QuoteReviewDraft>> listQuotes({String? jobId}) async {
    final company=_company();
    final records=<QuoteReviewDraft>[];
    var page=1;
    while(true) {
      final data=_data(await _api.get(
        '/api/v1/quotes',companyScoped:true,
        queryParameters:{
          'page':'$page','per_page':'100',
          if (int.tryParse(jobId ?? '') case final int id when id > 0)
            'job_id':'$id',
        },
      ));
      _check(company);
      final rows=data['quotes'];
      if (rows is! List) {
        throw const SignApiException('Invalid quote list.');
      }
      for (final item in rows) {
        if (item is! Map<String,dynamic>) {
          throw const SignApiException('Invalid quote list item.');
        }
        records.add(_readServerQuote(item, company));
      }
      final pagination=data['pagination'];
      if (pagination is! Map || _id(pagination['last_page']) < page) {
        throw const SignApiException('Invalid quote pagination.');
      }
      if(page == _id(pagination['last_page'])) break;
      if (++page > 10000) {
        throw const SignApiException('Quote pagination limit exceeded.');
      }
    }
    _check(company);
    return List<QuoteReviewDraft>.unmodifiable(records);
  }
}
).hasMatch(email)) {
      throw const SignApiException('Enter a valid customer email before sending.');
    }
    final response=_data(await _api.post(
      '/api/v1/quotes/${quote.serverId}/share-email-pdf',
      companyScoped:true,
      data:{'recipient_email':email,'message':message.trim()},
    ));
    _check(company);
    if (response['delivered']!=true || response['pdf_attached']!=true ||
        response['approved_pdf_sha256'] is! String) {
      throw const SignApiException('Quotation PDF delivery was not confirmed.');
    }
  }

  /// Sends the actual Flutter-generated, reviewed PDF as an email attachment
  /// alongside the server's independently verifiable quote-view link.
  /// Authoritative file approved by the authenticated company user.
  /// Never generate a second, potentially different PDF for delivery.
  Future<Uint8List> fetchApprovedPdf(QuoteReviewDraft quote) async {
    final company=_company();
    if (quote.isDemo || quote.serverId == null || !quote.approvedLocally ||
        int.tryParse(quote.companyId ?? '$company') != company) {
      throw const SignApiException(
        'A server-approved quote from the active company is required.');
    }
    final bytes=await _api.getPdf(
      '/api/v1/quotes/${quote.serverId}/approved-pdf',
      companyScoped:true,
    );
    _check(company);
    return bytes;
  }

  Future<Map<String,dynamic>> shareEmailWithPdf(
    QuoteReviewDraft quote, {
    required String email,
    required String message,
    required Uint8List pdfBytes,
  }) async {
    final company=_company();
    if (quote.serverId == null || !quote.approvedLocally || quote.isDemo) {
      throw const SignApiException('Approve this quote before attaching a PDF.');
    }
    if (pdfBytes.length < 8 || pdfBytes.length > 5 * 1024 * 1024 ||
        pdfBytes[0] != 37 || pdfBytes[1] != 80 ||
        pdfBytes[2] != 68 || pdfBytes[3] != 70 || pdfBytes[4] != 45) {
      throw const SignApiException('Generate a valid PDF under 5 MB to send.');
    }
    final response=await _api.postMultipart(
      '/api/v1/quotes/${quote.serverId}/share-email-pdf',
      filename:'Sign2Digital_Quote.pdf',
      bytes:pdfBytes,
      maxBytes:5 * 1024 * 1024,
      companyScoped:true,
      fields:{'recipient_email':email.trim(),'message':message.trim()},
    );
    _check(company);
    return _data(response);
  }

  /// Exact server quote payload mapping is shared by the list and ID lookup.
  /// Draft previews are never treated as approved PDF artifacts.
  static QuoteReviewDraft _readServerQuote(Map<String,dynamic> item, int company) {
    if (_id(item['company_id']) != company || _id(item['id']) <= 0) {
      throw const SignApiException('Cross-company quote response.');
    }
        final lines=item['items'];
        if (lines is! List) throw const SignApiException('Missing quote items.');
        String fromMinor(Object? minor) {
          final n=int.tryParse('$minor');
          if(n == null) return '';
          return '${n ~/ 100}.${(n % 100).toString().padLeft(2,'0')}';
        }
        return QuoteReviewDraft(
          id:'server-quote-${item['id']}',
          serverId:_id(item['id']),
          serverRevision:_id(item['revision']) > 0
              ? _id(item['revision']) : null,
          clientId:item['client_id']?.toString(),
          jobId:item['job_id']?.toString(),
          companyId:'$company',
          clientName:(item['client_name'] ?? '').toString(),
          clientEmail:(item['client_email'] ?? '').toString(),
          clientPhone:(item['client_phone'] ?? '').toString(),
          billingAddress:(item['billing_address'] ?? '').toString(),
          quoteNumber:(item['quote_number'] ?? item['reference_number'] ?? '').toString(),
          date:DateTime.tryParse('${item['quote_date']}') ?? DateTime.now(),
          validUntil:DateTime.tryParse('${item['valid_until']}'),
          currency:(item['currency'] ?? 'CHF').toString(),
          vatBasisPoints:_id(item['vat_basis_points']),
          vatConfirmed:item['vat_confirmed'] != false,
          depositBasisPoints:_id(item['deposit_basis_points']),
          depositFixedMinor:int.tryParse('${item['deposit_fixed_minor']}'),
          terms:(item['terms'] ?? '').toString(),
      specialInstructions:(item['special_instructions'] ?? '').toString(),
          logoMode:(item['logo_mode'] ?? 'auto').toString(),
          documentLogo:item.containsKey('document_logo') ? (item['document_logo'] ?? '').toString() : null,
          sourceMethod:(item['source_method'] ?? 'manual').toString(),
          payment:item['payment_details'] is Map ? QuotePaymentDetails(
            iban: (item['payment_details']['iban'] ?? '').toString(),
            accountHolder: (item['payment_details']['accountHolder'] ?? '').toString(),
            street: (item['payment_details']['street'] ?? '').toString(),
            buildingNumber: (item['payment_details']['buildingNumber'] ?? '').toString(),
            postalCode: (item['payment_details']['postalCode'] ?? '').toString(),
            city: (item['payment_details']['city'] ?? '').toString(),
            country: (item['payment_details']['country'] ?? 'CH').toString(),
            paymentReference: (item['payment_details']['paymentReference'] ?? '').toString(),
            raastPayload:(item['payment_details']['raastPayload']??'').toString(),
            debtor:item['payment_details']['debtor'] is Map ? Map<String,String>.from(item['payment_details']['debtor'] as Map) : null,
          ) : null,
          approvedLocally:item['status']=='approved' || item['status']=='sent',
          serverStatus:(item['status'] ?? 'draft').toString(),
          items:[
            for (final line in lines)
              if(line is Map<String,dynamic>)
                QuoteReviewWorkItem(
                  id:'${line['id']}',
                  title:(line['title'] ?? '').toString(),
                  description:(line['description'] ?? '').toString(),
                  quantity:line['quantity']?.toString() ?? '',
                  unitPrice:fromMinor(line['unit_price_minor']),
                  photos:line['photos'] is List
                      ? (line['photos'] as List).whereType<String>().toList() : null,
                  dimensions:line['dimensions']?.toString(),
                  otherFields:line['other_fields'] is Map
                      ? (line['other_fields'] as Map)
                          .map((k,v)=>MapEntry('$k','$v')) : null,
                  unresolvedOtherFields:line['unresolved_fields'] is List
                      ? (line['unresolved_fields'] as List)
                          .map((v)=>'$v').toSet() : null,
                ),
          ],
        );
  }

  Future<QuoteReviewDraft> getQuote(int id) async {
    if (id <= 0) {
      throw const SignApiException('Invalid saved quote identity.');
    }
    final company = _company();
    final response = _data(await _api.get(
      '/api/v1/quotes/$id', companyScoped: true,
    ));
    _check(company);
    final raw = response['quote'];
    if (raw is! Map<String,dynamic> || _id(raw['id']) != id) {
      throw const SignApiException('Saved quote details are invalid.');
    }
    return _readServerQuote(raw, company);
  }

  Future<List<QuoteReviewDraft>> listQuotes({String? jobId}) async {
    final company=_company();
    final records=<QuoteReviewDraft>[];
    var page=1;
    while(true) {
      final data=_data(await _api.get(
        '/api/v1/quotes',companyScoped:true,
        queryParameters:{
          'page':'$page','per_page':'100',
          if (int.tryParse(jobId ?? '') case final int id when id > 0)
            'job_id':'$id',
        },
      ));
      _check(company);
      final rows=data['quotes'];
      if (rows is! List) {
        throw const SignApiException('Invalid quote list.');
      }
      for (final item in rows) {
        if (item is! Map<String,dynamic>) {
          throw const SignApiException('Invalid quote list item.');
        }
        records.add(_readServerQuote(item, company));
      }
      final pagination=data['pagination'];
      if (pagination is! Map || _id(pagination['last_page']) < page) {
        throw const SignApiException('Invalid quote pagination.');
      }
      if(page == _id(pagination['last_page'])) break;
      if (++page > 10000) {
        throw const SignApiException('Quote pagination limit exceeded.');
      }
    }
    _check(company);
    return List<QuoteReviewDraft>.unmodifiable(records);
  }
}
