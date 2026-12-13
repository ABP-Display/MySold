"""MySold same-origin API. No cloud credentials or external runtime service."""
import copy
import hashlib
import json
import logging
import os
import re
import secrets
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation, ROUND_HALF_UP
from functools import wraps
from pathlib import Path

import psycopg
from flask import Flask, g, jsonify, request
from psycopg.rows import dict_row
from psycopg.types.json import Jsonb
from werkzeug.exceptions import HTTPException
from werkzeug.security import check_password_hash, generate_password_hash
from origin_policy import DEFAULT_APP_ORIGIN, is_allowed_origin
import totp
from annual_analysis import build_analysis, effects, cents
from investment_categories import validate_categories, category_ids
from encryption import INDEX_FIELDS, migrate_encryption, vault
from public_site import site, public_page
from shared_accounts import configure_shared
from password_recovery import configure_recovery
from administration import prepare_admin, admin_email, configure_admin
from navigation import asset_path, browser_navigation, home_redirect
from security_events import record_event

UTC = timezone.utc
SESSION_LIFETIME = timedelta(days=90)
COLLECTIONS = {'accounts', 'categories', 'investments', 'transactions', 'budgetAlerts', 'balanceEvents', 'annualReferences'}
FIELDS = {'date', 'type', 'fromAccountId', 'toAccountId', 'holdingAccountId',
          'categoryId', 'investmentId', 'name', 'balance', 'amount', 'createdAt'}
PROFILE_FIELDS = {'firstName', 'lastName', 'phone', 'pin', 'theme', 'currency',
                  'currencyCode', 'language', 'languageCode', 'reconnectionFrequency',
                  'lockDelayMinutes', 'createdAt', 'lastConnection', 'updatedAt',
                  'hideAmounts', 'email', 'authProvider', 'investmentCategories'}
app = Flask(__name__)
app.config['MAX_CONTENT_LENGTH'] = 4 * 1024 * 1024
app.register_blueprint(site)


class Problem(Exception):
    def __init__(self, message, code='invalid-data', status=400):
        self.message, self.code, self.status = message, code, status


def connect():
    return psycopg.connect(host=os.getenv('DB_HOST', 'db'),
                          dbname=os.getenv('POSTGRES_DB', 'mysold'),
                          user=os.getenv('POSTGRES_USER', 'mysold'),
                          password=os.environ['POSTGRES_PASSWORD'],
                          port=os.getenv('DB_PORT', '5432'), row_factory=dict_row,
                          options='-c statement_timeout=15000')


def migrate():
    with connect() as db:
        db.execute(Path(__file__).with_name('schema.sql').read_text())
        db.execute(Path(__file__).with_name('shared_schema.sql').read_text())
        db.commit()
        migrate_encryption(db)
        after = ''
        while True:
            rows = db.execute('''SELECT id FROM users WHERE id>%s AND last_login_at IS NULL
                ORDER BY id LIMIT 200''', (after,)).fetchall()
            if not rows:
                break
            for row in rows:
                previous = (load(db, row['id'], 'user') or {}).get('lastConnection')
                previous = previous.get('value') if isinstance(previous, dict) else previous
                if isinstance(previous, str):
                    try:
                        value = datetime.fromisoformat(previous.replace('Z', '+00:00'))
                        if value.tzinfo is not None:
                            db.execute('UPDATE users SET last_login_at=%s WHERE id=%s AND last_login_at IS NULL',
                                       (value, row['id']))
                    except ValueError:
                        pass
            after = rows[-1]['id']
            db.commit()
            vault(db).keys.clear()
    prepare_admin(connect)


def now():
    return datetime.now(UTC)


def timestamp():
    return {'_type': 'timestamp', 'value': now().isoformat(timespec='milliseconds').replace('+00:00', 'Z')}


def body():
    data = request.get_json()
    if not isinstance(data, dict):
        raise Problem('Un objet JSON est attendu.')
    return data


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


@app.errorhandler(Problem)
def problem(error):
    if error.status in {401, 403} and browser_navigation():
        return home_redirect()
    return jsonify(code=error.code, message=error.message), error.status


@app.errorhandler(HTTPException)
def http_problem(error):
    if (error.code in {401, 403, 404, 405} and not asset_path()
            and browser_navigation()):
        return home_redirect()
    if error.code == 404 and not request.path.startswith('/api/'):
        if request.method in {'GET', 'HEAD'} and not asset_path():
            return home_redirect()
        return public_page('not_found', 404)
    return jsonify(code='http-error', message=error.description), error.code


@app.errorhandler(Exception)
def unexpected(error):
    # No request bodies, credentials, or financial data in error logs.
    logging.error('Request failed: %s', type(error).__name__)
    return jsonify(code='server-error', message='Le serveur a rencontré une erreur.'), 500


@app.before_request
def require_application_header():
    if request.method in {'POST', 'PUT', 'PATCH', 'DELETE'}:
        if request.headers.get('X-MySold-Request') != '1':
            raise Problem('Requête refusée.', 'csrf', 403)
        if not is_allowed_origin(request.headers.get('Origin'),
                                 os.getenv('APP_ORIGIN', DEFAULT_APP_ORIGIN),
                                 allow_lan_http=os.getenv('MYSOLD_ALLOW_LAN_HTTP', 'false').lower() == 'true'):
            raise Problem('Origine refusée.', 'csrf', 403)


@app.after_request
def no_cache(response):
    attempt = getattr(g, 'security_attempt', None)
    if attempt:
        # The failed authentication transaction has rolled back before this hook.
        try:
            with connect() as db:
                record_event(db, *attempt)
        except Exception:
            logging.error('Security event recording failed')
    if request.blueprint != 'public_site' or request.path.startswith('/api/'):
        response.headers['Cache-Control'] = 'no-store'
    elif not request.path.startswith('/site-assets/'):
        response.headers['Cache-Control'] = 'public, max-age=0, must-revalidate'
    if request.path.startswith('/api/'):
        response.headers['X-Robots-Tag'] = 'noindex, nofollow'
    response.headers['X-Content-Type-Options'] = 'nosniff'
    response.headers['Referrer-Policy'] = 'same-origin'
    return response


def session_user(db):
    token = request.cookies.get('mysold_session', '')
    if not token or len(token) > 128:
        return None
    return db.execute('''SELECT u.id, u.email, u.registration_complete,u.mfa_reconfiguration_required,
        s.verified_at, s.expires_at FROM sessions s
        JOIN users u ON u.id = s.user_id WHERE s.token_hash = %s AND s.expires_at > now()
        AND u.temporary_password_expires_at IS NULL''',
                      (digest(token),)).fetchone()


def authenticated(function):
    @wraps(function)
    def wrapped(*args, **kwargs):
        with connect() as db:
            user = session_user(db)
            if not user:
                raise Problem('Veuillez vous reconnecter.', 'unauthorized', 401)
            if user['mfa_reconfiguration_required'] and request.path not in {
                    '/api/auth/mfa', '/api/auth/mfa/setup', '/api/auth/mfa/enable'}:
                raise Problem('Reconfigurez votre A2F avant d’accéder à vos données.', 'mfa-reconfiguration-required', 403)
            if not user['registration_complete'] and not request.path.startswith('/api/auth/'):
                raise Problem('Terminez la création de votre compte.', 'registration-incomplete', 403)
            g.db, g.user = db, user
            return function(*args, **kwargs)
    return wrapped


