"""Adversarial account recovery and access-control tests: isolated *_test DB only."""
import hashlib
import time
import unittest
from datetime import datetime, timezone
from unittest.mock import patch
import test_administration as fixture
from app import app, connect, issue_password_change
import totp


class SecurityBoundaryTests(unittest.TestCase):
    setUpClass = classmethod(fixture.AdministrationTests.setUpClass.__func__)
    setUp = fixture.AdministrationTests.setUp
    post = fixture.AdministrationTests.post
    login = fixture.AdministrationTests.login
    activate = fixture.AdministrationTests.activate

    def test_password_recovery_rejects_short_or_incomplete_new_passwords(self):
        for value in ('Aa1!short', 'all-lowercase-value', 'Uppercase-and-lowercase!'):
            result = self.post(self.user,'auth/recovery/complete',{
                'challenge':'A'*43,'password':value,'confirmation':value})
            self.assertEqual(result.status_code,400)

    def enable_user_mfa(self):
        setup = self.post(self.user,'auth/mfa/setup', {'password':fixture.USER_PASSWORD})
        self.user_secret = setup.json['secret']
        with patch('totp.time.time',return_value=(int(time.time())//30)*30):
            result = self.post(self.user,'auth/mfa/enable', {
                'password':fixture.USER_PASSWORD,'code':totp.code_at(self.user_secret,int(time.time())//30)})
        self.assertEqual(result.status_code,200,result.json)
        self.user_codes = result.json['recovery_codes']

    def reset(self, **overrides):
        return self.post(self.admin,'admin/users/'+self.uid+'/reset-mfa', {
            'password':fixture.PASSWORD,'code':self.admin_codes[0],
            'emailConfirmation':'person@example.test', **overrides})

    def test_reset_requires_fully_verified_admin_password_factor_and_target(self):
        self.enable_user_mfa()
        route='admin/users/'+self.uid+'/reset-mfa'
        for client in (app.test_client(),self.user):
            self.assertEqual(self.post(client,route,{}).status_code,401)
        self.login()
        self.assertEqual(self.post(self.admin,route,{}).status_code,403)
        self.activate()
        for change in ({'password':'wrong-password'}, {'code':'incorrect'}, {'emailConfirmation':'other@example.test'}):
            self.assertIn(self.reset(**change).status_code,(400,401))
        with connect() as db:
            self.assertTrue(db.execute('SELECT secret IS NOT NULL AS enabled FROM mfa WHERE user_id=%s',(self.uid,)).fetchone()['enabled'])
        self.assertEqual(self.reset().status_code,200)
        audit=self.admin.get('/api/admin/activity?source=administration&event=mfa_reset').json
        self.assertEqual(audit['total'],1)
        self.assertEqual(audit['events'][0]['event'],'mfa_reset')

    def test_reset_revokes_capabilities_and_blocks_finances_until_new_factor(self):
        self.enable_user_mfa(); self.activate()
        old=self.user.get_cookie('mysold_session').value
        pending=app.test_client()
        challenge=self.post(pending,'auth/login', {'email':'person@example.test','password':fixture.USER_PASSWORD}).json['challenge']
        with connect() as db:
            user=db.execute('SELECT * FROM users WHERE id=%s',(self.uid,)).fetchone()
            password_ticket=issue_password_change(db,user)
        self.assertEqual(self.reset().status_code,200)
        self.assertIsNone(self.user.get('/api/auth/session').json['user'])
        self.assertEqual(self.post(pending,'auth/mfa/verify',{'challenge':challenge,'code':self.user_codes[0]}).status_code,401)
        self.assertEqual(self.post(pending,'auth/recovery/complete',{'challenge':password_ticket,
            'password':'Changed-User-Password-123!','confirmation':'Changed-User-Password-123!'}).status_code,401)
        login=self.post(self.user,'auth/login',{'email':'person@example.test','password':fixture.USER_PASSWORD})
        self.assertTrue(login.json['user']['mfaReconfigurationRequired'])
        self.assertLessEqual((datetime.fromisoformat(login.json['expiresAt'])-datetime.now(timezone.utc)).total_seconds(),900)
        restricted=self.user.get_cookie('mysold_session').value
        for route,data in (
            ('documents/get',{'path':'users/'+self.uid}),
            ('documents/query',{'path':'users/'+self.uid+'/accounts'}),
            ('documents/commit',{'operations':[],'requestId':'forged'}),
            ('shared/accounts',{'action':'list'}),('analysis/annual',{'year':2026}),
            ('auth/registration/complete',{'legalAccepted':True,'skipMfa':True}),
            ('auth/account/email',{'email':'bypass@example.test'}),('auth/mfa/disable',{}),
        ):
            result=self.post(self.user,route,data)
            self.assertEqual((result.status_code,result.json['code']),(403,'mfa-reconfiguration-required'),route)
        setup=self.post(self.user,'auth/mfa/setup',{}).json
        self.assertEqual(self.post(self.user,'auth/mfa/setup',{}).json['secret'],setup['secret'])
        self.assertNotEqual(setup['secret'],self.user_secret)
        code=totp.code_at(setup['secret'],int(time.time())//30)
        enabled=self.post(self.user,'auth/mfa/enable',{'code':code})
        self.assertEqual(enabled.status_code,200,enabled.json)
        self.assertFalse(enabled.json['user']['mfaReconfigurationRequired'])
        self.assertEqual(len(enabled.json['recovery_codes']),10)
        self.assertEqual(self.post(self.user,'documents/get',{'path':'users/'+self.uid}).status_code,200)
        for token in (old,restricted):
            replay=app.test_client(); replay.set_cookie('mysold_session',token)
            self.assertEqual(self.post(replay,'documents/get',{'path':'users/'+self.uid}).status_code,401)
        challenge=self.post(pending,'auth/login',{'email':'person@example.test','password':fixture.USER_PASSWORD}).json['challenge']
        self.assertEqual(self.post(pending,'auth/mfa/verify',{'challenge':challenge,'code':self.user_codes[0]}).status_code,401)

    def seed_recovery_content(self, frequency='always'):
        profile = dict(theme='Clair', languageCode='en', currencyCode='USD',
                       reconnectionFrequency=frequency, lockDelayMinutes=5,
                       pin=hashlib.sha256(b'654321').hexdigest(), hideAmounts=False)
        documents = {
            'accounts/main': dict(name='Recovery checking', balance=1234.56),
            'categories/food': dict(name='Groceries recovery', type='expense'),
            'transactions/grocery': dict(amount=17.25, type='expense',
                description='Preserved grocery purchase', fromAccountId='main',
                categoryId='food', date={'_type':'timestamp','value':'2026-12-10T12:00:00.000Z'}),
        }
        result = self.post(self.user, 'documents/commit', {'requestId':'3'*32,
            'operations': [dict(path='users/'+self.uid, action='update', data=profile)] + [
                dict(path='users/'+self.uid+'/'+path, action='set', data=value)
                for path,value in documents.items()]})
        self.assertEqual(result.status_code,200,result.json)
        return profile, documents

    def test_reconfiguration_preserves_data_preferences_pin_and_encryption_key(self):
        preferences, documents = self.seed_recovery_content()
        before_profile = self.post(self.user,'documents/get',{'path':'users/'+self.uid}).json['data']
        with connect() as db:
            before_key = db.execute('SELECT wrapped_key FROM user_data_keys WHERE user_id=%s',
                                    (self.uid,)).fetchone()['wrapped_key']
            before_password = db.execute('SELECT password_hash FROM users WHERE id=%s',
                                         (self.uid,)).fetchone()['password_hash']
        self.enable_user_mfa(); self.activate()
        self.assertEqual(self.reset().status_code,200)
        phone = app.test_client()
        login = self.post(phone,'auth/login',{'email':'person@example.test','password':fixture.USER_PASSWORD})
        self.assertTrue(login.json['user']['mfaReconfigurationRequired'])
        setup = self.post(phone,'auth/mfa/setup',{}).json
        # Returning from the authenticator or reloading does not change the setup.
        self.assertTrue(phone.get('/api/auth/session').json['user']['mfaReconfigurationRequired'])
        self.assertEqual(self.post(phone,'auth/mfa/setup',{}).json['secret'],setup['secret'])
        code = totp.code_at(setup['secret'],int(time.time())//30)
        enabled = self.post(phone,'auth/mfa/enable',{'code':code})
        self.assertEqual(enabled.status_code,200,enabled.json)
        self.assertFalse(enabled.json['user']['mfaReconfigurationRequired'])
        after = self.post(phone,'documents/get',{'path':'users/'+self.uid}).json['data']
        self.assertEqual({k:v for k,v in before_profile.items() if k!='lastConnection'},
                         {k:v for k,v in after.items() if k!='lastConnection'})
        for key,value in preferences.items():
            self.assertEqual(after[key],value,key)
        for path,expected in documents.items():
            actual = self.post(phone,'documents/get',{'path':'users/'+self.uid+'/'+path})
            self.assertEqual(actual.status_code,200,actual.json)
            for key,value in expected.items():
                self.assertEqual(actual.json['data'][key],value,path+'/'+key)
        with connect() as db:
            self.assertEqual(db.execute('SELECT wrapped_key FROM user_data_keys WHERE user_id=%s',
                                       (self.uid,)).fetchone()['wrapped_key'],before_key)
            self.assertEqual(db.execute('SELECT password_hash FROM users WHERE id=%s',
                                       (self.uid,)).fetchone()['password_hash'],before_password)
        # A subsequent login still requires the new factor and retains the PIN.
        self.assertEqual(self.post(phone,'auth/logout',{}).status_code,200)
        challenge = self.post(phone,'auth/login',{'email':'person@example.test',
            'password':fixture.USER_PASSWORD}).json['challenge']
        verified = self.post(phone,'auth/mfa/verify',{'challenge':challenge,
            'code':enabled.json['recovery_codes'][0]})
        self.assertEqual(verified.status_code,200,verified.json)
        self.assertEqual(self.post(phone,'documents/get',{'path':'users/'+self.uid}).json['data']['pin'],
                         preferences['pin'])

    def test_never_pin_setting_cannot_skip_forced_mfa_after_session_expiry(self):
        preferences, _ = self.seed_recovery_content(frequency='never')
        self.enable_user_mfa(); self.activate()
        self.assertEqual(self.reset().status_code,200)
        phone = app.test_client()
        credentials = {'email':'person@example.test','password':fixture.USER_PASSWORD}
        self.post(phone,'auth/login',credentials)
        self.post(phone,'auth/mfa/setup',{})
        with connect() as db:
            db.execute("UPDATE sessions SET expires_at=now()-interval '1 second' WHERE user_id=%s",(self.uid,))
        self.assertIsNone(phone.get('/api/auth/session').json['user'])
        self.assertEqual(self.post(phone,'auth/mfa/enable',{'code':'123456'}).status_code,401)
        self.assertTrue(self.post(phone,'auth/login',credentials).json['user']['mfaReconfigurationRequired'])
        self.assertEqual(self.post(phone,'documents/get',{'path':'users/'+self.uid}).status_code,403)
        setup = self.post(phone,'auth/mfa/setup',{}).json
        enabled = self.post(phone,'auth/mfa/enable',{
            'code':totp.code_at(setup['secret'],int(time.time())//30)})
        self.assertEqual(enabled.status_code,200,enabled.json)
        profile = self.post(phone,'documents/get',{'path':'users/'+self.uid}).json['data']
        for key,value in preferences.items():
            self.assertEqual(profile[key],value,key)

    def test_normal_login_clears_administrator_identity_and_cookie_replay(self):
        self.activate()
        token=self.admin.get_cookie('mysold_admin_session',path='/api').value
        result=self.post(self.admin,'auth/login',{'email':'person@example.test','password':fixture.USER_PASSWORD})
        self.assertIn('user',result.json)
        self.assertNotIn('admin',self.admin.get('/api/auth/session').json)
        self.assertEqual(self.admin.get('/api/admin/overview').status_code,401)
        replay=app.test_client(); replay.set_cookie('mysold_admin_session',token,path='/api')
        self.assertEqual(replay.get('/api/admin/overview').status_code,401)

    def test_logout_revokes_both_roles_and_legacy_cookie_paths(self):
        self.activate()
        root=self.admin.get_cookie('mysold_admin_session',path='/api').value
        second=app.test_client()
        ticket=self.post(second,'auth/login',{'email':fixture.ADMIN,'password':fixture.PASSWORD}).json['challenge']
        self.post(second,'auth/mfa/verify',{'challenge':ticket,'code':self.admin_codes[0]})
        legacy=second.get_cookie('mysold_admin_session',path='/api').value
        self.admin.set_cookie('mysold_admin_session',legacy,path='/api/admin')
        self.assertEqual(self.post(self.admin,'admin/logout',{}).status_code,200)
        self.assertIsNone(self.admin.get('/api/auth/session').json['user'])
        for token in (root,legacy):
            replay=app.test_client(); replay.set_cookie('mysold_admin_session',token,path='/api')
            self.assertEqual(replay.get('/api/admin/overview').status_code,401)

    def test_reserved_admin_email_cannot_be_claimed_after_registration(self):
        result=self.post(self.user,'auth/account/email',{'password':fixture.USER_PASSWORD,'email':fixture.ADMIN})
        self.assertEqual((result.status_code,result.json['code']),(409,'reserved-email'))
        pending=app.test_client()
        self.post(pending,'auth/register',{'email':'pending@example.test','password':fixture.USER_PASSWORD})
        result=self.post(pending,'auth/registration',{'email':fixture.ADMIN,'password':fixture.USER_PASSWORD})
        self.assertEqual((result.status_code,result.json['code']),(409,'reserved-email'))

    def test_cross_user_paths_roles_and_injection_do_not_disclose_data(self):
        other=app.test_client()
        uid=self.post(other,'auth/register',{'email':'other@example.test','password':fixture.USER_PASSWORD}).json['user']['uid']
        with connect() as db:
            db.execute('UPDATE users SET registration_complete=true WHERE id=%s',(uid,))
        for path in ('users/'+uid, 'users/'+uid+'/accounts/private',
                     'users/'+self.uid+'/../'+uid, 'users/'+self.uid+'%2faccounts%2fprivate'):
            self.assertIn(self.post(self.user,'documents/get',{'path':path}).status_code,(400,403))
        self.assertEqual(self.post(self.user,'documents/query',{'path':'users/'+uid+'/accounts'}).status_code,403)
        self.assertEqual(self.post(self.user,'documents/commit',{'requestId':'1'*32,'operations':[
            {'path':'users/'+uid,'action':'update','data':{'firstName':'stolen'}}]}).status_code,403)
        self.assertEqual(self.post(self.user,'documents/commit',{'requestId':'2'*32,'operations':[
            {'path':'users/'+self.uid,'action':'update','data':{'role':'admin'}}]}).status_code,400)
        cookie=self.user.get_cookie('mysold_session').value
        self.user.set_cookie('mysold_admin_session',cookie,path='/api')
        for route in ('overview','users','activity'):
            self.assertEqual(self.user.get('/api/admin/'+route+'?search=%27%20OR%201=1--').status_code,401)
        self.assertIsNone(self.user.get('/api/auth/session').json.get('admin'))
