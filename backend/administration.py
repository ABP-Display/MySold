"""Instance operations with separate identities, cookies and explicit projections."""
import hashlib
import os
import re
import secrets
import json
from datetime import datetime, timedelta, timezone
from functools import wraps
from flask import g, jsonify, request, redirect
from werkzeug.security import check_password_hash, generate_password_hash
from account_maintenance import temporary_password
import totp
from encryption import seal, unseal, read_master, canonical
from security_events import EVENTS, record_event

COOKIE = 'mysold_admin_session'
LIFETIME = timedelta(hours=12)
DUMMY_HASH = generate_password_hash(secrets.token_hex(24), method='scrypt')


def admin_email():
    return os.getenv('MYSOLD_ADMIN_EMAIL', '').strip().lower()


def hashed(value):
    return hashlib.sha256(value.encode()).hexdigest()


def prepare_admin(connect):
    with connect() as db:
        db.execute('SELECT pg_advisory_xact_lock(183667922)')
        email = admin_email()
        if email:
            db.execute('DELETE FROM administrators WHERE email<>%s', (email,))
        else:
            db.execute('DELETE FROM administrator_sessions')
            db.execute('DELETE FROM administrator_challenges')


def encrypt_factor(value, purpose):
    return seal(read_master(), value.encode(), canonical(['mysold', 'administrator', purpose]))


def decrypt_factor(value, purpose):
    return unseal(read_master(), value, canonical(['mysold', 'administrator', purpose])).decode()


def bootstrap_admin(connect, force=False):
    email = admin_email()
    if not email:
        return None
    if len(email) > 254 or not re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+', email):
        raise ValueError('MYSOLD_ADMIN_EMAIL : adresse e-mail invalide.')
    with connect() as db:
        db.execute('SELECT pg_advisory_xact_lock(183667922)')
        current = db.execute('SELECT email,bootstrap_issued_at,must_change_password FROM administrators WHERE id=1 FOR UPDATE').fetchone()
        if (current and current['email'] == email and not force
                and (current['bootstrap_issued_at'] or not current['must_change_password'])):
            return None
        if current and current['email'] != email:
            db.execute('DELETE FROM administrators WHERE id=1')
        password = 'Ad1!' + secrets.token_urlsafe(24)
        db.execute('''INSERT INTO administrators(id,email,password_hash,password_expires_at,bootstrap_issued_at)
            VALUES (1,%s,%s,now()+interval '24 hours',now()) ON CONFLICT(id) DO UPDATE
            SET email=EXCLUDED.email,password_hash=EXCLUDED.password_hash,
                password_expires_at=EXCLUDED.password_expires_at,must_change_password=true,
                bootstrap_issued_at=EXCLUDED.bootstrap_issued_at''',
                   (email, generate_password_hash(password, method='scrypt')))
        db.execute('DELETE FROM administrator_sessions')
        db.execute('DELETE FROM administrator_challenges')
    return {'email': email, 'password': password}


def announce_admin(created):
    if created:
        print('Administration MySold : connectez-vous sur la page de connexion habituelle — ' + created['email'], flush=True)
        print('Jeton initial (mot de passe valable 24 h, remplacement obligatoire) : ' + created['password'], flush=True)
        print('Ce mot de passe ne sera plus affiché. Pour le renouveler : python manage.py admin-password', flush=True)


