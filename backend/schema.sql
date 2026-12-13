CREATE TABLE IF NOT EXISTS users (
    id text PRIMARY KEY,
    email text NOT NULL UNIQUE,
    password_hash text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE IF NOT EXISTS sessions (
    token_hash text PRIMARY KEY,
    user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL,
    verified_at timestamptz
);
ALTER TABLE users ADD COLUMN IF NOT EXISTS temporary_password_expires_at timestamptz;
ALTER TABLE users ADD COLUMN IF NOT EXISTS registration_complete boolean NOT NULL DEFAULT true;
ALTER TABLE users ADD COLUMN IF NOT EXISTS last_login_at timestamptz;
ALTER TABLE users ADD COLUMN IF NOT EXISTS mfa_reconfiguration_required boolean NOT NULL DEFAULT false;
CREATE TABLE IF NOT EXISTS user_security_events (
    id bigserial PRIMARY KEY,
    user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    event text NOT NULL CHECK (event IN (
        'registration_started', 'registration_completed', 'login_succeeded',
        'login_failed', 'mfa_failed', 'logout', 'password_changed', 'email_changed',
        'mfa_enabled', 'mfa_disabled', 'recovery_codes_renewed',
        'password_recovered', 'temporary_password_issued'
    )),
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS user_security_events_date ON user_security_events(created_at DESC,id DESC);
CREATE INDEX IF NOT EXISTS user_security_events_user ON user_security_events(user_id,created_at DESC,id DESC);
ALTER TABLE user_security_events DROP CONSTRAINT IF EXISTS user_security_events_event_check;
ALTER TABLE user_security_events ADD CONSTRAINT user_security_events_event_check CHECK (event IN (
    'registration_started', 'registration_completed', 'login_succeeded', 'login_failed',
    'mfa_failed', 'logout', 'password_changed', 'email_changed', 'mfa_enabled', 'mfa_disabled',
    'recovery_codes_renewed', 'password_recovered', 'temporary_password_issued', 'mfa_reset'
));
-- Administration identities never authorize access to user documents.
CREATE TABLE IF NOT EXISTS administrators (
    id integer PRIMARY KEY CHECK (id = 1),
    email text NOT NULL UNIQUE,
    password_hash text NOT NULL,
    must_change_password boolean NOT NULL DEFAULT true,
    password_expires_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    last_login_at timestamptz
);
CREATE TABLE IF NOT EXISTS administrator_sessions (
    token_hash text PRIMARY KEY,
    administrator_id integer NOT NULL REFERENCES administrators(id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL
);
CREATE TABLE IF NOT EXISTS administrator_audit (
    id bigserial PRIMARY KEY,
    administrator_email text NOT NULL,
    user_id text REFERENCES users(id) ON DELETE SET NULL,
    target_email text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE administrator_audit ADD COLUMN IF NOT EXISTS action text NOT NULL
    DEFAULT 'temporary_password_issued' CHECK (action IN ('temporary_password_issued','mfa_reset'));
ALTER TABLE administrators ADD COLUMN IF NOT EXISTS bootstrap_issued_at timestamptz;
UPDATE administrators SET bootstrap_issued_at=created_at
    WHERE bootstrap_issued_at IS NULL AND NOT must_change_password;
ALTER TABLE administrator_sessions ADD COLUMN IF NOT EXISTS mfa_verified boolean NOT NULL DEFAULT false;
CREATE TABLE IF NOT EXISTS administrator_mfa (
    administrator_id integer PRIMARY KEY REFERENCES administrators(id) ON DELETE CASCADE,
    secret bytea,
    pending_secret bytea,
    pending_expires_at timestamptz,
    last_counter bigint NOT NULL DEFAULT -1,
    recovery_bundle bytea,
    recovery_confirmed boolean NOT NULL DEFAULT false
);
CREATE TABLE IF NOT EXISTS administrator_mfa_recovery (
    administrator_id integer NOT NULL REFERENCES administrator_mfa(administrator_id) ON DELETE CASCADE,
    code_hash text NOT NULL,
    PRIMARY KEY (administrator_id,code_hash)
);
CREATE TABLE IF NOT EXISTS administrator_challenges (
    token_hash text PRIMARY KEY,
    administrator_id integer NOT NULL REFERENCES administrators(id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL
);
CREATE TABLE IF NOT EXISTS password_challenges (
    token_hash text PRIMARY KEY,
    user_id text REFERENCES users(id) ON DELETE CASCADE,
    stage text NOT NULL CHECK (stage IN ('phone','pin','totp','password')),
    credential_fingerprint text NOT NULL,
    expires_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS password_challenge_user ON password_challenges(user_id);
ALTER TABLE password_challenges DROP CONSTRAINT IF EXISTS password_challenges_stage_check;
ALTER TABLE password_challenges ADD CONSTRAINT password_challenges_stage_check CHECK (stage IN ('phone','pin','totp','password'));
CREATE INDEX IF NOT EXISTS sessions_user ON sessions(user_id);
CREATE TABLE IF NOT EXISTS documents (
    user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    path text NOT NULL,
    collection text NOT NULL,
    data jsonb NOT NULL CHECK (jsonb_typeof(data) = 'object'),
    PRIMARY KEY (user_id, path)
);
CREATE INDEX IF NOT EXISTS documents_collection ON documents(user_id, collection, path);
CREATE INDEX IF NOT EXISTS documents_date ON documents(user_id, collection, (data->'date'->>'value'), path);
CREATE INDEX IF NOT EXISTS documents_type ON documents(user_id, collection, (data->>'type'));
CREATE INDEX IF NOT EXISTS documents_fields ON documents USING gin(data);
ALTER TABLE documents ADD COLUMN IF NOT EXISTS sealed_data bytea;
CREATE INDEX IF NOT EXISTS documents_plaintext_migration ON documents(user_id,path) WHERE sealed_data IS NULL;
CREATE TABLE IF NOT EXISTS user_data_keys (
    user_id text PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    wrapped_key bytea NOT NULL
);
CREATE TABLE IF NOT EXISTS encryption_state (
    id integer PRIMARY KEY CHECK (id = 1),
    master_fingerprint text NOT NULL
);
CREATE TABLE IF NOT EXISTS requests (
    user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    id text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, id)
);
CREATE TABLE IF NOT EXISTS rate_limits (
    key text PRIMARY KEY,
    count integer NOT NULL DEFAULT 1,
    expires_at timestamptz NOT NULL
);
-- Authentication secrets are separate from user documents and CSV exports.
CREATE TABLE IF NOT EXISTS mfa (
    user_id text PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
    secret text,
    pending_secret text,
    pending_expires_at timestamptz,
    last_counter bigint NOT NULL DEFAULT -1
);
CREATE TABLE IF NOT EXISTS mfa_recovery (
    user_id text NOT NULL REFERENCES mfa(user_id) ON DELETE CASCADE,
    code_hash text NOT NULL,
    PRIMARY KEY (user_id, code_hash)
);
CREATE TABLE IF NOT EXISTS mfa_challenges (
    token_hash text PRIMARY KEY,
    user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS mfa_challenges_user ON mfa_challenges(user_id);
-- Derived, encrypted cache; authoritative history remains in documents/CSV.
CREATE TABLE IF NOT EXISTS annual_analysis_cache (
    user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    year integer NOT NULL,
    data jsonb NOT NULL,
    sealed_data bytea NOT NULL,
    PRIMARY KEY(user_id, year)
);
