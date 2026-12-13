"""Password rotation shared by the console and the administration API."""
import secrets
from datetime import datetime, timedelta, timezone
from werkzeug.security import generate_password_hash
from security_events import record_event
from password_policy import valid_password


def temporary_password(db, email, password=None):
    user = db.execute('SELECT id FROM users WHERE email=%s FOR UPDATE', (email,)).fetchone()
    if not user:
        raise LookupError('Compte introuvable.')
    value = password if password is not None else 'Ms1!' + secrets.token_urlsafe(24)
    if not valid_password(value):
        raise ValueError('Mot de passe invalide.')
    expires = datetime.now(timezone.utc) + timedelta(hours=24)
    db.execute('UPDATE users SET password_hash=%s,temporary_password_expires_at=%s WHERE id=%s',
               (generate_password_hash(value, method='scrypt'), expires, user['id']))
    for table in ('sessions', 'mfa_challenges', 'password_challenges'):
        db.execute(f'DELETE FROM {table} WHERE user_id=%s', (user['id'],))
    record_event(db, user['id'], 'temporary_password_issued')
    return user['id'], value, expires
