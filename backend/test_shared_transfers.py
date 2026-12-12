import os
import secrets
import unittest
from concurrent.futures import ThreadPoolExecutor
from app import app, connect, migrate

HEADERS = {'Origin': 'http://localhost:28086', 'X-MySold-Request': '1'}


class SharedTransferTests(unittest.TestCase):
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
            db.execute('DELETE FROM shared_accounts')
            db.execute('DELETE FROM rate_limits')
        self.alice, self.bob, self.outsider = [app.test_client() for _ in range(3)]
        self.ids = {}
        for client, name in [(self.alice, 'Alice'), (self.bob, 'Bob'), (self.outsider, 'Other')]:
            r = self.call(client, 'auth/register', email=name.lower()+'@example.test', password='Shared-Password-123!',
                          profile=dict(firstName=name, currencyCode='EUR'))
            uid = r.json['user']['uid']
            with connect() as db:
                db.execute('UPDATE users SET registration_complete=true WHERE id=%s', (uid,))
            self.ids[client] = uid
            self.call(client, 'documents/commit', requestId=secrets.token_hex(16),
                      operations=[dict(path='users/'+uid+'/accounts/personal', action='set',
                                       data=dict(name=name+' private bank', balance=100))])
        self.account = self.call(self.alice, 'shared/accounts', action='create', name='House', currencyCode='EUR').json['id']
        token = self.call(self.alice, 'shared/accounts', action='invite', accountId=self.account, role='editor').json['token']
        self.call(self.bob, 'shared/accounts', action='claim', token=token)
        pending = self.call(self.alice, 'shared/accounts', action='detail', accountId=self.account).json['pending'][0]['id']
        self.call(self.alice, 'shared/accounts', action='approve', accountId=self.account, invitationId=pending)

    def call(self, client, route, status=200, **data):
        r = client.post('/api/'+route, headers=HEADERS, json=data)
        self.assertEqual(r.status_code, status, r.json)
        return r

    def transfer(self, client=None, status=200, **changes):
        data = dict(action='create', accountId=self.account, requestId=secrets.token_hex(16),
                    personalAccountId='personal', amountCents=2500, direction='to-shared', date='2026-12-01')
        data.update(changes)
        return self.call(client or self.alice, 'shared/transfers', status=status, **data)

    def balances(self, client=None):
        client = client or self.alice
        private = self.call(client, 'documents/get', path='users/'+self.ids[client]+'/accounts/personal').json['data']['balance']
        shared = self.call(client, 'shared/accounts', action='detail', accountId=self.account).json['account']['balanceCents']
        return round(private*100), shared

    def test_create_update_delete_are_atomic_and_private(self):
        ident = secrets.token_hex(16)
        self.transfer(requestId=ident)
        self.assertEqual(self.balances(), (7500, 2500))
        guest = self.call(self.bob, 'shared/accounts', action='month', year=2026, month=12).json
        self.assertNotIn('private bank', str(guest))
        self.assertNotIn('personalAccountId', str(guest))
        self.assertTrue(guest['entries'][0]['linkedTransfer'])
        self.assertFalse(guest['entries'][0]['ownTransfer'])
        own = self.call(self.alice, 'shared/accounts', action='month', year=2026, month=12).json
        self.assertTrue(own['entries'][0]['ownTransfer'])
        self.transfer(action='update', entryId=ident, amountCents=4000, date='2026-11-15')
        self.assertEqual(self.balances(), (6000, 4000))
        self.assertEqual(self.call(self.alice, 'shared/accounts', action='account-month',
            accountId=self.account, year=2026, month=12).json['entries'], [])
        self.transfer(action='delete', entryId=ident)
        self.assertEqual(self.balances(), (10000, 0))
        self.assertIsNone(self.call(self.alice, 'documents/get',
            path='users/'+self.ids[self.alice]+'/transactions/'+ident).json['data'])
        self.transfer(requestId=ident)
        self.assertEqual(self.balances(), (10000, 0), 'Retry after deletion must not recreate the transfer')

    def test_foreign_members_and_legacy_routes_cannot_edit_the_private_side(self):
        ident = secrets.token_hex(16)
        self.transfer(self.bob, requestId=ident)
        self.transfer(self.alice, action='delete', entryId=ident, status=403)
        self.transfer(self.outsider, status=403)
        for action in ('save-entry', 'delete-entry'):
            self.call(self.alice, 'shared/accounts', action=action, accountId=self.account,
                      entryId=ident, kind='expense', amountCents=100, date='2026-12-01', status=409)
        for action in ('update', 'delete'):
            self.call(self.bob, 'documents/commit', requestId=secrets.token_hex(16),
                      operations=[dict(path='users/'+self.ids[self.bob]+'/transactions/'+ident, action=action,
                                       data=dict(amount=1))], status=409)
        self.call(self.alice, 'shared/accounts', action='set-role', accountId=self.account,
                  memberId=self.ids[self.bob], role='reader')
        self.transfer(self.bob, action='delete', entryId=ident, status=403)
        self.assertEqual(self.balances(self.bob), (7500, 2500))

    def test_insufficient_funds_roll_back_both_ledgers_and_retry_is_idempotent(self):
        self.transfer(amountCents=10001, status=409)
        self.assertEqual(self.balances(), (10000, 0))
        ident = secrets.token_hex(16)
        self.transfer(requestId=ident)
        self.transfer(requestId=ident, amountCents=9000)
        self.assertEqual(self.balances(), (7500, 2500))
        self.transfer(direction='to-personal', amountCents=2501, status=409)
        self.assertEqual(self.balances(), (7500, 2500))
        self.transfer(direction='to-personal', amountCents=2500)
        self.assertEqual(self.balances(), (10000, 0))
        self.call(self.alice, 'shared/accounts', action='archive', accountId=self.account)
        self.transfer(status=409)

    def test_currency_managed_accounts_and_personal_scope_are_validated(self):
        uid = self.ids[self.alice]
        self.call(self.alice, 'documents/commit', requestId=secrets.token_hex(16),
                  operations=[dict(path='users/'+uid+'/accounts/managed', action='set',
                                   data=dict(name='Invest', managedByInvestments=True, balance=0))])
        self.transfer(personalAccountId='managed', status=400)
        self.transfer(personalAccountId='users/'+self.ids[self.bob]+'/accounts/personal', status=400)
        self.transfer(personalAccountId='shared:'+self.account, status=400)
        self.transfer(amountCents=True, status=400)
        self.call(self.alice, 'documents/commit', requestId=secrets.token_hex(16),
                  operations=[dict(path='users/'+uid, action='update', data=dict(currencyCode='USD'))])
        self.transfer(status=400)
        self.assertEqual(self.balances(), (10000, 0))

    def test_concurrent_withdrawals_never_overdraw_the_shared_account(self):
        self.transfer(amountCents=3000)
        def withdraw(client):
            token = client.get_cookie('mysold_session').value
            with app.test_client() as concurrent:
                concurrent.set_cookie('mysold_session', token)
                return concurrent.post('/api/shared/transfers', headers=HEADERS, json=dict(
                    action='create', accountId=self.account, requestId=secrets.token_hex(16),
                    personalAccountId='personal', amountCents=2500, direction='to-personal', date='2026-12-02')).status_code
        with ThreadPoolExecutor(max_workers=2) as pool:
            self.assertEqual(sorted(pool.map(withdraw, [self.alice, self.bob])), [200, 409])
        alice, shared = self.balances()
        bob, _ = self.balances(self.bob)
        self.assertEqual(shared, 500)
        self.assertEqual(alice + bob + shared, 20000)

    def test_private_annual_analysis_cache_follows_the_transfer(self):
        def analysis():
            return next(e for e in self.call(self.alice, 'analysis/annual', year=2026).json['entities']
                        if e['path'] == 'accounts/personal')
        self.assertEqual(analysis()['current'], 100)
        ident = secrets.token_hex(16)
        self.transfer(requestId=ident)
        row = analysis()
        self.assertEqual((row['current'], row['opening'], row['netFlows']), (75, 100, -25))
        self.transfer(action='delete', entryId=ident)
        self.assertEqual(analysis()['current'], 100)

    def test_crediting_an_overdrawn_destination_is_allowed(self):
        self.account = self.call(self.alice, 'shared/accounts', action='create',
            name='Overdrawn', currencyCode='EUR', openingBalanceCents=-2000).json['id']
        self.transfer(amountCents=1000)
        self.assertEqual(self.balances(), (9000, -1000))
        self.transfer(direction='to-personal', amountCents=1, status=409)
        self.transfer(amountCents=2000)
        self.call(self.alice, 'documents/commit', requestId=secrets.token_hex(16),
            operations=[dict(path='users/'+self.ids[self.alice]+'/accounts/personal',
                             action='update', data=dict(balance=-100))])
        self.transfer(direction='to-personal', amountCents=500)
        self.assertEqual(self.balances(), (-9500, 500))

    def test_calendar_date_is_saved_in_the_personal_account_timezone(self):
        for offset, timestamp in [(60, '2026-11-30T23:00:00.000Z'), (-480, '2026-12-01T08:00:00.000Z')]:
            ident = secrets.token_hex(16)
            self.transfer(requestId=ident, amountCents=100, utcOffsetMinutes=offset)
            document = self.call(self.alice, 'documents/get',
                path='users/'+self.ids[self.alice]+'/transactions/'+ident).json['data']
            self.assertEqual(document['date']['value'], timestamp)
        self.transfer(amountCents=1, utcOffsetMinutes=841, status=400)
        self.assertEqual(self.balances(), (9800, 200))
