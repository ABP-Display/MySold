import 'dart:async';
import 'api_client.dart';
import 'document_store.dart';
import 'auth_draft.dart';

class UserInfo {
  final String providerId = 'password';
}

class MfaRequired implements Exception {
  final String challenge;
  const MfaRequired(this.challenge);
}

class PasswordChangeRequired implements Exception {
  final String challenge;
  const PasswordChangeRequired(this.challenge);
}

class User {
  final String uid;
  final String email;
  final bool registrationPending;
  User(this.uid, this.email, {this.registrationPending = false});
  List<UserInfo> get providerData => [UserInfo()];
}

class LocalAuth {
  static final instance = LocalAuth._();
  LocalAuth._();
  final _changes = StreamController<User?>.broadcast();
  final _expired = StreamController<void>.broadcast();
  Timer? _expiryTimer;
  DateTime? _expiresAt;
  User? currentUser;
  bool pendingMfaReminder = false;

  Stream<void> get sessionExpired => _expired.stream;

  void checkExpiry() {
    _expiryTimer?.cancel();
    final expiresAt = _expiresAt;
    if (currentUser == null || expiresAt == null) return;
    final remaining = expiresAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _accept({'user': null});
      _expired.add(null);
    } else {
      const maxDelay = Duration(days: 1);
      _expiryTimer = Timer(
        remaining < maxDelay ? remaining : maxDelay,
        checkExpiry,
      );
    }
  }

  Future<void> initialize() async {
    final response = await ApiClient.instance.request('auth/session');
    _accept(response);
  }

  void _accept(Map<String, dynamic> response, {bool notify = true}) {
    final value = response['user'];
    currentUser = value == null
        ? null
        : User(
            value['uid'],
            value['email'],
            registrationPending: value['registrationPending'] == true,
          );
    if (currentUser == null) {
      AuthDraft.clear('unlocked');
    } else if (!currentUser!.registrationPending) {
      // Also handles a reload after the completion response was lost.
      AuthDraft.clearFlow();
    }
    pendingMfaReminder =
        currentUser != null && response['mfaRecommended'] == true;
    _expiresAt = DateTime.tryParse(response['expiresAt']?.toString() ?? '');
    DocumentStore.instance.clear();
    if (notify) _changes.add(currentUser);
    checkExpiry();
  }

  Stream<User?> authStateChanges() async* {
    yield currentUser;
    yield* _changes.stream;
  }

  Future<User> authenticate(String action, Map<String, dynamic> data) async {
    final result = await ApiClient.instance.request('auth/$action', data);
    if (result['mfa_required'] == true) {
      throw MfaRequired(result['challenge'] as String);
    }
    if (result['password_change_required'] == true) {
      throw PasswordChangeRequired(result['challenge'] as String);
    }
    // Keep the registration route mounted, including its MFA state.
    _accept(result, notify: action != 'register');
    return currentUser!;
  }

  Future<void> signOut() async {
    await ApiClient.instance.request('auth/logout', {});
    AuthDraft.clearAll();
    _accept({'user': null});
  }

  Future<void> deleteAccount() async {
    await ApiClient.instance.request('auth/delete', {});
    AuthDraft.clearAll();
    _accept({'user': null});
  }
}