def cookie_response(user, db=None, mfa_recommended=False):
    token = secrets.token_urlsafe(32)
    state = None
    def store(connection):
        nonlocal state
        state = connection.execute('''SELECT registration_complete,mfa_reconfiguration_required
            FROM users WHERE id=%s FOR UPDATE''', (user['id'],)).fetchone()
        expires_at = now() + (timedelta(minutes=15) if state['mfa_reconfiguration_required'] else SESSION_LIFETIME)
        connection.execute('UPDATE users SET last_login_at=now() WHERE id=%s', (user['id'],))
        connection.execute('DELETE FROM sessions WHERE expires_at < now()')
        connection.execute('INSERT INTO sessions(token_hash,user_id,expires_at) VALUES (%s,%s,%s)',
                   (digest(token), user['id'], expires_at))
        if state['registration_complete'] and not state['mfa_reconfiguration_required']:
            record_event(connection, user['id'], 'login_succeeded')
        return expires_at
    if db is None:
        with connect() as connection:
            expires_at = store(connection)
    else:
        expires_at = store(db)
    response = jsonify(user={'uid': user['id'], 'email': user['email'],
                            'registrationPending': not state['registration_complete'],
                            'mfaReconfigurationRequired': state['mfa_reconfiguration_required']},
                       expiresAt=expires_at.isoformat(), mfaRecommended=mfa_recommended)
    # A browser switches identity; it must not retain an administrative session.
    def clear_administrator(connection):
        for value in request.cookies.getlist('mysold_admin_session'):
            if value and len(value) <= 128:
                connection.execute('DELETE FROM administrator_sessions WHERE token_hash=%s', (digest(value),))
    if db is not None:
        clear_administrator(db)
    elif request.cookies.get('mysold_admin_session'):
        with connect() as connection:
            clear_administrator(connection)
    response.set_cookie('mysold_session', token, httponly=True, samesite='Strict',
                        secure=(os.getenv('COOKIE_SECURE', 'true').lower() == 'true'
                                or request.headers.get('Origin', '').startswith('https://')),
                        max_age=max(0, int((expires_at-now()).total_seconds())), path='/')
    response.delete_cookie('mysold_admin_session', path='/api')
    response.delete_cookie('mysold_admin_session', path='/api/admin')
    return response


def rate_limit(key, maximum=15):
    with connect() as db:
        db.execute('DELETE FROM rate_limits WHERE expires_at < now()')
        row = db.execute('''INSERT INTO rate_limits(key,count,expires_at)
            VALUES (%s,1,now() + interval '15 minutes') ON CONFLICT (key)
            DO UPDATE SET count=rate_limits.count+1 RETURNING count''', (digest(key),)).fetchone()
    if row['count'] > maximum:
        raise Problem('Trop de tentatives. Réessayez dans 15 minutes.', 'rate-limited', 429)


def credentials(data):
    email, password = data.get('email', ''), data.get('password', '')
    if not isinstance(email, str) or not isinstance(password, str):
        raise Problem('Identifiants invalides.')
    email = email.strip().lower()
    if len(email) > 254 or not re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+', email):
        raise Problem('Adresse e-mail invalide.')
    if not 8 <= len(password) <= 256:
        raise Problem('Le mot de passe doit contenir de 8 à 256 caractères.')
    return email, password


@app.get('/api/health')
def health():
    with connect() as db:
        db.execute('SELECT 1')
    return jsonify(status='ok')


@app.get('/api/auth/session')
def session():
    administrator = admin_handlers['session']()
    if administrator:
        return jsonify(administrator)
    with connect() as db:
        user = session_user(db)
        return jsonify(user=None if not user else {'uid': user['id'], 'email': user['email'],
            'registrationPending': not user['registration_complete'],
            'mfaReconfigurationRequired': user['mfa_reconfiguration_required']},
                       expiresAt=user['expires_at'].isoformat() if user else None)


@app.post('/api/auth/register')
def register():
    if os.getenv('ALLOW_REGISTRATION', 'true').lower() != 'true':
        raise Problem('Les inscriptions sont fermées.', 'registration-closed', 403)
    data = body()
    email, password = credentials(data)
    if admin_email() and email == admin_email():
        raise Problem('Impossible de créer ce compte.', 'registration-failed', 409)
    if not (12 <= len(password) <= 256 and re.search(r'[A-Z]', password)
            and re.search(r'[a-z]', password) and re.search(r'[0-9]', password)
            and re.search(r'[^a-zA-Z0-9\s]', password)):
        raise Problem('Le mot de passe doit contenir au moins 12 caractères, une majuscule, une minuscule, un chiffre et un symbole.')
    rate_limit('register:' + request.headers.get('X-Real-IP', request.remote_addr), 10)
    profile = data.get('profile', {})
    if not isinstance(profile, dict):
        raise Problem('Profil invalide.')
    profile = {k: v for k, v in profile.items() if k in PROFILE_FIELDS}
    profile.update(email=email, authProvider='password', createdAt=timestamp(), lastConnection=timestamp())
    validate_document('user', profile)
    uid = secrets.token_hex(16)
    try:
        with connect() as db:
            db.execute('INSERT INTO users(id,email,password_hash,registration_complete) VALUES (%s,%s,%s,false)',
                       (uid, email, generate_password_hash(password, method='scrypt')))
            save(db, uid, 'user', profile)
            record_event(db, uid, 'registration_started')
    except psycopg.errors.UniqueViolation:
        raise Problem('Impossible de créer ce compte.', 'registration-failed', 409)
    return cookie_response({'id': uid, 'email': email})


@app.get('/api/auth/registration')
@authenticated
def registration_status():
    profile = load(g.db, g.user['id'], 'user') or {}
    return jsonify(profile={k: v for k, v in profile.items() if k != 'pin'},
                   complete=g.user['registration_complete'])


@app.post('/api/auth/registration')
@authenticated
def update_registration_credentials():
    db, uid = g.db, g.user['id']
    state = db.execute('SELECT registration_complete FROM users WHERE id=%s FOR UPDATE', (uid,)).fetchone()
    if state['registration_complete']:
        raise Problem('Ce compte est déjà créé.', status=403)
    factor = db.execute('SELECT secret FROM mfa WHERE user_id=%s', (uid,)).fetchone()
    if factor and factor['secret']:
        raise Problem('La double authentification est déjà activée.', status=409)
    email, password = credentials(body())
    if admin_email() and email == admin_email():
        raise Problem('Cette adresse est réservée à l’administration.', 'reserved-email', 409)
    if not (12 <= len(password) <= 256 and re.search(r'[A-Z]', password)
            and re.search(r'[a-z]', password) and re.search(r'[0-9]', password)
            and re.search(r'[^a-zA-Z0-9\s]', password)):
        raise Problem('Le mot de passe doit contenir au moins 12 caractères, une majuscule, une minuscule, un chiffre et un symbole.')
    try:
        db.execute('UPDATE users SET email=%s,password_hash=%s WHERE id=%s',
                   (email, generate_password_hash(password, method='scrypt'), uid))
    except psycopg.errors.UniqueViolation:
        raise Problem('Impossible de créer ce compte.', 'registration-failed', 409)
    profile = load(db, uid, 'user') or {}
    profile['email'] = email
    save(db, uid, 'user', profile)
    db.execute('UPDATE mfa SET pending_secret=NULL,pending_expires_at=NULL WHERE user_id=%s AND secret IS NULL', (uid,))
    return jsonify(user={'uid': uid, 'email': email, 'registrationPending': True})


