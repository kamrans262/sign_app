import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sign2digital/core/services/active_company_session.dart';
import 'package:sign2digital/core/services/sign_api_client.dart';
import 'package:sign2digital/features/expenses/data/remote_expense_repository.dart';
import 'package:sign2digital/features/expenses/domain/expense_record.dart';
import 'package:sign2digital/features/jobs/data/local_job_photo_source.dart';

Map<String,dynamic> expense({int company=7,int version=1,
  String status='to_review'}) => {
  'id':21,'company_id':company,'job_id':34,'job':'Kitchen',
  'client_name':'Example Client','category':'material',
  'supplier':'Shop','description':'Door bolts','expense_date':'2026-11-05',
  'amount_minor':1234,'currency':'CHF','status':status,
  'tags':['hardware'],'lock_version':version,
  'approved_at':null,'approved_by':null,
  'reimbursement_requested_at':null,
  'updated_at':'2026-11-05T11:00:00Z',
};

void main() {
  setUp(()=>ActiveCompanySession.set(7));
  tearDown(()=>ActiveCompanySession.clear());

  SignApiClient api(Future<http.Response> Function(http.Request) callback) =>
      SignApiClient(
        baseUrl:Uri.parse('https://example.test'),
        tokenProvider:() async=>'m14-test-token',
        activeCompanyId:()=>ActiveCompanySession.companyId,
        httpClient:MockClient(callback),
      );

  test('list is authenticated and amounts are exact CHF cents',() async {
    final client=api((req) async {
      expect(req.headers['Authorization'],'Bearer m14-test-token');
      expect(req.headers['X-Company-Id'],'7');
      expect(req.url.path,'/api/v1/expenses');
      return http.Response(jsonEncode({'data':{
        'records':[expense()],'page':1,'last_page':1,
      }}),200);
    });
    final list=await RemoteExpenseRepository(api:client).listExpenses();
    expect(list.single.demoOnly,false);
    expect(list.single.id,'expense-21');
    expect(list.single.amount,12.34);
    expect(list.single.supplier,'Shop');
    expect(list.single.status,ExpenseStatus.toReview);
    client.dispose();
  });

  test('general expense can be loaded and linked without changing its amount', () async {
    final client=api((req) async {
      if(req.method=='GET') {
        expect(req.url.path,'/api/v1/expenses');
        return http.Response(jsonEncode({'data':{
          'records':[ {...expense(),'job_id':null,'job':'','client_name':''} ],
          'page':1,'last_page':1,
        }}),200);
      }
      expect(req.method,'POST');
      expect(req.url.path,'/api/v1/expenses/21/link-job');
      expect(jsonDecode(req.body), {'job_id':34,'lock_version':1});
      return http.Response(jsonEncode({'data':{'expense':expense(version:2)}}),200);
    });
    final repo=RemoteExpenseRepository(api:client);
    final general=(await repo.listExpenses()).single;
    expect(general.jobId,isNull);
    final linked=await repo.linkJob(general,'34');
    expect(linked.jobId,'34');
    expect(linked.amount,general.amount);
    expect(linked.lockVersion,2);
    client.dispose();
  });

  test('cross company response is rejected on the client',() async {
    final client=api((req) async=>http.Response(jsonEncode({'data':{
      'records':[expense(company:8)],'page':1,'last_page':1,
    }}),200));
    await expectLater(RemoteExpenseRepository(api:client).listExpenses(),
        throwsA(isA<SignApiException>()));
    client.dispose();
  });

  test('saving a manual draft uses server amount and tenant',() async {
    final client=api((req) async {
      expect(req.method,'POST');
      expect(req.url.path,'/api/v1/expenses');
      final data=jsonDecode(req.body) as Map<String,dynamic>;
      expect(data['amount'],'12.34');
      expect(data['supplier'],'Shop');
      expect(data['job_id'],34);
      return http.Response(jsonEncode({'data':{'expense':expense()}}),201);
    });
    await RemoteExpenseRepository(api:client).saveDraft(ExpenseRecord(
      id:'local-expense-1',jobId:'34',job:'Kitchen',report:'',
      category:ExpenseCategory.material,title:'Material',
      amount:12.34,date:DateTime(2026,11,5),
      status:ExpenseStatus.toReview,supplier:'Shop',
    ));
    client.dispose();
  });

  test('saving without a job or receipt creates only a general expense', () async {
    var requests = 0;
    final client = api((req) async {
      requests++;
      expect(req.method, 'POST');
      expect(req.url.path, '/api/v1/expenses');
      final data = jsonDecode(req.body) as Map<String, dynamic>;
      expect(data.containsKey('job_id'), isTrue);
      expect(data['job_id'], isNull);
      expect(data['amount'], '12.34');
      return http.Response(jsonEncode({'data':{'expense':{
        ...expense(), 'job_id':null, 'job':'', 'client_name':'',
      }}}),201);
    });
    await RemoteExpenseRepository(api:client).saveDraft(ExpenseRecord(
      id:'local-expense-1', job:'', report:'',
      category:ExpenseCategory.material, title:'Material',
      amount:12.34, date:DateTime(2026,11,5),
      status:ExpenseStatus.toReview,
    ));
    expect(requests, 1);
    client.dispose();
  });

  test('verified private receipt can be loaded with its SHA256',() async {
    final bytes=Uint8List.fromList([137,80,78,71,13,10,26,10,0,0,0,0]);
    final digest=sha256.convert(bytes).toString();
    final client=api((req) async {
      if(req.url.path.endsWith('/receipts/41')) {
        expect(req.headers['Authorization'],'Bearer m14-test-token');
        return http.Response.bytes(bytes,200,headers:{
          'content-type':'image/png',
        });
      }
      return http.Response(jsonEncode({'data':{
        'expense':expense(),
        'history':[{'id':1,'type':'created',
          'created_at':'2026-11-05T11:00:00Z','actor_id':1}],
        'receipts':[{'id':41,'name':'receipt.png','mime_type':'image/png',
          'sha256':digest,'byte_size':bytes.length}],
      }}),200);
    });
    final loaded=await RemoteExpenseRepository(api:client)
        .getExpense('expense-21');
    expect(loaded.photos.single.bytes,bytes);
    expect(loaded.photos.single.sourceKey,'remote-receipt-41');
    expect(loaded.history.single.title,'Created');
    client.dispose();
  });

  test('expense review checks capability, posts confirmation and reloads history',
      () async {
    var approvals=0;
    final client=api((req) async {
      if(req.url.path.endsWith('/approve')){
        approvals++;
        expect(req.method,'POST');
        expect(jsonDecode(req.body)['confirm'], true);
        return http.Response(jsonEncode({'data':{
          'expense':expense(status:'approved', version:2),
        }}),200);
      }
      return http.Response(jsonEncode({'data':{
        'expense':expense(status:approvals==0?'to_review':'approved',
          version:approvals==0?1:2),
        'can_approve':true,
        'history':[{
          'id':1,'type':'reimbursement_requested',
          'created_at':'2026-11-05T11:00:00Z','actor_id':3,
        }],
        'receipts':[],
      }}),200);
    });
    final repository=RemoteExpenseRepository(api:client);
    final pending=await repository.getExpense('expense-21');
    expect(pending.canApprove,true);
    expect(pending.history.single.title,'Reimbursement Requested');
    final approved=await repository.approveExpense(pending);
    expect(approved.status, ExpenseStatus.approved);
    expect(approvals,1);
    client.dispose();
  });

  test('supplier search matches real expense supplier', () async {
    final client=api((req) async=>http.Response(jsonEncode({'data':{
      'records':[expense()],'page':1,'last_page':1,
    }}),200));
    final items=await RemoteExpenseRepository(api:client).listExpenses();
    expect(items.single.matches('shop'),isTrue);
    expect(items.single.matches('unrelated'),isFalse);
    client.dispose();
  });

  test('bad receipt is rejected before creating the expense', () async {
    var posts=0;
    final client=api((req) async {
      posts++;
      return http.Response('Unexpected API call',500);
    });
    final draft=ExpenseRecord(
      id:'local-expense-2',jobId:'34',job:'Kitchen',report:'',
      category:ExpenseCategory.material,title:'Material',amount:12.34,
      date:DateTime(2026,11,5),status:ExpenseStatus.toReview,
      photos:[LocalJobPhotoSelection(name:'empty.png',
          bytes:Uint8List(0),sourceKey:'empty')],
    );
    await expectLater(RemoteExpenseRepository(api:client).saveDraft(draft),
      throwsA(isA<SignApiException>()));
    expect(posts,0,reason:'Do not create an expense for an invalid attachment');
    client.dispose();
  });

  test('receipt upload failure reports the already-saved expense ID',
      () async {
    var creates=0;
    var uploadCalls=0;
    final client=api((req) async {
      if(req.url.path=='/api/v1/expenses') {
        creates++;
        return http.Response(jsonEncode({'data':{
          'expense':expense(),
        }}),201);
      }
      if(req.url.path=='/api/v1/expenses/21/receipts') {
        uploadCalls++;
        return http.Response(jsonEncode({'message':'Invalid receipt',
          'errors':{'file':['Invalid receipt']}}),422,
          headers:{'content-type':'application/json'});
      }
      return http.Response('Unexpected API path',404);
    });
    final draft=ExpenseRecord(
      id:'local-expense-3',jobId:'34',job:'Kitchen',report:'',
      category:ExpenseCategory.material,title:'Material',amount:12.34,
      date:DateTime(2026,11,5),status:ExpenseStatus.toReview,
      photos:[LocalJobPhotoSelection(name:'receipt.png',
          bytes:Uint8List.fromList([137,80,78,71,13,10,26,10]),
          sourceKey:'receipt')],
    );
    await expectLater(RemoteExpenseRepository(api:client).saveDraft(draft),
      throwsA(isA<SignApiException>().having(
        (e)=>e.message,'message',allOf(
          contains('Expense #21 was saved'),contains('do not create it again')))));
    expect(creates,1);
    expect(uploadCalls,1);
    client.dispose();
  });

  test('invalid receipt digest fails closed',() async {
    final bytes=Uint8List.fromList([137,80,78,71,13,10,26,10,0,0]);
    final client=api((req) async {
      if(req.url.path.endsWith('/receipts/41')) {
        return http.Response.bytes(bytes,200,headers:{
          'content-type':'image/png',
        });
      }
      return http.Response(jsonEncode({'data':{
        'expense':expense(),
        'history':[],
        'receipts':[{'id':41,'name':'receipt.png','mime_type':'image/png',
          'sha256':'0'*64,'byte_size':bytes.length}],
      }}),200);
    });
    await expectLater(RemoteExpenseRepository(api:client)
      .getExpense('expense-21'),throwsA(isA<SignApiException>()));
    client.dispose();
  });
}