# Logical row bytes include owned shared data, never the values of those rows.
# Indexes, backups and free database pages cannot be attributed per user.
STORAGE = '''WITH personal AS (
 SELECT user_id, sum(pg_column_size(d))::bigint AS bytes,
 count(*) AS documents,
 count(*) FILTER(WHERE collection='accounts') AS accounts,
 count(*) FILTER(WHERE collection='transactions') AS transactions,
 count(*) FILTER(WHERE collection='investments') AS investments
 FROM documents d GROUP BY user_id
), extras AS (
 SELECT user_id,sum(bytes)::bigint AS bytes FROM (
  SELECT user_id,pg_column_size(c) AS bytes FROM annual_analysis_cache c
  UNION ALL SELECT user_id,pg_column_size(k) FROM user_data_keys k
  UNION ALL SELECT user_id,pg_column_size(p) FROM shared_entry_private p
 ) x GROUP BY user_id
), shared_entries_size AS (
 SELECT account_id,sum(pg_column_size(e))::bigint AS bytes FROM shared_entries e GROUP BY account_id
), owned AS (
 SELECT m.user_id,sum(pg_column_size(a)+coalesce(e.bytes,0))::bigint AS bytes
 FROM shared_accounts a JOIN shared_members m ON m.account_id=a.id AND m.role='owner'
 LEFT JOIN shared_entries_size e ON e.account_id=a.id GROUP BY m.user_id
), totals AS (
 SELECT u.id,coalesce(p.bytes,0)+coalesce(x.bytes,0)+coalesce(o.bytes,0) AS bytes,
 coalesce(p.documents,0) AS documents,coalesce(p.accounts,0) AS accounts,
 coalesce(p.transactions,0) AS transactions,coalesce(p.investments,0) AS investments
 FROM users u LEFT JOIN personal p ON p.user_id=u.id
 LEFT JOIN extras x ON x.user_id=u.id LEFT JOIN owned o ON o.user_id=u.id
) '''


