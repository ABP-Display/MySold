SELECT pg_advisory_xact_lock(183667921);
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'mysold_shared_client') THEN
        CREATE ROLE mysold_shared_client NOLOGIN NOSUPERUSER NOBYPASSRLS NOINHERIT;
    END IF;
    GRANT mysold_shared_client TO CURRENT_USER;
END $$;

CREATE TABLE IF NOT EXISTS shared_accounts (
    id text PRIMARY KEY,
    archived boolean NOT NULL DEFAULT false,
    has_history boolean NOT NULL DEFAULT false,
    wrapped_key bytea NOT NULL,
    sealed_data bytea NOT NULL
);
CREATE TABLE IF NOT EXISTS shared_members (
    account_id text REFERENCES shared_accounts(id) ON DELETE CASCADE,
    user_id text REFERENCES users(id) ON DELETE CASCADE,
    role text NOT NULL CHECK (role IN ('owner', 'editor', 'reader')),
    PRIMARY KEY (account_id,user_id)
);
CREATE UNIQUE INDEX IF NOT EXISTS shared_single_owner ON shared_members(account_id) WHERE role='owner';
CREATE INDEX IF NOT EXISTS shared_member_user ON shared_members(user_id,account_id);
CREATE TABLE IF NOT EXISTS shared_invitations (
    token_hash text PRIMARY KEY,
    account_id text NOT NULL REFERENCES shared_accounts(id) ON DELETE CASCADE,
    role text NOT NULL CHECK (role IN ('editor','reader')),
    claimant text REFERENCES users(id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL DEFAULT now() + interval '24 hours'
);
CREATE INDEX IF NOT EXISTS shared_invitation_account ON shared_invitations(account_id);
CREATE TABLE IF NOT EXISTS shared_entries (
    account_id text REFERENCES shared_accounts(id) ON DELETE CASCADE,
    id text NOT NULL,
    request_id text NOT NULL,
    created_by text REFERENCES users(id) ON DELETE SET NULL,
    entry_date date NOT NULL,
    sealed_data bytea NOT NULL,
    PRIMARY KEY (account_id,id),
    UNIQUE (account_id,request_id)
);
CREATE INDEX IF NOT EXISTS shared_entry_date ON shared_entries(account_id,entry_date DESC,id DESC);
CREATE TABLE IF NOT EXISTS shared_entry_private (
    account_id text NOT NULL,
    entry_id text NOT NULL,
    user_id text NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    sealed_data bytea NOT NULL,
    PRIMARY KEY (account_id,entry_id,user_id),
    FOREIGN KEY (account_id,entry_id) REFERENCES shared_entries(account_id,id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS shared_entry_private_user ON shared_entry_private(user_id);
CREATE TABLE IF NOT EXISTS shared_transfers (
    account_id text NOT NULL,
    entry_id text NOT NULL,
    user_id text REFERENCES users(id) ON DELETE SET NULL,
    transaction_id text NOT NULL,
    personal_account_id text NOT NULL,
    PRIMARY KEY (account_id,entry_id),
    UNIQUE (user_id,transaction_id),
    FOREIGN KEY (account_id,entry_id) REFERENCES shared_entries(account_id,id) ON DELETE CASCADE
);
ALTER TABLE shared_transfers ENABLE ROW LEVEL SECURITY;

GRANT SELECT ON shared_members TO mysold_shared_client;
GRANT SELECT ON shared_accounts TO mysold_shared_client;
GRANT UPDATE (sealed_data, has_history) ON shared_accounts TO mysold_shared_client;
GRANT SELECT, INSERT, DELETE ON shared_entries TO mysold_shared_client;
GRANT UPDATE (entry_date, sealed_data) ON shared_entries TO mysold_shared_client;
REVOKE UPDATE ON shared_entry_private FROM mysold_shared_client;
GRANT SELECT, INSERT ON shared_entry_private TO mysold_shared_client;
GRANT UPDATE (sealed_data) ON shared_entry_private TO mysold_shared_client;
ALTER TABLE shared_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE shared_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE shared_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE shared_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE shared_entry_private ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS shared_entry_private_own ON shared_entry_private;
CREATE POLICY shared_entry_private_own ON shared_entry_private TO mysold_shared_client
    USING (user_id = current_setting('mysold.actor', true)
           AND account_id IN (SELECT account_id FROM shared_members))
    WITH CHECK (user_id = current_setting('mysold.actor', true)
           AND account_id IN (SELECT id FROM shared_accounts WHERE NOT archived)
           AND account_id IN (SELECT account_id FROM shared_members WHERE role IN ('owner','editor')));

DROP POLICY IF EXISTS shared_self ON shared_members;
CREATE POLICY shared_self ON shared_members FOR SELECT TO mysold_shared_client
    USING (user_id = current_setting('mysold.actor', true));
DROP POLICY IF EXISTS shared_account_read ON shared_accounts;
CREATE POLICY shared_account_read ON shared_accounts FOR SELECT TO mysold_shared_client
    USING (id IN (SELECT account_id FROM shared_members));
DROP POLICY IF EXISTS shared_account_write ON shared_accounts;
CREATE POLICY shared_account_write ON shared_accounts FOR UPDATE TO mysold_shared_client
    USING (id IN (SELECT account_id FROM shared_members WHERE role IN ('owner','editor')))
    WITH CHECK (NOT archived AND id IN (SELECT account_id FROM shared_members WHERE role IN ('owner','editor')));
DROP POLICY IF EXISTS shared_entry_read ON shared_entries;
CREATE POLICY shared_entry_read ON shared_entries FOR SELECT TO mysold_shared_client
    USING (account_id IN (SELECT account_id FROM shared_members));
DROP POLICY IF EXISTS shared_entry_insert ON shared_entries;
CREATE POLICY shared_entry_insert ON shared_entries FOR INSERT TO mysold_shared_client
    WITH CHECK (created_by = current_setting('mysold.actor', true) AND account_id IN (
        SELECT id FROM shared_accounts WHERE NOT archived AND id IN (
            SELECT account_id FROM shared_members WHERE role IN ('owner','editor')
        )
    ));
DROP POLICY IF EXISTS shared_entry_update ON shared_entries;
CREATE POLICY shared_entry_update ON shared_entries FOR UPDATE TO mysold_shared_client
    USING (account_id IN (SELECT id FROM shared_accounts WHERE NOT archived AND id IN (
        SELECT account_id FROM shared_members WHERE role IN ('owner','editor')
    )));
DROP POLICY IF EXISTS shared_entry_delete ON shared_entries;
CREATE POLICY shared_entry_delete ON shared_entries FOR DELETE TO mysold_shared_client
    USING (account_id IN (SELECT id FROM shared_accounts WHERE NOT archived AND id IN (
        SELECT account_id FROM shared_members WHERE role IN ('owner','editor')
    )));
