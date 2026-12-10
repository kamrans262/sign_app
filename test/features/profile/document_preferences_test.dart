import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/features/profile/data/document_preferences_repository.dart';

void main() {
  test('PDF styles default safely and preserve all known selections', () {
    expect(DocumentPreferences.fromJson({'texts': {}}).pdfStyle, 'default');
    for(final style in DocumentPreferences.pdfStyles) {
      expect(DocumentPreferences.fromJson({'texts': {}, 'pdf_style': style}).pdfStyle, style);
    }
    expect(DocumentPreferences.fromJson({'texts': {}, 'pdf_style': 'unknown'}).pdfStyle, 'default');
  });
  test('unset VAT is not treated as zero VAT', () {
    expect(DocumentPreferences.fromJson({'vat_basis_points': null, 'texts': {}}).vatBasisPoints, isNull);
    expect(DocumentPreferences.fromJson({'vat_basis_points': 0, 'texts': {}}).vatBasisPoints, 0);
  });
  test('Swiss and custom VAT preserve exact basis points', () {
    for (final rate in [810, 260, 380, 0, 725]) {
      expect(DocumentPreferences.fromJson({'vat_basis_points': rate, 'texts': {}}).vatBasisPoints, rate);
    }
    expect(() => DocumentPreferences.fromJson({'vat_basis_points': 10001, 'texts': {}}), throwsFormatException);
  });
  test('templates substitute actual values and remove unavailable variables', () {
    expect(DocumentPreferences.render('Hi {client}, {amount} {link}', {'client': 'Anne', 'amount': 'CHF 108.10'}),
      'Hi Anne, CHF 108.10 ');
  });
}
