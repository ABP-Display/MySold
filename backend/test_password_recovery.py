import hashlib
import os
import secrets
import subprocess
import sys
import time
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from app import app, connect, migrate
import totp

HEADERS = {'X-MySold-Request': '1', 'Origin': 'http://localhost:28086'}
EMAIL = 'recovery@example.test'
PASSWORD = 'Original-password-123!'
NEW_PASSWORD = 'Replacement-password-456!'


class RecoveryTests(unittest.TestCase):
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
        registered = self.post('register', {'email': EMAIL, 'password': PASSWORD,
            'profile': {'pin': hashlib.sha256(b'123456').hexdigest(), 'phone': '+33 6 12 34 56 78'}})
        self.assertEqual(registered.status_code, 200, registered.json)
        self.uid = registered.json['user']['uid']
        with connect() as db:
            db.execute('UPDATE users SET registration_complete=true WHERE id=%s', (self.uid,))
        self.guest = app.test_client()
        self.counter = int(time.time()) // 30

    def post(self, path, data, client=None):
        return (client or self.client).post('/api/auth/' + path, headers=HEADERS, json=data)

    def enroll(self):
        setup = self.post('mfa/setup', {'password': PASSWORD})
        self.secret = setup.json['secret']
        with patch('totp.time.time', return_value=self.counter * 30):
            enabled = self.post('mfa/enable', {'password': PASSWORD,
                'code': totp.code_at(self.secret, self.counter)})
        self.assertEqual(enabled.status_code, 200, enabled.json)
        self.codes = enabled.json['recovery_codes']

    def start(self, email=EMAIL):
        response = self.post('recovery/start', {'email': email}, self.guest)
        self.assertEqual(response.status_code, 200, response.json)
        self.assertNotIn('Set-Cookie', response.headers)
        return response.json['challenge']

    def verify_pin(self, token):
        response = self.post('recovery/phone', {'challenge': token, 'phone': '0033 (6) 12-34-56-78'}, self.guest)
        self.assertEqual(response.status_code, 200, response.json)
        token = response.json['challenge']
        response = self.post('recovery/pin', {'challenge': token, 'pin': '123456'}, self.guest)
        self.assertEqual(response.status_code, 200, response.json)
        return response.json['challenge']

    def password_ticket(self):
        pin = self.start()
        factor = self.verify_pin(pin)
        with patch('totp.time.time', return_value=(self.counter + 1) * 30):
            verified = self.post('recovery/totp', {'challenge': factor,
                'code': totp.code_at(self.secret, self.counter + 1)}, self.guest)
        self.assertEqual(verified.status_code, 200, verified.json)
        return verified.json['challenge']

    def complete(self, token, password=NEW_PASSWORD, confirmation=NEW_PASSWORD, client=None):
        return self.post('recovery/complete', dict(challenge=token, password=password,
            confirmation=confirmation), client or self.guest)

    def test_full_recovery_rotates_tokens_revokes_sessions_and_keeps_mfa(self):
        self.enroll()
        token = self.password_ticket()
        self.assertIsNone(self.guest.get('/api/auth/session').json['user'])
        self.assertEqual(self.complete(token, confirmation='wrong').status_code, 400)
        self.assertEqual(self.complete(token).status_code, 200)
        self.assertEqual(self.complete(token).status_code, 401)
        self.assertIsNone(self.client.get('/api/auth/session').json['user'])
        self.assertEqual(self.post('login', {'email': EMAIL, 'password': PASSWORD}, self.guest).status_code, 401)
        login = self.post('login', {'email': EMAIL, 'password': NEW_PASSWORD}, self.guest)
        self.assertTrue(login.json['mfa_required'])
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS n FROM password_challenges WHERE user_id=%s',
                (self.uid,)).fetchone()['n'], 0)

    def test_same_field_accepts_backup_after_invalid_totp_and_consumes_it_once(self):
        self.enroll()
        factor = self.verify_pin(self.start())
        denied = self.post('recovery/totp', {'challenge': factor, 'code': 'wrong'}, self.guest)
        self.assertEqual((denied.status_code, denied.json['code']), (401, 'invalid-mfa'))
        code = '  ' + self.codes[0].lower().replace('-', ' ') + '  '
        accepted = self.post('recovery/totp', {'challenge': factor, 'code': code}, self.guest)
        self.assertEqual(accepted.status_code, 200, accepted.json)
        self.assertNotIn('Set-Cookie', accepted.headers)
        self.assertIsNone(self.guest.get('/api/auth/session').json['user'])
        self.assertEqual(self.post('recovery/totp', {'challenge': factor, 'code': self.codes[1]}, self.guest).status_code, 401)
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS n FROM mfa_recovery WHERE user_id=%s',
                (self.uid,)).fetchone()['n'], 9)
            self.assertEqual(db.execute('SELECT last_counter FROM mfa WHERE user_id=%s',
                (self.uid,)).fetchone()['last_counter'], self.counter)
        self.assertEqual(self.complete(accepted.json['challenge']).status_code, 200)
        login = self.post('login', {'email': EMAIL, 'password': NEW_PASSWORD}, self.guest)
        challenge = login.json['challenge']
        self.assertEqual(self.post('mfa/verify', {'challenge': challenge, 'code': self.codes[0]}, self.guest).status_code, 401)
        self.assertEqual(self.post('mfa/verify', {'challenge': challenge, 'code': self.codes[1]}, self.guest).status_code, 200)

    def test_backup_consumed_at_login_is_rejected_during_password_recovery(self):
        self.enroll()
        login = self.post('login', {'email': EMAIL, 'password': PASSWORD}, self.guest)
        self.assertEqual(self.post('mfa/verify', {'challenge': login.json['challenge'],
            'code': self.codes[0]}, self.guest).status_code, 200)
        factor = self.verify_pin(self.start())
        replay = self.post('recovery/totp', {'challenge': factor, 'code': self.codes[0]}, self.guest)
        self.assertEqual((replay.status_code, replay.json['code']), (401, 'invalid-mfa'))
        with patch('totp.time.time', return_value=(self.counter + 1) * 30):
            valid = self.post('recovery/totp', {'challenge': factor,
                'code': totp.code_at(self.secret, self.counter + 1)}, self.guest)
        self.assertEqual(valid.status_code, 200, valid.json)

    def test_concurrent_recovery_backup_redemption_succeeds_once(self):
        self.enroll()
        challenges = [self.verify_pin(self.start()) for _ in range(2)]
        def verify(challenge):
            return self.post('recovery/totp', {'challenge': challenge,
                'code': self.codes[0]}, app.test_client()).status_code
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(verify, challenges)), [200, 401])
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS n FROM mfa_recovery WHERE user_id=%s',
                (self.uid,)).fetchone()['n'], 9)

    def test_unknown_and_missing_totp_have_same_public_responses(self):
        unknown, known = self.start('unknown@example.test'), self.start()
        a = self.post('recovery/phone', {'challenge': unknown, 'phone': '+33612345678'}, self.guest)
        b = self.post('recovery/phone', {'challenge': known, 'phone': '+33612345678'}, self.guest)
        self.assertEqual((a.status_code, a.json), (b.status_code, b.json))
        self.assertEqual(a.status_code, 401)
        self.assertIn('administrateur', a.json['message'])

    def test_pin_totp_cannot_be_skipped_or_replayed(self):
        self.enroll()
        token = self.start()
        self.assertEqual(self.complete(token).status_code, 401)
        self.assertEqual(self.post('recovery/totp', {'challenge': token, 'code': '123456'}, self.guest).status_code, 401)
        self.assertEqual(self.post('recovery/pin', {'challenge': token, 'pin': '000000'}, self.guest).status_code, 401)
        factor = self.verify_pin(token)
        self.assertEqual(self.post('recovery/pin', {'challenge': token, 'pin': '123456'}, self.guest).status_code, 401)
        self.assertEqual(self.complete(factor).status_code, 401)
        with patch('totp.time.time', return_value=self.counter * 30):
            self.assertEqual(self.post('recovery/totp', {'challenge': factor,
                'code': totp.code_at(self.secret, self.counter)}, self.guest).status_code, 401)

    def test_expiry_and_brute_force_limits(self):
        self.enroll()
        token = self.start()
        with connect() as db:
            db.execute("UPDATE password_challenges SET expires_at=now()-interval '1 second'")
        self.assertEqual(self.post('recovery/pin', {'challenge': token, 'pin': '123456'}, self.guest).status_code, 401)
        token = self.start()
        token = self.post('recovery/phone', {'challenge': token, 'phone': '+33612345678'}, self.guest).json['challenge']
        for _ in range(5):
            self.assertEqual(self.post('recovery/pin', {'challenge': token, 'pin': '000000'}, self.guest).status_code, 401)
        self.assertEqual(self.post('recovery/pin', {'challenge': token, 'pin': '123456'}, self.guest).status_code, 429)

    def test_password_ticket_is_single_use_under_concurrency(self):
        self.enroll()
        token = self.password_ticket()
        def finish(_):
            with app.test_client() as client:
                return self.complete(token, client=client).status_code
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(finish, range(2))), [200, 401])

    def temporary(self):
        result = subprocess.run([sys.executable, 'manage.py', 'temporary-password', EMAIL],
            check=True, capture_output=True, text=True)
        return result.stdout.strip().split(' : ')[-1]

    def test_admin_temporary_password_has_no_session_and_must_be_changed(self):
        temporary = self.temporary()
        self.assertIsNone(self.client.get('/api/auth/session').json['user'])
        login = self.post('login', {'email': EMAIL, 'password': temporary}, self.guest)
        self.assertEqual(login.status_code, 200, login.json)
        self.assertTrue(login.json['password_change_required'])
        self.assertNotIn('Set-Cookie', login.headers)
        self.assertIsNone(self.guest.get('/api/auth/session').json['user'])
        token = login.json['challenge']
        self.assertEqual(self.complete(token, password=temporary, confirmation=temporary).status_code, 400)
        self.assertEqual(self.complete(token).status_code, 200)
        self.assertEqual(self.post('login', {'email': EMAIL, 'password': NEW_PASSWORD}, self.guest).json['user']['uid'], self.uid)

    def test_temporary_requires_totp_and_expires(self):
        self.enroll()
        temporary = self.temporary()
        login = self.post('login', {'email': EMAIL, 'password': temporary}, self.guest)
        self.assertTrue(login.json['mfa_required'])
        self.assertNotIn('password_change_required', login.json)
        with patch('totp.time.time', return_value=(self.counter + 1) * 30):
            verified = self.post('mfa/verify', {'challenge': login.json['challenge'],
                'code': totp.code_at(self.secret, self.counter + 1)}, self.guest)
        self.assertTrue(verified.json['password_change_required'])
        with connect() as db:
            db.execute("UPDATE users SET temporary_password_expires_at=now()-interval '1 second' WHERE id=%s", (self.uid,))
        self.assertEqual(self.complete(verified.json['challenge']).status_code, 401)
        self.assertEqual(self.post('login', {'email': EMAIL, 'password': temporary}, self.guest).status_code, 401)

    def test_no_csrf_and_no_forged_ticket(self):
        response = self.guest.post('/api/auth/recovery/start', json={'email': EMAIL})
        self.assertEqual(response.status_code, 403)
        self.assertEqual(self.complete(secrets.token_urlsafe(32)).status_code, 401)

    def test_new_admin_password_invalidates_older_password_ticket(self):
        temporary = self.temporary()
        token = self.post('login', {'email': EMAIL, 'password': temporary}, self.guest).json['challenge']
        self.temporary()
        self.assertEqual(self.complete(token).status_code, 401)

    def test_pin_and_totp_can_recover_an_expired_temporary_password(self):
        self.enroll()
        self.temporary()
        with connect() as db:
            db.execute("UPDATE users SET temporary_password_expires_at=now()-interval '1 second' WHERE id=%s", (self.uid,))
        self.assertEqual(self.complete(self.password_ticket()).status_code, 200)

    def test_phone_hint_normalization_and_stage_cannot_be_skipped(self):
        self.enroll()
        started = self.post('recovery/start', {'email': EMAIL}, self.guest)
        self.assertEqual(started.json['phoneHint'], '33*******78')
        self.assertNotIn('6123456', str(started.json))
        token = started.json['challenge']
        self.assertEqual(self.post('recovery/pin', {'challenge': token, 'pin': '123456'}, self.guest).status_code, 401)
        self.assertEqual(self.post('recovery/phone', {'challenge': token, 'phone': '+33600000078'}, self.guest).status_code, 401)
        self.assertEqual(self.verify_pin(token) is not None, True)


if __name__ == '__main__':
    unittest.main()