@app.post('/api/auth/registration/complete')
@authenticated
def complete_registration():
    db, uid = g.db, g.user['id']
    state = db.execute('SELECT registration_complete FROM users WHERE id=%s FOR UPDATE', (uid,)).fetchone()
    if state['registration_complete']:
        return jsonify(ok=True)
    profile = load(db, uid, 'user') or {}
    payload = body()
    if payload.get('legalAccepted') is not True:
        raise Problem('Acceptez les CGU, la politique de confidentialité et la politique relative aux cookies.', 'legal-acceptance-required')
    updates = payload.get('profile', {})
    editable = PROFILE_FIELDS - {'email', 'authProvider', 'createdAt', 'lastConnection', 'investmentCategories'}
    if not isinstance(updates, dict) or not set(updates).issubset(editable):
        raise Problem('Profil invalide.')
    profile.update(updates)
    validate_document('user', profile)
    factor = db.execute('SELECT secret IS NOT NULL AS enabled FROM mfa WHERE user_id=%s', (uid,)).fetchone()
    if not factor or not factor['enabled']:
        if payload.get('skipMfa') is not True:
            raise Problem('Activez la double authentification ou choisissez explicitement de passer cette étape.', 'mfa-required', 409)
        db.execute('DELETE FROM mfa WHERE user_id=%s AND secret IS NULL', (uid,))
    if (not all(isinstance(profile.get(k), str) and profile[k].strip() for k in ('firstName','lastName','phone','theme','languageCode','currencyCode'))
            or not re.fullmatch(r'[a-fA-F0-9]{64}', str(profile.get('pin', '')))
            or profile.get('reconnectionFrequency') not in ('always', 'never')
            or type(profile.get('lockDelayMinutes')) is not int
            or profile['lockDelayMinutes'] not in (0, 1, 5, 15, 60)):
        raise Problem('Complétez votre profil et vos préférences de sécurité.')
    save(db, uid, 'user', profile)
    db.execute('UPDATE users SET registration_complete=true WHERE id=%s', (uid,))
    record_event(db, uid, 'registration_completed')
    return jsonify(ok=True)


# A fixed hash ensures nonexistent users also pay the password-check cost.
DUMMY_HASH = generate_password_hash(secrets.token_hex(24), method='scrypt')


@app.post('/api/auth/login')
def login():
    email, password = credentials(body())
    if admin_email() and email == admin_email():
        return admin_handlers['login']({'email': email, 'password': password})
    rate_limit('login-email:' + email)
    rate_limit('login-ip:' + request.headers.get('X-Real-IP', request.remote_addr), 100)
    with connect() as db:
        user = db.execute('SELECT * FROM users WHERE email=%s FOR UPDATE', (email,)).fetchone()
        valid = check_password_hash(user['password_hash'] if user else DUMMY_HASH, password)
        if not user or not valid:
            if user:
                g.security_attempt = (user['id'], 'login_failed')
            raise Problem('Adresse e-mail ou mot de passe incorrect.', 'invalid-credentials', 401)
        if user['temporary_password_expires_at'] and user['temporary_password_expires_at'] <= now():
            raise Problem('Mot de passe temporaire expiré. Contactez l’administrateur.', 'temporary-expired', 401)
        factor = db.execute('SELECT secret FROM mfa WHERE user_id=%s', (user['id'],)).fetchone()
        if factor and factor['secret']:
            challenge = secrets.token_urlsafe(32)
            db.execute('DELETE FROM mfa_challenges WHERE expires_at < now()')
            db.execute('INSERT INTO mfa_challenges(token_hash,user_id,expires_at) VALUES (%s,%s,%s)',
                       (digest(challenge), user['id'], now() + timedelta(minutes=5)))
            return jsonify(mfa_required=True, challenge=challenge)
        if user['temporary_password_expires_at']:
            return jsonify(password_change_required=True, challenge=issue_password_change(db, user, temporary=True))
        profile = load(db, user['id'], 'user')
        if profile is not None:
            profile['lastConnection'] = timestamp()
            save(db, user['id'], 'user', profile)
        return cookie_response(user, db, mfa_recommended=True)


def consume_mfa_code(db, uid, factor, code):
    if isinstance(code, str):
        code = code.strip()
    counter = totp.verify(factor['secret'], code, factor['last_counter'])
    if counter is not None:
        db.execute('UPDATE mfa SET last_counter=%s WHERE user_id=%s', (counter, uid))
        return True
    hashed = totp.recovery_hash(code)
    if hashed:
        return db.execute('DELETE FROM mfa_recovery WHERE user_id=%s AND code_hash=%s RETURNING code_hash',
                          (uid, hashed)).fetchone() is not None
    return False


@app.post('/api/auth/mfa/verify')
def mfa_verify():
    data = body()
    if isinstance(data.get('challenge'), str) and data['challenge'].startswith('admin.'):
        return admin_handlers['verify'](data)
    challenge, code = data.get('challenge'), data.get('code')
    if not isinstance(challenge, str) or not 32 <= len(challenge) <= 128:
        raise Problem('Vérification expirée. Recommencez la connexion.', 'mfa-expired', 401)
    rate_limit('mfa-ip:' + request.headers.get('X-Real-IP', request.remote_addr), 100)
    rate_limit('mfa-challenge:' + digest(challenge), 10)
    with connect() as db:
        user = db.execute('''SELECT u.id,u.email FROM users u JOIN mfa_challenges c ON c.user_id=u.id
            WHERE c.token_hash=%s AND c.expires_at > now() FOR UPDATE OF u''', (digest(challenge),)).fetchone()
        if not user:
            raise Problem('Vérification expirée. Recommencez la connexion.', 'mfa-expired', 401)
        rate_limit('mfa-user:' + user['id'], 15)
        pending = db.execute('SELECT token_hash FROM mfa_challenges WHERE token_hash=%s AND expires_at > now() FOR UPDATE',
                             (digest(challenge),)).fetchone()
        factor = load_factor(db, user['id'])
        if not pending or not factor or not factor['secret'] or not consume_mfa_code(db, user['id'], factor, code):
            g.security_attempt = (user['id'], 'mfa_failed')
            raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
        db.execute('DELETE FROM mfa_challenges WHERE user_id=%s', (user['id'],))
        current = db.execute('SELECT * FROM users WHERE id=%s', (user['id'],)).fetchone()
        if current['temporary_password_expires_at']:
            if current['temporary_password_expires_at'] <= now():
                raise Problem('Mot de passe temporaire expiré. Contactez l’administrateur.', 'temporary-expired', 401)
            return jsonify(password_change_required=True, challenge=issue_password_change(db, current, temporary=True))
        profile = load(db, user['id'], 'user')
        if profile is not None:
            profile['lastConnection'] = timestamp()
            save(db, user['id'], 'user', profile)
        return cookie_response(user, db)


def mfa_password(data):
    rate_limit('mfa-settings:' + g.user['id'], 15)
    user = g.db.execute('SELECT password_hash,mfa_reconfiguration_required FROM users WHERE id=%s FOR UPDATE', (g.user['id'],)).fetchone()
    if not session_user(g.db):
        raise Problem('Veuillez vous reconnecter.', 'unauthorized', 401)
    if g.user['mfa_reconfiguration_required']:
        if not user['mfa_reconfiguration_required']:
            raise Problem('Veuillez vous reconnecter.', 'unauthorized', 401)
        return load_factor(g.db, g.user['id'])
    password = data.get('password')
    if not isinstance(password, str) or len(password) > 256 or not check_password_hash(user['password_hash'], password):
        raise Problem('Mot de passe incorrect.', 'invalid-credentials', 401)
    return load_factor(g.db, g.user['id'])