def configure_admin(app, connect, body, Problem, rate_limit):
    def identity(db, lock=False):
        token = request.cookies.get(COOKIE, '')
        if not admin_email() or not token or len(token) > 128:
            return None
        return db.execute('''SELECT a.*,s.expires_at,s.mfa_verified FROM administrators a
            JOIN administrator_sessions s ON s.administrator_id=a.id
            WHERE a.email=%s AND s.token_hash=%s AND s.expires_at>now()
            AND (a.password_expires_at IS NULL OR a.password_expires_at>now())'''
            + (' FOR UPDATE OF a' if lock else ''), (admin_email(), hashed(token))).fetchone()

    def protected(function=None, *, allow_change=False, allow_enrollment=False):
        def decorate(action):
            @wraps(action)
            def wrapped(*args, **kwargs):
                with connect() as db:
                    # Credential changes and resets serialize on the admin row.
                    admin = identity(db, lock=request.method == 'POST')
                    if not admin:
                        raise Problem('Connectez-vous à l’administration.', 'admin-unauthorized', 401)
                    if admin['must_change_password'] and not allow_change:
                        raise Problem('Remplacez d’abord votre mot de passe initial.', 'admin-password-required', 403)
                    factor = db.execute('SELECT * FROM administrator_mfa WHERE administrator_id=1').fetchone()
                    if not allow_change and not allow_enrollment and not (
                            factor and factor['secret'] and factor['recovery_confirmed'] and admin['mfa_verified']):
                        raise Problem('Terminez la configuration A2F de l’administration.', 'admin-mfa-required', 403)
                    if (allow_change and factor and factor['secret'] and not admin['mfa_verified']):
                        raise Problem('Confirmez votre A2F pour continuer.', 'admin-mfa-required', 403)
                    g.admin_db, g.admin = db, admin
                    return action(*args, **kwargs)
            return wrapped
        return decorate(function) if function else decorate

    def public_identity(db, admin):
        factor = db.execute('''SELECT secret IS NOT NULL AS enabled,recovery_confirmed,
            pending_secret IS NOT NULL AND pending_expires_at>now() AS pending
            FROM administrator_mfa WHERE administrator_id=1''').fetchone()
        return {'email': admin['email'], 'mustChangePassword': admin['must_change_password'],
                'mfaEnabled': bool(factor and factor['enabled']), 'mfaVerified': bool(admin.get('mfa_verified')),
                'mfaSetupPending': bool(factor and factor['pending']),
                'recoveryRequired': bool(factor and factor['enabled'] and not factor['recovery_confirmed'])}

    def session_response(db, admin, mfa_verified=False):
        token = secrets.token_urlsafe(32)
        expiry = datetime.now(timezone.utc) + (LIFETIME if mfa_verified and not admin['must_change_password'] else timedelta(minutes=15))
        if admin['password_expires_at']:
            expiry = min(expiry, admin['password_expires_at'])
        db.execute('DELETE FROM administrator_sessions WHERE expires_at<=now()')
        old = request.cookies.get(COOKIE, '')
        if old and len(old) <= 128:
            db.execute('DELETE FROM administrator_sessions WHERE token_hash=%s', (hashed(old),))
        db.execute('INSERT INTO administrator_sessions(token_hash,administrator_id,expires_at,mfa_verified) VALUES (%s,1,%s,%s)', (hashed(token), expiry, mfa_verified))
        admin = {**admin, 'mfa_verified': mfa_verified}
        response = jsonify(admin=public_identity(db, admin), expiresAt=expiry.isoformat())
        response.delete_cookie(COOKIE, path='/api/admin')
        response.delete_cookie('mysold_session', path='/')
        user_token = request.cookies.get('mysold_session', '')
        if user_token and len(user_token) <= 128:
            db.execute('DELETE FROM sessions WHERE token_hash=%s', (hashed(user_token),))
        response.set_cookie(COOKIE, token, httponly=True, samesite='Strict', path='/api',
            secure=os.getenv('COOKIE_SECURE', 'true').lower() == 'true'
            or request.headers.get('Origin', '').startswith('https://'),
            max_age=max(0, int((expiry-datetime.now(timezone.utc)).total_seconds())))
        return response

    def confirm_password(value):
        rate_limit('admin-confirm:' + g.admin['email'], 10)
        if (not isinstance(value, str) or len(value) > 256
                or not check_password_hash(g.admin['password_hash'], value)):
            raise Problem('Mot de passe administrateur incorrect.', 'admin-invalid-password', 401)

    def consume_code(db, factor, code):
        if not factor or not factor['secret']:
            return False
        code = code.strip() if isinstance(code, str) else code
        counter = totp.verify(decrypt_factor(factor['secret'], 'totp'), code, factor['last_counter'])
        if counter is not None:
            db.execute('UPDATE administrator_mfa SET last_counter=%s WHERE administrator_id=1', (counter,))
            return True
        value = totp.recovery_hash(code)
        return bool(value and db.execute('''DELETE FROM administrator_mfa_recovery
            WHERE administrator_id=1 AND code_hash=%s RETURNING code_hash''', (value,)).fetchone())

    def verify_admin(data):
        challenge = data.get('challenge')
        rate_limit('admin-mfa-ip:' + request.headers.get('X-Real-IP', request.remote_addr), 60)
        if not isinstance(challenge, str) or not re.fullmatch(r'admin\.[A-Za-z0-9_-]{43}', challenge):
            raise Problem('Vérification expirée. Recommencez la connexion.', 'mfa-expired', 401)
        rate_limit('admin-mfa-ticket:' + hashed(challenge), 10)
        with connect() as db:
            admin = db.execute('SELECT * FROM administrators WHERE id=1 AND email=%s FOR UPDATE', (admin_email(),)).fetchone()
            ticket = db.execute('SELECT 1 FROM administrator_challenges WHERE token_hash=%s AND expires_at>now() FOR UPDATE', (hashed(challenge),)).fetchone()
            if not admin or not ticket or (admin['password_expires_at'] and admin['password_expires_at']<=datetime.now(timezone.utc)):
                raise Problem('Vérification expirée. Recommencez la connexion.', 'mfa-expired', 401)
            rate_limit('admin-mfa-user:' + admin['email'], 15)
            factor = db.execute('SELECT * FROM administrator_mfa WHERE administrator_id=1').fetchone()
            if not consume_code(db, factor, data.get('code')):
                raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
            db.execute('DELETE FROM administrator_challenges WHERE token_hash=%s', (hashed(challenge),))
            db.execute('UPDATE administrators SET last_login_at=now() WHERE id=1')
            return session_response(db, admin, mfa_verified=True)

    def common_session():
        if not admin_email() or not request.cookies.get(COOKIE):
            return None
        with connect() as db:
            admin = identity(db)
            if not admin:
                return None
            return {'user': None, 'admin': public_identity(db, admin), 'expiresAt': admin['expires_at'].isoformat()}

    @app.get('/admin')
    @app.get('/admin/')
    def admin_entry():
        announce_admin(bootstrap_admin(connect))
        response = redirect('/', code=302)
        response.headers['X-Robots-Tag'] = 'noindex, nofollow, noarchive'
        return response

    @app.get('/api/admin/mfa')
    @protected(allow_enrollment=True)
    def administrator_mfa_status():
        factor = g.admin_db.execute('SELECT * FROM administrator_mfa WHERE administrator_id=1').fetchone()
        data = {'enabled': bool(factor and factor['secret'])}
        if factor:
            data['recoveryRemaining'] = g.admin_db.execute('SELECT count(*) AS n FROM administrator_mfa_recovery WHERE administrator_id=1').fetchone()['n']
            if factor['pending_secret'] and factor['pending_expires_at'] > datetime.now(timezone.utc):
                secret = decrypt_factor(factor['pending_secret'], 'totp-pending')
                data.update(secret=secret, uri=totp.provisioning_uri(secret, 'Administration:'+g.admin['email']))
            if (factor['recovery_bundle'] and not factor['recovery_confirmed'] and g.admin['mfa_verified']):
                data['recovery_codes'] = json.loads(decrypt_factor(factor['recovery_bundle'], 'recovery'))
        return jsonify(data)

    @app.post('/api/admin/mfa/setup')
    @protected(allow_enrollment=True)
    def administrator_mfa_setup():
        data = body()
        rate_limit('admin-mfa-setup:' + g.admin['email'], 15)
        db = g.admin_db
        factor = db.execute('SELECT * FROM administrator_mfa WHERE administrator_id=1').fetchone()
        if factor and factor['secret']:
            if not g.admin['mfa_verified'] or not factor['recovery_confirmed']:
                raise Problem('Confirmez votre A2F pour continuer.', 'admin-mfa-required', 403)
            confirm_password(data.get('password'))
            if not consume_code(db, factor, data.get('code')):
                raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
        elif factor and factor['pending_secret'] and factor['pending_expires_at']>datetime.now(timezone.utc):
            secret = decrypt_factor(factor['pending_secret'], 'totp-pending')
            return jsonify(secret=secret, uri=totp.provisioning_uri(secret, 'Administration:'+g.admin['email']))
        secret = totp.new_secret()
        db.execute('''INSERT INTO administrator_mfa(administrator_id,pending_secret,pending_expires_at)
            VALUES(1,%s,now()+interval '10 minutes') ON CONFLICT(administrator_id)
            DO UPDATE SET pending_secret=EXCLUDED.pending_secret,pending_expires_at=EXCLUDED.pending_expires_at''',
                   (encrypt_factor(secret, 'totp-pending'),))
        return jsonify(secret=secret, uri=totp.provisioning_uri(secret, 'Administration:'+g.admin['email']))

    @app.post('/api/admin/mfa/cancel')
    @protected
    def administrator_mfa_cancel():
        g.admin_db.execute('UPDATE administrator_mfa SET pending_secret=NULL,pending_expires_at=NULL WHERE administrator_id=1')
        return jsonify(ok=True)

    @app.post('/api/admin/mfa/enable')
    @protected(allow_enrollment=True)
    def administrator_mfa_enable():
        data = body()
        rate_limit('admin-mfa-enable:' + g.admin['email'], 10)
        db = g.admin_db
        factor = db.execute('SELECT * FROM administrator_mfa WHERE administrator_id=1').fetchone()
        if not factor or not factor['pending_secret'] or factor['pending_expires_at']<=datetime.now(timezone.utc):
            raise Problem('Configuration A2F expirée. Recommencez la configuration.', 'mfa-setup-expired', 409)
        if factor['secret'] and not g.admin['mfa_verified']:
            raise Problem('Confirmez votre A2F pour continuer.', 'admin-mfa-required', 403)
        secret = decrypt_factor(factor['pending_secret'], 'totp-pending')
        counter = totp.verify(secret, data.get('code'))
        if counter is None:
            raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
        codes = totp.recovery_codes()
        db.execute('''UPDATE administrator_mfa SET secret=%s,pending_secret=NULL,pending_expires_at=NULL,
            last_counter=%s,recovery_bundle=%s,recovery_confirmed=false WHERE administrator_id=1''',
            (encrypt_factor(secret, 'totp'), counter, encrypt_factor(json.dumps(codes), 'recovery')))
        db.execute('DELETE FROM administrator_mfa_recovery WHERE administrator_id=1')
        for code in codes:
            db.execute('INSERT INTO administrator_mfa_recovery VALUES (1,%s)', (totp.recovery_hash(code),))
        db.execute('DELETE FROM administrator_sessions')
        db.execute('DELETE FROM administrator_challenges')
        # A verified enrollment session can retrieve its encrypted recovery bundle
        # after a reload; the bundle is erased once storage is acknowledged.
        return session_response(db, g.admin, mfa_verified=True)

    @app.post('/api/admin/mfa/confirm')
    @protected(allow_enrollment=True)
    def administrator_mfa_confirm():
        data = body()
        if not g.admin['mfa_verified'] or data.get('saved') is not True:
            raise Problem('Confirmez la sauvegarde de vos codes de secours.', 'admin-mfa-required', 403)
        changed = g.admin_db.execute('''UPDATE administrator_mfa SET recovery_bundle=NULL,recovery_confirmed=true
            WHERE administrator_id=1 AND secret IS NOT NULL RETURNING administrator_id''').fetchone()
        if not changed:
            raise Problem('Terminez la configuration A2F de l’administration.', 'admin-mfa-required', 403)
        return jsonify(admin=public_identity(g.admin_db, g.admin))

    @app.get('/api/admin/session')
    def admin_session():
        with connect() as db:
            admin = identity(db)
            return jsonify(enabled=bool(admin_email()), admin=public_identity(db, admin) if admin else None)

    @app.post('/api/admin/login')
    def admin_login():
        return login_admin(body())

    def login_admin(data):
        email, password = data.get('email'), data.get('password')
        email = email.strip().lower() if isinstance(email, str) else ''
        rate_limit('admin-login-ip:' + request.headers.get('X-Real-IP', request.remote_addr), 30)
        rate_limit('admin-login-email:' + email[:254], 10)
        with connect() as db:
            admin = db.execute('SELECT * FROM administrators WHERE id=1 AND email=%s FOR UPDATE',
                               (admin_email(),)).fetchone() if admin_email() else None
            valid = isinstance(password, str) and len(password) <= 256 and check_password_hash(
                admin['password_hash'] if admin else DUMMY_HASH, password)
            if (not admin or email != admin['email'] or not valid
                    or admin['password_expires_at'] and admin['password_expires_at'] <= datetime.now(timezone.utc)):
                raise Problem('Adresse e-mail ou mot de passe incorrect.', 'invalid-credentials', 401)
            factor = db.execute('SELECT secret FROM administrator_mfa WHERE administrator_id=1').fetchone()
            if factor and factor['secret']:
                challenge = 'admin.' + secrets.token_urlsafe(32)
                db.execute('DELETE FROM administrator_challenges WHERE expires_at<=now()')
                db.execute('INSERT INTO administrator_challenges VALUES (%s,1,now()+interval \'5 minutes\')', (hashed(challenge),))
                return jsonify(mfa_required=True, challenge=challenge)
            return session_response(db, admin)

    @app.post('/api/admin/logout')
    def admin_logout():
        with connect() as db:
            for token in request.cookies.getlist(COOKIE):
                if token and len(token) <= 128:
                    db.execute('DELETE FROM administrator_sessions WHERE token_hash=%s', (hashed(token),))
            db.execute('DELETE FROM sessions WHERE token_hash=%s',
                       (hashed(request.cookies.get('mysold_session', '')),))
        response = jsonify(ok=True)
        response.delete_cookie(COOKIE, path='/api/admin')
        response.delete_cookie(COOKIE, path='/api')
        response.delete_cookie('mysold_session', path='/')
        return response

    @app.post('/api/admin/password')
    @protected(allow_change=True)
    def admin_password():
        data = body()
        confirm_password(data.get('currentPassword'))
        password = data.get('password')
        if not (isinstance(password, str) and 12 <= len(password) <= 256
                and re.search(r'[A-Z]', password) and re.search(r'[a-z]', password)
                and re.search(r'[0-9]', password) and re.search(r'[^A-Za-z0-9\s]', password)
                and password == data.get('confirmation')):
            raise Problem('Choisissez deux mots de passe identiques : 12 caractères minimum, majuscule, minuscule, chiffre et symbole.')
        if check_password_hash(g.admin['password_hash'], password):
            raise Problem('Choisissez un mot de passe différent du précédent.')
        updated = g.admin_db.execute('''UPDATE administrators SET password_hash=%s,
            must_change_password=false,password_expires_at=NULL WHERE id=1 RETURNING *''',
            (generate_password_hash(password, method='scrypt'),)).fetchone()
        g.admin_db.execute('DELETE FROM administrator_sessions')
        g.admin_db.execute('DELETE FROM administrator_challenges')
        return session_response(g.admin_db, updated, mfa_verified=g.admin['mfa_verified'])

    @app.get('/api/admin/overview')
    @protected
    def admin_overview():
        db = g.admin_db
        counts = db.execute('''SELECT count(*) AS total,
            count(*) FILTER(WHERE registration_complete) AS complete FROM users''').fetchone()
        storage = db.execute(STORAGE + 'SELECT coalesce(sum(bytes),0)::bigint AS bytes FROM totals').fetchone()
        activity = db.execute('''SELECT id,target_email,created_at FROM administrator_audit
            ORDER BY id DESC LIMIT 20''').fetchall()
        daily = db.execute('''WITH days AS (
            SELECT generate_series((now() AT TIME ZONE 'UTC')::date-29,
                (now() AT TIME ZONE 'UTC')::date,interval '1 day')::date AS day
            ), registrations AS (
                SELECT (created_at AT TIME ZONE 'UTC')::date AS day,count(*) AS n FROM users
                WHERE created_at>=((now() AT TIME ZONE 'UTC')::date-29) AT TIME ZONE 'UTC' GROUP BY 1
            ), logins AS (
                SELECT (created_at AT TIME ZONE 'UTC')::date AS day,
                    count(*) FILTER(WHERE event='login_succeeded') AS n,
                    count(*) FILTER(WHERE event IN ('login_failed','mfa_failed')) AS failed
                FROM user_security_events
                WHERE created_at>=((now() AT TIME ZONE 'UTC')::date-29) AT TIME ZONE 'UTC' GROUP BY 1
            ) SELECT d.day,coalesce(r.n,0) AS registrations,coalesce(l.n,0) AS logins,
                coalesce(l.failed,0) AS failed FROM days d LEFT JOIN registrations r USING(day)
                LEFT JOIN logins l USING(day) ORDER BY d.day''').fetchall()
        active = db.execute("SELECT count(*) AS n FROM users WHERE registration_complete AND last_login_at>=now()-interval '30 days'").fetchone()['n']
        latest = db.execute('''SELECT e.id,e.event,e.created_at,u.id AS uid,u.email
            FROM user_security_events e JOIN users u ON u.id=e.user_id
            ORDER BY e.created_at DESC,e.id DESC LIMIT 5''').fetchall()
        return jsonify(totalUsers=counts['total'], completedUsers=counts['complete'],
            pendingUsers=counts['total']-counts['complete'], userStorageBytes=storage['bytes'],
            databaseBytes=db.execute('SELECT pg_database_size(current_database()) AS n').fetchone()['n'],
            mfaUsers=db.execute('SELECT count(*) AS n FROM mfa WHERE secret IS NOT NULL').fetchone()['n'],
            activeSessions=db.execute('SELECT count(*) AS n FROM sessions WHERE expires_at>now()').fetchone()['n'],
            activeUsers30d=active, logins30d=sum(x['logins'] for x in daily),
            failedLogins30d=sum(x['failed'] for x in daily),
            daily=[{'date': str(x['day']), 'registrations': x['registrations'],
                    'logins': x['logins'], 'failed': x['failed']} for x in daily],
            recentEvents=[{'id': x['id'], 'event': x['event'], 'userId': x['uid'],
                           'email': x['email'], 'createdAt': x['created_at'].isoformat()} for x in latest],
            activity=[{'id': x['id'], 'email': x['target_email'], 'createdAt': x['created_at'].isoformat()}
                      for x in activity])

    @app.get('/api/admin/users')
    @protected
    def admin_users():
        try:
            page = int(request.args.get('page', '1'))
            size = int(request.args.get('pageSize', '10'))
            if not 1 <= page <= 1000000 or size not in {10, 25, 50}:
                raise ValueError()
        except ValueError:
            raise Problem('Page invalide.')
        search = request.args.get('search', '').strip()
        if len(search) > 254:
            raise Problem('Recherche trop longue.')
        match = '%' + search.replace('\\', '\\\\').replace('%', '\\%').replace('_', '\\_') + '%'
        status = request.args.get('status', 'all')
        filters = {'all': '', 'complete': ' AND u.registration_complete',
                   'pending': ' AND NOT u.registration_complete',
                   'unprotected': ' AND NOT EXISTS(SELECT 1 FROM mfa WHERE user_id=u.id AND secret IS NOT NULL)'}
        if status not in filters:
            raise Problem('Filtre invalide.')
        condition = 'u.email ILIKE %s' + filters[status]
        db = g.admin_db
        total = db.execute('SELECT count(*) AS n FROM users u WHERE '+condition, (match,)).fetchone()['n']
        page = min(page, max(1, (total+size-1)//size))
        rows = db.execute(STORAGE + '''SELECT u.id,u.email,u.created_at,u.last_login_at,
            u.registration_complete,u.temporary_password_expires_at,u.mfa_reconfiguration_required,t.*,
            EXISTS(SELECT 1 FROM mfa WHERE user_id=u.id AND secret IS NOT NULL) AS mfa,
            (SELECT count(*) FROM sessions WHERE user_id=u.id AND expires_at>now()) AS sessions,
            (SELECT count(*) FROM shared_members WHERE user_id=u.id) AS shared
            FROM users u JOIN totals t ON t.id=u.id WHERE '''+condition+'''
            ORDER BY u.created_at DESC,u.id LIMIT %s OFFSET %s''', (match, size, (page-1)*size)).fetchall()
        return jsonify(total=total, page=page, pageSize=size, users=[{
            'id': x['id'], 'email': x['email'], 'createdAt': x['created_at'].isoformat(),
            'lastLoginAt': x['last_login_at'].isoformat() if x['last_login_at'] else None,
            'registrationComplete': x['registration_complete'], 'mfaEnabled': x['mfa'],
            'mfaReconfigurationRequired': x['mfa_reconfiguration_required'],
            'sessions': x['sessions'], 'sharedAccounts': x['shared'],
            'documents': x['documents'], 'accounts': x['accounts'],
            'transactions': x['transactions'], 'investments': x['investments'],
            'storageBytes': x['bytes'], 'temporaryPassword': x['temporary_password_expires_at'] is not None,
        } for x in rows])

    @app.get('/api/admin/activity')
    @protected
    def admin_activity():
        try:
            page = int(request.args.get('page', '1'))
            size = int(request.args.get('pageSize', '25'))
            if not 1 <= page <= 1000000 or size not in {10, 25, 50}:
                raise ValueError()
        except ValueError:
            raise Problem('Page invalide.')
        source = request.args.get('source', 'users')
        if source not in {'users', 'administration'}:
            raise Problem('Filtre invalide.')
        search, uid, event = (request.args.get(k, '').strip() for k in ('search', 'userId', 'event'))
        if len(search)>254 or len(uid)>128 or (event and event not in EVENTS):
            raise Problem('Filtre invalide.')
        match = '%'+search.replace('\\','\\\\').replace('%','\\%').replace('_','\\_')+'%'
        params = [match]
        if source == 'users':
            base = ' FROM user_security_events e JOIN users u ON u.id=e.user_id WHERE u.email ILIKE %s'
            fields = "e.id,e.event,e.created_at,u.id AS uid,u.email,NULL::text AS actor"
        else:
            base = ' FROM administrator_audit e WHERE e.target_email ILIKE %s'
            fields = "e.id,e.action AS event,e.created_at,e.user_id AS uid,e.target_email AS email,e.administrator_email AS actor"
        if uid:
            base += ' AND e.user_id=%s'
            params.append(uid)
        if event:
            base += ' AND '+('e.event=%s' if source == 'users' else 'e.action=%s')
            params.append(event)
        total = g.admin_db.execute('SELECT count(*) AS n'+base, params).fetchone()['n']
        page = min(page,max(1,(total+size-1)//size))
        rows = g.admin_db.execute('SELECT '+fields+base+' ORDER BY e.created_at DESC,e.id DESC LIMIT %s OFFSET %s',
                                 [*params,size,(page-1)*size]).fetchall()
        return jsonify(total=total,page=page,pageSize=size,events=[{
            'id': x['id'], 'event': x['event'], 'email': x['email'], 'userId': x['uid'],
            'actor': x['actor'], 'createdAt': x['created_at'].isoformat(),
        } for x in rows])

    @app.post('/api/admin/users/<uid>/temporary-password')
    @protected
    def reset_user_password(uid):
        data = body()
        confirm_password(data.get('password'))
        rate_limit('admin-password-reset:' + g.admin['email'], 30)
        user = g.admin_db.execute('SELECT email FROM users WHERE id=%s FOR UPDATE', (uid,)).fetchone()
        if not user:
            raise Problem('Compte introuvable.', 'not-found', 404)
        _, password, expiry = temporary_password(g.admin_db, user['email'])
        g.admin_db.execute('''INSERT INTO administrator_audit(administrator_email,user_id,target_email)
            VALUES (%s,%s,%s)''', (g.admin['email'], uid, user['email']))
        return jsonify(temporaryPassword=password, expiresAt=expiry.isoformat(), email=user['email'])

    @app.post('/api/admin/users/<uid>/reset-mfa')
    @protected
    def reset_user_mfa(uid):
        data, db = body(), g.admin_db
        confirm_password(data.get('password'))
        factor = db.execute('SELECT * FROM administrator_mfa WHERE administrator_id=1 FOR UPDATE').fetchone()
        if not consume_code(db, factor, data.get('code')):
            raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
        user = db.execute('SELECT email FROM users WHERE id=%s FOR UPDATE', (uid,)).fetchone()
        if not user:
            raise Problem('Compte introuvable.', 'not-found', 404)
        if data.get('emailConfirmation') != user['email']:
            raise Problem('Saisissez l’adresse e-mail du compte concerné.', 'confirmation-required')
        enabled = db.execute('SELECT secret IS NOT NULL AS enabled FROM mfa WHERE user_id=%s', (uid,)).fetchone()
        if not enabled or not enabled['enabled']:
            raise Problem('L’A2F de ce compte n’est pas activée.', 'mfa-not-enabled', 409)
        db.execute('DELETE FROM mfa WHERE user_id=%s', (uid,))
        db.execute('UPDATE users SET mfa_reconfiguration_required=true WHERE id=%s', (uid,))
        for table in ('sessions','mfa_challenges','password_challenges'):
            db.execute('DELETE FROM '+table+' WHERE user_id=%s', (uid,))
        record_event(db, uid, 'mfa_reset')
        db.execute('''INSERT INTO administrator_audit(administrator_email,user_id,target_email,action)
            VALUES (%s,%s,%s,'mfa_reset')''', (g.admin['email'],uid,user['email']))
        return jsonify(ok=True,mfaReconfigurationRequired=True)

    return {'login': login_admin, 'verify': verify_admin, 'session': common_session}
