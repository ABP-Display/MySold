import os
import unittest
from app import app, connect, migrate

HEADERS = {'Origin': 'http://localhost:8801', 'X-MySold-Request': '1'}
PASSWORD = 'Current-Test-123!'
NEW_PASSWORD = 'Updated-Test-456!'


class AccountCredentialsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not os.getenv('POSTGRES_DB', '').endswith('_test'):
            raise RuntimeError('An isolated _test database is required.')
        os.environ['APP_ORIGIN'] = HEADERS['Origin']
        os.environ['COOKIE_SECURE'] = 'false'
        migrate()

    def setUp(self):
        with connect() as db:
            db.execute('DELETE FROM users')
            db.execute('DELETE FROM rate_limits')
        self.client = app.test_client()
        response = self.post('auth/register', {'email': 'account@example.test', 'password': PASSWORD, 'profile': {'pin': 'a' * 64}})
        self.assertEqual(response.status_code, 200, response.json)
        self.uid = response.json['user']['uid']
        with connect() as db:
            db.execute('UPDATE users SET registration_complete=true WHERE id=%s', (self.uid,))

    def post(self, path, body, client=None):
        return (client or self.client).post('/api/' + path, headers=HEADERS, json=body)

    def login(self, client, email='account@example.test', password=PASSWORD):
        return self.post('auth/login', {'email': email, 'password': password}, client)

    def test_anonymous_and_pending_accounts_cannot_change_credentials(self):
        for action, value in [('email', {'email': 'new@example.test'}), ('password', {'newPassword': NEW_PASSWORD})]:
            data = dict(password=PASSWORD, **value)
            self.assertEqual(self.post('auth/account/' + action, data, app.test_client()).status_code, 401)
        with connect() as db:
            db.execute('UPDATE users SET registration_complete=false WHERE id=%s', (self.uid,))
        self.assertEqual(self.post('auth/account/email', {'password': PASSWORD, 'email': 'new@example.test'}).status_code, 403)

    def test_password_change_requires_current_password_and_password_policy(self):
        for value in ['Short-123!', 'NOLOWERCASE-123!', 'nouppercase-123!', 'NoNumber-abc!', 'NoSymbol123456', PASSWORD, None, 'a' * 257]:
            self.assertEqual(self.post('auth/account/password', {'password': PASSWORD, 'newPassword': value}).status_code, 400)
        self.assertEqual(self.post('auth/account/password', {'password': 'wrong', 'newPassword': NEW_PASSWORD}).status_code, 401)
        self.assertEqual(self.login(app.test_client()).status_code, 200)

    def test_password_change_keeps_current_session_revokes_other_sessions_and_tickets(self):
        other = app.test_client()
        self.assertEqual(self.login(other).status_code, 200)
        self.post('auth/recovery/start', {'email': 'account@example.test'})
        self.assertEqual(self.post('auth/account/password', {'password': PASSWORD, 'newPassword': NEW_PASSWORD}).status_code, 200)
        self.assertEqual(self.client.get('/api/auth/session').json['user']['uid'], self.uid)
        self.assertIsNone(other.get('/api/auth/session').json['user'])
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS n FROM password_challenges WHERE user_id=%s', (self.uid,)).fetchone()['n'], 0)
        self.assertEqual(self.login(app.test_client()).status_code, 401)
        self.assertEqual(self.login(app.test_client(), password=NEW_PASSWORD).status_code, 200)

    def test_email_change_updates_login_and_profile_and_revokes_other_sessions(self):
        other = app.test_client()
        self.login(other)
        result = self.post('auth/account/email', {'password': PASSWORD, 'email': '  New@Example.Test '})
        self.assertEqual(result.status_code, 200, result.json)
        self.assertEqual(self.client.get('/api/auth/session').json['user']['email'], 'new@example.test')
        self.assertIsNone(other.get('/api/auth/session').json['user'])
        profile = self.post('documents/get', {'path': 'users/' + self.uid}).json['data']
        self.assertEqual(profile['email'], 'new@example.test')
        self.assertEqual(profile['pin'], 'a' * 64)
        self.assertEqual(self.login(app.test_client()).status_code, 401)
        self.assertEqual(self.login(app.test_client(), email='new@example.test').status_code, 200)

    def test_invalid_or_duplicate_email_does_not_change_account(self):
        other = app.test_client()
        self.post('auth/register', {'email': 'taken@example.test', 'password': PASSWORD}, other)
        for value in [None, 42, 'invalid', 'a' * 255 + '@example.test', 'account@example.test']:
            self.assertEqual(self.post('auth/account/email', {'password': PASSWORD, 'email': value}).status_code, 400)
        self.assertEqual(self.post('auth/account/email', {'password': 'wrong', 'email': 'new@example.test'}).status_code, 401)
        response = self.post('auth/account/email', {'password': PASSWORD, 'email': 'taken@example.test'})
        self.assertEqual(response.status_code, 409, response.json)
        self.assertEqual(self.client.get('/api/auth/session').json['user']['email'], 'account@example.test')

    def test_enabled_mfa_is_required_and_preserved_for_both_changes(self):
        import time
        import totp
        setup = self.post('auth/mfa/setup', {'password': PASSWORD}).json
        codes = self.post('auth/mfa/enable', {'password': PASSWORD, 'code': totp.code_at(setup['secret'], int(time.time()) // 30)}).json['recovery_codes']
        for action, data in [('password', {'newPassword': NEW_PASSWORD}), ('email', {'email': 'new@example.test'})]:
            self.assertEqual(self.post('auth/account/' + action, dict(password=PASSWORD, code='invalid', **data)).status_code, 401)
        self.assertEqual(self.post('auth/account/password', {'password': PASSWORD, 'code': codes[0], 'newPassword': NEW_PASSWORD}).status_code, 200)
        self.assertEqual(self.post('auth/account/email', {'password': NEW_PASSWORD, 'code': codes[0], 'email': 'new@example.test'}).status_code, 401)
        self.assertEqual(self.post('auth/account/email', {'password': NEW_PASSWORD, 'code': codes[1], 'email': 'new@example.test'}).status_code, 200)
        self.assertEqual(self.client.get('/api/auth/mfa').json, {'enabled': True, 'recovery_remaining': 8})
        self.assertTrue(self.login(app.test_client(), 'new@example.test', NEW_PASSWORD).json['mfa_required'])


if __name__ == '__main__':
    unittest.main()
