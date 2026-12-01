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
