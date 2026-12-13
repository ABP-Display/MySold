import io
import time
import unittest
from contextlib import redirect_stdout
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
import test_administration as fixture
from app import app, connect, migrate
from administration import bootstrap_admin
import totp


class AdministratorMfaTests(unittest.TestCase):
    setUpClass = classmethod(fixture.AdministrationTests.setUpClass.__func__)
    setUp = fixture.AdministrationTests.setUp
    post = fixture.AdministrationTests.post
    login = fixture.AdministrationTests.login
    activate = fixture.AdministrationTests.activate

    def test_visit_emits_one_console_token_and_redirects_without_disclosing_it(self):
        with connect() as db:
            db.execute('DELETE FROM administrators')
        output = io.StringIO()
        with redirect_stdout(output):
            migrate()
        self.assertNotIn('Jeton initial', output.getvalue())
        with connect() as db:
            self.assertEqual(db.execute('SELECT count(*) AS n FROM administrators').fetchone()['n'], 0)
        with patch('administration.announce_admin') as announce:
            first = app.test_client().get('/admin')
            second = app.test_client().get('/admin/')
        issued = [call.args[0] for call in announce.call_args_list if call.args[0]]
        self.assertEqual(len(issued), 1)
        self.assertEqual((first.status_code, second.status_code), (302, 302))
        self.assertEqual(first.headers['Location'], '/')
        self.assertIn('noindex', first.headers['X-Robots-Tag'])
        self.assertIn('noarchive', first.headers['X-Robots-Tag'])
        self.assertIn('no-store', first.headers['Cache-Control'])
        self.assertNotIn(issued[0]['password'], first.get_data(as_text=True))
        self.assertIsNone(bootstrap_admin(connect))

    def test_unified_login_requires_mfa_then_accepts_backup_in_the_same_field(self):
        self.activate()
        guest = app.test_client()
        login = self.post(guest, 'auth/login', {'email': fixture.ADMIN, 'password': fixture.PASSWORD})
        self.assertTrue(login.json['mfa_required'])
        self.assertNotIn('Set-Cookie', login.headers)
        ticket = login.json['challenge']
        self.assertTrue(ticket.startswith('admin.'))
        self.assertEqual(guest.get('/api/admin/users').status_code, 401)
        invalid = self.post(guest, 'auth/mfa/verify', {'challenge': ticket, 'code': 'wrong'})
        self.assertEqual((invalid.status_code, invalid.json['code']), (401, 'invalid-mfa'))
        valid = self.post(guest, 'auth/mfa/verify', {'challenge': ticket, 'code': self.admin_codes[0]})
        self.assertEqual(valid.status_code, 200, valid.json)
        self.assertTrue(valid.json['admin']['mfaVerified'])
        session = guest.get('/api/auth/session').json
        self.assertIsNone(session['user'])
        self.assertEqual(session['admin']['email'], fixture.ADMIN)
        self.assertEqual(guest.get('/api/admin/users').status_code, 200)
        self.assertEqual(self.post(guest, 'documents/get', {'path': 'users/'+self.uid}).status_code, 401)
        self.assertEqual(self.post(guest, 'auth/mfa/verify', {'challenge': ticket, 'code': self.admin_codes[1]}).status_code, 401)
        other = app.test_client()
        again = self.post(other, 'auth/login', {'email': fixture.ADMIN, 'password': fixture.PASSWORD}).json['challenge']
        self.assertEqual(self.post(other, 'auth/mfa/verify', {'challenge': again, 'code': self.admin_codes[0]}).status_code, 401)
        with patch('totp.time.time', return_value=(self.admin_counter+1)*30):
            valid = self.post(other, 'auth/mfa/verify', {'challenge': again,
                'code': totp.code_at(self.admin_secret, self.admin_counter+1)})
        self.assertEqual(valid.status_code, 200, valid.json)

    def test_setup_survives_reload_and_secrets_are_encrypted_until_acknowledgement(self):
        self.login()
        self.assertEqual(self.post(self.admin, 'admin/mfa/setup', {}).status_code, 403)
        self.assertEqual(self.post(self.admin, 'admin/password', {'currentPassword': self.initial,
            'password': fixture.PASSWORD, 'confirmation': fixture.PASSWORD}).status_code, 200)
        first = self.post(self.admin, 'admin/mfa/setup', {}).json
        again = self.post(self.admin, 'admin/mfa/setup', {}).json
        self.assertEqual(first['secret'], again['secret'])
        self.assertEqual(self.admin.get('/api/admin/mfa').json['secret'], first['secret'])
        self.assertTrue(self.admin.get('/api/auth/session').json['admin']['mfaSetupPending'])
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 403)
        counter = int(time.time())//30
        with patch('totp.time.time', return_value=counter*30):
            enabled = self.post(self.admin, 'admin/mfa/enable', {'code': totp.code_at(first['secret'], counter)})
        self.assertEqual(enabled.status_code, 200, enabled.json)
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 403)
        codes = self.admin.get('/api/admin/mfa').json['recovery_codes']
        self.assertEqual(len(codes), 10)
        self.assertEqual(self.admin.get('/api/admin/mfa').json['recovery_codes'], codes)
        with connect() as db:
            factor = db.execute('SELECT * FROM administrator_mfa').fetchone()
            self.assertNotIn(first['secret'].encode(), bytes(factor['secret']))
            for code in codes:
                self.assertNotIn(code.encode(), bytes(factor['recovery_bundle']))
        self.assertEqual(self.post(self.admin, 'admin/mfa/confirm', {'saved': False}).status_code, 403)
        self.assertEqual(self.post(self.admin, 'admin/mfa/confirm', {'saved': True}).status_code, 200)
        self.assertNotIn('recovery_codes', self.admin.get('/api/admin/mfa').json)
        self.assertNotIn('secret', self.admin.get('/api/admin/mfa').json)
        with connect() as db:
            self.assertIsNone(db.execute('SELECT recovery_bundle FROM administrator_mfa').fetchone()['recovery_bundle'])
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 200)

    def test_concurrent_backup_redemption_only_succeeds_once(self):
        self.activate()
        tickets = [self.post(app.test_client(), 'auth/login', {'email': fixture.ADMIN,
            'password': fixture.PASSWORD}).json['challenge'] for _ in range(2)]
        def verify(ticket):
            return self.post(app.test_client(), 'auth/mfa/verify', {'challenge': ticket,
                'code': self.admin_codes[0]}).status_code
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(verify, tickets)), [200, 401])

    def test_reconfiguration_keeps_old_factor_until_confirmed_and_can_be_cancelled(self):
        self.activate()
        bad = self.post(self.admin, 'admin/mfa/setup', {'password': 'wrong', 'code': self.admin_codes[0]})
        self.assertEqual(bad.status_code, 401)
        setup = self.post(self.admin, 'admin/mfa/setup', {'password': fixture.PASSWORD, 'code': self.admin_codes[0]})
        self.assertEqual(setup.status_code, 200, setup.json)
        self.assertNotEqual(setup.json['secret'], self.admin_secret)
        self.assertEqual(self.post(self.admin, 'admin/mfa/cancel', {}).status_code, 200)
        self.assertNotIn('secret', self.admin.get('/api/admin/mfa').json)
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 200)
        setup = self.post(self.admin, 'admin/mfa/setup', {'password': fixture.PASSWORD, 'code': self.admin_codes[1]})
        counter = int(time.time())//30
        with patch('totp.time.time', return_value=counter*30):
            enabled = self.post(self.admin, 'admin/mfa/enable', {'code': totp.code_at(setup.json['secret'], counter)})
        self.assertEqual(enabled.status_code, 200, enabled.json)
        codes = self.admin.get('/api/admin/mfa').json['recovery_codes']
        self.post(self.admin, 'admin/mfa/confirm', {'saved': True})
        guest = app.test_client()
        ticket = self.post(guest, 'auth/login', {'email': fixture.ADMIN, 'password': fixture.PASSWORD}).json['challenge']
        self.assertEqual(self.post(guest, 'auth/mfa/verify', {'challenge': ticket, 'code': self.admin_codes[2]}).status_code, 401)
        self.assertEqual(self.post(guest, 'auth/mfa/verify', {'challenge': ticket, 'code': codes[0]}).status_code, 200)

    def test_console_password_reset_preserves_mfa_and_revokes_sessions(self):
        self.activate()
        renewed = bootstrap_admin(connect, force=True)['password']
        self.assertEqual(self.admin.get('/api/admin/overview').status_code, 401)
        guest = app.test_client()
        login = self.post(guest, 'auth/login', {'email': fixture.ADMIN, 'password': renewed})
        self.assertTrue(login.json['mfa_required'])
        verified = self.post(guest, 'auth/mfa/verify', {'challenge': login.json['challenge'], 'code': self.admin_codes[0]})
        self.assertTrue(verified.json['admin']['mustChangePassword'])
        self.assertEqual(guest.get('/api/admin/overview').status_code, 403)
        changed = self.post(guest, 'admin/password', {'currentPassword': renewed,
            'password': 'Changed-Again-Admin-456!', 'confirmation': 'Changed-Again-Admin-456!'})
        self.assertEqual(changed.status_code, 200, changed.json)
        self.assertEqual(guest.get('/api/admin/overview').status_code, 200)

    def test_expired_ticket_cannot_consume_a_recovery_code(self):
        self.activate()
        guest = app.test_client()
        ticket = self.post(guest, 'auth/login', {'email': fixture.ADMIN, 'password': fixture.PASSWORD}).json['challenge']
        with connect() as db:
            db.execute("UPDATE administrator_challenges SET expires_at=now()-interval '1 second'")
        denied = self.post(guest, 'auth/mfa/verify', {'challenge': ticket, 'code': self.admin_codes[0]})
        self.assertEqual((denied.status_code, denied.json['code']), (401, 'mfa-expired'))
        ticket = self.post(guest, 'auth/login', {'email': fixture.ADMIN, 'password': fixture.PASSWORD}).json['challenge']
        self.assertEqual(self.post(guest, 'auth/mfa/verify', {'challenge': ticket, 'code': self.admin_codes[0]}).status_code, 200)

    def test_public_registration_cannot_create_an_administrator(self):
        result = self.post(app.test_client(), 'auth/register', {'email': fixture.ADMIN,
            'password': fixture.USER_PASSWORD, 'profile': {'role': 'admin', 'pin': 'a'*64}})
        self.assertEqual(result.status_code, 409)

    def test_tampered_browser_links_never_bypass_role_or_mfa(self):
        navigation = {'Accept': 'text/html', 'Sec-Fetch-Mode': 'navigate'}
        guest = app.test_client()
        for client in (guest, self.user):
            response = client.get('/api/admin/users', headers=navigation)
            self.assertEqual(response.status_code, 302)
            self.assertEqual(response.headers['Location'], '/')
            self.assertIn('no-store', response.headers['Cache-Control'])
            self.assertEqual(client.get('/api/admin/users').status_code, 401)
        self.login()
        # A valid password alone does not grant panel access.
        self.assertEqual(self.admin.get('/api/admin/users', headers=navigation).status_code, 302)
        self.assertEqual(self.admin.get('/api/admin/users').status_code, 403)
        self.activate()
        self.assertEqual(self.admin.get('/api/admin/users', headers=navigation).status_code, 200)
        with connect() as db:
            db.execute("UPDATE administrator_sessions SET expires_at=now()-interval '1 second'")
        self.assertEqual(self.admin.get('/api/admin/users', headers=navigation).status_code, 302)
        self.assertEqual(self.admin.get('/api/admin/users').status_code, 401)
