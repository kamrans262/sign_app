import '../../../core/utils/sign2digital_server_timestamp.dart';
import 'dart:typed_data';
import 'dart:convert';
import 'package:crypto/crypto.dart';

import '../../../core/services/active_company_session.dart';
import '../../../core/services/sign_api_client.dart';
import '../../auth/data/mobile_auth_repository.dart';
import '../../jobs/data/local_job_photo_source.dart';
import '../../jobs/data/remote_job_repository.dart';
import '../../jobs/domain/job_model.dart';
import '../../quotes/domain/quote_review_models.dart';
import '../domain/invoice_record.dart';

/// M17: server-led invoice records, never demo data for authenticated users.
class RemoteInvoiceRepository extends InvoiceRepository {
  RemoteInvoiceRepository({SignApiClient? api})
      : _api=api??MobileAuthRepository.shared.api;
  static final shared=RemoteInvoiceRepository();
  final SignApiClient _api;
  final Map<String,String> _deliveryAttemptKeys = {};

  int _company(){
    final c=ActiveCompanySession.companyId;
    if(c==null||c<1)throw const SignApiException('Select a company first.');
    return c;
  }
  void _check(int c){
    if(ActiveCompanySession.companyId!=c){
      throw const SignApiException('Company changed during invoice request.');
    }
  }
  static Map<String,dynamic> _map(Object? raw){
    if(raw is! Map)throw const SignApiException('Invalid invoice response.');
    return Map<String,dynamic>.from(raw);
  }
  static Map<String,dynamic> _data(Map<String,dynamic> raw)=>_map(raw['data']);
  static int _int(Object? raw)=>raw is int?raw:int.tryParse('$raw')??0;
  // A persisted Laravel datetime is a UTC instant, not a calendar date.
  static DateTime _timestamp(Object? raw) {
    final value = Sign2DigitalServerTimestamp.tryParse(raw);
    if (value == null) {
      throw const SignApiException('Invalid server timestamp.');
    }
    return value;
  }