def revoke_other_sessions():
    g.db.execute('DELETE FROM sessions WHERE user_id=%s AND token_hash<>%s',
                 (g.user['id'], digest(request.cookies['mysold_session'])))
    g.db.execute('DELETE FROM mfa_challenges WHERE user_id=%s', (g.user['id'],))


@app.post('/api/auth/account/password')
@app.post('/api/auth/account/email')
@authenticated
def change_account_credentials():
    if not g.user['registration_complete']:
        raise Problem('Terminez la création de votre compte.', 'registration-incomplete', 403)
    data = body()
    factor = mfa_password(data)
    changing_password = request.path.endswith('/password')
    if changing_password:
        value = data.get('newPassword')
        if not (isinstance(value, str) and 12 <= len(value) <= 256
                and re.search(r'[A-Z]', value) and re.search(r'[a-z]', value)
                and re.search(r'[0-9]', value) and re.search(r'[^a-zA-Z0-9\s]', value)):
            raise Problem('Choisissez un mot de passe respectant les critères indiqués.', 'weak-password')
        if value == data['password']:
            raise Problem('Choisissez un mot de passe différent du mot de passe actuel.', 'unchanged-password')
    else:
        value, _ = credentials({'email': data.get('email'), 'password': 'validation-only'})
        if admin_email() and value == admin_email():
            raise Problem('Cette adresse est réservée à l’administration.', 'reserved-email', 409)
        if value == g.user['email']:
            raise Problem('Cette adresse est déjà votre adresse de connexion.', 'unchanged-email')
    if factor and factor['secret'] and not consume_mfa_code(g.db, g.user['id'], factor, data.get('code')):
        raise Problem('Code incorrect.', 'invalid-mfa', 401)
    if changing_password:
        g.db.execute('UPDATE users SET password_hash=%s WHERE id=%s',
                     (generate_password_hash(value, method='scrypt'), g.user['id']))
    else:
        try:
            with g.db.transaction():
                g.db.execute('UPDATE users SET email=%s WHERE id=%s', (value, g.user['id']))
        except psycopg.errors.UniqueViolation:
            raise Problem('Cette adresse e-mail est déjà utilisée.', 'email-exists', 409)
        profile = load(g.db, g.user['id'], 'user') or {}
        profile['email'] = value
        save(g.db, g.user['id'], 'user', profile)
    revoke_other_sessions()
    g.db.execute('DELETE FROM password_challenges WHERE user_id=%s', (g.user['id'],))
    record_event(g.db, g.user['id'], 'password_changed' if changing_password else 'email_changed')
    return jsonify(ok=True)


def replace_recovery_codes():
    codes = totp.recovery_codes()
    g.db.execute('DELETE FROM mfa_recovery WHERE user_id=%s', (g.user['id'],))
    for code in codes:
        g.db.execute('INSERT INTO mfa_recovery(user_id,code_hash) VALUES (%s,%s)',
                     (g.user['id'], totp.recovery_hash(code)))
    return codes


@app.get('/api/auth/mfa')
@authenticated
def mfa_status():
    factor = g.db.execute('SELECT secret IS NOT NULL AS enabled FROM mfa WHERE user_id=%s', (g.user['id'],)).fetchone()
    count = g.db.execute('SELECT count(*) AS count FROM mfa_recovery WHERE user_id=%s', (g.user['id'],)).fetchone()
    return jsonify(enabled=bool(factor and factor['enabled']), recovery_remaining=count['count'])


@app.post('/api/auth/mfa/setup')
@authenticated
def mfa_setup():
    data = body()
    factor = mfa_password(data)
    if factor and factor['secret']:
        raise Problem('La double authentification est déjà activée.', status=409)
    secret = (factor['pending_secret'] if factor and factor['pending_secret']
              and factor['pending_expires_at'] > now() and not data.get('restart')
              else totp.new_secret())
    g.db.execute('''INSERT INTO mfa(user_id,pending_secret,pending_expires_at) VALUES (%s,%s,%s)
        ON CONFLICT(user_id) DO UPDATE SET pending_secret=excluded.pending_secret,pending_expires_at=excluded.pending_expires_at''',
        (g.user['id'], vault(g.db).mfa_seal(g.user['id'], secret), now() + timedelta(minutes=10)))
    return jsonify(secret=secret, uri=totp.provisioning_uri(secret, g.user['email']))


@app.post('/api/auth/registration/mfa/restart')
@authenticated
def restart_registration_mfa():
    # Never permit this onboarding action to reset a completed account's MFA.
    state = g.db.execute('SELECT registration_complete FROM users WHERE id=%s FOR UPDATE',
                         (g.user['id'],)).fetchone()
    if state['registration_complete']:
        raise Problem('Ce compte est déjà créé.', 'registration-complete', 403)
    factor = mfa_password(body())
    # Reuse an unexpired pending secret when retrying a lost reset response.
    secret = (factor['pending_secret'] if factor and not factor['secret']
              and factor['pending_secret'] and factor['pending_expires_at'] > now()
              else totp.new_secret())
    g.db.execute('DELETE FROM mfa_recovery WHERE user_id=%s', (g.user['id'],))
    revoke_other_sessions()
    g.db.execute('''INSERT INTO mfa(user_id,secret,pending_secret,pending_expires_at,last_counter)
        VALUES (%s,NULL,%s,%s,-1) ON CONFLICT(user_id) DO UPDATE SET
        secret=NULL,pending_secret=excluded.pending_secret,pending_expires_at=excluded.pending_expires_at,last_counter=-1''',
        (g.user['id'], vault(g.db).mfa_seal(g.user['id'], secret), now() + timedelta(minutes=10)))
    return jsonify(secret=secret, uri=totp.provisioning_uri(secret, g.user['email']))


@app.post('/api/auth/mfa/enable')
@authenticated
def mfa_enable():
    data = body()
    factor = mfa_password(data)
    if not factor or factor['secret'] or not factor['pending_secret'] or factor['pending_expires_at'] <= now():
        raise Problem('Configuration expirée. Recommencez l’activation.', 'mfa-setup-expired', 409)
    counter = totp.verify(factor['pending_secret'], data.get('code'))
    if counter is None:
        raise Problem('Code incorrect. Vérifiez l’heure de votre appareil.', 'invalid-mfa', 401)
    g.db.execute('''UPDATE mfa SET secret=pending_secret,pending_secret=NULL,pending_expires_at=NULL,last_counter=%s
        WHERE user_id=%s''', (counter, g.user['id']))
    codes = replace_recovery_codes()
    revoke_other_sessions()
    record_event(g.db, g.user['id'], 'mfa_enabled')
    if g.user['mfa_reconfiguration_required']:
        g.db.execute('UPDATE users SET mfa_reconfiguration_required=false WHERE id=%s', (g.user['id'],))
        g.db.execute('DELETE FROM sessions WHERE user_id=%s', (g.user['id'],))
        response = cookie_response(g.user, g.db)
        data = response.get_json()
        data.update(ok=True, recovery_codes=codes)
        response.set_data(app.json.dumps(data))
        return response
    return jsonify(ok=True, recovery_codes=codes)


