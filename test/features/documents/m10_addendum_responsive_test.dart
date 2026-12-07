import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/documents/domain/document_record.dart';
import 'package:sign2digital/features/documents/presentation/screens/create_addendum_screen.dart';

class _FixedDocuments implements DocumentRepository {
  const _FixedDocuments(this.records);
  final List<DocumentRecord> records;

  @override
  Future<List<DocumentRecord>> listDocuments() async => records;
}

void main() {
  testWidgets('M10 addendum fills landscape width and keeps original controls',
      (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final original = DocumentRecord(
      id: 'documents-figma-signed-1',
      category: DocumentCategory.quotes,
      number: 'Q-10',
      title: 'Signed Quote Q-10',
      project: 'Roof',
      customer: 'Customer',
      status: 'Signed',
      timestamp: DateTime(2026, 11, 4),
      demoOnly: true,
    );
    const widths = <(Size, double)>[
      // The existing field has a 20px icon plus fixed internal padding.
      // Assert its editable text area expands with the screen width.
      (Size(320, 650), 180),
      (Size(430, 932), 275),
      (Size(720, 390), 550),
      (Size(1024, 768), 850),
    ];
    for (final (screen, minimumInputWidth) in widths) {
      tester.view.physicalSize = screen;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(MaterialApp(
        home: CreateAddendumScreen(
          repository: _FixedDocuments([original]),
          linkedDocument: original,
          draftId: 'responsive-${screen.width}',
        ),
      ));
      await tester.pump();
      expect(find.byKey(const Key('create-addendum-scroll')), findsOneWidget);
      expect(find.byKey(const Key('addendum-linked-document')), findsOneWidget);
      expect(find.byKey(const Key('addendum-review')), findsOneWidget);
      final add = find.byKey(const Key('addendum-add-item'));
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(tester.getSize(add).width, greaterThan(minimumInputWidth - 10));
      expect(find.byKey(const Key('addendum-effective-date')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('addendum-create')));
      await tester.pump();
      final review = find.byKey(const Key('addendum-review'));
      final saveDraft = find.byKey(const Key('addendum-save-draft'));
      expect(tester.getTopLeft(review).dy, tester.getTopLeft(saveDraft).dy);
      expect(tester.getTopLeft(review).dx, greaterThan(tester.getTopLeft(saveDraft).dx));
      expect(tester.getBottomLeft(find.byKey(const Key('addendum-create'))).dy,
          greaterThan(tester.getBottomLeft(review).dy));
      expect(find.text('Create Addendum'), findsOneWidget);
      expect(find.byKey(const Key('addendum-create')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });
}
