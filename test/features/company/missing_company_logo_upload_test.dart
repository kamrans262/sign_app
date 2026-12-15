import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sign2digital/core/services/active_company_session.dart';
import 'package:sign2digital/core/services/sign_api_client.dart';
import 'package:sign2digital/core/widgets/sign2digital_image_upload.dart';
import 'package:sign2digital/features/company/data/remote_company_repository.dart';
import 'package:sign2digital/features/company/presentation/widgets/missing_company_logo_upload.dart';

void main() {
  setUp(() => ActiveCompanySession.setVerified(7, role: 'owner', permissions: []));
  tearDown(ActiveCompanySession.clear);

  testWidgets('shows only for missing logo and disappears after company upload',
      (tester) async {
    var hasLogo = false;
    var uploads = 0;
    final api = SignApiClient(baseUrl: Uri.parse('https://example.test'),
      tokenProvider: () async => 'token',
      httpClient: MockClient((request) async {
        if (request.method == 'POST') {
          expect(request.url.path, '/api/v1/companies/7/files/logo');
          uploads++;
          hasLogo = true;
        } else {
          expect(request.url.path, '/api/v1/companies/7');
        }
        return http.Response(jsonEncode({'data': {'company': {
          'id': 7, 'name': 'Example SA', 'role': 'owner',
          'logo_file_name': hasLogo ? 'logo.png' : null,
        }}}), 200);
      }));
    final repo = RemoteCompanyRepository(api: api);
    final busy = <bool>[];
    Widget screen(Key key) => MaterialApp(home: Scaffold(body:
      MissingCompanyLogoUpload(key: key, repository: repo,
        onUploadingChanged: busy.add)));
    await tester.pumpWidget(screen(const Key('first-document')));
    await tester.pumpAndSettle();
    expect(find.byType(Sign2DigitalImageUpload), findsOneWidget);
    final bytes = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aA1sAAAAASUVORK5CYII=');
    tester.widget<Sign2DigitalImageUpload>(find.byType(Sign2DigitalImageUpload))
      .onChanged!(PlatformFile(name:'logo.png',size:bytes.length,bytes:bytes));
    await tester.pumpAndSettle();
    expect(uploads, 1);
    expect(busy, [true, false]);
    expect(find.byType(Sign2DigitalImageUpload), findsNothing);
    await tester.pumpWidget(screen(const Key('second-document')));
    await tester.pumpAndSettle();
    expect(find.byType(Sign2DigitalImageUpload), findsNothing);
    expect(uploads, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    api.dispose();
  });
}