@app.post('/api/auth/mfa/disable')
@authenticated
def mfa_disable():
    data = body()
    factor = mfa_password(data)
    if not factor or not factor['secret'] or not consume_mfa_code(g.db, g.user['id'], factor, data.get('code')):
        raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
    g.db.execute('DELETE FROM mfa WHERE user_id=%s', (g.user['id'],))
    revoke_other_sessions()
    record_event(g.db, g.user['id'], 'mfa_disabled')
    return jsonify(ok=True)


@app.post('/api/auth/mfa/recovery')
@authenticated
def mfa_recovery():
    data = body()
    factor = mfa_password(data)
    if not factor or not factor['secret'] or not consume_mfa_code(g.db, g.user['id'], factor, data.get('code')):
        raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
    codes = replace_recovery_codes()
    revoke_other_sessions()
    record_event(g.db, g.user['id'], 'recovery_codes_renewed')
    return jsonify(recovery_codes=codes)


@app.post('/api/auth/logout')
def logout():
    with connect() as db:
        closed = db.execute('DELETE FROM sessions WHERE token_hash=%s RETURNING user_id',
                            (digest(request.cookies.get('mysold_session', '')),)).fetchone()
        if closed:
            record_event(db, closed['user_id'], 'logout')
        db.execute('DELETE FROM administrator_sessions WHERE token_hash=%s',
                   (digest(request.cookies.get('mysold_admin_session', '')),))
    response = jsonify(ok=True)
    response.delete_cookie('mysold_session', path='/')
    response.delete_cookie('mysold_admin_session', path='/api')
    response.delete_cookie('mysold_admin_session', path='/api/admin')
    return response


@app.post('/api/auth/reauthenticate')
@authenticated
def reauthenticate():
    rate_limit('reauth:' + g.user['id'])
    password = body().get('password')
    if not isinstance(password, str) or len(password) > 256:
        raise Problem('Mot de passe invalide.', status=401)
    user = g.db.execute('SELECT password_hash FROM users WHERE id=%s', (g.user['id'],)).fetchone()
    if not check_password_hash(user['password_hash'], password):
        raise Problem('Mot de passe incorrect.', status=401)
    g.db.execute('UPDATE sessions SET verified_at=now() WHERE token_hash=%s',
                 (digest(request.cookies['mysold_session']),))
    return jsonify(ok=True)


@app.post('/api/auth/delete')
@authenticated
def delete_account():
    if not g.user['verified_at'] or now() - g.user['verified_at'] > timedelta(minutes=5):
        raise Problem('Confirmez votre mot de passe avant la suppression.', status=403)
    uid = g.user['id']
    g.db.execute('SELECT id FROM users WHERE id=%s FOR UPDATE', (uid,))
    if g.db.execute("SELECT 1 FROM shared_members WHERE user_id=%s AND role='owner'", (uid,)).fetchone():
        raise Problem('Transférez la propriété de vos comptes partagés ou supprimez les comptes partagés inutilisés avant de supprimer votre profil.', 'shared-owner', 409)
    g.db.execute('DELETE FROM users WHERE id=%s', (uid,))
    response = jsonify(ok=True)
    response.delete_cookie('mysold_session', path='/')
    return response


def local_path(value, collection=False):
    if not isinstance(value, str) or len(value) > 512:
        raise Problem('Chemin invalide.')
    parts = value.split('/')
    if len(parts) < 2 or parts[:2] != ['users', g.user['id']]:
        raise Problem('Accès refusé.', 'forbidden', 403)
    if len(parts) == 2 and not collection:
        return 'user'
    if len(parts) != (3 if collection else 4) or parts[2] not in COLLECTIONS:
        raise Problem('Collection inconnue.')
    if any(not re.fullmatch(r'[\w-]{1,128}', p) for p in parts[2:]):
        raise Problem('Identifiant invalide.')
    return '/'.join(parts[2:])


def absolute(path):
    return 'users/' + g.user['id'] + ('' if path == 'user' else '/' + path)


def load_factor(db, uid):
    factor = db.execute('SELECT * FROM mfa WHERE user_id=%s FOR UPDATE', (uid,)).fetchone()
    if factor:
        store = vault(db)
        for field in ('secret', 'pending_secret'):
            factor[field] = store.mfa_open(uid, factor[field])
    return factor


def load(db, uid, path):
    row = db.execute('SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND path=%s', (uid, path)).fetchone()
    return vault(db).decode(uid, row) if row else None


def save(db, uid, path, data):
    collection = path.split('/')[0] if path != 'user' else ''
    index, encrypted = vault(db).encode(uid, path, data)
    db.execute('''INSERT INTO documents(user_id,path,collection,data,sealed_data) VALUES (%s,%s,%s,%s,%s)
        ON CONFLICT(user_id,path) DO UPDATE SET data=excluded.data,sealed_data=excluded.sealed_data''',
        (uid, path, collection, Jsonb(index), encrypted))


@app.post('/api/documents/get')
@authenticated
def get_document():
    return jsonify(data=load(g.db, g.user['id'], local_path(body().get('path'))))


@app.post('/api/documents/query')
@authenticated
def query_documents():
    data = body()
    collection = local_path(data.get('path'), collection=True)
    clauses, params = ['user_id=%s', 'collection=%s'], [g.user['id'], collection]
    filters = data.get('filters', [])
    if not isinstance(filters, list) or len(filters) > 10:
        raise Problem('Filtres invalides.')
    private_query = bool(data.get('order') and data['order'] not in INDEX_FIELDS)
    normalized_filters = []
    for item in filters:
        if not isinstance(item, dict):
            raise Problem('Filtre invalide.')
        field, operator, value = item.get('field'), item.get('op'), item.get('value')
        if field not in FIELDS or operator not in {'eq', 'gte', 'lt'}:
            raise Problem('Filtre inconnu.')
        op = {'eq': '=', 'gte': '>=', 'lt': '<'}[operator]
        if isinstance(value, dict) and value.get('_type') == 'timestamp':
            expr = "data->%s->>'value'"
            value = parse_date(value['value']).isoformat(timespec='milliseconds').replace('+00:00', 'Z')
        else:
            expr = 'data->>%s'
            if isinstance(value, (dict, list)):
                raise Problem('Valeur de filtre invalide.')
            value = str(value).lower() if isinstance(value, bool) else str(value)
        normalized_filters.append((field, operator, value))
        if field not in INDEX_FIELDS:
            private_query = True
        else:
            clauses.append(f'{expr} {op} %s')
            params.extend([field, value])
    order = data.get('order')
    if order and order not in FIELDS:
        raise Problem('Tri inconnu.')
    direction = 'DESC' if data.get('descending') else 'ASC'
    ordering = 'path ASC'
    if order and order in INDEX_FIELDS:
        expr = "data->%s->>'value'" if order in {'date', 'createdAt'} else 'data->>%s'
        ordering = f'{expr} {direction} NULLS LAST, path ASC'
        params.append(order)
    try:
        offset = int(data.get('cursor') or 0)
        maximum = data.get('limit')
        maximum = None if maximum is None else int(maximum)
    except (ValueError, TypeError):
        raise Problem('Pagination invalide.')
    if offset < 0 or (maximum is not None and maximum < 1):
        raise Problem('Pagination invalide.')
    count = 500 if maximum is None else min(500, max(0, maximum-offset))
    store = vault(g.db)
    if private_query:
        if order and order in INDEX_FIELDS:
            params.pop()  # Server-side sorting applies after private filtering.
        rows = g.db.execute('SELECT path,data,sealed_data FROM documents WHERE ' + ' AND '.join(clauses), params).fetchall()
        rows = [{'path': r['path'], 'data': store.decode(g.user['id'], r)} for r in rows]
        def text_value(document, field):
            value = document.get(field)
            if isinstance(value, dict) and value.get('_type') == 'timestamp':
                value = value.get('value')
            if value is None:
                return None
            if field in {'amount', 'balance'}:
                return Decimal(str(value))
            return str(value).lower() if isinstance(value, bool) else str(value)
        for field, operator, value in normalized_filters:
            if field in {'amount', 'balance'}:
                try:
                    value = Decimal(value)
                    if not value.is_finite():
                        raise InvalidOperation()
                except InvalidOperation:
                    raise Problem('Montant de filtre invalide.')
            rows = [r for r in rows if (actual := text_value(r['data'], field)) is not None and
                    {'eq': lambda: actual == value, 'gte': lambda: actual >= value, 'lt': lambda: actual < value}[operator]()]
        rows.sort(key=lambda r: r['path'])
        if order:
            present = [r for r in rows if text_value(r['data'], order) is not None]
            missing = [r for r in rows if text_value(r['data'], order) is None]
            present.sort(key=lambda r: text_value(r['data'], order), reverse=direction == 'DESC')
            rows = present + missing
        rows = rows[offset:offset+count+1]
    else:
        params.extend([count+1, offset])
        rows = g.db.execute('SELECT path,data,sealed_data FROM documents WHERE ' + ' AND '.join(clauses) +
                            ' ORDER BY ' + ordering + ' LIMIT %s OFFSET %s', params).fetchall()
        rows = [{'path': r['path'], 'data': store.decode(g.user['id'], r)} for r in rows]
    more = len(rows) > count and (maximum is None or offset+count < maximum)
    return jsonify(documents=[{'path': absolute(r['path']), 'data': r['data']} for r in rows[:count]],
                   cursor=str(offset+count) if more else None)


