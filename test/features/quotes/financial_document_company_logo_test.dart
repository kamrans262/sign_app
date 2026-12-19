import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sign2digital/core/services/active_company_session.dart';
import 'package:sign2digital/core/services/sign_api_client.dart';
import 'package:sign2digital/features/company/data/remote_company_repository.dart';
import 'package:sign2digital/features/quotes/presentation/widgets/financial_document_company_logo.dart';

void main() {
  setUp(() => ActiveCompanySession.setVerified(7, role: 'owner', permissions: []));
  tearDown(ActiveCompanySession.clear);

  RemoteCompanyRepository repository({required bool withLogo}) =>
      RemoteCompanyRepository(api: SignApiClient(
        baseUrl: Uri.parse('https://example.test'),
        tokenProvider: () async => 'test-token',
        httpClient: MockClient((request) async {
          if (request.url.path == '/api/v1/companies/7') {
            return http.Response(jsonEncode({'data': {'company': {
              'id': 7, 'name': 'Example SA', 'role': 'owner',
              'logo_file_name': withLogo ? 'logo.png' : null,
            }}}), 200);
          }
          expect(request.url.path, '/api/v1/companies/7/files/logo');
          return http.Response.bytes(base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aA1sAAAAASUVORK5CYII='),
            200, headers: {'content-type': 'image/png'});
        })));

  testWidgets('missing logo displays issuer name instead of app logo', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      FinancialDocumentCompanyLogo(documentCompanyId: '7',
        repository: repository(withLogo: false)))));
    await tester.pumpAndSettle();
    expect(find.text('Example SA'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('document override is used instead of company logo and cleared on tenant switch', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      FinancialDocumentCompanyLogo(documentCompanyId: '7',
        documentLogo: 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAIAAAB7QOjdAAAADUlEQVR4nGMQS2oCIgAGBQH1EjZhBwAAAABJRU5ErkJggg==',
        repository: repository(withLogo: false)))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('financial-document-company-logo-image')), findsOneWidget);
    ActiveCompanySession.setVerified(8, role: 'owner', permissions: []);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('saved logo is rendered and hidden after company switch', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      FinancialDocumentCompanyLogo(documentCompanyId: '7',
        repository: repository(withLogo: true)))));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('financial-document-company-logo-image')), findsOneWidget);
    ActiveCompanySession.setVerified(8, role: 'owner', permissions: []);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNothing);
    expect(find.text('Example SA'), findsNothing);
  });
}
