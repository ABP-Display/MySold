"""Opt-in full Compose installation test; uses its own project and storage only."""
import hashlib
from html.parser import HTMLParser
import http.cookiejar
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import urllib.request
import uuid

ROOT = Path(__file__).resolve().parents[1]
DOCKER = shutil.which('docker')


class PageHeadings(HTMLParser):
    def __init__(self):
        super().__init__()
        self.h1_count = 0

    def handle_starttag(self, tag, attrs):
        if tag == 'h1':
            self.h1_count += 1


@unittest.skipUnless(os.getenv('MYSOLD_INSTALLATION_TEST') == '1' and DOCKER,
                     'Set MYSOLD_INSTALLATION_TEST=1 to test an isolated installation')
class InstallationTests(unittest.TestCase):
    def setUp(self):
        self.project = 'mysold-install-test-' + uuid.uuid4().hex[:12]
        self.folder = tempfile.TemporaryDirectory(prefix=self.project + '-')
        self.addCleanup(self.folder.cleanup)
        self.directory = Path(self.folder.name)
        self.compose_file = self.directory / 'compose.yaml'
        self.compose_file.write_text((ROOT / 'compose.yaml').read_text(), encoding='utf-8')
        # No user .env or exported project configuration may enter this fixture.
        self.env = {k: v for k, v in os.environ.items() if not k.startswith('COMPOSE_')}
        for key in ('POSTGRES_DB', 'POSTGRES_USER', 'POSTGRES_PASSWORD', 'APP_ORIGIN',
                    'WEB_PORT', 'WEB_BIND_ADDRESS', 'WEB_HTTPS_PORT', 'WEB_HTTPS_BIND_ADDRESS',
                    'TLS_ENABLED', 'TLS_CERTS_DIR', 'TLS_CERT_GID', 'COOKIE_SECURE',
                    'ALLOW_REGISTRATION', 'MYSOLD_REPOSITORY', 'WEB_DOCKERFILE', 'FLUTTER_VERSION'):
            self.env.pop(key, None)
        self.addCleanup(self.remove_project)
        config = json.loads(self.compose('config', '--no-interpolate', '--format', 'json').stdout)
        db_mounts = config['services']['db']['volumes']
        self.assertEqual({Path(v['source']).name for v in db_mounts},
                         {'postgres', 'backups'})
        self.assertTrue(all(v['type'] == 'bind' for v in db_mounts))
        config['name'] = self.project
        services = config['services']
        services['api']['build']['context'] = str(ROOT / 'backend')
        services['keys']['build']['context'] = str(ROOT / 'backend')
        services['web']['build']['context'] = str(ROOT / 'frontend')
        if os.getenv('MYSOLD_TEST_WEB_IMAGE'):
            services['web'].pop('build')
            services['web']['image'] = os.environ['MYSOLD_TEST_WEB_IMAGE']
        services['web']['ports'] = [{'target': 8080, 'published': '0',
                                     'host_ip': '127.0.0.1', 'protocol': 'tcp'}]
        # Compose has not resolved the certificate directory interpolation yet.
        services['web']['volumes'][0]['source'] = str(self.directory / 'data' / 'tls')
        for service in services.values():
            service['restart'] = 'no'
            service['labels'] = {'mysold.installation-test': self.project}
        # Windows bind mounts do not enforce Unix ownership. Use isolated named
        # volumes there; the root Linux CI exercises the actual host data folders.
        if os.name == 'nt':
            config['volumes'] = {n: {'labels': {'mysold.installation-test': self.project}}
                                 for n in ('postgres', 'backups', 'keys', 'tls')}
            for service in services.values():
                for mount in service.get('volumes', []):
                    mount['source'] = Path(mount['source']).name
                    mount['type'] = 'volume'
                    mount.pop('bind', None)
        self.compose_file.write_text(json.dumps(config), encoding='utf-8')

    def compose(self, *args, check=True, data=None):
        result = subprocess.run([DOCKER, 'compose', '--project-name', self.project,
                                 '--project-directory', str(self.directory),
                                 '-f', str(self.compose_file), *args],
                                env=self.env, input=data, capture_output=True, timeout=600)
        if check and result.returncode:
            # Do not dump the rendered Compose configuration or any credentials.
            self.fail(result.stderr.decode(errors='replace')[-4000:])
        return result

    def remove_project(self):
        # Explicitly named, uniquely labelled test resources, never the live stack.
        self.compose('down', '--volumes', '--remove-orphans', check=False)

    def request(self, path, body=None, opener=None):
        opener = opener or urllib.request.build_opener()
        headers = {'Origin': 'http://localhost:28080', 'X-MySold-Request': '1'}
        if body is not None:
            headers['Content-Type'] = 'application/json'
        req = urllib.request.Request(self.url + path, headers=headers,
                                     data=None if body is None else json.dumps(body).encode())
        with opener.open(req, timeout=20) as response:
            return json.load(response)

    def secret_fingerprint(self):
        result = self.compose('exec', '-T', 'api', 'python', '-c',
                              'import hashlib,os; '
                              'print(hashlib.sha256(os.environ["POSTGRES_PASSWORD"].encode()).hexdigest())')
        return result.stdout.strip()

    def start(self, *extra):
        self.compose('up', '-d', '--build', '--wait', '--wait-timeout', '120', *extra)
        address = self.compose('port', 'web', '8080').stdout.decode().strip()
        self.url = 'http://' + address

    def test_fresh_installation_rebuild_and_example_configuration(self):
        self.assertFalse((self.directory / '.env').exists())
        missing = self.compose('config', '--quiet', check=False)
        self.assertNotEqual(missing.returncode, 0)
        self.assertIn(b'POSTGRES_PASSWORD', missing.stderr)
        shutil.copyfile(ROOT / '.env.example', self.directory / '.env')
        empty = self.compose('config', '--quiet', check=False)
        self.assertNotEqual(empty.returncode, 0)
        # Simulate the operator setting their own database, user and password.
        secret = uuid.uuid4().hex + uuid.uuid4().hex
        configured = (self.directory / '.env').read_text(encoding='utf-8')
        configured = configured.replace('POSTGRES_DB=mysold', 'POSTGRES_DB=personal_budget')
        configured = configured.replace('POSTGRES_USER=mysold', 'POSTGRES_USER=budget_owner')
        configured = configured.replace('POSTGRES_PASSWORD=\n', 'POSTGRES_PASSWORD=' + secret + '\n')
        (self.directory / '.env').write_text(configured, encoding='utf-8')
        self.start()
        self.assertEqual(self.request('/api/health'), {'status': 'ok'})
        for path in ('/presentation', '/presentation/', '/decouvrir/', '/?presentation=1',
                     '/conditions/', '/confidentialite/', '/cookies/', '/mentions-legales/'):
            with urllib.request.urlopen(self.url + path, timeout=20) as response:
                self.assertEqual(response.status, 200)
                self.assertNotIn('Set-Cookie', response.headers)
                self.assertEqual(response.headers.get_content_type(), 'text/html', path)
                headings = PageHeadings()
                headings.feed(response.read().decode('utf-8'))
                self.assertEqual(headings.h1_count, 1, path)
        with urllib.request.urlopen(self.url + '/presentation', timeout=20) as response:
            page = response.read()
            self.assertIn(b'href="/"', page)
            self.assertNotIn(b'flutter_bootstrap.js', page)
        for path, final_path in (('/', '/'), ('/index.html', '/index.html'), ('/app', '/app/')):
            with urllib.request.urlopen(self.url + path, timeout=20) as response:
                self.assertEqual(response.url, self.url + final_path)
                self.assertIn('noindex', response.headers['X-Robots-Tag'])
                self.assertIn(b'flutter_bootstrap.js', response.read())
        first_secret = self.secret_fingerprint()
        first_key = self.compose('exec', '-T', 'api', 'python', '-c',
                                 'from encryption import read_master; import hashlib; print(hashlib.sha256(read_master()).hexdigest())').stdout
        self.assertEqual(first_secret.decode(), hashlib.sha256(secret.encode()).hexdigest())
        cookies = http.cookiejar.CookieJar()
        client = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(cookies))
        password = 'Installation-test-password-123!'
        user = self.request('/api/auth/register', {
            'email': 'installation@example.test', 'password': password,
            'profile': {'firstName': 'Installation', 'pin': hashlib.sha256(b'123456').hexdigest()},
        }, client)['user']
        # This installation fixture exercises persisted data, not onboarding.
        self.compose('exec', '-T', 'api', 'python', '-c',
            'from app import connect; db=connect(); '
            'db.execute("UPDATE users SET registration_complete=true WHERE id=%s", ('
            + repr(user['uid']) + ',)); db.commit(); db.close()')
        with client.open(self.url + '/', timeout=20) as response:
            self.assertEqual(response.url, self.url + '/')
            self.assertIn(b'flutter_bootstrap.js', response.read())
        self.request('/api/documents/commit', {'requestId': uuid.uuid4().hex, 'operations': [{
            'path': 'users/' + user['uid'] + '/accounts/restore-test', 'action': 'set',
            'data': {'name': 'Private restore fixture', 'balance': 123.45},
        }]}, client)
        self.compose('exec', '-T', 'db', 'sh', '-ec',
                     'umask 077; pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" '
                     '-Fc -f /backups/installation.dump; pg_restore --list '
                     '/backups/installation.dump >/dev/null')
        self.compose('down')
        self.start('--force-recreate')
        self.assertEqual(first_secret, self.secret_fingerprint())
        self.assertEqual(first_key, self.compose('exec', '-T', 'api', 'python', '-c',
                         'from encryption import read_master; import hashlib; print(hashlib.sha256(read_master()).hexdigest())').stdout)
        logged_in = self.request('/api/auth/login', {
            'email': 'installation@example.test', 'password': password}, client)
        self.assertEqual(user['uid'], logged_in['user']['uid'])
        self.assertEqual(configured, (self.directory / '.env').read_text(encoding='utf-8'))
        # A logical dump restores encrypted values using the original key mount.
        self.compose('exec', '-T', 'db', 'createdb', '-U', 'budget_owner', 'mysold_restore_test')
        self.compose('exec', '-T', 'db', 'pg_restore', '-U', 'budget_owner', '-d', 'mysold_restore_test',
                     '--no-owner', '--no-privileges', '--exit-on-error', '--single-transaction', '/backups/installation.dump')
        restored = self.compose('exec', '-T', '-e', 'POSTGRES_DB=mysold_restore_test', 'api', 'python', '-c',
            'from app import connect,migrate,load; migrate(); '
            'db=connect(); print(load(db, ' + repr(user['uid']) + ', "accounts/restore-test")["balance"]); db.close()')
        self.assertEqual(restored.stdout.strip(), b'123.45')
        # The normal API suites run against an explicitly separate test database.
        self.compose('exec', '-T', 'db', 'createdb', '-U', 'budget_owner', 'mysold_test')
        self.compose('exec', '-T', '-e', 'POSTGRES_DB=mysold_test', 'api',
                     'python', '-m', 'unittest', '-v',
                     'test_api', 'test_mfa', 'test_totp', 'test_origin_policy', 'test_encryption', 'test_public_site')


if __name__ == '__main__':
    unittest.main()
