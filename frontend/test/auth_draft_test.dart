import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:web/web.dart' as web;

void main() {
  setUp(AuthDraft.clearAll);
  tearDown(AuthDraft.clearAll);
  test(
    'Drafts are tab-scoped, survive reconstruction and are removed after success',
    () {
      AuthDraft.write('register', {
        'step': 2,
        'password': 'Temporary-123!',
        'pin': '123456',
      });
      expect(
        web.window.sessionStorage.getItem('mysold.auth.register'),
        contains('Temporary-123!'),
      );
      expect(web.window.localStorage.getItem('mysold.auth.register'), isNull);
      expect(AuthDraft.read('register')['step'], 2);
      AuthDraft.write('unlocked', {'uid': 'current-user'});
      AuthDraft.clearFlow();
      expect(AuthDraft.read('register'), isEmpty);
      expect(AuthDraft.read('unlocked')['uid'], 'current-user');
      AuthDraft.clearAll();
      expect(web.window.sessionStorage.getItem('mysold.auth.register'), isNull);
      expect(AuthDraft.read('register'), isEmpty);
    },
  );
}
