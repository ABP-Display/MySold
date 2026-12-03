"""Shared ledgers stay separate from the personal document store."""
from contextlib import contextmanager
from datetime import date, datetime, timezone
import hashlib
import hmac
import json
import re
import secrets

from flask import g, jsonify

from encryption import canonical, read_master, seal, unseal, vault

MAX_AMOUNT_CENTS = 100_000_000_000


def key_aad(account_id):
    return canonical(['mysold', 'shared-key', account_id])


def aad(account_id, entry_id=None):
    return canonical(['mysold', 'shared-account', account_id, entry_id])


def token_hash(token):
    return hashlib.sha256(token.encode()).hexdigest()


def private_aad(account_id, entry_id, uid):
    return canonical(['mysold', 'shared-entry-private', account_id, entry_id, uid])


def actor_id(key, uid):
    return hmac.digest(key, canonical(['mysold', 'shared-actor', uid]), 'sha256').hex()[:24]


@contextmanager
def shared_scope(db, actor):
    # This role can only see the caller's memberships and has no access to
    # personal data, invitations or administrative writes.
    db.execute("SELECT set_config('mysold.actor', %s, true)", (actor,))
    db.execute('SET LOCAL ROLE mysold_shared_client')
    try:
        yield
    except Exception:
        # The request wrapper rolls the whole transaction back, including SET LOCAL.
        raise
    else:
        db.execute('RESET ROLE')