def parse_date(value):
    try:
        result = datetime.fromisoformat(value.replace('Z', '+00:00'))
        if result.tzinfo is None:
            result = result.replace(tzinfo=UTC)
        return result.astimezone(UTC)
    except (ValueError, AttributeError, OverflowError):
        raise Problem('Date invalide.')


def money(value):
    try:
        if isinstance(value, bool):
            raise ValueError()
        number = Decimal(str(value))
        if not number.is_finite() or abs(number) > Decimal('1000000000000'):
            raise ValueError()
        return float(number.quantize(Decimal('.01'), rounding=ROUND_HALF_UP))
    except (ValueError, InvalidOperation):
        raise Problem('Montant invalide.')


def resolve(value, previous=None, depth=0):
    if depth > 20:
        raise Problem('Document trop imbriqué.')
    if isinstance(value, dict):
        if '_op' in value:
            if value['_op'] == 'serverTimestamp':
                return timestamp()
            if value['_op'] == 'increment':
                return money(Decimal(str(previous or 0)) + Decimal(str(money(value.get('value')))))
            raise Problem('Opération inconnue.')
        if value.get('_type') == 'timestamp':
            return {'_type': 'timestamp', 'value': parse_date(value.get('value')).isoformat(timespec='milliseconds').replace('+00:00', 'Z')}
        return {k: resolve(v, (previous or {}).get(k) if isinstance(previous, dict) else None, depth+1)
                for k, v in value.items()}
    if isinstance(value, list):
        return [resolve(v, depth=depth+1) for v in value]
    if isinstance(value, str) and len(value) > 20000:
        raise Problem('Texte trop long.')
    return value


def validate_document(path, data):
    if path.split('/')[0] in {'accounts', 'categories', 'investments'}:
        if 'archived' in data and type(data['archived']) is not bool:
            raise Problem('Statut d’archivage invalide.')
    if not isinstance(data, dict):
        raise Problem('Document invalide.')
    if len(json.dumps(data)) > 262144:
        raise Problem('Document trop volumineux.')
    collection = path.split('/')[0]
    if collection in {'balanceEvents', 'annualReferences'}:
        if not re.fullmatch(r'(accounts|investments)/[^/]{1,200}', str(data.get('entityPath', ''))):
            raise Problem('Élément de référence invalide.')
        data['amount'] = money(data.get('amount'))
        if collection == 'balanceEvents':
            if not isinstance(data.get('date'), dict) or data['date'].get('_type') != 'timestamp':
                raise Problem('Date d’ajustement invalide.')
            data['date']['value'] = parse_date(data['date'].get('value')).isoformat(timespec='milliseconds').replace('+00:00', 'Z')
        elif type(data.get('year')) is not int or not 1900 <= data['year'] <= 2200:
            raise Problem('Année invalide.')
    for field in ('balance', 'amount'):
        if field in data:
            data[field] = money(data[field])
    if path == 'user':
        if not set(data).issubset(PROFILE_FIELDS):
            raise Problem('Champ de profil non autorisé.')
        if data.get('pin') is not None and not re.fullmatch(r'[a-fA-F0-9]{64}', str(data['pin'])):
            raise Problem('PIN invalide.')
        if 'investmentCategories' in data:
            try:
                data['investmentCategories'] = validate_categories(data['investmentCategories'])
            except ValueError as error:
                raise Problem(str(error))
    elif collection in {'accounts', 'categories', 'investments'}:
        if not isinstance(data.get('name'), str) or not data['name'].strip() or len(data['name']) > 200:
            raise Problem('Le nom doit contenir de 1 à 200 caractères.')
        if collection == 'categories' and data.get('type') not in {'expense', 'income'}:
            raise Problem('Type de catégorie invalide.')
        if collection == 'investments':
            if data.get('investmentType') is None:
                data['investmentType'] = 'other'
            if not isinstance(data['investmentType'], str) or not re.fullmatch(r'[A-Za-z0-9_-]{1,80}', data['investmentType']):
                raise Problem('Catégorie d’investissement invalide.')
    elif collection == 'transactions':
        if data.get('type') not in {'expense', 'income', 'investment', 'transfer'} or data.get('amount', 0) <= 0:
            raise Problem('Transaction invalide.')
        if not isinstance(data.get('date'), dict) or data['date'].get('_type') != 'timestamp':
            raise Problem('Date de transaction manquante.')
        data['date']['value'] = parse_date(data['date'].get('value')).isoformat(timespec='milliseconds').replace('+00:00', 'Z')
        if data.get('fromAccountId') and data.get('fromAccountId') == data.get('toAccountId'):
            raise Problem('Les comptes source et destination doivent être différents.')


TRANSACTION_LINKS = (
    ('fromAccountId', 'accounts'), ('toAccountId', 'accounts'),
    ('categoryId', 'categories'), ('investmentId', 'investments'),
)


