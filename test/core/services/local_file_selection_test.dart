import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sign2digital/core/services/local_file_selection.dart';

void main() {
  test('file validation accepts supported extensions and exactly 2 MB', () {
    final file = PlatformFile(
      name: 'logo.PNG',
      size: LocalFileSelection.maxBytes,
    );
    expect(
      LocalFileSelection.validate(file, extensions: ['png', 'jpg', 'svg']),
      same(file),
    );
  });

  test('file validation rejects unsupported extension', () {
    final file = PlatformFile(name: 'script.exe', size: 100);
    expect(
      () => LocalFileSelection.validate(file, extensions: ['pdf']),
      throwsFormatException,
    );
  });

  test('logo picker supports a 5 MB input limit without changing PDF limit', () {
    final file = PlatformFile(name: 'logo.webp', size: 5 * 1024 * 1024);
    expect(LocalFileSelection.validate(file, extensions: ['webp'],
      limitBytes: 5 * 1024 * 1024), same(file));
    expect(() => LocalFileSelection.validate(file, extensions: ['webp']),
      throwsFormatException);
  });

  test('file validation rejects files larger than 2 MB', () {
    final file = PlatformFile(
      name: 'terms.pdf',
      size: LocalFileSelection.maxBytes + 1,
    );
    expect(
      () => LocalFileSelection.validate(file, extensions: ['pdf']),
      throwsFormatException,
    );
  });
}