  static DateTime _date(Object? raw){
    final d=DateTime.tryParse('$raw');
    if(d==null)throw const SignApiException('Invalid invoice date.');
    return d;
  }
  static int _id(String s){
    final match=RegExp(r'^invoice-([1-9]\d*)$').firstMatch(s);
    if(match==null)throw const SignApiException('Invalid invoice ID.');
    return int.parse(match.group(1)!);
  }
  static int? _fileId(String s){
    final match=RegExp(r'^invoice-attachment-([1-9]\d*)$').firstMatch(s);
    return match==null?null:int.parse(match.group(1)!);
  }
  InvoiceRecord _record(Object? raw,int company,{
    List<InvoiceLineItem> items=const [],
    List<InvoicePaymentRecord> payments=const [],
    List<InvoiceHistoryEvent> history=const [],
    List<LocalJobPhotoSelection> photos=const [],
    Uint8List? customerSignaturePng,
  }){
    final row=_map(raw);
    final id=_int(row['id']);
    final job=row['job_id']==null?null:_int(row['job_id']);
    final sourceQuote=row['quote_id']==null?null:_int(row['quote_id']);
    final client=_int(row['client_id']);
    final total=_int(row['total_minor']),version=_int(row['lock_version']);
    final status=switch(row['status']){
      'draft'=>InvoiceStatus.draft,
      'approved'=>InvoiceStatus.pending,
      'pending'=>InvoiceStatus.pending,
      'sent'=>InvoiceStatus.sent,
      'partially_paid'=>InvoiceStatus.partiallyPaid,
      'paid'=>InvoiceStatus.paid,
      'overdue'=>InvoiceStatus.overdue,
      'void'=>InvoiceStatus.voided,
      _=>throw const SignApiException('Invalid invoice lifecycle.'),
    };
    if(id<1||(job!=null&&job<1)||(job==null&&(sourceQuote==null||sourceQuote<1)&&client<1)||total<1||version<1||
        row['currency']!='CHF'||_int(row['company_id'])!=company){
      throw const SignApiException('Invalid or cross-company invoice.');
    }
    return InvoiceRecord(
      id:'invoice-$id',number:(row['number']??'').toString(),
      project:(row['job']??'').toString(),jobId:job?.toString(),
      clientId:row['client_id']?.toString(),
      clientName:(row['client_name']??'').toString(),
      amount:total/100.0,date:_date(row['invoice_date']),
      dueDate:_date(row['due_date']),
      status:status,demoOnly:false,
      currency:'CHF',iban:(row['iban']??'').toString(),
      notes:(row['notes']??'').toString(),
      terms:(row['terms']??'').toString(),
      specialInstructions:(row['special_instructions']??'').toString(),
      logoMode:(row['logo_mode']??'auto').toString(),
      documentLogo:row.containsKey('document_logo') ? (row['document_logo']??'').toString() : null,
      vatBasisPoints:_int(row['vat_basis_points']),
      depositPaidMinor:_int(row['deposit_paid_minor']),
      billingAddress:(row['billing_address']??'').toString(),
      clientEmail:(row['client_email']??'').toString(),
      clientPhone:(row['client_phone']??'').toString(),
      lockVersion:version,invoiceType:(row['type']??'final').toString(),
      lifecycleStatus:(row['lifecycle_status']??'draft').toString(),
      sourceQuoteId:sourceQuote,
      customerSignedAt:Sign2DigitalServerTimestamp.tryParse(row['customer_signed_at']),
      customerSignaturePng:customerSignaturePng,
      customerSignatureRequired:row['customer_signature_required']!=false,
      sourceAddendaIds:[
        if(row['source_addenda_ids'] is List)
          for(final raw in row['source_addenda_ids'] as List)_int(raw),
      ],
      sentAt:Sign2DigitalServerTimestamp.tryParse(row['sent_at']),
      createdAt:Sign2DigitalServerTimestamp.tryParse(row['created_at']),
      updatedAt:Sign2DigitalServerTimestamp.tryParse(row['updated_at']),
      createdBy:row['created_by_name']?.toString(),
      items:items,payments:payments,history:history,photos:photos,
      payment:row['payment_details'] is Map ? QuotePaymentDetails(
        iban:(row['payment_details']['iban']??'').toString(),
        accountHolder:(row['payment_details']['accountHolder']??'').toString(),
        street:(row['payment_details']['street']??'').toString(),
        buildingNumber:(row['payment_details']['buildingNumber']??'').toString(),
        postalCode:(row['payment_details']['postalCode']??'').toString(),
        city:(row['payment_details']['city']??'').toString(),
        country:(row['payment_details']['country']??'CH').toString(),
        paymentReference:(row['payment_details']['paymentReference']??'').toString(),
        debtor:row['payment_details']['debtor'] is Map ? Map<String,String>.from(row['payment_details']['debtor'] as Map) : null,
      ) : null,
    );
  }