def validate_links(db, uid, path, data, previous=None):
    collection = path.split('/')[0]
    if path == 'user':
        removed = category_ids(previous) - category_ids(data)
        if removed:
            rows = db.execute("SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection='investments'", (uid,)).fetchall()
            if any(vault(db).decode(uid, row).get('investmentType', 'other') in removed for row in rows):
                raise Problem('Cette catégorie contient des actifs. Réaffectez-les avant de la supprimer.', 'in-use', 409)
    if collection in {'balanceEvents', 'annualReferences'}:
        if not load(db, uid, data['entityPath']) and not body().get('restore', False):
            raise Problem('Élément introuvable.')
        if collection == 'annualReferences' and path.split('/')[-1] != digest(data['entityPath'] + ':' + str(data['year'])):
            raise Problem('Identifiant de référence invalide.')
    if collection == 'transactions':
        for field, target in TRANSACTION_LINKS:
            value = data.get(field)
            if value:
                linked = load(db, uid, target + '/' + str(value))
                if linked is None:
                    raise Problem('Référence introuvable : ' + field)
                if linked.get('archived') and not body().get('restore') and (
                    not previous or previous.get(field) != value
                    or any(previous.get(key) != data.get(key) for key in ('type', 'amount', 'date'))
                ):
                    raise Problem('Cette opération utilise un élément archivé.', 'archived', 409)
        kind = data['type']
        if kind in {'expense', 'income'}:
            if not data.get('fromAccountId') or not data.get('categoryId'):
                raise Problem('Compte et catégorie requis.')
            category = load(db, uid, 'categories/' + data['categoryId'])
            account = load(db, uid, 'accounts/' + data['fromAccountId'])
            if category['type'] != kind or account.get('managedByInvestments'):
                raise Problem('Compte ou catégorie incompatible.')
        if kind == 'investment':
            inv = load(db, uid, 'investments/' + str(data.get('investmentId')))
            source = load(db, uid, 'accounts/' + str(data.get('fromAccountId')))
            if not inv or not source or source.get('managedByInvestments') or inv.get('holdingAccountId') != data.get('toAccountId'):
                raise Problem('Comptes de l’investissement invalides.')
        if kind == 'transfer':
            if not data.get('toAccountId') or not (data.get('fromAccountId') or data.get('investmentId')):
                raise Problem('Source et destination requises.')
            destination = load(db, uid, 'accounts/' + data['toAccountId'])
            source = load(db, uid, 'accounts/' + str(data.get('fromAccountId')))
            if destination.get('managedByInvestments') or (source and source.get('managedByInvestments') and not data.get('investmentId')):
                raise Problem('Utilisez un retrait d’actif pour ce compte.')
            if data.get('investmentId'):
                investment = load(db, uid, 'investments/' + data['investmentId'])
                if investment.get('holdingAccountId') != data.get('fromAccountId'):
                    raise Problem('Le compte source ne détient pas cet actif.')
    elif collection == 'investments':
        account = load(db, uid, 'accounts/' + str(data.get('holdingAccountId')))
        if not account or not account.get('managedByInvestments'):
            raise Problem('Un compte support géré par les investissements est requis.')
        if account.get('archived') and not data.get('archived'):
            raise Problem('Réactivez d’abord le compte support.', 'archived', 409)
        if data.get('balance', 0) < 0:
            raise Problem('La valeur d’un actif ne peut pas être négative.')
        kind = data.get('investmentType', 'other')
        if kind not in category_ids(load(db, uid, 'user')) and not body().get('restore', False):
            if previous is None or previous.get('investmentType', 'other') != kind:
                raise Problem('Catégorie d’investissement introuvable.')


def validate_removed_transaction(db, uid, previous):
    messages = {
        'accounts': 'Cette transaction est liée à un compte archivé. Désarchivez-le avant de réessayer.',
        'categories': 'Cette transaction est liée à une catégorie archivée. Désarchivez-la avant de réessayer.',
        'investments': 'Cette transaction est liée à un actif archivé. Désarchivez-le avant de réessayer.',
    }
    for field, collection in TRANSACTION_LINKS:
        value = previous.get(field)
        if value:
            linked = load(db, uid, f'{collection}/{value}')
            if linked and linked.get('archived'):
                raise Problem(messages[collection], 'archived', 409)


def validate_removed_entity(db, uid, path, previous):
    collection, entity_id = path.split('/')
    if previous is None:
        return
    if collection == 'categories' and previous.get('name', '').lower() == 'others':
        raise Problem('La catégorie Others est protégée.', 'in-use', 409)
    fields = {'accounts': ['fromAccountId', 'toAccountId'],
              'categories': ['categoryId'], 'investments': ['investmentId']}[collection]
    reference_messages = {
        'accounts': 'Ce compte est utilisé par des transactions. Modifiez le compte dans les transactions concernées avant de réessayer.',
        'categories': 'Cette catégorie est utilisée par des transactions. Réaffectez les transactions concernées à une autre catégorie avant de réessayer.',
        'investments': 'Cet actif est utilisé par des transactions. Modifiez l’actif dans les transactions concernées avant de réessayer.',
    }
    for field in fields:
        if db.execute("SELECT 1 FROM documents WHERE user_id=%s AND collection='transactions' AND data @> %s LIMIT 1",
                      (uid, Jsonb({field: entity_id}))).fetchone():
            raise Problem(reference_messages[collection], 'in-use', 409)
    if collection == 'accounts' and db.execute(
        "SELECT 1 FROM documents WHERE user_id=%s AND collection='investments' AND data @> %s LIMIT 1",
        (uid, Jsonb({'holdingAccountId': entity_id})),
    ).fetchone():
        raise Problem('Ce compte sert de support à des actifs. Changez leur compte support avant de réessayer.', 'in-use', 409)
    if collection != 'categories' and cents(previous.get('balance')):
        raise Problem('La suppression est possible uniquement si le solde est à zéro.', 'nonzero-balance', 409)
    if collection != 'categories':
        rows = db.execute("SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection IN ('balanceEvents','annualReferences')", (uid,)).fetchall()
        for row in rows:
            entry = vault(db).decode(uid, row)
            if entry.get('entityPath') != path:
                continue
            if row['path'].startswith('balanceEvents/') and entry.get('kind') == 'initial' and not cents(entry.get('amount')):
                db.execute('DELETE FROM documents WHERE user_id=%s AND path=%s', (uid, row['path']))
            else:
                raise Problem('Cet élément a un historique de solde, même sans transaction liée. Archivez-le pour conserver cet historique.', 'in-use', 409)


