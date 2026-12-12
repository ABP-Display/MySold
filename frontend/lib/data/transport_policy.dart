/// Production requires TLS outside loopback. LAN HTTP is opt-in at build time
/// for the separate local testing instance.
bool isSecureApiOrigin(Uri uri, {
  bool allowLanHttp = const bool.fromEnvironment('MYSOLD_ALLOW_LAN_HTTP'),
}) =>
    uri.scheme == 'https' ||
    (uri.scheme == 'http' &&
        (const {'localhost', '127.0.0.1', '::1', '[::1]'}.contains(uri.host) ||
          allowLanHttp && _isPrivateLanIpv4(uri.host)));

bool _isPrivateLanIpv4(String host) {
  final parts = host.split('.');
  if (parts.length != 4) return false;
  final octets = parts.map(int.tryParse).toList();
  if (octets.any((n) => n == null || n < 0 || n > 255)) return false;
  return octets[0] == 10 || octets[0] == 192 && octets[1] == 168 ||
      octets[0] == 172 && octets[1]! >= 16 && octets[1]! <= 31;
}
