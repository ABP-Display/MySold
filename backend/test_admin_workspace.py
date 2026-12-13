"""Pagination, minimal account logs and aggregate analytics on an isolated DB."""
import unittest
import test_administration as fixture
from app import app, connect
from security_events import record_event


class AdminWorkspaceTests(unittest.TestCase):
    setUpClass = classmethod(fixture.AdministrationTests.setUpClass.__func__)
    setUp = fixture.AdministrationTests.setUp
    post = fixture.AdministrationTests.post
    login = fixture.AdministrationTests.login
    activate = fixture.AdministrationTests.activate

    def test_user_pagination_filters_and_invalid_limits(self):
        self.activate()
        with connect() as db:
            db.execute('''INSERT INTO users(id,email,password_hash,registration_complete)
                SELECT 'extra-'||n,'person-'||n||'@example.test',u.password_hash,n%%2=0
                FROM generate_series(1,32) AS n CROSS JOIN users u WHERE u.id=%s''', (self.uid,))
        first = self.admin.get('/api/admin/users').json
        second = self.admin.get('/api/admin/users?page=2').json
        self.assertEqual((first['pageSize'], first['total'], len(first['users'])), (10,33,10))
        self.assertTrue(set(x['id'] for x in first['users']).isdisjoint(x['id'] for x in second['users']))
        self.assertEqual(self.admin.get('/api/admin/users?page=999').json['page'], 4)
        self.assertEqual(len(self.admin.get('/api/admin/users?pageSize=25').json['users']), 25)
        self.assertEqual(self.admin.get('/api/admin/users?status=pending').json['total'], 16)
        self.assertEqual(self.admin.get('/api/admin/users?search=%25').json['total'], 0)
        for query in ('pageSize=1000','pageSize=0','pageSize=no','status=admin','page=-1'):
            self.assertEqual(self.admin.get('/api/admin/users?'+query).status_code, 400)

    def test_account_logs_and_analytics_do_not_contain_secrets(self):
        self.activate()
        self.assertEqual(self.post(self.user, 'auth/login', {
            'email':'person@example.test','password':fixture.USER_PASSWORD}).status_code, 200)
        self.assertEqual(self.post(self.user, 'auth/login', {
            'email':'person@example.test','password':'Incorrect-password-123!'}).status_code, 401)
        response = self.admin.get('/api/admin/activity?userId='+self.uid).json
        events = {x['event'] for x in response['events']}
        self.assertTrue({'registration_started','login_succeeded','login_failed'}.issubset(events))
        for row in response['events']:
            self.assertEqual(set(row), {'id','event','email','userId','actor','createdAt'})
            self.assertNotIn(fixture.USER_PASSWORD, str(row))
        self.assertEqual(self.admin.get('/api/admin/activity?event=login_failed').json['total'], 1)
        overview = self.admin.get('/api/admin/overview').json
        self.assertEqual(len(overview['daily']), 30)
        self.assertEqual(sum(x['logins'] for x in overview['daily']), 1)
        self.assertEqual(sum(x['failed'] for x in overview['daily']), 1)
        self.assertEqual(overview['activeUsers30d'], 1)
        self.assertEqual(self.post(self.user,'auth/logout',{}).status_code, 200)
        self.assertEqual(self.admin.get('/api/admin/activity?event=logout').json['total'], 1)

    def test_log_endpoints_require_full_administrator_and_bound_results(self):
        for client in (app.test_client(), self.user):
            self.assertEqual(client.get('/api/admin/activity').status_code, 401)
        self.login()
        self.assertEqual(self.admin.get('/api/admin/activity').status_code, 403)
        self.activate()
        with connect() as db:
            for _ in range(31):
                record_event(db,self.uid,'login_succeeded')
        a = self.admin.get('/api/admin/activity?pageSize=10').json
        b = self.admin.get('/api/admin/activity?pageSize=10&page=2').json
        self.assertEqual(len(a['events']), 10)
        self.assertTrue(set(x['id'] for x in a['events']).isdisjoint(x['id'] for x in b['events']))
        self.assertEqual(self.admin.get('/api/admin/activity?userId=unknown').json['total'], 0)
        for query in ('source=private','pageSize=999','event=password','page=0'):
            self.assertEqual(self.admin.get('/api/admin/activity?'+query).status_code, 400)

    def test_administration_history_and_user_deletion(self):
        self.activate()
        self.post(self.admin,'admin/users/'+self.uid+'/temporary-password', {'password':fixture.PASSWORD})
        rows = self.admin.get('/api/admin/activity?source=administration').json['events']
        self.assertEqual(len(rows),1)
        self.assertEqual(rows[0]['actor'],fixture.ADMIN)
        self.assertEqual(rows[0]['event'],'temporary_password_issued')
        with connect() as db:
            with self.assertRaises(ValueError):
                record_event(db,self.uid,'arbitrary-private-value')
            db.execute('DELETE FROM users WHERE id=%s',(self.uid,))
            self.assertEqual(db.execute('SELECT count(*) AS n FROM user_security_events').fetchone()['n'],0)