def configure_shared(app, authenticated, body, Problem, rate_limit, load, save):
    def deny():
        raise Problem('Accès à ce compte partagé refusé.', 'shared-forbidden', 403)

    def identifier(value):
        if not isinstance(value, str) or not re.fullmatch('[a-f0-9]{32}', value):
            raise Problem('Identifiant invalide.')
        return value

    def label(value, maximum, optional=False):
        if not isinstance(value, str) or len(value.strip()) > maximum or (not optional and not value.strip()):
            raise Problem('Vérifiez les champs saisis.')
        return value.strip()

    def membership(db, uid, account_id):
        result = db.execute('SELECT role FROM shared_members WHERE account_id=%s AND user_id=%s',
                            (account_id, uid)).fetchone()
        return result['role'] if result else None

    def account_lock(db, account_id):
        return db.execute('SELECT * FROM shared_accounts WHERE id=%s FOR UPDATE', (account_id,)).fetchone()

    def account_data(row):
        key = unseal(read_master(), row['wrapped_key'], key_aad(row['id']))
        return key, json.loads(unseal(key, row['sealed_data'], aad(row['id'])))

    def summary(row, role, data):
        return dict(id=row['id'], role=role, archived=row['archived'],
                    hasHistory=row['has_history'], **data)

    def entry_data(payload):
        kind, amount = payload.get('kind'), payload.get('amountCents')
        if kind not in ('expense', 'income') or type(amount) is not int or not 1 <= amount <= MAX_AMOUNT_CENTS:
            raise Problem('Montant ou type d’opération invalide.')
        try:
            when = date.fromisoformat(payload.get('date', ''))
        except (ValueError, TypeError):
            raise Problem('Date invalide.') from None
        if when.year < 1900 or when.year > 2200:
            raise Problem('Date invalide.')
        return dict(kind=kind, amountCents=amount, date=when.isoformat())

    def public_entry(key, account_id, row, entry):
        creator = row['created_by']
        actor = entry.get('actorId') or actor_id(key, creator)
        name = entry.get('actorName') or None
        return dict(id=row['id'], accountId=account_id, kind=entry['kind'],
                    amountCents=entry['amountCents'], date=entry['date'],
                    actorId=actor, actorName=name,
                    sharedDescription=entry.get('sharedDescription', ''),
                    linkedTransfer=entry.get('linkedTransfer') is True)

    def impact(entry):
        return entry['amountCents'] * (1 if entry['kind'] == 'income' else -1)

    @app.post('/api/shared/accounts')
    @authenticated
    def shared_accounts_endpoint():
        payload = body()
        db, uid = g.db, g.user['id']
        action = payload.get('action')
        if action == 'list':
            with shared_scope(db, uid):
                rows = db.execute('SELECT a.*, m.role FROM shared_members m JOIN shared_accounts a ON a.id=m.account_id ORDER BY a.id').fetchall()
                return jsonify(accounts=[summary(row, row['role'], account_data(row)[1]) for row in rows])
        if action in ('month', 'account-month'):
            year, month = payload.get('year'), payload.get('month')
            if type(year) is not int or type(month) is not int or not (1900 <= year <= 2200 and 1 <= month <= 12):
                raise Problem('Date invalide.')
            start = date(year, month, 1)
            end = date(year + (month == 12), month % 12 + 1, 1)
            if action == 'account-month':
                account_id = identifier(payload.get('accountId'))
                actor = payload.get('actorId')
                if actor is not None and (not isinstance(actor, str) or not re.fullmatch('[a-f0-9]{24}', actor)):
                    raise Problem('Identifiant invalide.')
                with shared_scope(db, uid):
                    row = db.execute('SELECT * FROM shared_accounts WHERE id=%s', (account_id,)).fetchone()
                    if not row or not membership(db, uid, account_id):
                        deny()
                    key, _ = account_data(row)
                    entries = db.execute('''SELECT id, created_by, sealed_data FROM shared_entries
                        WHERE account_id=%s AND entry_date >= %s AND entry_date < %s
                        ORDER BY entry_date DESC, id DESC''', (account_id, start, end))
                    result = []
                    for e in entries:
                        visible = public_entry(key, account_id, e, json.loads(unseal(
                            key, e['sealed_data'], aad(account_id, e['id']))))
                        if actor is None or visible['actorId'] == actor:
                            result.append(visible)
                    return jsonify(entries=result)
            with shared_scope(db, uid):
                rows = db.execute('''SELECT a.*, m.role FROM shared_members m
                    JOIN shared_accounts a ON a.id=m.account_id ORDER BY a.id''').fetchall()
                keys, accounts = {}, []
                for row in rows:
                    key, data = account_data(row)
                    keys[row['id']] = key
                    accounts.append(dict(
                        id=row['id'], name=data['name'], currencyCode=data['currencyCode'],
                        role=row['role'], archived=row['archived'],
                    ))
                entries = db.execute('''SELECT e.account_id,e.id,e.created_by,e.sealed_data,
                        p.sealed_data AS private_data
                    FROM shared_entries e LEFT JOIN shared_entry_private p
                        ON (p.account_id,p.entry_id,p.user_id) = (e.account_id,e.id,%s)
                    WHERE e.account_id = ANY(%s) AND e.entry_date >= %s AND e.entry_date < %s
                    ORDER BY e.entry_date DESC, e.id DESC''',
                                     (uid, list(keys), start, end)).fetchall() if accounts else []
            user_key = vault(db).user_key(uid) if any(e['private_data'] for e in entries) else None
            result = []
            for entry_row in entries:
                scope, entry_id = entry_row['account_id'], entry_row['id']
                key = keys[scope]
                entry = json.loads(unseal(key, entry_row['sealed_data'], aad(scope, entry_id)))
                if entry_row['private_data']:
                    private = json.loads(unseal(user_key, entry_row['private_data'], private_aad(scope, entry_id, uid)))
                else:
                    # Previously stored shared notes are no longer disclosed to others.
                    private = dict(description=entry.get('description', '') if entry_row['created_by'] == uid else '',
                                   categoryId=None)
                result.append({**public_entry(key, scope, entry_row, entry), **private,
                               'ownTransfer': entry.get('linkedTransfer') is True and entry_row['created_by'] == uid,
                               'description': entry.get('sharedDescription') or private.get('description', '')})
            return jsonify(accounts=accounts, entries=result)
        if action == 'create':
            name = label(payload.get('name'), 80)
            description = label(payload.get('description', ''), 240, optional=True)
            opening = payload.get('openingBalanceCents', 0)
            if type(opening) is not int or not -MAX_AMOUNT_CENTS <= opening <= MAX_AMOUNT_CENTS:
                raise Problem('Solde invalide')
            currency = payload.get('currencyCode')
            if not isinstance(currency, str) or not re.fullmatch('[A-Z]{3}', currency):
                raise Problem('Devise invalide.')
            rate_limit('shared-create:' + uid, 20)
            account_id, key = secrets.token_hex(16), secrets.token_bytes(32)
            account = dict(name=name, description=description, currencyCode=currency,
                           openingBalanceCents=opening, balanceCents=opening)
            db.execute('SELECT id FROM users WHERE id=%s FOR UPDATE', (uid,))
            db.execute('INSERT INTO shared_accounts(id,wrapped_key,sealed_data) VALUES (%s,%s,%s)',
                       (account_id, seal(read_master(), key, key_aad(account_id)),
                        seal(key, canonical(account), aad(account_id))))
            db.execute("INSERT INTO shared_members VALUES (%s,%s,'owner')", (account_id, uid))
            return jsonify(id=account_id)
        if action == 'claim':
            rate_limit('shared-claim:' + uid)
            token = payload.get('token')
            if not isinstance(token, str) or not re.fullmatch('[A-Za-z0-9_-]{43}', token):
                raise Problem('Invitation invalide ou expirée.', 'invalid-invite', 404)
            invite = db.execute('SELECT account_id FROM shared_invitations WHERE token_hash=%s AND expires_at>now()',
                                (token_hash(token),)).fetchone()
            if not invite:
                raise Problem('Invitation invalide ou expirée.', 'invalid-invite', 404)
            account_id = invite['account_id']
            row = account_lock(db, account_id)
            if not row or row['archived'] or membership(db, uid, account_id):
                raise Problem('Invitation indisponible.', 'invalid-invite', 409)
            claimed = db.execute('''UPDATE shared_invitations SET claimant=%s
                WHERE token_hash=%s AND claimant IS NULL AND expires_at>now() RETURNING account_id''',
                                 (uid, token_hash(token))).fetchone()
            if not claimed:
                raise Problem('Invitation déjà utilisée ou expirée.', 'invalid-invite', 409)
            return jsonify(ok=True)

        account_id = identifier(payload.get('accountId'))
        if action == 'detail':
            year = payload.get('year', datetime.now(timezone.utc).year)
            if type(year) is not int or not 1900 <= year <= 2200:
                raise Problem('Date invalide.')
            with shared_scope(db, uid):
                role = membership(db, uid, account_id)
                row = db.execute('SELECT * FROM shared_accounts WHERE id=%s', (account_id,)).fetchone()
                if not role or not row:
                    deny()
                key, account = account_data(row)
                limit = 0 if payload.get('includeEntries') is False else 100
                range_rows = db.execute('''SELECT id, created_by, sealed_data FROM shared_entries
                    WHERE account_id=%s AND entry_date >= %s AND entry_date < %s
                    ORDER BY entry_date DESC, id DESC''',
                                        (account_id, date(year, 1, 1), date(year + 1, 1, 1)))
                result, totals = [], {}
                for e in range_rows:
                    entry = json.loads(unseal(key, e['sealed_data'], aad(account_id, e['id'])))
                    visible = public_entry(key, account_id, e, entry)
                    actor = visible['actorId']
                    if actor not in totals:
                        totals[actor] = dict(actorId=actor, actorName=visible['actorName'],
                                             incomeCents=0, expenseCents=0, count=0,
                                             monthly=dict(incomeCents=[0]*12, expenseCents=[0]*12))
                    total = totals[actor]
                    field = entry['kind'] + 'Cents'
                    total[field] += entry['amountCents']
                    total['monthly'][field][date.fromisoformat(entry['date']).month - 1] += entry['amountCents']
                    total['count'] += 1
                    if len(result) < limit:
                        result.append(visible)
            roster, pending = [], []
            # Only the owner sees membership management data. Recheck the role
            # before privileged reads, with no arbitrary lookup of other users.
            if role == 'owner':
                roster = db.execute('''SELECT m.user_id AS id, u.email, m.role FROM shared_members m
                    JOIN users u ON u.id=m.user_id WHERE m.account_id=%s AND EXISTS (
                    SELECT 1 FROM shared_members o WHERE o.account_id=m.account_id AND o.user_id=%s AND o.role='owner'
                    ) ORDER BY u.email''', (account_id, uid)).fetchall()
                for member in roster:
                    member['actorId'] = actor_id(key, member['id'])
                pending = db.execute('''SELECT i.token_hash AS id, u.email, i.role FROM shared_invitations i
                    JOIN users u ON u.id=i.claimant WHERE i.account_id=%s AND i.expires_at>now() AND EXISTS (
                    SELECT 1 FROM shared_members o WHERE o.account_id=i.account_id AND o.user_id=%s AND o.role='owner'
                    ) ORDER BY u.email''', (account_id, uid)).fetchall()
            return jsonify(account=summary(row, role, account), entries=result, year=year,
                           truncated=sum(row['count'] for row in totals.values()) > limit,
                           totals=list(totals.values()), members=roster, pending=pending)
        if action in ('save-entry', 'delete-entry'):
            if membership(db, uid, account_id) not in ('owner', 'editor'):
                deny()
            if action == 'save-entry':
                entry = entry_data(payload)
                private = {}
                if 'sharedDescription' in payload:
                    entry['sharedDescription'] = label(payload['sharedDescription'], 240, optional=True)
                else:
                    # Older PWAs still label this field as a private note.
                    private['description'] = label(payload.get('description', ''), 240, optional=True)
                category = payload.get('categoryId')
                if category is not None:
                    if not isinstance(category, str) or not re.fullmatch(r'[^/]{1,200}', category):
                        raise Problem('Catégorie invalide.')
                    category_doc = load(db, uid, 'categories/' + category)
                    if not category_doc or category_doc.get('type') != entry['kind']:
                        raise Problem('Catégorie invalide.')
                private['categoryId'] = category
                user_key = vault(db).user_key(uid)
                profile = load(db, uid, 'user') or {}
                first_name = profile.get('firstName')
                author = first_name.strip()[:80] if isinstance(first_name, str) else ''
            with shared_scope(db, uid):
                if membership(db, uid, account_id) not in ('owner', 'editor'):
                    deny()
                row = account_lock(db, account_id)
                if not row or membership(db, uid, account_id) not in ('owner', 'editor'):
                    deny()
                if row['archived']:
                    raise Problem('Ce compte partagé est archivé.', 'archived', 409)
                key, account = account_data(row)
                entry_id = payload.get('entryId')
                previous = None
                if entry_id is not None:
                    identifier(entry_id)
                    entry_row = db.execute('SELECT created_by,sealed_data FROM shared_entries WHERE account_id=%s AND id=%s',
                                           (account_id, entry_id)).fetchone()
                    if not entry_row:
                        raise Problem('Opération introuvable.', 'not-found', 404)
                    previous = json.loads(unseal(key, entry_row['sealed_data'], aad(account_id, entry_id)))
                    if previous.get('linkedTransfer'):
                        raise Problem('Modifiez ce transfert depuis le compte de son auteur.', 'linked-transfer', 409)
                if action == 'delete-entry':
                    if previous is None:
                        raise Problem('Opération introuvable.', 'not-found', 404)
                    db.execute('DELETE FROM shared_entries WHERE account_id=%s AND id=%s', (account_id, entry_id))
                    delta = -impact(previous)
                else:
                    creator = entry_row['created_by'] if previous else uid
                    entry['actorId'] = (previous or {}).get('actorId') or actor_id(key, creator)
                    entry['actorName'] = previous.get('actorName') if previous else author or None
                    if previous and 'description' in previous:
                        entry['description'] = previous['description']
                    if previous and 'sharedDescription' in previous and 'sharedDescription' not in entry:
                        entry['sharedDescription'] = previous['sharedDescription']
                    if previous and 'description' not in private:
                        old = db.execute('''SELECT sealed_data FROM shared_entry_private
                            WHERE account_id=%s AND entry_id=%s AND user_id=%s''',
                                         (account_id, entry_id, uid)).fetchone()
                        if old:
                            old = json.loads(unseal(user_key, old['sealed_data'], private_aad(account_id, entry_id, uid)))
                        private['description'] = (old or {}).get('description', previous.get('description', '')
                                                                if creator == uid else '')
                    delta = impact(entry) - (impact(previous) if previous else 0)
                    if previous:
                        db.execute('UPDATE shared_entries SET entry_date=%s,sealed_data=%s WHERE account_id=%s AND id=%s',
                                   (entry['date'], seal(key, canonical(entry), aad(account_id, entry_id)), account_id, entry_id))
                    else:
                        entry_id = identifier(payload.get('requestId'))
                        inserted = db.execute('''INSERT INTO shared_entries(account_id,id,request_id,created_by,entry_date,sealed_data)
                            VALUES (%s,%s,%s,%s,%s,%s) ON CONFLICT DO NOTHING RETURNING id''',
                                              (account_id, entry_id, entry_id, uid, entry['date'],
                                               seal(key, canonical(entry), aad(account_id, entry_id)))).fetchone()
                        if not inserted:
                            return jsonify(ok=True)
                    db.execute('''INSERT INTO shared_entry_private(account_id,entry_id,user_id,sealed_data)
                        VALUES (%s,%s,%s,%s) ON CONFLICT (account_id,entry_id,user_id)
                        DO UPDATE SET sealed_data=excluded.sealed_data''',
                               (account_id, entry_id, uid, seal(
                                   user_key, canonical(private), private_aad(account_id, entry_id, uid))))
                account['balanceCents'] += delta
                db.execute('UPDATE shared_accounts SET sealed_data=%s,has_history=true WHERE id=%s',
                           (seal(key, canonical(account), aad(account_id)), account_id))
                return jsonify(ok=True)

        # Administrative actions cannot use the ledger role's grants. They
        # address one account and recheck ownership under its write lock.
        role = membership(db, uid, account_id)
        if not role or (role != 'owner' and action != 'leave'):
            deny()
        if action == 'transfer-owner':
            target = identifier(payload.get('memberId'))
            if target == uid or not membership(db, target, account_id):
                raise Problem('Membre introuvable.')
            # Private/shared transfer writes lock users before shared accounts.
            if not db.execute('SELECT id FROM users WHERE id=%s FOR UPDATE', (target,)).fetchone():
                raise Problem('Membre introuvable.')
        row = account_lock(db, account_id)
        role = membership(db, uid, account_id)
        if not row or not role or (role != 'owner' and action != 'leave'):
            deny()
        if action == 'leave':
            if role == 'owner':
                raise Problem('Transférez la propriété avant de quitter ce compte.', 'shared-owner', 409)
            db.execute('DELETE FROM shared_members WHERE account_id=%s AND user_id=%s', (account_id, uid))
        elif action == 'invite':
            rate_limit('shared-invite:' + uid, 30)
            invite_role = payload.get('role')
            if row['archived'] or invite_role not in ('editor', 'reader'):
                raise Problem('Impossible de créer cette invitation.')
            token = secrets.token_urlsafe(32)
            db.execute('DELETE FROM shared_invitations WHERE account_id=%s AND expires_at<=now()', (account_id,))
            db.execute('INSERT INTO shared_invitations(token_hash,account_id,role) VALUES (%s,%s,%s)',
                       (token_hash(token), account_id, invite_role))
            return jsonify(token=token)
        elif action in ('approve', 'reject'):
            invitation = payload.get('invitationId')
            if not isinstance(invitation, str) or not re.fullmatch('[a-f0-9]{64}', invitation):
                raise Problem('Invitation invalide.')
            claimed = db.execute('''DELETE FROM shared_invitations WHERE account_id=%s AND token_hash=%s
                AND claimant IS NOT NULL AND expires_at>now() RETURNING claimant,role''', (account_id, invitation)).fetchone()
            if not claimed:
                raise Problem('Invitation invalide ou expirée.', 'invalid-invite', 404)
            if action == 'approve':
                if row['archived']:
                    raise Problem('Ce compte partagé est archivé.', 'archived', 409)
                db.execute('INSERT INTO shared_members VALUES (%s,%s,%s) ON CONFLICT DO NOTHING',
                           (account_id, claimed['claimant'], claimed['role']))
        elif action == 'update-info':
            if row['archived']:
                raise Problem('Ce compte partagé est archivé.', 'archived', 409)
            key, account = account_data(row)
            account['name'] = label(payload.get('name'), 80)
            account['description'] = label(payload.get('description', ''), 240, optional=True)
            db.execute('UPDATE shared_accounts SET sealed_data=%s WHERE id=%s',
                       (seal(key, canonical(account), aad(account_id)), account_id))
        elif action in ('revoke', 'transfer-owner', 'set-role'):
            target = identifier(payload.get('memberId'))
            if target == uid or not membership(db, target, account_id):
                raise Problem('Membre introuvable.')
            if action == 'set-role':
                next_role = payload.get('role')
                if next_role not in ('editor', 'reader'):
                    raise Problem('Droit invalide.')
                db.execute('UPDATE shared_members SET role=%s WHERE account_id=%s AND user_id=%s',
                           (next_role, account_id, target))
            elif action == 'revoke':
                db.execute('DELETE FROM shared_members WHERE account_id=%s AND user_id=%s', (account_id, target))
            else:
                db.execute("UPDATE shared_members SET role='editor' WHERE account_id=%s AND user_id=%s", (account_id, uid))
                db.execute("UPDATE shared_members SET role='owner' WHERE account_id=%s AND user_id=%s", (account_id, target))
        elif action in ('archive', 'restore', 'delete'):
            if action != 'restore' and account_data(row)[1]['balanceCents']:
                raise Problem('Le solde du compte partagé doit être nul.', 'nonzero-balance', 409)
            if action == 'delete':
                if row['has_history']:
                    raise Problem('Ce compte partagé a un historique. Archivez-le pour le conserver.', 'in-use', 409)
                db.execute('DELETE FROM shared_accounts WHERE id=%s', (account_id,))
            else:
                db.execute('UPDATE shared_accounts SET archived=%s WHERE id=%s', (action == 'archive', account_id))
                if action == 'archive':
                    db.execute('DELETE FROM shared_invitations WHERE account_id=%s', (account_id,))
        else:
            raise Problem('Action inconnue.')
        return jsonify(ok=True)

    from shared_transfers import configure_shared_transfers
    configure_shared_transfers(app, authenticated, body, Problem, load, save,
                               membership, account_lock, account_data, MAX_AMOUNT_CENTS)
