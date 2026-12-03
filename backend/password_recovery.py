"""Short-lived recovery capabilities never create an authenticated session."""
import hmac
import re
import secrets
from datetime import timedelta
from flask import jsonify, request
from werkzeug.security import generate_password_hash, check_password_hash
import totp
from phone_number import normalize_phone, mask_phone
from encryption import read_master


def configure_recovery(app, connect, body, credentials, Problem, rate_limit,
                       load, load_factor, now, digest):
    unavailable = 'Vérification impossible. Contactez l’administrateur de cette instance.'
    expired = 'Vérification expirée. Recommencez la récupération.'

    def fingerprint(db, user, stage):
        parts = [user['password_hash'], str(user['temporary_password_expires_at'])]
        if stage != 'password':
            profile = load(db, user['id'], 'user') or {}
            factor = load_factor(db, user['id'])
            parts += [str(profile.get('pin', '')), str((factor or {}).get('secret', '')),
                      str(normalize_phone(profile.get('phone')))]
        return digest('|'.join(parts))

    def issue(db, user, stage='password', temporary=False):
        token = secrets.token_urlsafe(32)
        db.execute('DELETE FROM password_challenges WHERE expires_at <= now()')
        db.execute('''INSERT INTO password_challenges VALUES (%s,%s,%s,%s,%s)''',
                   (digest(token), user['id'] if user else None, stage,
                    fingerprint(db, user, stage) if user else digest(secrets.token_hex(32)),
                    min(now() + timedelta(minutes=5), user['temporary_password_expires_at'])
                    if temporary else now() + timedelta(minutes=5)))
        return token

    def request_limit():
        rate_limit('password-recovery-ip:' + request.headers.get('X-Real-IP', request.remote_addr), 60)

    def ticket(db, data, stage):
        token = data.get('challenge')
        if not isinstance(token, str) or not re.fullmatch(r'[A-Za-z0-9_-]{43}', token):
            raise Problem(expired, 'recovery-expired', 401)
        rate_limit('password-ticket:' + digest(token), 5)
        # All authentication changes lock the user first, avoiding lock inversions.
        pending = db.execute('SELECT user_id FROM password_challenges WHERE token_hash=%s',
                             (digest(token),)).fetchone()
        user = db.execute('SELECT * FROM users WHERE id=%s FOR UPDATE',
                          (pending['user_id'],)).fetchone() if pending and pending['user_id'] else None
        row = db.execute('''SELECT * FROM password_challenges WHERE token_hash=%s
            AND stage=%s AND expires_at > now() FOR UPDATE''', (digest(token), stage)).fetchone()
        if not row:
            raise Problem(expired, 'recovery-expired', 401)
        if user and not hmac.compare_digest(row['credential_fingerprint'], fingerprint(db, user, stage)):
            raise Problem(expired, 'recovery-expired', 401)
        if user:
            rate_limit('password-recovery-user:' + user['id'] + ':' + stage, 5)
        return user, token

    @app.post('/api/auth/recovery/start')
    def start():
        data = body()
        email, _ = credentials({'email': data.get('email'), 'password': 'validation-only'})
        request_limit()
        rate_limit('password-recovery-email:' + email, 5)
        with connect() as db:
            user = db.execute('SELECT * FROM users WHERE email=%s FOR UPDATE', (email,)).fetchone()
            profile = load(db, user['id'], 'user') if user else {}
            # A stable dummy hint has the same shape for unknown/unconfigured accounts.
            dummy = hmac.digest(read_master(), ('recovery-phone:' + email).encode(), 'sha256')
            digits = '0' + ''.join(str(v % 10) for v in dummy[:9])
            hint = mask_phone((profile or {}).get('phone')) or mask_phone(digits)
            return jsonify(challenge=issue(db, user, 'phone'), phoneHint=hint)

    @app.post('/api/auth/recovery/phone')
    def phone():
        data = body()
        request_limit()
        with connect() as db:
            user, token = ticket(db, data, 'phone')
            value = normalize_phone(data.get('phone'))
            profile = load(db, user['id'], 'user') if user else {}
            stored = normalize_phone((profile or {}).get('phone'))
            factor = load_factor(db, user['id']) if user else None
            if not (user and value and stored and factor and factor['secret']
                    and (profile or {}).get('pin') and hmac.compare_digest(stored, value)):
                raise Problem(unavailable, 'recovery-unavailable', 401)
            db.execute('DELETE FROM password_challenges WHERE token_hash=%s', (digest(token),))
            return jsonify(challenge=issue(db, user, 'pin'))

    @app.post('/api/auth/recovery/pin')
    def pin():
        data = body()
        request_limit()
        with connect() as db:
            user, token = ticket(db, data, 'pin')
            value = data.get('pin')
            profile = load(db, user['id'], 'user') if user else None
            factor = load_factor(db, user['id']) if user else None
            stored = (profile or {}).get('pin')
            valid = isinstance(value, str) and re.fullmatch(r'[0-9]{6}', value)
            if not (user and factor and factor['secret'] and isinstance(stored, str) and valid
                    and hmac.compare_digest(stored.lower(), digest(value))):
                raise Problem(unavailable, 'recovery-unavailable', 401)
            db.execute('DELETE FROM password_challenges WHERE token_hash=%s', (digest(token),))
            return jsonify(challenge=issue(db, user, 'totp'))

    @app.post('/api/auth/recovery/totp')
    def verify():
        data = body()
        request_limit()
        with connect() as db:
            user, token = ticket(db, data, 'totp')
            factor = load_factor(db, user['id']) if user else None
            counter = totp.verify(factor['secret'], data.get('code'), factor['last_counter']) if factor and factor['secret'] else None
            if counter is None:
                raise Problem('Code incorrect ou déjà utilisé.', 'invalid-mfa', 401)
            db.execute('UPDATE mfa SET last_counter=%s WHERE user_id=%s', (counter, user['id']))
            db.execute('DELETE FROM password_challenges WHERE token_hash=%s', (digest(token),))
            return jsonify(challenge=issue(db, user))

    @app.post('/api/auth/recovery/complete')
    def complete():
        data = body()
        request_limit()
        password, confirmation = data.get('password'), data.get('confirmation')
        if (not isinstance(password, str) or not 8 <= len(password) <= 256
                or not isinstance(confirmation, str) or password != confirmation):
            raise Problem('Saisissez deux mots de passe identiques de 8 à 256 caractères.')
        with connect() as db:
            user, token = ticket(db, data, 'password')
            if not user:
                raise Problem(expired, 'recovery-expired', 401)
            if check_password_hash(user['password_hash'], password):
                raise Problem('Choisissez un mot de passe différent du précédent.')
            db.execute('''UPDATE users SET password_hash=%s,temporary_password_expires_at=NULL WHERE id=%s''',
                       (generate_password_hash(password, method='scrypt'), user['id']))
            for table in ('sessions', 'mfa_challenges', 'password_challenges'):
                db.execute(f'DELETE FROM {table} WHERE user_id=%s', (user['id'],))
            response = jsonify(ok=True)
            response.delete_cookie('mysold_session', path='/')
            return response

    return issue
