import os
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from werkzeug.security import check_password_hash
from app import app, connect, migrate
from administration import bootstrap_admin
import totp

HEADERS = {'Origin': 'http://localhost:8801', 'X-MySold-Request': '1'}
ADMIN = 'admin@example.test'
PASSWORD = 'Admin-Changed-123!'
USER_PASSWORD = 'User-Original-123!'


class AdministrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not os.getenv('POSTGRES_DB', '').endswith('_test'):
            raise RuntimeError('An isolated _test database is required.')
        os.environ['APP_ORIGIN'] = HEADERS['Origin']
        os.environ['COOKIE_SECURE'] = 'false'
        migrate()

    def setUp(self):
        self.environment = patch.dict(os.environ, {'MYSOLD_ADMIN_EMAIL': ADMIN})
        self.environment.start()
        self.addCleanup(self.environment.stop)
        with connect() as db:
            for table in ('administrator_audit', 'administrators', 'users', 'rate_limits'):
                db.execute('DELETE FROM ' + table)
        self.initial = bootstrap_admin(connect)['password']
        self.admin = app.test_client()
        self.user = app.test_client()
        response = self.post(self.user, 'auth/register', {'email': 'person@example.test',
            'password': USER_PASSWORD, 'profile': {'pin': 'b'*64, 'firstName': 'Private-name',
            'lastName': 'Private-surname', 'phone': '0612345678'}})
        self.assertEqual(response.status_code, 200, response.json)
        self.uid = response.json['user']['uid']
        with connect() as db:
            db.execute('UPDATE users SET registration_complete=true WHERE id=%s', (self.uid,))

    def post(self, client, path, data):
        return client.post('/api/'+path, json=data, headers=HEADERS)

    def login(self, password=None):
        result = self.post(self.admin, 'auth/login', {'email': ADMIN, 'password': password or self.initial})
        self.assertEqual(result.status_code, 200, result.json)
        return result

    def activate(self):
        self.login()
        result = self.post(self.admin, 'admin/password', {'currentPassword': self.initial,
            'password': PASSWORD, 'confirmation': PASSWORD})
        self.assertEqual(result.status_code, 200, result.json)
        setup = self.post(self.admin, 'admin/mfa/setup', {})
        self.admin_secret = setup.json['secret']
        self.admin_counter = int(time.time()) // 30
        with patch('totp.time.time', return_value=self.admin_counter*30):
            enabled = self.post(self.admin, 'admin/mfa/enable', {'code': totp.code_at(self.admin_secret, self.admin_counter)})
        self.assertEqual(enabled.status_code, 200, enabled.json)
        self.admin_codes = self.admin.get('/api/admin/mfa').json['recovery_codes']
        self.assertEqual(self.post(self.admin, 'admin/mfa/confirm', {'saved': True}).status_code, 200)

    def test_bootstrap_is_idempotent_and_concurrent_and_never_uses_user_identity(self):
        self.assertIsNone(bootstrap_admin(connect))
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(list(pool.map(lambda _: bootstrap_admin(connect), range(2))), [None, None])
        with connect() as db:
            row = db.execute('SELECT * FROM administrators').fetchone()
            self.assertTrue(check_password_hash(row['password_hash'], self.initial))
            self.assertEqual(db.execute('SELECT count(*) AS n FROM users').fetchone()['n'], 1)

    def test_initial_password_only_allows_password_change_and_rotates_cookie(self):
        before = self.login()
        self.assertTrue(before.json['admin']['mustChangePassword'])
        self.assertIn('HttpOnly', before.headers.getlist('Set-Cookie')[-1])
        self.assertIn('Path=/api;', before.headers.getlist('Set-Cookie')[-1])
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 403)
        bad = self.post(self.admin, 'admin/password', {'currentPassword': self.initial,
            'password': 'short', 'confirmation': 'short'})
        self.assertEqual(bad.status_code, 400)
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 403)
        changed = self.post(self.admin, 'admin/password', {'currentPassword': self.initial,
            'password': PASSWORD, 'confirmation': PASSWORD})
        self.assertFalse(changed.json['admin']['mustChangePassword'])
        self.assertNotEqual(before.headers.getlist('Set-Cookie')[-1], changed.headers.getlist('Set-Cookie')[-1])
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 403)
        self.assertEqual(self.post(app.test_client(), 'admin/login', {'email': ADMIN,
            'password': self.initial}).status_code, 401)

    def test_normal_user_cannot_access_admin_and_admin_has_no_user_session(self):
        self.activate()
        self.assertEqual(self.user.get('/api/admin/users').status_code, 401)
        self.assertIsNone(self.admin.get('/api/auth/session').json['user'])
        self.assertEqual(self.post(self.admin, 'documents/get', {'path': 'users/'+self.uid}).status_code, 401)
        self.assertEqual(self.post(self.user, 'admin/users/'+self.uid+'/temporary-password',
            {'password': USER_PASSWORD}).status_code, 401)

    def test_metadata_is_allowlisted_and_has_measured_storage_without_private_fields(self):
        self.activate()
        data = self.admin.get('/api/admin/users').json
        row = data['users'][0]
        self.assertEqual(row['email'], 'person@example.test')
        self.assertGreater(row['storageBytes'], 0)
        self.assertGreater(row['documents'], 0)
        self.assertIsNotNone(row['lastLoginAt'])
        for value in (USER_PASSWORD, self.initial, 'Private-name', 'Private-surname', '0612345678', 'b'*64):
            self.assertNotIn(value, str(data))
        for key in ('password_hash', 'pin', 'secret', 'firstName', 'data', 'sealed_data'):
            self.assertNotIn(key, row)
        overview = self.admin.get('/api/admin/overview').json
        self.assertEqual(overview['totalUsers'], 1)
        self.assertEqual(overview['completedUsers'], 1)
        self.assertEqual(overview['userStorageBytes'], row['storageBytes'])
        self.assertGreater(overview['databaseBytes'], overview['userStorageBytes'])
        self.assertEqual(self.admin.get('/api/admin/users?search=not-found').json['users'], [])
        self.assertEqual(self.admin.get('/api/admin/users?page=0').status_code, 400)
        self.assertEqual(self.admin.get('/api/admin/users?page=wrong').status_code, 400)

    def test_reset_requires_admin_password_revokes_user_sessions_and_audits_without_secret(self):
        self.activate()
        path = 'admin/users/'+self.uid+'/temporary-password'
        self.assertEqual(self.post(self.admin, path, {'password': 'wrong'}).status_code, 401)
        result = self.post(self.admin, path, {'password': PASSWORD})
        self.assertEqual(result.status_code, 200, result.json)
        temporary = result.json['temporaryPassword']
        self.assertGreaterEqual(len(temporary), 24)
        self.assertIsNone(self.user.get('/api/auth/session').json['user'])
        login = self.post(self.user, 'auth/login', {'email': 'person@example.test', 'password': temporary})
        self.assertTrue(login.json['password_change_required'])
        self.assertIsNone(self.user.get('/api/auth/session').json['user'])
        with connect() as db:
            audit = db.execute('SELECT * FROM administrator_audit').fetchone()
            self.assertEqual(audit['target_email'], 'person@example.test')
            self.assertNotIn(temporary, str(audit))
        self.assertNotIn(temporary, str(self.admin.get('/api/admin/overview').json))

    def test_csrf_and_cross_origin_requests_are_rejected(self):
        self.activate()
        self.assertEqual(self.admin.post('/api/admin/users/'+self.uid+'/temporary-password',
            json={'password': PASSWORD}).status_code, 403)
        self.assertEqual(self.admin.post('/api/admin/logout', headers={**HEADERS, 'Origin': 'https://evil.test'}, json={}).status_code, 403)
        self.assertEqual(self.admin.get('/api/admin/users').status_code, 200)

    def test_disable_and_email_change_revoke_access_and_generate_only_once(self):
        self.activate()
        with patch.dict(os.environ, {'MYSOLD_ADMIN_EMAIL': ''}):
            self.assertEqual(self.admin.get('/api/admin/overview').status_code, 401)
            self.assertFalse(self.admin.get('/api/admin/session').json['enabled'])
            self.assertIsNone(bootstrap_admin(connect))
        with patch.dict(os.environ, {'MYSOLD_ADMIN_EMAIL': 'other-admin@example.test'}):
            renewed = bootstrap_admin(connect)
            self.assertNotEqual(renewed['password'], self.initial)
            self.assertEqual(self.admin.get('/api/admin/overview').status_code, 401)
            self.assertIsNone(bootstrap_admin(connect))

    def test_expired_admin_password_and_session_are_rejected(self):
        self.login()
        with connect() as db:
            db.execute("UPDATE administrators SET password_expires_at=now()-interval '1 second'")
        self.assertEqual(self.admin.get('/api/admin/session').json['admin'], None)
        self.assertEqual(self.post(self.admin, 'admin/login', {'email': ADMIN, 'password': self.initial}).status_code, 401)
        bootstrap_admin(connect, force=True)
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS n FROM administrator_sessions').fetchone()['n'], 0)

    def test_login_is_rate_limited(self):
        for _ in range(10):
            self.assertEqual(self.post(self.admin, 'admin/login', {'email': ADMIN, 'password': 'wrong'}).status_code, 401)
        self.assertEqual(self.post(self.admin, 'admin/login', {'email': ADMIN, 'password': self.initial}).status_code, 429)

    def test_existing_last_connection_is_preserved_when_upgrading(self):
        with connect() as db:
            db.execute('UPDATE users SET last_login_at=NULL WHERE id=%s', (self.uid,))
        migrate()
        self.activate()
        self.assertIsNotNone(self.admin.get('/api/admin/users').json['users'][0]['lastLoginAt'])

    def test_expired_session_cannot_access_administration(self):
        self.activate()
        with connect() as db:
            db.execute("UPDATE administrator_sessions SET expires_at=now()-interval '1 second'")
        self.assertEqual(self.admin.get('/api/admin/users').status_code, 401)

    def test_password_reset_preserves_user_mfa_and_requires_it_before_password_change(self):
        setup = self.post(self.user, 'auth/mfa/setup', {'password': USER_PASSWORD})
        secret = setup.json['secret']
        counter = int(time.time()) // 30
        enabled = self.post(self.user, 'auth/mfa/enable', {'password': USER_PASSWORD,
            'code': totp.code_at(secret, counter)})
        self.assertEqual(enabled.status_code, 200, enabled.json)
        self.activate()
        result = self.post(self.admin, 'admin/users/'+self.uid+'/temporary-password', {'password': PASSWORD})
        login = self.post(self.user, 'auth/login', {'email': 'person@example.test',
            'password': result.json['temporaryPassword']})
        self.assertTrue(login.json['mfa_required'])
        self.assertNotIn('password_change_required', login.json)
        verified = self.post(self.user, 'auth/mfa/verify', {'challenge': login.json['challenge'],
            'code': enabled.json['recovery_codes'][0]})
        self.assertTrue(verified.json['password_change_required'])
        self.assertIsNone(self.user.get('/api/auth/session').json['user'])


if __name__ == '__main__':
    unittest.main()
