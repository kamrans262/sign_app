import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:sign2digital/core/services/active_company_session.dart';
import 'package:sign2digital/core/services/sign_api_client.dart';
import 'package:sign2digital/features/quotes/data/remote_signature_request_repository.dart';
import 'package:sign2digital/features/quotes/domain/quote_document_tracking.dart';
import 'package:sign2digital/features/quotes/domain/quote_review_models.dart';
import 'package:sign2digital/features/quotes/domain/quote_signature_draft.dart';

QuoteReviewDraft approvedSource() {
  final quote = QuoteReviewDraft(
    id:'local-quote',clientId:'7',jobId:'9',
    clientName:'Signer Customer',clientEmail:'signer@example.test',
    date:DateTime.utc(2026,11,4),terms:'Approved terms',
    items:[QuoteReviewWorkItem(
      id:'line',title:'Repair',description:'Work',quantity:'1',unitPrice:'120.00',
    )],
  );
  quote.serverId=22;
  quote.serverRevision=2;
  quote.approvedLocally=true;
  return quote;
}

Map<String,dynamic> requestRecord({String status='ready'}) => {
  'id':101,
  'request_id':'99999999-aaaa-4444-bbbb-aaaaaaaaaaaa',
  'quote_id':22,
  'status':status,
  'expires_at':'2031-01-01T00:00:00Z',
};

SignApiClient client(http.Client httpClient) => SignApiClient(
  baseUrl:Uri.parse('https://example.test'),
  httpClient:httpClient,
  activeCompanyId:()=>ActiveCompanySession.companyId,
  tokenProvider:() async=>'verified-user-token',
);

