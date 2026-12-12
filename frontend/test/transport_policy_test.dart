import 'package:flutter_test/flutter_test.dart';
import 'package:mysold/data/transport_policy.dart';

void main() {
  test('The local build flag controls the default LAN policy', () {
    expect(isSecureApiOrigin(Uri.parse('http://192.168.1.123:28086')),
      const bool.fromEnvironment('MYSOLD_ALLOW_LAN_HTTP'));
  });
  test('LAN HTTP is opt-in and limited to private IPv4 addresses', () {
    for (final host in ['192.168.1.123', '10.0.0.1', '172.16.0.1', '172.31.255.254']) {
      final uri = Uri.parse('http://$host:28086');
      expect(isSecureApiOrigin(uri, allowLanHttp: false), false);
      expect(isSecureApiOrigin(uri, allowLanHttp: true), true);
    }
    for (final host in ['example.test', '8.8.8.8', '203.0.113.1', '100.84.10.70', '172.32.0.1', '192.168.1.1.evil.test']) {
      expect(isSecureApiOrigin(Uri.parse('http://$host'), allowLanHttp: true), false);
    }
  });
  test('Remote HTTP cannot send credentials; localhost dev and HTTPS work', () {
    for (final origin in [
      'https://finances.example.test',
      'http://localhost:28085',
      'http://127.0.0.1:28085',
      'http://[::1]:28085',
    ]) {
      expect(isSecureApiOrigin(Uri.parse(origin), allowLanHttp: false), true);
    }
    for (final origin in [
      'http://example.test',
      'http://192.168.1.2:28085',
      'http://localhost.evil.test',
      'ftp://localhost',
    ]) {
      expect(isSecureApiOrigin(Uri.parse(origin), allowLanHttp: false), false);
    }
  });
}
