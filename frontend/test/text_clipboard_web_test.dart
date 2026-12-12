import 'dart:js_interop';
import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/services/text_clipboard_web.dart';
import 'package:web/web.dart' as web;

@JS('document.execCommand')
external JSFunction get exec;
@JS('document.execCommand')
external set exec(JSFunction value);

void main() {
  test(
    'HTTP copy selects the DOM text and removes its temporary field',
    () async {
      final original = exec;
      String? copied;
      final before = web.document.querySelectorAll('textarea').length;
      exec = ((String command) {
        expect(command, 'copy');
        copied = (web.document.activeElement as web.HTMLTextAreaElement).value;
        return true;
      }).toJS;
      try {
        await copyBrowserText('TEST-TOTP-KEY');
        expect(copied, 'TEST-TOTP-KEY');
        expect(web.document.querySelectorAll('textarea').length, before);
      } finally {
        exec = original;
      }
    },
  );
  test('A refused browser copy is reported as failure', () async {
    final original = exec;
    exec = ((String command) => false).toJS;
    try {
      await expectLater(copyBrowserText('TEST-TOTP-KEY'), throwsStateError);
    } finally {
      exec = original;
    }
  });
}
