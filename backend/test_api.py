"""Integration tests against an isolated PostgreSQL database ending in _test."""
import os
import secrets
import unittest
from concurrent.futures import ThreadPoolExecutor
from app import app, connect, migrate

HEADERS = {'X-MySold-Request': '1', 'Origin': 'http://localhost:28085'}
PASSWORD = 'Test-password-123!'
DATE = {'_type': 'timestamp', 'value': '2026-10-22T12:00:00.000Z'}


class ApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not os.environ.get('POSTGRES_DB', '').endswith('_test'):
            raise RuntimeError('Tests require a separate database ending in _test.')
        os.environ['COOKIE_SECURE'] = 'false'
        os.environ['APP_ORIGIN'] = 'http://localhost:28085'
        migrate()

    def setUp(self):
        with connect() as db:
            db.execute('DELETE FROM users')
            db.execute('DELETE FROM rate_limits')
        self.client = app.test_client()
        self.uid = self.register(self.client, 'first@example.test')
        self.other = app.test_client()
        self.other_uid = self.register(self.other, 'second@example.test')

    def register(self, client, email):
        response = client.post('/api/auth/register', json={
            'email': email, 'password': PASSWORD, 'profile': {'firstName': 'Test', 'pin': 'a'*64},
        }, headers=HEADERS)
        self.assertEqual(response.status_code, 200, response.json)
        self.assertIn('HttpOnly', response.headers['Set-Cookie'])
        # These fixtures represent existing, fully onboarded accounts. The new
        # registration lifecycle is exercised separately in test_registration.
        with connect() as db:
            db.execute('UPDATE users SET registration_complete=true WHERE id=%s', (response.json['user']['uid'],))
        return response.json['user']['uid']

    def path(self, path, uid=None):
        return 'users/' + (uid or self.uid) + ('' if path == 'user' else '/' + path)

    def operation(self, path, data=None, action='set'):
        return {'path': self.path(path), 'action': action, 'data': data or {}}

    def commit(self, operations, client=None, request_id=None):
        return (client or self.client).post('/api/documents/commit', headers=HEADERS,
            json={'operations': operations, 'requestId': request_id or secrets.token_hex(16)})

    def get(self, path, client=None):
        response = (client or self.client).post('/api/documents/get', headers=HEADERS, json={'path': self.path(path)})
        self.assertEqual(response.status_code, 200, response.json)
        return response.json['data']

    def seed(self):
        result = self.commit([
            self.operation('accounts/cash', {'name': 'Cash', 'balance': 100}),
            self.operation('accounts/holding', {'name': 'Titres', 'balance': 0, 'managedByInvestments': True}),
            self.operation('categories/expense', {'name': 'Courses', 'type': 'expense'}),
            self.operation('categories/income', {'name': 'Salaire', 'type': 'income'}),
            self.operation('investments/gold', {'name': 'Or', 'balance': 0, 'holdingAccountId': 'holding'}),
        ])
        self.assertEqual(result.status_code, 200, result.json)

    def test_authentication_and_cross_user_isolation(self):
        anonymous = app.test_client()
        self.assertEqual(anonymous.post('/api/documents/get', headers=HEADERS, json={'path': self.path('user')}).status_code, 401)
        self.assertEqual(self.other.post('/api/documents/get', headers=HEADERS, json={'path': self.path('user')}).status_code, 403)

    def test_shared_account_permissions_invitation_and_balances(self):
        def shared(action, client=None, **data):
            return (client or self.client).post('/api/shared/accounts', headers=HEADERS,
                json={'action': action, **data})

        def call(action, client=None, **data):
            response = shared(action, client, **data)
            self.assertEqual(response.status_code, 200, response.json)
            return response.json

        account = call('create', name='Household', currencyCode='EUR')['id']
        second = call('create', name='Private shared ledger', currencyCode='EUR')['id']
        self.assertEqual(shared('detail', self.other, accountId=account).status_code, 403)
        self.assertEqual(shared('detail', app.test_client(), accountId=account).status_code, 401)
        token = call('invite', accountId=account, role='reader')['token']
        call('claim', self.other, token=token)
        self.assertEqual(shared('claim', self.other, token=token).status_code, 409)
        self.assertEqual(shared('detail', self.other, accountId=account).status_code, 403)
        pending = call('detail', accountId=account)['pending'][0]
        self.assertEqual(shared('approve', accountId=second, invitationId=pending['id']).status_code, 404)
        call('approve', accountId=account, invitationId=pending['id'])
        self.assertEqual(shared('claim', self.other, token=token).status_code, 404)
        details = call('detail', self.other, accountId=account)
        self.assertEqual(details['account']['role'], 'reader')
        self.assertEqual(details['members'], [])
        self.assertEqual([a['id'] for a in call('list', self.other)['accounts']], [account])
        self.assertEqual(shared('detail', self.other, accountId=second).status_code, 403)
        entry = dict(accountId=account, kind='expense', amountCents=4000,
                     date='2026-12-01', description='Groceries', requestId=secrets.token_hex(16))
        self.assertEqual(shared('save-entry', self.other, **entry).status_code, 403)
        self.assertEqual(shared('invite', self.other, accountId=account, role='editor').status_code, 403)
        call('revoke', accountId=account, memberId=self.other_uid)
        self.assertEqual(shared('detail', self.other, accountId=account).status_code, 403)
        self.assertEqual(shared('account-month', self.other, accountId=account,
                                year=2026, month=12, actorId='1'*24).status_code, 403)
        token = call('invite', accountId=account, role='editor')['token']
        call('claim', self.other, token=token)
        call('approve', accountId=account, invitationId=call('detail', accountId=account)['pending'][0]['id'])
        call('save-entry', self.other, **entry)
        call('save-entry', self.other, **entry)
        self.assertEqual(call('detail', accountId=account)['account']['balanceCents'], -4000)
        self.assertEqual(shared('archive', accountId=account).status_code, 409)
        self.assertEqual(shared('delete-entry', accountId=second, entryId=entry['requestId']).status_code, 404)
        call('save-entry', self.other, **dict(entry, entryId=entry['requestId'], amountCents=4500))
        self.assertEqual(call('detail', accountId=account)['account']['balanceCents'], -4500)
        self.assertEqual(shared('revoke', self.other, accountId=account, memberId=self.uid).status_code, 403)
        call('transfer-owner', accountId=account, memberId=self.other_uid)
        self.assertEqual(call('detail', self.other, accountId=account)['account']['role'], 'owner')
        call('revoke', self.other, accountId=account, memberId=self.uid)
        self.assertEqual(shared('detail', accountId=account).status_code, 403)
        self.assertEqual(len(call('detail', self.other, accountId=account, year=2026)['entries']), 1)
        call('delete-entry', self.other, accountId=account, entryId=entry['requestId'])
        self.assertEqual(shared('delete', self.other, accountId=account).status_code, 409)
        call('archive', self.other, accountId=account)
        self.assertEqual(shared('save-entry', self.other, **entry).status_code, 409)
        self.assertEqual(shared('update-info', self.other, accountId=account, name='New').status_code, 409)

    def test_shared_month_only_lists_visible_accounts_and_selected_dates(self):
        def call(action, client=None, **data):
            response = (client or self.client).post('/api/shared/accounts', headers=HEADERS,
                json={'action': action, **data})
            self.assertEqual(response.status_code, 200, response.json)
            return response.json

        account = call('create', name='Household', currencyCode='EUR')['id']
        other_account = call('create', name='Not shared with the guest', currencyCode='USD')['id']
        for account_id, date, label in [
            (account, '2026-11-30', 'Previous month'),
            (account, '2026-12-01', 'Visible'),
            (account, '2027-01-01', 'Next month'),
            (other_account, '2026-12-01', 'Private'),
        ]:
            call('save-entry', accountId=account_id, kind='expense', amountCents=125,
                 requestId=secrets.token_hex(16), date=date, description=label)
        call('claim', self.other, token=call('invite', accountId=account, role='reader')['token'])
        self.assertEqual(call('month', self.other, year=2026, month=12), {'accounts': [], 'entries': []})
        call('approve', accountId=account, invitationId=call('detail', accountId=account)['pending'][0]['id'])
        result = call('month', self.other, year=2026, month=12)
        self.assertEqual([(a['id'], a['role']) for a in result['accounts']], [(account, 'reader')])
        self.assertEqual([entry['amountCents'] for entry in result['entries']], [125])
        self.assertEqual(result['entries'][0]['description'], '')
        call('revoke', accountId=account, memberId=self.other_uid)
        self.assertEqual(call('month', self.other, year=2026, month=12), {'accounts': [], 'entries': []})

    def test_shared_opening_balance_is_not_a_transaction(self):
        def call(action, **data):
            return self.client.post('/api/shared/accounts', headers=HEADERS,
                json={'action': action, **data})

        for invalid in [True, 1.5, '1200', 100_000_000_001, -100_000_000_001]:
            self.assertEqual(call('create', name='Household', currencyCode='EUR',
                                  openingBalanceCents=invalid).status_code, 400)
        for opening in [120_045, -2_915, 0]:
            created = call('create', name='Household', currencyCode='EUR',
                           description='  Existing joint account  ', openingBalanceCents=opening)
            self.assertEqual(created.status_code, 200, created.json)
            account_id = created.json['id']
            detail = call('detail', accountId=account_id, year=2026).json
            self.assertEqual(detail['account']['description'], 'Existing joint account')
            self.assertEqual(detail['account']['openingBalanceCents'], opening)
            self.assertEqual(detail['account']['balanceCents'], opening)
            self.assertEqual(detail['entries'], [])
            entry_id = secrets.token_hex(16)
            self.assertEqual(call('save-entry', accountId=account_id, requestId=entry_id,
                                  kind='income', amountCents=250, date='2026-12-01').status_code, 200)
            detail = call('detail', accountId=account_id, year=2026).json
            self.assertEqual(detail['account']['balanceCents'], opening + 250)
            self.assertEqual(detail['account']['openingBalanceCents'], opening)
            self.assertEqual(len(detail['entries']), 1)

    def test_shared_reporting_roles_and_per_member_private_fields(self):
        def result(client, action, **data):
            return client.post('/api/shared/accounts', headers=HEADERS,
                json={'action': action, **data})

        def call(client, action, **data):
            response = result(client, action, **data)
            self.assertEqual(response.status_code, 200, response.json)
            return response.json

        owner, guest = self.client, self.other
        self.assertEqual(self.commit([self.operation('user', {'firstName': 'Alice'}, 'update'),
                                      self.operation('categories/owner', {'name': 'Alice private', 'type': 'expense'})]).status_code, 200)
        self.assertEqual(self.commit([
            dict(path=self.path('user', self.other_uid), action='update', data={'firstName': 'Bob'}),
            dict(path=self.path('categories/guest', self.other_uid), action='set',
                 data={'name': 'Bob private', 'type': 'expense'}),
        ], client=guest).status_code, 200)
        scope = {'accountId': call(owner, 'create', name='House', currencyCode='EUR')['id']}
        self.assertEqual(result(guest, 'account-month', year=2026, month=12, **scope).status_code, 403)
        call(guest, 'claim', token=call(owner, 'invite', role='editor', **scope)['token'])
        invite = call(owner, 'detail', **scope)['pending'][0]['id']
        call(owner, 'approve', invitationId=invite, **scope)

        a = dict(kind='expense', date='2026-12-05', amountCents=4500, description='private Alice',
                 categoryId='owner', **scope)
        a_id = secrets.token_hex(16)
        call(owner, 'save-entry', requestId=a_id, **a)
        call(guest, 'save-entry', requestId=secrets.token_hex(16), kind='income',
             date='2026-12-08', amountCents=8100, **scope)
        call(guest, 'save-entry', **dict(a, entryId=a_id, amountCents=4600,
                                        description='private Bob', categoryId='guest'))
        self.assertEqual(result(guest, 'save-entry', **dict(a, entryId=a_id)).status_code, 400)
        for client, category, note in [(owner, 'owner', 'private Alice'), (guest, 'guest', 'private Bob')]:
            month = call(client, 'month', year=2026, month=12)
            entry = next(e for e in month['entries'] if e['id'] == a_id)
            self.assertEqual((entry['categoryId'], entry['description'], entry['actorName']), (category, note, 'Alice'))
            detail = call(client, 'detail', year=2026, **scope)
            self.assertEqual(detail['account']['balanceCents'], 3500)
            self.assertTrue(all('description' not in e and 'categoryId' not in e for e in detail['entries']))
            self.assertEqual({row['actorName']: (row['incomeCents'], row['expenseCents']) for row in detail['totals']},
                             {'Alice': (0, 4600), 'Bob': (8100, 0)})
            for row in detail['totals']:
                for field in ('incomeCents', 'expenseCents'):
                    self.assertEqual(row['monthly'][field], [0]*11 + [row[field]])
            if client is owner:
                self.assertEqual({m['actorId'] for m in detail['members']},
                                 {r['actorId'] for r in detail['totals']})
        self.assertEqual(call(owner, 'detail', year=2025, **scope)['totals'], [])
        self.assertEqual(result(guest, 'update-info', name='Intruder', **scope).status_code, 403)
        call(owner, 'update-info', name='Maison', description='Visible to members', **scope)
        renamed = call(guest, 'detail', year=2026, **scope)['account']
        self.assertEqual((renamed['name'], renamed['description'], renamed['balanceCents']),
                         ('Maison', 'Visible to members', 3500))
        self.assertEqual(result(guest, 'set-role', memberId=self.uid, role='reader', **scope).status_code, 403)
        call(owner, 'set-role', memberId=self.other_uid, role='reader', **scope)
        self.assertEqual(result(guest, 'save-entry', **dict(a, entryId=a_id)).status_code, 403)
        old_rows = call(guest, 'account-month', year=2026, month=12, **scope)['entries']
        self.assertEqual(len(old_rows), 2)
        for r in old_rows:
            scoped = call(guest, 'account-month', year=2026, month=12, actorId=r['actorId'], **scope)
            self.assertEqual(scoped['entries'], [r])
        self.assertTrue(all(not r['sharedDescription'] and 'categoryId' not in r and
                            'description' not in r for r in old_rows))
        new_id = secrets.token_hex(16)
        call(owner, 'save-entry', requestId=new_id, kind='expense', amountCents=1200,
             date='2026-11-30', sharedDescription='Électricité', categoryId='owner', **scope)
        for client in (owner, guest):
            selected = call(client, 'account-month', year=2026, month=11, **scope)['entries']
            self.assertEqual([(r['id'], r['actorName'], r['sharedDescription']) for r in selected],
                             [(new_id, 'Alice', 'Électricité')])
            self.assertEqual(call(client, 'month', year=2026, month=11)['entries'][0]['description'],
                             'Électricité')
            self.assertEqual(call(client, 'detail', year=2026, includeEntries=False, **scope)['entries'], [])
        from shared_accounts import shared_scope
        with connect() as db, shared_scope(db, self.other_uid):
            private_rows = db.execute('SELECT user_id FROM shared_entry_private WHERE entry_id=%s', (a_id,)).fetchall()
            self.assertEqual(private_rows, [{'user_id': self.other_uid}])

    def test_shared_database_role_only_reads_memberships(self):
        from shared_accounts import shared_scope

        account = self.client.post('/api/shared/accounts', headers=HEADERS,
            json={'action': 'create', 'name': 'Household', 'currencyCode': 'EUR'}).json['id']
        with connect() as db, shared_scope(db, self.other_uid):
            self.assertEqual(db.execute('SELECT id FROM shared_accounts WHERE id=%s', (account,)).fetchall(), [])
            permission = db.execute("SELECT has_table_privilege(current_user, 'documents', 'SELECT') AS allowed").fetchone()
            self.assertFalse(permission['allowed'])
            for column in ('account_id', 'entry_id', 'user_id'):
                self.assertFalse(db.execute("SELECT has_column_privilege(current_user, 'shared_entry_private', %s, 'UPDATE') AS allowed",
                                            (column,)).fetchone()['allowed'])
        with connect() as db:
            row = db.execute('SELECT * FROM shared_accounts WHERE id=%s', (account,)).fetchone()
            self.assertNotIn(b'Household', bytes(row['sealed_data']))
        self.assertEqual(self.other.post('/api/documents/commit', headers=HEADERS, json={
            'requestId': secrets.token_hex(16), 'operations': [self.operation('user', {'firstName': 'Stolen'})],
        }).status_code, 403)
        self.assertEqual(self.get('user')['firstName'], 'Test')

    def test_investment_categories_are_private_and_deletion_is_protected(self):
        self.seed()
        def cat(ident, name):
            return {'id': ident, 'name': name, 'color': 0xff77b8ae, 'icon': 0xe047}
        custom = 'a' * 32
        catalog = [cat('other', 'Autres'), cat(custom, 'Métaux précieux')]
        self.assertEqual(self.commit([self.operation('user', {'investmentCategories': catalog}, 'update')]).status_code, 200)
        self.assertEqual(self.get('user')['investmentCategories'], catalog)
        other_profile = self.other.post('/api/documents/get', headers=HEADERS,
            json={'path': self.path('user', self.other_uid)})
        self.assertNotIn('investmentCategories', other_profile.json['data'])
        self.assertEqual(self.commit([self.operation('investments/gold', {'investmentType': custom}, 'update')]).status_code, 200)
        blocked = self.commit([self.operation('user', {'investmentCategories': catalog[:1]}, 'update')])
        self.assertEqual(blocked.status_code, 409, blocked.json)
        self.assertEqual(self.get('user')['investmentCategories'], catalog)
        self.assertEqual(self.commit([self.operation('investments/gold', {'investmentType': 'other'}, 'update'),
                                     self.operation('user', {'investmentCategories': catalog[:1]}, 'update')]).status_code, 200)
        self.assertEqual(self.get('accounts/holding')['balance'], 0)
        invalid = self.commit([self.operation('investments/gold', {'investmentType': custom}, 'update')])
        self.assertEqual(invalid.status_code, 400)
        invalid = self.commit([self.operation('user', {'investmentCategories': []}, 'update')])
        self.assertEqual(invalid.status_code, 400)

    def test_csrf_and_unknown_collections(self):
        self.assertEqual(self.client.post('/api/auth/logout', json={}).status_code, 403)
        self.assertEqual(self.client.post('/api/auth/logout', headers={'Origin': 'https://example.test'}, json={}).status_code, 403)
        self.assertEqual(self.client.post('/api/auth/logout', headers={'X-MySold-Request': '1'}, json={}).status_code, 403)
        self.assertEqual(self.client.post('/api/auth/logout', headers={**HEADERS, 'Origin': 'https://evil.test'}, json={}).status_code, 403)
        self.assertEqual(self.commit([self.operation('../secrets', {})]).status_code, 400)

    def test_public_credentials_validate_types_lengths_and_json_before_authentication(self):
        for data in ({'email': [], 'password': PASSWORD},
                     {'email': 'not-an-email', 'password': PASSWORD},
                     {'email': 'valid@example.test', 'password': 'short'},
                     {'email': 'valid@example.test', 'password': 'x' * 257}):
            with self.subTest(data=data):
                self.assertEqual(app.test_client().post('/api/auth/login', headers=HEADERS, json=data).status_code, 400)
        self.assertEqual(app.test_client().post('/api/auth/login', headers=HEADERS, json=[]).status_code, 400)
        response = app.test_client().post('/api/auth/login', headers=HEADERS,
                                         data=b'x' * (4 * 1024 * 1024 + 1), content_type='application/json')
        self.assertEqual(response.status_code, 413)
        self.assertEqual(response.headers['Cache-Control'], 'no-store')

    def test_login_rate_limit_persists_across_new_browser_sessions(self):
        for _ in range(15):
            response = app.test_client().post('/api/auth/login', headers=HEADERS,
                                             json={'email': 'nonexistent@example.test', 'password': PASSWORD})
            self.assertEqual(response.status_code, 401)
        response = app.test_client().post('/api/auth/login', headers=HEADERS,
                                         json={'email': 'nonexistent@example.test', 'password': PASSWORD})
        self.assertEqual(response.status_code, 429)
        self.assertNotIn('Set-Cookie', response.headers)

    def test_https_login_uses_a_secure_session_and_logout_invalidates_it(self):
        from unittest.mock import patch
        with patch.dict(os.environ, {'APP_ORIGIN': 'https://mysold.ydoxide.fr'}):
            client = app.test_client()
            headers = {**HEADERS, 'Origin': 'https://mysold.ydoxide.fr'}
            response = client.post('/api/auth/login', headers=headers,
                                   json={'email': 'first@example.test', 'password': PASSWORD})
            self.assertEqual(response.status_code, 200)
            for flag in ('HttpOnly', 'Secure', 'SameSite=Strict'):
                self.assertIn(flag, response.headers['Set-Cookie'])
            token = client.get_cookie('mysold_session').value
            self.assertEqual(client.post('/api/auth/logout', headers=headers, json={}).status_code, 200)
            stolen = app.test_client()
            stolen.set_cookie('mysold_session', token)
            self.assertIsNone(stolen.get('/api/auth/session').json['user'])

    def test_batch_rollback_insufficient_funds_and_idempotency(self):
        self.seed()
        operations = [self.operation('accounts/cash', {'balance': {'_op': 'increment', 'value': -150}}, 'update')]
        self.assertEqual(self.commit(operations).status_code, 409)
        self.assertEqual(self.get('accounts/cash')['balance'], 100)
        request_id = secrets.token_hex(16)
        operations[0]['data']['balance']['value'] = -29.14
        self.assertEqual(self.commit(operations, request_id=request_id).status_code, 200)
        self.assertEqual(self.commit(operations, request_id=request_id).status_code, 200)
        self.assertEqual(self.get('accounts/cash')['balance'], 70.86)

    def test_links_and_protected_deletion(self):
        self.seed()
        transaction = {'amount': 10, 'date': DATE, 'type': 'expense', 'fromAccountId': 'cash', 'categoryId': 'expense'}
        self.assertEqual(self.commit([self.operation('transactions/t1', transaction)]).status_code, 200)
        account_error = self.commit([self.operation('accounts/cash', action='delete')])
        self.assertEqual(account_error.status_code, 409)
        self.assertIn('compte est utilisé par des transactions', account_error.json['message'])
        category_error = self.commit([self.operation('categories/expense', action='delete')])
        self.assertEqual(category_error.status_code, 409)
        self.assertIn('Réaffectez les transactions', category_error.json['message'])
        holding_error = self.commit([self.operation('accounts/holding', action='delete')])
        self.assertEqual(holding_error.status_code, 409)
        self.assertIn('compte support', holding_error.json['message'])
        transaction['fromAccountId'] = 'missing'
        self.assertEqual(self.commit([self.operation('transactions/t2', transaction)]).status_code, 400)
        self.assertIsNone(self.get('transactions/t2'))

    def test_archived_category_keeps_history_and_blocks_new_use(self):
        self.seed()
        category = 'categories/expense'
        transaction = {'amount': 10, 'date': DATE, 'type': 'expense',
                       'fromAccountId': 'cash', 'categoryId': 'expense'}
        self.assertEqual(self.commit([self.operation('transactions/t1', transaction)]).status_code, 200)
        self.assertEqual(self.commit([self.operation(category, {'archived': True}, 'update')]).status_code, 200)
        self.assertEqual(self.get('transactions/t1')['categoryId'], 'expense')
        self.assertEqual(self.get(category)['name'], 'Courses')
        self.assertEqual(self.commit([self.operation('transactions/t1', {'description': 'Note'}, 'update')]).status_code, 200)
        response = self.commit([self.operation('transactions/t1', {'amount': 11}, 'update')])
        self.assertEqual(response.json['code'], 'archived')
        response = self.commit([self.operation('transactions/t2', transaction)])
        self.assertEqual(response.json['code'], 'archived')
        self.assertIsNone(self.get('transactions/t2'))
        self.assertEqual(self.commit([self.operation(category, action='delete')]).json['code'], 'in-use')
        self.assertEqual(self.commit([self.operation(category, {'archived': False}, 'update')]).status_code, 200)
        self.assertEqual(self.commit([self.operation('transactions/t2', transaction)]).status_code, 200)

    def test_archive_balances_dependencies_and_unused_delete(self):
        self.seed()
        archive = {'archived': True}
        restore = {'archived': False}
        cash, holding, gold = 'accounts/cash', 'accounts/holding', 'investments/gold'
        self.assertEqual(self.commit([self.operation(cash, archive, 'update')]).json['code'], 'nonzero-balance')
        self.assertEqual(self.commit([self.operation(holding, archive, 'update')]).json['code'], 'in-use')
        self.assertEqual(self.commit([self.operation(gold, archive, 'update'),
                                      self.operation(holding, archive, 'update')]).status_code, 200)
        self.assertEqual(self.commit([self.operation(gold, restore, 'update')]).json['code'], 'archived')
        self.assertEqual(self.commit([self.operation(holding, restore, 'update'),
                                      self.operation(gold, restore, 'update')]).status_code, 200)
        self.assertEqual(self.commit([self.operation(gold, action='delete'),
                                      self.operation(holding, action='delete')]).status_code, 200)
        self.assertIsNone(self.get(gold))
        self.assertIsNone(self.get(holding))
        self.assertEqual(self.commit([self.operation(cash, {'balance': 0}, 'update')]).status_code, 200)
        self.assertEqual(self.commit([self.operation(cash, action='delete')]).json['code'], 'in-use')
        self.assertEqual(self.commit([self.operation(cash, archive, 'update')]).status_code, 200)
        self.assertEqual(self.commit([self.operation(cash, {'balance': 1}, 'update')]).json['code'], 'nonzero-balance')
        self.assertEqual(self.get(cash)['balance'], 0)

    def test_transaction_delete_requires_unarchiving_references_and_rolls_back(self):
        self.seed()
        destination = 'accounts/destination'
        transfer = {'amount': 10, 'date': DATE, 'type': 'transfer',
                    'fromAccountId': 'cash', 'toAccountId': 'destination'}
        expense = {'amount': 10, 'date': DATE, 'type': 'expense',
                   'fromAccountId': 'cash', 'categoryId': 'expense'}
        investment = {'amount': 10, 'date': DATE, 'type': 'investment',
                      'fromAccountId': 'cash', 'toAccountId': 'holding', 'investmentId': 'gold'}
        self.assertEqual(self.commit([
            self.operation(destination, {'name': 'Destination', 'balance': 0}),
            self.operation('transactions/tr', transfer),
            self.operation('transactions/exp', expense),
            self.operation('transactions/inv', investment),
        ]).status_code, 200)
        for entity, tx, label in [
            (destination, 'transactions/tr', 'compte archivé'),
            ('categories/expense', 'transactions/exp', 'catégorie archivée'),
            ('investments/gold', 'transactions/inv', 'actif archivé'),
        ]:
            with self.subTest(entity=entity):
                self.assertEqual(self.commit([self.operation(entity, {'archived': True}, 'update')]).status_code, 200)
                response = self.commit([
                    self.operation('accounts/cash', {'balance': {'_op': 'increment', 'value': 10}}, 'update'),
                    self.operation(tx, action='delete'),
                ])
                self.assertEqual(response.status_code, 409)
                self.assertEqual(response.json['code'], 'archived')
                self.assertIn(label, response.json['message'])
                self.assertEqual(self.get('accounts/cash')['balance'], 100)
                self.assertIsNotNone(self.get(tx))
                self.assertEqual(self.commit([self.operation(entity, {'archived': False}, 'update')]).status_code, 200)
                self.assertEqual(self.commit([self.operation(tx, action='delete')]).status_code, 200)
                self.assertIsNone(self.get(tx))

    def test_investment_purchase_withdrawal_and_managed_balances(self):
        self.seed()
        result = self.commit([
            self.operation('accounts/cash', {'balance': {'_op': 'increment', 'value': -20}}, 'update'),
            self.operation('investments/gold', {'balance': {'_op': 'increment', 'value': 20}}, 'update'),
            self.operation('accounts/holding', {'balance': {'_op': 'increment', 'value': 20}}, 'update'),
            self.operation('transactions/buy', {'amount': 20, 'date': DATE, 'type': 'investment', 'fromAccountId': 'cash', 'toAccountId': 'holding', 'investmentId': 'gold'}),
        ])
        self.assertEqual(result.status_code, 200, result.json)
        self.assertEqual(self.get('accounts/holding')['balance'], 20)
        result = self.commit([
            self.operation('accounts/cash', {'balance': {'_op': 'increment', 'value': 5}}, 'update'),
            self.operation('investments/gold', {'balance': {'_op': 'increment', 'value': -5}}, 'update'),
            self.operation('accounts/holding', {'balance': {'_op': 'increment', 'value': -5}}, 'update'),
            self.operation('transactions/sell', {'amount': 5, 'date': DATE, 'type': 'transfer', 'fromAccountId': 'holding', 'toAccountId': 'cash', 'investmentId': 'gold'}),
        ])
        self.assertEqual(result.status_code, 200, result.json)
        self.assertEqual(self.get('accounts/cash')['balance'], 85)
        self.assertEqual(self.get('accounts/holding')['balance'], 15)
        result = self.commit([self.operation('accounts/holding', {'balance': 999}, 'update')])
        self.assertEqual(result.status_code, 200)
        self.assertEqual(self.get('accounts/holding')['balance'], 15)

    def test_import_paths_are_owned_by_destination_and_transactions_not_replayed(self):
        self.seed()
        # CSV restores opening/final balances and raw transactions separately.
        self.commit([self.operation('investments/gold', {'balance': 42.35}, 'update')])
        self.assertEqual(self.get('accounts/holding')['balance'], 42.35)
        tx = {'amount': 20, 'date': DATE, 'type': 'expense', 'fromAccountId': 'cash', 'categoryId': 'expense'}
        self.assertEqual(self.commit([self.operation('transactions/imported', tx)]).status_code, 200)
        self.assertEqual(self.get('accounts/cash')['balance'], 100)

    def test_date_filter_pagination_and_sql_injection(self):
        self.seed()
        operations = [self.operation('transactions/t' + str(i), {
            'amount': 1, 'date': DATE, 'type': 'income', 'fromAccountId': 'cash', 'categoryId': 'income',
        }) for i in range(512)]
        self.assertEqual(self.commit(operations[:500]).status_code, 200)
        self.assertEqual(self.commit(operations[500:]).status_code, 200)
        query = {'path': self.path('transactions'), 'filters': [{'field': 'date', 'op': 'gte', 'value': DATE}], 'order': 'date', 'limit': 3}
        response = self.client.post('/api/documents/query', headers=HEADERS, json=query)
        self.assertEqual(response.status_code, 200, response.json)
        self.assertEqual(len(response.json['documents']), 3)
        self.assertIsNone(response.json['cursor'])
        query['limit'] = None
        first = self.client.post('/api/documents/query', headers=HEADERS, json=query).json
        self.assertEqual(len(first['documents']), 500)
        query['cursor'] = first['cursor']
        second = self.client.post('/api/documents/query', headers=HEADERS, json=query).json
        self.assertEqual(len(second['documents']), 12)
        self.assertIsNone(second['cursor'])
        self.assertFalse({d['path'] for d in first['documents']} & {d['path'] for d in second['documents']})
        query['order'] = "date'); DROP TABLE users; --"
        self.assertEqual(self.client.post('/api/documents/query', headers=HEADERS, json=query).status_code, 400)
        self.assertIsNotNone(self.get('user'))

    def test_concurrent_debits_are_serialized(self):
        self.seed()
        cookie = self.client.get_cookie('mysold_session').value
        def debit(_):
            client = app.test_client()
            client.set_cookie('mysold_session', cookie)
            return self.commit([self.operation('accounts/cash', {'balance': {'_op': 'increment', 'value': -60}}, 'update')], client=client).status_code
        with ThreadPoolExecutor(max_workers=2) as executor:
            self.assertEqual(sorted(executor.map(debit, range(2))), [200, 409])
        self.assertEqual(self.get('accounts/cash')['balance'], 40)

    def test_delete_requires_password_and_cascades_all_data(self):
        self.seed()
        self.assertEqual(self.client.post('/api/auth/delete', json={}, headers=HEADERS).status_code, 403)
        response = self.client.post('/api/auth/reauthenticate', json={'password': PASSWORD}, headers=HEADERS)
        self.assertEqual(response.status_code, 200)
        self.assertEqual(self.client.post('/api/auth/delete', json={}, headers=HEADERS).status_code, 200)
        with connect() as db:
            for table in ('users', 'sessions', 'documents'):
                column = 'id' if table == 'users' else 'user_id'
                self.assertEqual(db.execute(f'SELECT count(*) AS n FROM {table} WHERE {column}=%s', (self.uid,)).fetchone()['n'], 0)


if __name__ == '__main__':
    unittest.main()