@app.post('/api/documents/commit')
@authenticated
def commit():
    payload = body()
    if 'restore' in payload and type(payload['restore']) is not bool:
        raise Problem('Mode de restauration invalide.')
    operations, request_id = payload.get('operations'), payload.get('requestId')
    if not isinstance(operations, list) or not 1 <= len(operations) <= 500:
        raise Problem('Un lot doit contenir de 1 à 500 opérations.')
    if not isinstance(request_id, str) or not re.fullmatch('[a-f0-9]{32}', request_id):
        raise Problem('Identifiant de requête invalide.')
    db, uid = g.db, g.user['id']
    # Serialize writes for this user. All increments, links and balances are
    # checked inside the same database transaction, including concurrent tabs.
    db.execute('SELECT id FROM users WHERE id=%s FOR UPDATE', (uid,))
    if db.execute('SELECT 1 FROM requests WHERE user_id=%s AND id=%s', (uid, request_id)).fetchone():
        return jsonify(ok=True)
    touched, originals, investments_changed = {}, {}, False
    financial_change = any(isinstance(o, dict) and isinstance(o.get('path'), str) and
        o['path'].split('/')[-2:-1] and o['path'].split('/')[-2] in
        {'accounts', 'investments', 'transactions', 'categories', 'annualReferences', 'balanceEvents'} for o in operations)
    before_values = {r['path']: vault(db).decode(uid, r) for r in db.execute(
        "SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection IN ('accounts','investments')", (uid,)).fetchall()} if financial_change else {}
    for operation in operations:
        if not isinstance(operation, dict):
            raise Problem('Opération invalide.')
        path = local_path(operation.get('path'))
        action = operation.get('action')
        old = load(db, uid, path)
        if path.startswith('transactions/') and (
                (old or {}).get('sharedTransferId') or
                (isinstance(operation.get('data'), dict) and any(key in operation['data']
                    for key in ('sharedTransferId','sharedAccountId','sharedAccountName')))):
            raise Problem('Modifiez ce transfert depuis le compte de son auteur.', 'linked-transfer', 409)
        originals.setdefault(path, copy.deepcopy(old))
        if action == 'delete':
            if path == 'user':
                raise Problem('Utilisez la suppression de compte.', status=403)
            db.execute('DELETE FROM documents WHERE user_id=%s AND path=%s', (uid, path))
            touched[path] = None
        elif action in {'set', 'update'}:
            if action == 'update' and old is None:
                raise Problem('Document introuvable.', status=404)
            patch = operation.get('data')
            if not isinstance(patch, dict):
                raise Problem('Données invalides.')
            merged = copy.deepcopy(old or {}) if action == 'update' or operation.get('merge') else {}
            for key, value in patch.items():
                merged[key] = resolve(value, (old or {}).get(key))
            validate_document(path, merged)
            if path == 'user':
                merged['email'], merged['authProvider'] = g.user['email'], 'password'
            save(db, uid, path, merged)
            touched[path] = merged
        else:
            raise Problem('Action inconnue.')
        investments_changed |= path.startswith('investments/')
    # Check before other validations, so a failed balance reversal points to
    # the archived reference rather than a secondary balance error.
    for path, data in touched.items():
        if path.startswith('transactions/') and data is None and originals[path]:
            validate_removed_transaction(db, uid, originals[path])
    for path, data in touched.items():
        if data is not None:
            validate_links(db, uid, path, data, originals[path])
            if path.startswith('investments/') and data.get('archived') and cents(data.get('balance')):
                raise Problem('Le solde doit être nul pour archiver cet élément.', 'nonzero-balance', 409)
            if path.startswith('categories/') and data.get('archived') and (originals[path] or data).get('name', '').lower() == 'others':
                raise Problem('La catégorie Others est protégée.', 'in-use', 409)
        elif path.split('/')[0] in {'accounts', 'categories', 'investments'}:
            validate_removed_entity(db, uid, path, originals[path])
    # Managed account values always derive from holdings, including CSV imports.
    account_rows = db.execute("SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection='accounts'", (uid,)).fetchall()
    for row in account_rows:
        path, account = row['path'], vault(db).decode(uid, row)
        if account.get('managedByInvestments'):
            if investments_changed or path in touched:
                values = db.execute("SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection='investments' AND data->>'holdingAccountId'=%s", (uid, path.split('/')[-1])).fetchall()
                holdings = [vault(db).decode(uid, value) for value in values]
                if account.get('archived') and any(not asset.get('archived') for asset in holdings):
                    raise Problem('Archivez d’abord les actifs de ce compte.', 'in-use', 409)
                account['balance'] = money(sum((Decimal(str(asset.get('balance', 0))) for asset in holdings), Decimal(0)))
                save(db, uid, path, account)
        elif path in touched:
            previous = originals[path]
            # Explicit balance edits may represent an opening balance/overdraft;
            # transaction debits, represented as increments, must remain funded.
            debit = any(o.get('path') == absolute(path) and isinstance(o.get('data', {}).get('balance'), dict)
                        and o['data']['balance'].get('_op') == 'increment' for o in operations)
            if debit and account.get('balance', 0) < 0:
                raise Problem('Solde insuffisant.', 'insufficient-funds', 409)
            if previous and previous.get('managedByInvestments'):
                if db.execute("SELECT 1 FROM documents WHERE user_id=%s AND collection='investments' AND data->>'holdingAccountId'=%s LIMIT 1", (uid, path.split('/')[-1])).fetchone():
                    raise Problem('Ce compte détient encore des investissements.')
        if account.get('archived') and cents(account.get('balance')):
            raise Problem('Le solde doit être nul pour archiver cet élément.', 'nonzero-balance', 409)
    tx_changes = {}
    for path, value in touched.items():
        if path.startswith('transactions/'):
            for sign, tx in [(-1, originals[path]), (1, value)]:
                for entity, change in effects(tx or {}).items():
                    tx_changes[entity] = tx_changes.get(entity, 0) + sign * change
    # Restores carry their own history; never generate duplicate adjustments.
    if financial_change and not payload.get('restore'):
        for row in db.execute("SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection IN ('accounts','investments')", (uid,)).fetchall():
            path = row['path']
            if path not in before_values:
                current = vault(db).decode(uid, row)
                save(db, uid, 'balanceEvents/' + secrets.token_hex(16), dict(entityPath=path, kind='initial', amount=current.get('balance', 0), date=timestamp()))
                continue
            current = vault(db).decode(uid, row)
            residual = cents(current.get('balance')) - cents(before_values[path].get('balance')) - tx_changes.get(path, 0)
            if residual:
                save(db, uid, 'balanceEvents/' + secrets.token_hex(16), dict(entityPath=path, kind='adjustment', amount=residual / 100, date=timestamp()))
    if financial_change:
        db.execute('DELETE FROM annual_analysis_cache WHERE user_id=%s', (uid,))
    db.execute("DELETE FROM requests WHERE user_id=%s AND created_at < now() - interval '7 days'", (uid,))
    db.execute('INSERT INTO requests(user_id,id) VALUES (%s,%s)', (uid, request_id))
    return jsonify(ok=True)


@app.post('/api/analysis/annual')
@authenticated
def annual_analysis():
    year = body().get('year')
    if type(year) is not int or not 1900 <= year <= now().year:
        raise Problem('Année invalide.')
    uid, db = g.user['id'], g.db
    # Serialize cache construction with commits: never publish a stale version.
    db.execute('SELECT id FROM users WHERE id=%s FOR UPDATE', (uid,))
    path = 'analysis/' + str(year)
    row = db.execute('SELECT data,sealed_data FROM annual_analysis_cache WHERE user_id=%s AND year=%s', (uid, year)).fetchone()
    if row:
        result = vault(db).decode(uid, dict(row, path=path))
        if result['asOf'][:10] == min(now(), datetime(year + 1, 1, 1, tzinfo=UTC)).isoformat()[:10]:
            return jsonify(result)
    rows = db.execute("SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection IN ('accounts','categories','investments','annualReferences')", (uid,)).fetchall()
    rows += db.execute("SELECT path,data,sealed_data FROM documents WHERE user_id=%s AND collection IN ('transactions','balanceEvents') AND data->'date'->>'value'>=%s",
                       (uid, f'{year-1:04d}-01-01T00:00:00.000Z')).fetchall()
    docs = {r['path']: vault(db).decode(uid, r) for r in rows}
    result = build_analysis(docs, year, now())
    index, sealed = vault(db).encode(uid, path, result)
    db.execute('INSERT INTO annual_analysis_cache(user_id,year,data,sealed_data) VALUES (%s,%s,%s,%s) ON CONFLICT(user_id,year) DO UPDATE SET data=excluded.data,sealed_data=excluded.sealed_data', (uid, year, Jsonb(index), sealed))
    return jsonify(result)


configure_shared(app, authenticated, body, Problem, rate_limit, load, save)
admin_handlers = configure_admin(app, connect, body, Problem, rate_limit)
issue_password_change = configure_recovery(app, connect, body, credentials, Problem,
                                          rate_limit, load, load_factor, now, digest, consume_mfa_code)


if __name__ == '__main__':
    migrate()
    app.run(host='127.0.0.1', port=8000)
