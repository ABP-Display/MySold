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