  /// Server-issued PDF is the only official version for authenticated invoices.
  Future<Map<String,dynamic>> _ensureIssued(String identifier) async {
    final company=_company(),id=_id(identifier);
    var data=_data(await _api.get('/api/v1/invoices/$id/document',
      companyScoped:true,queryParameters:{'allow_unissued':'1'}));
    _check(company);
    if(data.containsKey('document') && data['document']==null){
      data=_data(await _api.post('/api/v1/invoices/$id/issue',
        companyScoped:true,data:{
          'confirm':true, 'business_signature_only':true,
        }));
    }
    _check(company);
    final document=_map(data['document']);
    final hash=(document['sha256']??'').toString();
    if(_int(document['invoice_id'])!=id ||
        _int(document['revision'])<1 ||
        _int(document['byte_size'])<12 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash)){
      throw const SignApiException('Invalid issued invoice PDF metadata.');
    }
    return document;
  }

  Future<Uint8List> issuedPdf(String identifier) async {
    final company=_company(),id=_id(identifier);
    final document=await _ensureIssued(identifier);
    final bytes=await _api.getPrivateAttachment(
      '/api/v1/invoices/$id/pdf',mimeType:'application/pdf',
      maxBytes:5*1024*1024);
    _check(company);
    if(bytes.length!=_int(document['byte_size']) ||
        sha256.convert(bytes).toString()!=document['sha256']){
      throw const SignApiException('Issued invoice PDF SHA-256 mismatch.');
    }
    return bytes;
  }

  Future<String> customerLink(String identifier) async {
    final company=_company(),id=_id(identifier);
    await _ensureIssued(identifier);
    final data=_data(await _api.post(
      '/api/v1/invoices/$id/customer-link',companyScoped:true));
    _check(company);
    final url=(data['secure_link']??'').toString();
    final parsed=Uri.tryParse(url);
    if(parsed==null||parsed.scheme!='https'||
        !RegExp(r'^/invoice-view/[a-f0-9]{64}$').hasMatch(parsed.path)||
        data['delivered']!=false){
      throw const SignApiException('Invalid secure invoice link.');
    }
    return url;
  }

  Future<String> invoiceEmailPreview(String identifier) async {
    final company=_company(), id=_id(identifier);
    final data=_data(await _api.get('/api/v1/invoices/$id/email-preview', companyScoped:true));
    _check(company);
    final message=data['message'];
    if (message is! String || message.trim().isEmpty) {
      throw const SignApiException('Invalid invoice email preview.');
    }
    return message;
  }

  Future<Uint8List> previewPdf(InvoiceRecord invoice) async {
    if(invoice.lifecycleStatus!='draft')return issuedPdf(invoice.id);
    final company=_company(),id=_id(invoice.id);
    final bytes=await _api.getPdf('/api/v1/invoices/$id/review-pdf',
      companyScoped:true,queryParameters:{'business_signature_only':'1'});
    _check(company);
    return bytes;
  }

  Future<InvoiceRecord> applyQrBilling(InvoiceRecord invoice) async {
    final company=_company(),id=_id(invoice.id);
    await _api.post('/api/v1/invoices/$id/apply-qr-billing',companyScoped:true,
      data:{'lock_version':invoice.lockVersion});
    _check(company);
    return invoiceDetail(invoice.id,includeAttachments:false);
  }

  Future<void> sendBill(String identifier,{required String recipientEmail}) async {
    final company=_company(),id=_id(identifier);
    final email=recipientEmail.trim();
    if(!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)){
      throw const SignApiException('Add a customer email address before sending the bill.');
    }
    final document=await _ensureIssued(identifier);
    _check(company);
    final scope=sha256.convert(utf8.encode(jsonEncode([
      company,id,document['revision'],email,'bill',
    ]))).toString();
    final key=_deliveryAttemptKeys.putIfAbsent(scope,
        ()=>'invoice-bill-$id-${DateTime.now().microsecondsSinceEpoch}');
    final data=_data(await _api.post('/api/v1/invoices/$id/send-bill',
      companyScoped:true,data:{'recipient_email':email,'request_key':key}));
    _check(company);
    if(data['delivered']!=true || data['bill_attached']!=true){
      throw const SignApiException('QR-bill email delivery was not confirmed.');
    }
    _deliveryAttemptKeys.remove(scope);
  }

  Future<void> sendIssuedInvoice(String identifier,{
    required String recipientEmail,String mode='pdf', String? message,
  }) async {
    final company=_company(),id=_id(identifier);
    final email=recipientEmail.trim();
    if(!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)||
        !const ['pdf','link'].contains(mode)){
      throw const SignApiException('Enter a valid invoice recipient.');
    }
    // Sending uses the server's verified PDF, not the device download limit.
    final document=await _ensureIssued(identifier);
    // Retry the same delivery attempt after a network error or rate limit.
    // An explicit later resend after confirmed success gets a new key.
    final attemptScope=sha256.convert(utf8.encode(jsonEncode([
      company,id,document['revision'],email,mode,message,
    ]))).toString();
    final key=_deliveryAttemptKeys.putIfAbsent(attemptScope,
      ()=>'invoice-send-$id-${DateTime.now().microsecondsSinceEpoch}');
    final data=_data(await _api.post('/api/v1/invoices/$id/send',
      companyScoped:true,data:{
        'recipient_email':email,'mode':mode,'request_key':key,
        if (message != null) 'message':message,
      }));
    _check(company);
    if(data['delivered']!=true ||
        data['pdf_attached']!=(mode=='pdf') ||
        data['pdf_sha256']!=document['sha256']){
      throw const SignApiException('Invoice delivery could not be confirmed.');
    }
    _deliveryAttemptKeys.remove(attemptScope);
  }

  @override
  Future<List<InvoiceRecord>> listInvoices() async {
    final company=_company(),out=<InvoiceRecord>[];
    var page=1;
    while(true){
      final data=_data(await _api.get('/api/v1/invoices',
        companyScoped:true,
        queryParameters:{'page':'$page','per_page':'100'}));
      _check(company);
      if(data['records'] is! List){
        throw const SignApiException('Invalid invoice listing.');
      }
      out.addAll((data['records'] as List).map((r)=>_record(r,company)));
      final last=_int(data['last_page']);
      if(last<1||last>100||page>last){
        throw const SignApiException('Invalid invoice pagination.');
      }
      if(page==last)break;
      page++;
    }
    return out;
  }

  Future<List<JobModel>> jobs() async {
    final company=_company();
    final rows=await RemoteJobRepository.shared.listJobs();
    _check(company);
    return rows.where((x)=>x.category!=JobCategory.archived).toList();
  }

  Future<Map<String,dynamic>> sources(int job) async {
    final company=_company();
    final data=_data(await _api.get('/api/v1/jobs/$job/invoice-sources',
      companyScoped:true));
    _check(company);
    if(_int(data['job_id'])!=job||data['currency']!='CHF'||
        data['quotes'] is! List||data['addenda'] is! List||
        data['completed_work'] is! List){
      throw const SignApiException('Invalid approved invoice sources.');
    }
    return data;
  }

  Future<Map<String,dynamic>> _availability(int job) async {
    final company=_company();
    final data=_data(await _api.get(
      '/api/v1/jobs/$job/invoice-deposits',companyScoped:true));
    _check(company);
    if(_int(data['job_id'])!=job||data['currency']!='CHF'||
        data['allocation_policy']!='whole_deposits_once'||
        _int(data['available_minor'])<0){
      throw const SignApiException('Invalid deposit credit summary.');
    }
    return data;
  }

  Future<int> availableDeposits(int job) async =>
      _int((await _availability(job))['available_minor']);

  /// Mirrors the server's whole-deposit, oldest-first allocation policy.
  /// Total available is not the same as credit that fits an invoice.
  Future<List<int>> availableDepositCandidates(int job) async {
    final data=await _availability(job);
    final raw=data['deposit_candidates'];
    if(raw is! List){
      throw const SignApiException('Missing deposit allocation candidates.');
    }
    final ids=<int>{},amounts=<int>[];
    var total=0;
    for(final item in raw){
      final row=_map(item);
      final id=_int(row['id']),amount=_int(row['amount_minor']);
      if(id<1||amount<1||!ids.add(id)){
        throw const SignApiException('Invalid invoice deposit allocation.');
      }
      amounts.add(amount);
      total+=amount;
    }
    if(total!=_int(data['available_minor'])){
      throw const SignApiException('Deposit allocation summary mismatch.');
    }
    return amounts;
  }

  @override
  // ignore: avoid_renaming_method_parameters
  Future<InvoiceRecord> invoiceDetail(String identifier, {bool includeAttachments = true}) async {
    final company=_company(),id=_id(identifier);
    final data=_data(await _api.get('/api/v1/invoices/$id',
      companyScoped:true));
    _check(company);
    if(data['items'] is! List||data['payments'] is! List||
        data['history'] is! List||data['attachments'] is! List){
      throw const SignApiException('Incomplete invoice detail response.');
    }
    final items=<InvoiceLineItem>[
      for(final raw in data['items'] as List)
        InvoiceLineItem(
          description:(_map(raw)['description']??'').toString(),
          quantity:_int(_map(raw)['quantity']),
          unitPriceMinor:_int(_map(raw)['unit_price_minor']),
        ),
    ];
    final payments=<InvoicePaymentRecord>[
      for(final raw in data['payments'] as List)
        InvoicePaymentRecord(
          id:_map(raw)['id'].toString(),
          amountMinor:_int(_map(raw)['amount_minor']),
          paidAt:_date(_map(raw)['paid_at']),
          method:(_map(raw)['method']??'').toString(),
          referenceNumber:_map(raw)['reference_number']?.toString(),
          status:(_map(raw)['status']??'').toString(),
        ),
    ];
    final history=<InvoiceHistoryEvent>[
      for(final raw in data['history'] as List)
        InvoiceHistoryEvent(
          id:_map(raw)['id'].toString(),
          title:(_map(raw)['type']??'').toString().replaceAll('_',' '),
          occurredAt:_timestamp(_map(raw)['created_at']),
          description:_map(raw)['actor_user_id']==null?null:
            'User #${_map(raw)['actor_user_id']}',
        ),
    ];
    final files=<LocalJobPhotoSelection>[];
    for(final raw in includeAttachments ? data['attachments'] as List : const []){
      final row=_map(raw),id=_int(_map(raw)['id']);
      final mime=(row['mime_type']??'').toString();
      if(id<1||!const ['image/png','image/jpeg','application/pdf'].contains(mime)){
        throw const SignApiException('Invalid invoice attachment type.');
      }
      final bytes=await _api.getPrivateAttachment(
        '/api/v1/invoices/${_id(identifier)}/attachments/$id',
        mimeType:mime,maxBytes:10*1024*1024);
      _check(company);
      if(bytes.length!=_int(row['byte_size'])||
          sha256.convert(bytes).toString()!=row['sha256']){
        throw const SignApiException('Invoice SHA-256 fingerprint mismatch.');
      }
      files.add(LocalJobPhotoSelection(
        name:(row['name']??'attachment').toString(),
        bytes:bytes,sourceKey:'invoice-attachment-$id',
      ));
    }
    final row=_map(data['invoice']);
    Uint8List? ink;
    if(data['customer_signature'] is Map){
      final evidence=_map(data['customer_signature']);
      ink=base64Decode((evidence['png_base64']??'').toString());
      if(ink.isEmpty || sha256.convert(ink).toString()!=evidence['sha256'] ||
          Sign2DigitalServerTimestamp.tryParse(evidence['signed_at']) !=
          Sign2DigitalServerTimestamp.tryParse(row['customer_signed_at'])){
        throw const SignApiException('Customer signature integrity failed.');
      }
    }
    return _record(row,company,
      items:items,payments:payments,history:history,photos:files,customerSignaturePng:ink);
  }

  static Map<String,dynamic> _fields(InvoiceRecord draft){
    final job=int.tryParse(draft.jobId??'');
    final client=int.tryParse(draft.clientId??'');
    if((job==null && ((draft.sourceQuoteId==null || draft.sourceQuoteId!<1) && (client==null||client<1) || draft.invoiceType!='final'))||
        (job!=null&&job<1)||draft.items.isEmpty||
        draft.dueDate==null||draft.totalMinor==null||draft.totalMinor!<=0||
        !const ['final','deposit'].contains(draft.invoiceType)){
      throw const SignApiException('Select a saved job and actual invoice items.');
    }
    final items=<Map<String,dynamic>>[];
    for(final item in draft.items){
      if(!item.valid||item.unitPriceMinor==null){
        throw const SignApiException('Price every invoice item.');
      }
      items.add({
        'description':item.description.trim(),'quantity':item.quantity,
        'unit_price_minor':item.unitPriceMinor,
      });
    }
    String day(DateTime d)=>[
      d.year.toString().padLeft(4,'0'),d.month.toString().padLeft(2,'0'),
      d.day.toString().padLeft(2,'0'),
    ].join('-');
    final result=<String,dynamic>{
      'job_id':job,'quote_id':draft.sourceQuoteId,
      if(client!=null && client>0) 'client_id':client,
      'addenda_ids':draft.sourceAddendaIds,
      'invoice_type':draft.invoiceType,
      if (draft.id.startsWith('invoice-'))
        'invoice_number':draft.number.trim(),
      'invoice_date':day(draft.date),'due_date':day(draft.dueDate!),
      'vat_basis_points':draft.vatBasisPoints,
      'iban':draft.iban.trim(),'notes':draft.notes.trim(),
      'terms':draft.terms.trim(),'special_instructions':draft.specialInstructions.trim(),'items':items,
      'logo_mode':draft.logoMode,
      if(draft.logoMode == 'custom') 'document_logo':draft.documentLogo,
      'allocate_deposits':job!=null && draft.invoiceType=='final',
      if(draft.id.startsWith('invoice-'))'lock_version':draft.lockVersion,
    };
    if(RegExp(r'^[A-Za-z0-9._-]{8,100}$').hasMatch(draft.id)&&
        !draft.id.startsWith('invoice-')){
      result['request_key']=draft.id;
    }
    return result;
  }

  Future<InvoiceRecord> linkJob(String identifier, String jobId) async {
    final company = _company(), id = _id(identifier);
    final job = int.tryParse(jobId);
    if (job == null || job < 1) throw const SignApiException('Invalid job.');
    await _api.request('PATCH','/api/v1/invoices/$id/job',
      companyScoped:true,data:{'job_id':job});
    _check(company);
    final record = await invoiceDetail(identifier);
    _check(company);
    if (record.jobId != jobId) throw const SignApiException('Job link was not confirmed.');
    return record;
  }

  /// Create and return the server-assigned invoice number immediately.
  Future<InvoiceRecord> createInvoice(InvoiceRecord invoice, {bool copyQuotePhotos = false}) async {
    final company=_company();
    final response=_data(await _api.post('/api/v1/invoices',
      companyScoped:true,data:{..._fields(invoice), if(copyQuotePhotos) 'copy_quote_photos':true}));
    _check(company);
    final saved=_record(response['invoice'],company);
    // Legacy invoice records may still have their historical numbering.
    // Only require a real nonempty number from the authoritative server.
    if (invoice.logoMode != 'auto' && (saved.logoMode != invoice.logoMode ||
        (invoice.logoMode == 'custom' && saved.documentLogo != invoice.documentLogo))) {
      throw const SignApiException('Document logo was not confirmed.');
    }
    if (saved.specialInstructions != invoice.specialInstructions.trim()) {
      throw const SignApiException('Special instructions were not confirmed.');
    }
    if(saved.status!=InvoiceStatus.draft || saved.number.trim().isEmpty){
      throw const SignApiException('Invoice numbering was not confirmed.');
    }
    return saved;
  }

  @override
  Future<void> saveDraft(InvoiceRecord invoice) async {
    await createInvoice(invoice);
  }

  @override
  // ignore: avoid_renaming_method_parameters
  Future<InvoiceRecord> updateInvoice(InvoiceRecord invoice) async {
    final company=_company(),id=_id(invoice.id);
    if(invoice.lifecycleStatus!='draft'||invoice.status!=InvoiceStatus.draft){
      throw const SignApiException('Approved invoices cannot be edited.');
    }
    final data=_data(await _api.request('PATCH','/api/v1/invoices/$id',
      companyScoped:true,data:_fields(invoice)));
    _check(company);
    final saved = _record(data['invoice'],company);
    if (invoice.logoMode != 'auto' && (saved.logoMode != invoice.logoMode ||
        (invoice.logoMode == 'custom' && saved.documentLogo != invoice.documentLogo))) {
      throw const SignApiException('Document logo was not confirmed.');
    }
    if (saved.specialInstructions != invoice.specialInstructions.trim()) {
      throw const SignApiException('Special instructions were not confirmed.');
    }
    if(saved.id!=invoice.id){
      throw const SignApiException('Invoice ID changed.');
    }
    return invoiceDetail(invoice.id);
  }

  @override
  // ignore: avoid_renaming_method_parameters
  Future<InvoiceRecord> approveInvoice(String identifier) async {
    final company=_company(),before=await invoiceDetail(identifier, includeAttachments:false);
    _check(company);
    if(before.lifecycleStatus=='approved' || before.lifecycleStatus=='sent') return before;
    if(before.lifecycleStatus!='draft'){
      throw const SignApiException('Only draft invoices can be approved.');
    }
    final data=_data(await _api.post(
      '/api/v1/invoices/${_id(identifier)}/approve',
      companyScoped:true,data:{
        'confirm':true,'lock_version':before.lockVersion,
      }));
    _check(company);
    if(_record(data['invoice'],company).lifecycleStatus!='approved'){
      throw const SignApiException('Invoice approval not confirmed.');
    }
    return invoiceDetail(identifier, includeAttachments:false);
  }

  @override
  Future<InvoiceRecord> markAsPaid(String identifier) async {
    final company=_company(),before=await invoiceDetail(identifier, includeAttachments:false);
    _check(company);
    if(before.status==InvoiceStatus.paid)return before;
    final due=before.amountDueMinor;
    if(!before.status.canMarkPaid||due==null||due<=0){
      throw const SignApiException('Invoice must be approved first.');
    }
    final now=DateTime.now();
    final response=_data(await _api.post(
      '/api/v1/invoices/${_id(identifier)}/payments',
      companyScoped:true,data:{
        'confirm':true,'amount':(due/100).toStringAsFixed(2),
        'method':'other',
        'payment_date':[
          now.year.toString().padLeft(4,'0'),now.month.toString().padLeft(2,'0'),
          now.day.toString().padLeft(2,'0'),
        ].join('-'),
        'reference_number':'Manual payment confirmed in app',
        'request_key':'invoice-paid-${_id(identifier)}-$due-${before.history.length}',
      }));
    _check(company);
    if(_map(response['invoice'])['status']!='paid'){
      throw const SignApiException('Invoice still has an outstanding balance.');
    }
    return invoiceDetail(identifier);
  }

  /// Append new local photos before approval. Existing quote images stay intact.
  /// The server deduplicates by SHA-256, so partial uploads can be retried safely.
  Future<void> appendPhotos(String identifier, List<LocalJobPhotoSelection> photos) async {
    final company = _company(), id = _id(identifier);
    for (final photo in photos) {
      _valid(photo);
      DeviceJobPhotoSource.validate(photo.name, photo.bytes);
    }
    for (final photo in photos) {
      _check(company);
      await _api.postMultipart('/api/v1/invoices/$id/attachments',
        filename: photo.name, bytes: photo.bytes, companyScoped: true,
        maxBytes: 10 * 1024 * 1024);
      _check(company);
    }
  }

  static void _valid(LocalJobPhotoSelection p){
    if(p.bytes.isEmpty||p.bytes.length>10*1024*1024){
      throw const SignApiException('Invoice attachment exceeds 10 MB.');
    }
  }

  @override
  // ignore: avoid_renaming_method_parameters
  Future<InvoiceRecord> updateAttachments(String identifier,
      List<LocalJobPhotoSelection> photos) async {
    final company=_company(),id=_id(identifier);
    final existing=await invoiceDetail(identifier);
    _check(company);
    if(existing.status!=InvoiceStatus.draft){
      throw const SignApiException('Approved invoice attachments are locked.');
    }
    if(photos.length>20)throw const SignApiException('Maximum 20 attachments.');
    final previous=existing.photos.map((p)=>_fileId(p.sourceKey))
        .whereType<int>().toSet();
    final keep=<int>{};
    for(final photo in photos){
      _valid(photo);
      final key=_fileId(photo.sourceKey);
      if(key!=null){
        if(!previous.contains(key)){
          throw const SignApiException('Attachment belongs to another invoice.');
        }
        keep.add(key);
      }
    }
    for(final photo in photos){
      if(_fileId(photo.sourceKey)==null){
        await _api.postMultipart('/api/v1/invoices/$id/attachments',
          filename:photo.name,bytes:photo.bytes,companyScoped:true,
          maxBytes:10*1024*1024);
      }
      _check(company);
    }
    for(final key in previous.difference(keep)){
      await _api.delete('/api/v1/invoices/$id/attachments/$key',
        companyScoped:true);
      _check(company);
    }
    return invoiceDetail(identifier);
  }
}
