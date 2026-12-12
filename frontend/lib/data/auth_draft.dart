import 'dart:convert';
import 'auth_draft_stub.dart'
    if (dart.library.js_interop) 'auth_draft_web.dart'
    as storage;

/// A draft belongs to this tab, never to persistent preferences or a backup.
/// It includes credentials only until authentication/onboarding succeeds.
abstract final class AuthDraft {
  static Map<String, dynamic> read(String name) {
    try {
      final value = storage.readDraft(name);
      return value == null ? {} : Map<String, dynamic>.from(jsonDecode(value));
    } catch (_) {
      return {};
    }
  }

  static void write(String name, Map<String, dynamic> value) {
    storage.writeDraft(name, jsonEncode(value));
  }

  static void clear(String name) => storage.writeDraft(name, null);
  static void clearFlow() {
    for (final name in ['login', 'register', 'mfa', 'route']) {
      clear(name);
    }
  }

  static void clearAll() {
    clearFlow();
    clear('unlocked');
  }
}