void main() {
  setUp(()=>ActiveCompanySession.set(5));
  tearDown(ActiveCompanySession.clear);

  test('email success needs a recorded send or retry, not a ready or viewed link', () {
    RemoteSigningRequest request(String status, List<QuoteDocumentEventType> types) =>
        RemoteSigningRequest(id: 101, status: status, tracking: QuoteDocumentTracking(
          quoteId: 'local-quote', requestId: 'server-request',
          events: [for (final type in types) QuoteDocumentEvent(
            id: type.name, type: type, occurredAt: DateTime.utc(2026, 12, 7))],
        ));
    expect(request('ready', [QuoteDocumentEventType.businessSigned]).emailConfirmed, isFalse);
    expect(request('viewed', [QuoteDocumentEventType.documentViewed]).emailConfirmed, isFalse);
    expect(request('sent', []).emailConfirmed, isFalse);
    expect(request('sent', [QuoteDocumentEventType.documentSent]).emailConfirmed, isTrue);
    expect(request('sent', [QuoteDocumentEventType.reminderSent]).emailConfirmed, isTrue);
  });

  test('create signing link uses authenticated tenant and only server events',
      () async {
    final calls=<String>[];
    final api=client(MockClient((request) async {
      calls.add(request.method + ' ' + request.url.path);
      expect(request.headers['Authorization'],'Bearer verified-user-token');
      expect(request.headers['X-Company-Id'],'5');
      if(request.method=='POST' && request.url.path.endsWith('/signature-requests')) {
        final body=jsonDecode(request.body) as Map<String,dynamic>;
        expect(body['delivery'],'link');
        expect(body['signer_name'],'Signer Customer');
        expect(body['signer_email'],'signer@example.test');
        return http.Response(jsonEncode({'data':{
          'request':requestRecord(),
          'secure_link':'https://example.test/sign/opaque-token',
          'delivered':false,
        }}),201);
      }
      if(request.method=='GET' && request.url.path.endsWith('/101')) {
        return http.Response(jsonEncode({'data':{
          'request':requestRecord(),
          'events':[{
            'id':'300','type':'signatureRequested',
            'occurredAt':'2026-11-04T00:00:00Z',
          }],
        }}),200);
      }
      throw StateError('Unexpected endpoint');
    }));
    final result=await RemoteSignatureRequestRepository(api:api).create(
      approvedSource(), signerName:'Signer Customer',
      signerEmail:'signer@example.test',delivery:'link',
    );
    expect(result.id,101);
    expect(result.tracking.requestId,
      '99999999-aaaa-4444-bbbb-aaaaaaaaaaaa');
    expect(result.tracking.secureUrl.toString(),
      'https://example.test/sign/opaque-token');
    expect(result.tracking.events.single.type,
      QuoteDocumentEventType.signatureRequested);
    expect(result.tracking.sent,isFalse);
    expect(result.tracking.viewed,isFalse);
    expect(calls,[
      'POST /api/v1/quotes/22/signature-requests',
      'GET /api/v1/signature-requests/101',
    ]);
  });

  test('issuer signing uses server-provided authorization and preserves email contents',
      () async {
    final calls = <String>[];
    const ref = '12345678-aaaa-4444-bbbb-aaaaaaaaaaaa';
    final api = client(MockClient((request) async {
      calls.add(request.method + ' ' + request.url.path);
      if (request.method == 'GET' &&
          request.url.path.endsWith('/business-signature-context')) {
        return http.Response(jsonEncode({'data':{'context':{
          'quote_id':'22', 'document_id':ref, 'request_id':ref,
          'signer_id':ref, 'document_version':'2:verified-sha',
          'consent_reference':'consent', 'authorization':'opaque-server-ticket',
        }}}),200);
      }
      if (request.method == 'POST' &&
          request.url.path.endsWith('/signature-requests')) {
        final body = jsonDecode(request.body) as Map<String,dynamic>;
        expect(body['business_authorization'],'opaque-server-ticket');
        expect(body['business_signature_png_base64'],base64Encode([1,2,3]));
        expect(body['business_signature_method'],'draw');
        expect(body['business_consent_accepted'],isTrue);
        expect(body['message'],'Please sign this quote');
        expect(body['attach_pdf'],isTrue);
        return http.Response(jsonEncode({'data':{
          'request':requestRecord(status:'sent'),
          'secure_link':null,'delivered':true,
        }}),201);
      }
      if (request.method == 'GET' && request.url.path.endsWith('/101')) {
        return http.Response(jsonEncode({'data':{
          'request':requestRecord(status:'sent'),
          'events':[{
            'id':'1','type':'documentSent',
            'occurredAt':'2026-11-04T00:00:00Z',
          }],
        }}),200);
      }
      throw StateError('Unexpected request: ${request.url}');
    }));
    final service = RemoteSignatureRequestRepository(api:api);
    final ctx = await service.prepareBusiness(approvedSource());
    final signature = QuoteSignatureDraft(
      quoteId:ctx.quoteId, documentId:ctx.documentId,
      requestId:ctx.requestId, signerId:ctx.signerId,
      documentVersion:ctx.documentVersion,
      consentReference:ctx.consentReference,
      method:QuoteSignatureMethod.draw,
      pngBytes:Uint8List.fromList([1,2,3]),
      capturedAt:DateTime.utc(2026,11,12),
      consentAccepted:true,
    );
    final result = await service.create(
      approvedSource(),
      signerName:'Signer Customer', signerEmail:'signer@example.test',
      delivery:'email', message:'Please sign this quote', attachPdf:true,
      businessContext:ctx, businessSignature:signature,
    );
    expect(result.status,'sent');
    expect(result.tracking.sent,isTrue);
    expect(result.emailConfirmed,isTrue);
    expect(calls,[
      'GET /api/v1/quotes/22/business-signature-context',
      'POST /api/v1/quotes/22/signature-requests',
      'GET /api/v1/signature-requests/101',
    ]);
  });

  test('issuer submission recovers matching persisted ink when email returns 502', () async {
    final bytes = Uint8List.fromList([1,2,3]);
    final context = BusinessSignatureContext(
      quoteId:'22', documentId:'doc', signerId:'owner',
      requestId:requestRecord()['request_id'] as String,
      documentVersion:'2:verified-sha', consentReference:'consent',
      authorization:'opaque-server-ticket',
    );
    final signature = QuoteSignatureDraft(
      quoteId:context.quoteId, documentId:context.documentId,
      requestId:context.requestId, signerId:context.signerId,
      documentVersion:context.documentVersion,
      consentReference:context.consentReference, method:QuoteSignatureMethod.draw,
      pngBytes:bytes, capturedAt:DateTime.utc(2026,11,12),
      consentAccepted:true,
    );
    for (final matching in [true, false]) {
      var posts = 0;
      final record = {...requestRecord(),
        'business_signer_name':'Verified Owner',
        'business_signed_at':'2026-11-15T09:45:00Z',
        'business_signature_sha256':matching ? sha256.convert(bytes).toString() : 'a'*64,
        'approved_revision':2,
      };
      final api = client(MockClient((request) async {
        if (request.method == 'POST') {
          posts++;
          return http.Response(jsonEncode({'message':'Request created, but email was not delivered.'}),502);
        }
        if (request.url.path.endsWith('/signature-requests')) {
          return http.Response(jsonEncode({'data':{'requests':[record]}}),200);
        }
        return http.Response(jsonEncode({'data':{'request':record,'events':[
          {'id':'1','type':'signatureRequested','occurredAt':'2026-11-15T09:45:00Z'},
        ]}}),200);
      }));
      final result = RemoteSignatureRequestRepository(api:api).create(
        approvedSource(), signerName:'Signer Customer',
        signerEmail:'signer@example.test',delivery:'email',
        businessContext:context,businessSignature:signature,
      );
      if (matching) {
        final recovered = await result;
        expect(recovered.hasVerifiedBusinessSignature,isTrue);
        expect(recovered.tracking.sent,isFalse);
      } else {
        await expectLater(result,throwsA(isA<SignApiException>()));
      }
      expect(posts,1);
    }
  });

  test('business preview accepts only persisted checksum-verified ink',
      () async {
    final png = Uint8List.fromList(
        [137,80,78,71,13,10,26,10,1,2,3,4,5,6]);
    final checksum = sha256.convert(png).toString();
    final api = client(MockClient((request) async {
      expect(request.headers['X-Company-Id'], '5');
      if (request.url.path.endsWith('/101/business-signature')) {
        return http.Response.bytes(png,200,
            headers:{'content-type':'image/png'});
      }
      if (request.url.path.endsWith('/101')) {
        return http.Response(jsonEncode({'data':{
          'request':{
            ...requestRecord(status:'sent'),
            'business_signer_name':'Verified Owner',
            'business_signed_at':'2026-11-15T09:45:00Z',
            'business_signature_sha256':checksum,
            'approved_revision':2,
          },
          'events':[],
        }}),200);
      }
      throw StateError('Unexpected endpoint');
    }));
    final signatures = RemoteSignatureRequestRepository(api:api);
    final quote = approvedSource();
    final request = await signatures.show(quote,101);
    expect(request.hasVerifiedBusinessSignature,isTrue);
    final evidence = await signatures.verifiedBusinessSignature(quote,
        signingRequest:request);
    expect(evidence?.signerName,'Verified Owner');
    expect(evidence?.pngBytes,png);
    expect(evidence!.signedAt.toUtc(),DateTime.utc(2026,11,15,9,45));
  });

  test('business signature preview rejects corrupted evidence',() async {
    final png=Uint8List.fromList([137,80,78,71,13,10,26,10,0,0,0]);
    final api=client(MockClient((request) async {
      if (request.url.path.endsWith('/101/business-signature')) {
        return http.Response.bytes(png,200,
            headers:{'content-type':'image/png'});
      }
      throw StateError('Unexpected endpoint');
    }));
    final request=RemoteSigningRequest(
      id:101,status:'sent',
      tracking:QuoteDocumentTracking(quoteId:approvedSource().id),
      approvedRevision:2,
      businessSignerName:'Verified Owner',
      businessSignedAt:DateTime.utc(2026,11,15,9,45),
      businessSignatureSha256:'a'*64,
    );
    await expectLater(
      RemoteSignatureRequestRepository(api:api).verifiedBusinessSignature(
        approvedSource(),signingRequest:request),
      throwsA(isA<SignApiException>()),
    );
  });

  test('company response isolation prevents accepting a foreign quote',() async {
    final api=client(MockClient((request) async =>
      http.Response(jsonEncode({'data':{
        'request':{...requestRecord(),'quote_id':999},'events':[],
      }}),200)));
    await expectLater(
      RemoteSignatureRequestRepository(api:api).show(approvedSource(),101),
      throwsA(isA<SignApiException>()),
    );
  });

  test('new signature requests require real approved server quote',() async {
    final invalid=approvedSource()..approvedLocally=false;
    final api=client(MockClient((_) async =>
      throw StateError('Must not make network requests')));
    await expectLater(
      RemoteSignatureRequestRepository(api:api).create(
        invalid,signerName:'Customer',
        signerEmail:'signer@example.test',delivery:'link',
      ),throwsA(isA<SignApiException>()),
    );
  });

  test('latest reads server events and never fabricates delivery',() async {
    final api=client(MockClient((request) async {
      if(request.url.path.endsWith('/signature-requests')) {
        return http.Response(jsonEncode({'data':{
          'requests':[requestRecord(status:'viewed')],'total':1,
        }}),200);
      }
      if(request.url.path.endsWith('/101')) {
        return http.Response(jsonEncode({'data':{
          'request':requestRecord(status:'viewed'),
          'events':[
            {'id':'300','type':'signatureRequested',
             'occurredAt':'2026-11-04T07:30:00Z'},
            {'id':'301','type':'documentViewed',
             'occurredAt':'2026-11-04T08:00:00Z'},
          ],
        }}),200);
      }
      throw StateError('Unexpected endpoint');
    }));
    final result=await RemoteSignatureRequestRepository(api:api).latest(
      approvedSource());
    expect(result?.tracking.viewed,isTrue);
    expect(result?.tracking.sent,isFalse);
    expect(result?.tracking.requestIsActive,isTrue);
    expect(result?.tracking.secureUrl,isNull);
  });
}
