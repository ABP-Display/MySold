"""Exact origin allowlist for browser requests that modify application data."""
from urllib.parse import urlsplit
from ipaddress import ip_address, ip_network

DEFAULT_APP_ORIGIN = 'http://localhost:28080,https://mysold.ydoxide.fr'


def is_allowed_origin(origin, configured_origins, allow_lan_http=False):
    if not origin or origin == 'null':
        return False
    try:
        parsed = urlsplit(origin)
        if (parsed.scheme not in {'http', 'https'} or not parsed.hostname
                or parsed.username is not None or parsed.password is not None
                or parsed.path or parsed.query or parsed.fragment):
            return False
        # Accessing port also rejects malformed/out-of-range ports.
        parsed.port
        # Production keeps TLS mandatory. An explicit development flag may allow
        # a private LAN IPv4 origin, still subject to the exact allowlist below.
        if parsed.scheme == 'http' and parsed.hostname not in {'localhost', '127.0.0.1', '::1'}:
            if not allow_lan_http or not any(ip_address(parsed.hostname) in ip_network(net)
                    for net in ('10.0.0.0/8', '172.16.0.0/12', '192.168.0.0/16')):
                return False
    except ValueError:
        return False
    allowed = {value.strip().rstrip('/') for value in configured_origins.split(',')
               if value.strip()}
    return origin in allowed
