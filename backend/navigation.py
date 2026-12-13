"""Keep page navigation on the session-controlled entry point, never a next URL."""
from pathlib import PurePosixPath

from flask import redirect, request


def browser_navigation():
    if request.method not in {'GET', 'HEAD'}:
        return False
    return (request.headers.get('Sec-Fetch-Mode') == 'navigate'
            or request.accept_mimetypes['text/html'] > request.accept_mimetypes['application/json'])


def asset_path():
    return (request.path.startswith(('/site-assets/', '/assets/', '/icons/', '/canvaskit/'))
            or PurePosixPath(request.path).suffix.lower() in {
                '.js', '.mjs', '.css', '.json', '.map', '.wasm', '.bin', '.txt',
                '.xml', '.png', '.webp', '.jpg', '.jpeg', '.gif', '.svg', '.ico',
                '.woff', '.woff2', '.ttf', '.otf',
            })


def home_redirect():
    response = redirect('/', code=302)
    response.headers['Cache-Control'] = 'no-store'
    response.headers['X-Robots-Tag'] = 'noindex, nofollow, noarchive'
    return response
