"""Allowlisted account events: no credentials, request bodies or financial data."""
EVENTS = frozenset({
    'registration_started', 'registration_completed', 'login_succeeded',
    'login_failed', 'mfa_failed', 'logout', 'password_changed', 'email_changed',
    'mfa_enabled', 'mfa_disabled', 'recovery_codes_renewed',
    'password_recovered', 'temporary_password_issued', 'mfa_reset',
})


def record_event(db, uid, event):
    if event not in EVENTS:
        raise ValueError('Unknown security event')
    db.execute('INSERT INTO user_security_events(user_id,event) VALUES (%s,%s)', (uid, event))
