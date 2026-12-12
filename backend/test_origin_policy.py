"""Origin policy tests; no database or third-party packages required."""
import unittest

from origin_policy import DEFAULT_APP_ORIGIN, is_allowed_origin


class OriginPolicyTests(unittest.TestCase):
    def test_explicit_lan_http_development_mode_still_requires_exact_private_origin(self):
        origin = 'http://192.168.1.123:28086'
        self.assertFalse(is_allowed_origin(origin, origin))
        self.assertTrue(is_allowed_origin(origin, origin, allow_lan_http=True))
        self.assertFalse(is_allowed_origin(origin, 'http://192.168.1.124:28086', allow_lan_http=True))
        for value in ('http://example.test', 'http://8.8.8.8', 'http://203.0.113.1',
                      'http://100.84.10.70', 'http://172.32.0.1', 'http://192.168.1.1.evil.test'):
            self.assertFalse(is_allowed_origin(value, value, allow_lan_http=True))
    def test_default_localhost_and_public_domain(self):
        for origin in ('http://localhost:28080', 'https://mysold.ydoxide.fr'):
            with self.subTest(origin=origin):
                self.assertTrue(is_allowed_origin(origin, DEFAULT_APP_ORIGIN))

    def test_custom_configuration_replaces_defaults(self):
        configured = 'https://finances.example.test'
        self.assertTrue(is_allowed_origin(configured, configured))
        self.assertFalse(is_allowed_origin('https://mysold.ydoxide.fr', configured))
        self.assertFalse(is_allowed_origin('http://localhost:28080', configured))

    def test_multiple_origins_whitespace_and_config_trailing_slash(self):
        configured = ' https://finances.example.test/ , http://192.168.1.20:28085 , '
        self.assertTrue(is_allowed_origin('https://finances.example.test', configured))
        self.assertFalse(is_allowed_origin('http://192.168.1.20:28085', configured))

    def test_remote_http_is_rejected_even_when_allowlisted(self):
        for origin in ('http://example.test', 'http://192.0.2.1:28085',
                       'http://localhost.evil.test', 'http://127.0.0.2:28085'):
            self.assertFalse(is_allowed_origin(origin, origin))
        for origin in ('http://127.0.0.1:28085', 'http://[::1]:28085'):
            self.assertTrue(is_allowed_origin(origin, origin))

    def test_scheme_port_and_hostname_must_match(self):
        for origin in ('http://mysold.ydoxide.fr', 'https://mysold.ydoxide.fr:444',
                       'http://localhost:8080', 'https://mysold.ydoxide.fr.evil.test',
                       'https://evil.test'):
            with self.subTest(origin=origin):
                self.assertFalse(is_allowed_origin(origin, DEFAULT_APP_ORIGIN))

    def test_missing_null_or_malformed_origin_is_rejected(self):
        for origin in (None, '', 'null', 'https://mysold.ydoxide.fr/path',
                       'https://mysold.ydoxide.fr?query', 'https://mysold.ydoxide.fr#hash',
                       'https://user@mysold.ydoxide.fr', 'https://[bad',
                       'https://mysold.ydoxide.fr:99999'):
            with self.subTest(origin=origin):
                self.assertFalse(is_allowed_origin(origin, DEFAULT_APP_ORIGIN))

    def test_empty_configuration_denies_requests(self):
        self.assertFalse(is_allowed_origin('http://localhost:28085', ' , '))

    def test_wildcards_do_not_allow_arbitrary_domains(self):
        self.assertFalse(is_allowed_origin('https://evil.test', '*'))


if __name__ == '__main__':
    unittest.main()
