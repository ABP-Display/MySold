import 'package:mysold/data/api_client.dart';
import 'package:mysold/data/document_store.dart';
import 'package:mysold/data/local_auth.dart';
import 'package:mysold/data/auth_draft.dart';
import 'package:mysold/services/app_logger.dart';

class AuthService {
  final _auth = LocalAuth.instance;
  Stream<User?> get userChanges => _auth.authStateChanges();
  User? get currentUser => _auth.currentUser;
  Future<void> updateLastConnection(User user) async {}

  Future<User?> signUp({
    required String email,
    required String password,
    required Map<String, dynamic> additionalData,
  }) async {
    try {
      return await _auth.authenticate('register', {
        'email': email,
        'password': password,
        'profile': encodeValue(additionalData),
      });
    } catch (e) {
      AppLogger.error('Registration failed', error: e);
      return null;
    }
  }

  Future<User?> signIn({
    required String email,
    required String password,
  }) async {
    try {
      return await _auth.authenticate('login', {
        'email': email,
        'password': password,
      });
    } on MfaRequired {
      rethrow;
    } on AdminRequired {
      rethrow;
    } on PasswordChangeRequired {
      rethrow;
    } on ApiException {
      rethrow;
    } catch (e) {
      AppLogger.error('Login failed', error: e);
      return null;
    }
  }

  Future<User> verifySecondFactor({
    required String challenge,
    required String code,
  }) =>
      _auth.authenticate('mfa/verify', {'challenge': challenge, 'code': code});

  Future<bool> reauthenticateForAccountDeletion({String? password}) async {
    try {
      await ApiClient.instance.request('auth/reauthenticate', {
        'password': password,
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> deleteCurrentAuthUser() async {
    try {
      await _auth.deleteAccount();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> signOut() => _auth.signOut();

  Future<void> completeRegistration({
    Map<String, dynamic>? profile,
    bool skipMfa = false,
    required bool legalAccepted,
  }) async {
    await ApiClient.instance.request('auth/registration/complete', {
      if (profile != null) 'profile': encodeValue(profile),
      'skipMfa': skipMfa,
      'legalAccepted': legalAccepted,
    });
    final uid = _auth.currentUser?.uid;
    AuthDraft.clearAll();
    if (uid != null) AuthDraft.write('unlocked', {'uid': uid});
    await _auth.initialize();
  }

  Future<User?> resumeRegistration(String email) async {
    final response = await ApiClient.instance.request('auth/session');
    final user = response['user'];
    if (user is! Map ||
        user['registrationPending'] != true ||
        user['email'] != email.trim().toLowerCase())
      return null;
    await _auth.initialize();
    return _auth.currentUser;
  }

  Future<Map<String, dynamic>> registrationProfile() =>
      ApiClient.instance.request('auth/registration');

  Future<User> updatePendingCredentials(String email, String password) async {
    final response = await ApiClient.instance.request('auth/registration', {
      'email': email,
      'password': password,
    });
    final data = response['user'] as Map;
    final user = User(data['uid'], data['email'], registrationPending: true);
    _auth.currentUser = user;
    return user;
  }
}
