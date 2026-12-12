"""Registration is provisional until the profile, preferences and MFA are ready."""
import hashlib
import os
import time
import unittest
from unittest.mock import patch
from app import app, connect, migrate
import totp

HEADERS = {'Origin': 'http://localhost:28086', 'X-MySold-Request': '1'}
PASSWORD = 'Registration-123!'


class RegistrationTests(unittest.TestCase):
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

    def post(self, path, data):
        if path == 'auth/registration/complete':
            data = {'legalAccepted': True, **data}
        return self.client.post('/api/' + path, headers=HEADERS, json=data)

    def register(self):
        response = self.post('auth/register', {
            'email': 'new@example.test', 'password': PASSWORD,
            'profile': dict(firstName='Alice', lastName='Martin', phone='0612345678',
                pin=hashlib.sha256(b'123456').hexdigest(), theme='Sombre',
                languageCode='fr', currencyCode='EUR',
                reconnectionFrequency='always', lockDelayMinutes=5),
        })
        self.assertEqual(response.status_code, 200, response.json)
        return response.json['user']['uid']

    def test_password_policy_is_enforced_on_server_without_changing_login_policy(self):
        for password in ['Short-123!', 'NOLOWERCASE-12345!', 'nouppercase-12345!',
                         'NoDigits-abcdefgh!', 'NoSymbol123456789', 'a' * 257]:
            with self.subTest(password=password):
                response = self.post('auth/register', dict(email='new@example.test', password=password))
                self.assertEqual(response.status_code, 400)
        self.register()

    def test_completion_requires_explicit_boolean_legal_acceptance(self):
        uid = self.register()
        for value in [None, False, 'true', 1, [], {}]:
            data = {'skipMfa': True}
            if value is not None:
                data['legalAccepted'] = value
            response = self.client.post('/api/auth/registration/complete', headers=HEADERS, json=data)
            self.assertEqual(response.status_code, 400, response.json)
            self.assertEqual(response.json['code'], 'legal-acceptance-required')
        with connect() as db:
            self.assertFalse(db.execute('SELECT registration_complete FROM users WHERE id=%s', (uid,)).fetchone()['registration_complete'])
        self.assertEqual(self.post('auth/registration/complete', {'skipMfa': True}).status_code, 200)

    def test_return_from_recovery_invalidates_old_factor_and_codes_and_can_retry(self):
        uid = self.register()
        old = self.post('auth/mfa/setup', {'password': PASSWORD}).json['secret']
        enabled = self.post('auth/mfa/enable', {'password': PASSWORD, 'code': totp.code_at(old, int(time.time()) // 30)})
        self.assertEqual(enabled.status_code, 200, enabled.json)
        old_codes = enabled.json['recovery_codes']
        other = app.test_client()
        challenge = other.post('/api/auth/login', headers=HEADERS, json={'email': 'new@example.test', 'password': PASSWORD})
        self.assertTrue(challenge.json['mfa_required'])
        verified = other.post('/api/auth/mfa/verify', headers=HEADERS,
                              json={'challenge': challenge.json['challenge'], 'code': old_codes[0]})
        self.assertEqual(verified.status_code, 200, verified.json)
        waiting = app.test_client().post('/api/auth/login', headers=HEADERS,
                                        json={'email': 'new@example.test', 'password': PASSWORD})
        self.assertTrue(waiting.json['mfa_required'])
        wrong = self.post('auth/registration/mfa/restart', {'password': 'wrong'})
        self.assertEqual(wrong.status_code, 401)
        self.assertTrue(self.client.get('/api/auth/mfa').json['enabled'])
        reset = self.post('auth/registration/mfa/restart', {'password': PASSWORD})
        self.assertEqual(reset.status_code, 200, reset.json)
        self.assertNotEqual(old, reset.json['secret'])
        self.assertFalse(self.client.get('/api/auth/mfa').json['enabled'])
        self.assertIsNone(other.get('/api/auth/session').json['user'])
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS n FROM mfa_recovery WHERE user_id=%s', (uid,)).fetchone()['n'], 0)
            self.assertEqual(db.execute('SELECT count(*) AS n FROM mfa_challenges WHERE user_id=%s', (uid,)).fetchone()['n'], 0)
        retry = self.post('auth/registration/mfa/restart', {'password': PASSWORD})
        self.assertEqual(retry.json['secret'], reset.json['secret'])
        activated = self.post('auth/mfa/enable', {'password': PASSWORD, 'code': totp.code_at(reset.json['secret'], int(time.time()) // 30)})
        self.assertEqual(activated.status_code, 200, activated.json)
        self.assertTrue(set(old_codes).isdisjoint(activated.json['recovery_codes']))
        self.assertTrue(self.client.get('/api/auth/session').json['user']['registrationPending'])
        self.assertEqual(self.post('auth/registration/complete', {}).status_code, 200)
        self.assertEqual(self.post('auth/registration/mfa/restart', {'password': PASSWORD}).status_code, 403)
        self.assertTrue(self.client.get('/api/auth/mfa').json['enabled'])
        self.assertEqual(app.test_client().post('/api/auth/registration/mfa/restart', headers=HEADERS, json={'password': PASSWORD}).status_code, 401)

    def test_twelve_characters_are_accepted_but_eleven_are_rejected(self):
        response = self.post('auth/register', dict(email='new@example.test', password='Valid-tes1!'))
        self.assertEqual(response.status_code, 400)
        response = self.post('auth/register', dict(email='new@example.test', password='Valid-test1!'))
        self.assertEqual(response.status_code, 200, response.json)

    def test_returning_to_password_updates_the_pending_account_and_rotates_the_key(self):
        uid = self.register()
        first = self.post('auth/mfa/setup', {'password': PASSWORD}).json['secret']
        updated = self.post('auth/registration', {'email': 'updated@example.test', 'password': 'Valid-test1!'})
        self.assertEqual(updated.status_code, 200, updated.json)
        self.assertEqual(updated.json['user']['uid'], uid)
        second = self.post('auth/mfa/setup', {'password': 'Valid-test1!', 'restart': True}).json['secret']
        self.assertNotEqual(first, second)
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS count FROM users').fetchone()['count'], 1)
        self.assertEqual(self.post('auth/registration/complete', {'skipMfa': True}).status_code, 200)
        self.assertEqual(self.post('auth/registration', {'email': 'updated@example.test', 'password': PASSWORD}).status_code, 403)

    def test_resume_and_completion_require_mfa_and_keep_the_same_pending_key(self):
        uid = self.register()
        self.assertTrue(self.client.get('/api/auth/session').json['user']['registrationPending'])
        denied = self.post('documents/get', {'path': 'users/' + uid})
        self.assertEqual(denied.status_code, 403)
        self.assertEqual(denied.json['code'], 'registration-incomplete')
        self.assertEqual(self.post('auth/registration/complete', {}).status_code, 409)
        setup = self.post('auth/mfa/setup', {'password': PASSWORD}).json
        resumed = self.post('auth/mfa/setup', {'password': PASSWORD}).json
        self.assertEqual(setup['secret'], resumed['secret'])
        profile = self.client.get('/api/auth/registration').json['profile']
        self.assertNotIn('pin', profile)
        self.assertEqual(profile['lockDelayMinutes'], 5)
        code = totp.code_at(setup['secret'], int(time.time()) // 30)
        enabled = self.post('auth/mfa/enable', {'password': PASSWORD, 'code': code})
        self.assertEqual(enabled.status_code, 200, enabled.json)
        # Merely enabling MFA must not finish registration.
        self.assertTrue(self.client.get('/api/auth/session').json['user']['registrationPending'])
        self.assertEqual(self.post('auth/registration/complete', {}).status_code, 200)
        self.assertFalse(self.client.get('/api/auth/session').json['user']['registrationPending'])
        self.assertEqual(self.post('documents/get', {'path': 'users/' + uid}).status_code, 200)
        self.assertEqual(self.post('auth/registration/complete', {}).status_code, 200)

    def test_explicit_restart_replaces_pending_key_and_other_users_stay_isolated(self):
        self.register()
        setup = self.post('auth/mfa/setup', {'password': PASSWORD}).json
        restarted = self.post('auth/mfa/setup', {'password': PASSWORD, 'restart': True}).json
        self.assertNotEqual(setup['secret'], restarted['secret'])
        self.assertEqual(app.test_client().get('/api/auth/registration').status_code, 401)

    def test_logging_back_into_an_unfinished_account_does_not_finish_it(self):
        uid = self.register()
        self.assertEqual(self.post('auth/logout', {}).status_code, 200)
        response = self.post('auth/login', {'email': 'new@example.test', 'password': PASSWORD})
        self.assertEqual(response.status_code, 200, response.json)
        self.assertEqual(response.json['user']['uid'], uid)
        self.assertTrue(response.json['user']['registrationPending'])
        self.assertEqual(self.post('documents/get', {'path': 'users/' + uid}).status_code, 403)

    def test_explicit_mfa_skip_and_final_pin_complete_the_account_atomically(self):
        # New ordering: preferences/profile/password precede MFA and the PIN.
        response = self.post('auth/register', {
            'email': 'new@example.test', 'password': PASSWORD,
            'profile': dict(firstName='Alice', lastName='Martin', phone='0612345678',
                theme='Clair', languageCode='en', currencyCode='USD'),
        })
        self.assertEqual(response.status_code, 200, response.json)
        uid = response.json['user']['uid']
        self.post('auth/mfa/setup', {'password': PASSWORD})
        self.assertEqual(self.post('auth/registration/complete', {'skipMfa': True}).status_code, 400)
        self.assertTrue(self.client.get('/api/auth/session').json['user']['registrationPending'])
        final_profile = dict(pin=hashlib.sha256(b'123456').hexdigest(),
                             reconnectionFrequency='always', lockDelayMinutes=5)
        self.assertEqual(self.post('auth/registration/complete', {
            'profile': final_profile, 'skipMfa': True}).status_code, 200)
        self.assertFalse(self.client.get('/api/auth/session').json['user']['registrationPending'])
        stored = self.post('documents/get', {'path': 'users/' + uid}).json['data']
        self.assertEqual(stored['lockDelayMinutes'], 5)
        self.assertEqual(stored['languageCode'], 'en')
        with connect() as db:
            self.assertIsNone(db.execute('SELECT * FROM mfa WHERE user_id=%s', (uid,)).fetchone())
        self.assertEqual(self.post('auth/registration/complete', {
            'profile': final_profile, 'skipMfa': True}).status_code, 200)

    def test_first_login_keeps_final_preferences_pin_policy_and_mfa_choice(self):
        for enabled, frequency, delay in [(True, 'always', 5), (False, 'always', 15), (False, 'never', 0)]:
            with self.subTest(mfa=enabled, frequency=frequency, delay=delay):
                self.setUp()
                uid = self.register()
                secret = self.post('auth/mfa/setup', {'password': PASSWORD}).json['secret']
                counter = int(time.time()) // 30
                if enabled:
                    with patch('totp.time.time', return_value=counter * 30):
                        response = self.post('auth/mfa/enable', {'password': PASSWORD, 'code': totp.code_at(secret, counter)})
                    self.assertEqual(response.status_code, 200, response.json)
                final = dict(firstName='Alice', lastName='Martin', phone='0612345678',
                             theme='Clair', language='English', languageCode='en',
                             currency='$', currencyCode='USD', pin=hashlib.sha256(b'654321').hexdigest(),
                             reconnectionFrequency=frequency, lockDelayMinutes=delay)
                response = self.post('auth/registration/complete', {'profile': final, 'skipMfa': not enabled})
                self.assertEqual(response.status_code, 200, response.json)
                self.assertEqual(self.post('auth/logout', {}).status_code, 200)
                login = self.post('auth/login', {'email': 'new@example.test', 'password': PASSWORD})
                self.assertEqual(login.status_code, 200, login.json)
                if enabled:
                    self.assertTrue(login.json['mfa_required'])
                    self.assertIsNone(self.client.get('/api/auth/session').json['user'])
                    with patch('totp.time.time', return_value=(counter + 1) * 30):
                        login = self.post('auth/mfa/verify', {'challenge': login.json['challenge'],
                                                            'code': totp.code_at(secret, counter + 1)})
                    self.assertEqual(login.status_code, 200, login.json)
                self.assertEqual(login.json['user']['uid'], uid)
                self.assertFalse(login.json['user']['registrationPending'])
                stored = self.post('documents/get', {'path': 'users/' + uid}).json['data']
                for key, value in final.items():
                    self.assertEqual(stored[key], value, key)
                self.assertEqual(self.client.get('/api/auth/mfa').json['enabled'], enabled)

    def test_skip_is_explicit_and_never_disables_an_enabled_factor(self):
        uid = self.register()
        setup = self.post('auth/mfa/setup', {'password': PASSWORD}).json
        code = totp.code_at(setup['secret'], int(time.time()) // 30)
        self.assertEqual(self.post('auth/mfa/enable', {'password': PASSWORD, 'code': code}).status_code, 200)
        self.assertEqual(self.post('auth/registration/complete', {'skipMfa': True}).status_code, 200)
        self.assertTrue(self.client.get('/api/auth/mfa').json['enabled'])


if __name__ == '__main__':
    unittest.main()
