"""Atomic bridge between a user's private account and a shared ledger."""
import json
import re
from datetime import date, datetime, time, timedelta, timezone
from flask import g, jsonify
from annual_analysis import cents
from encryption import canonical, seal, unseal
from shared_accounts import aad, actor_id


def configure_shared_transfers(app, authenticated, body, Problem, load, save,
                               membership, account_lock, account_data, maximum):
    @app.post('/api/shared/transfers')
    @authenticated
    def transfer():
        db, uid, data = g.db, g.user['id'], body()
        action, account_id = data.get('action'), data.get('accountId')
        ident = data.get('entryId') if action in ('update', 'delete') else data.get('requestId')
        if action not in ('create', 'update', 'delete') or not all(
                isinstance(v, str) and re.fullmatch('[a-f0-9]{32}', v) for v in (account_id, ident)):
            raise Problem('Identifiant invalide.')
        # Same lock order as private document commits, then shared ledger writes.
        db.execute('SELECT id FROM users WHERE id=%s FOR UPDATE', (uid,))
        row = account_lock(db, account_id)
        if not row or membership(db, uid, account_id) not in ('owner', 'editor'):
            raise Problem('Accès à ce compte partagé refusé.', 'shared-forbidden', 403)
        if row['archived']:
            raise Problem('Ce compte partagé est archivé.', 'archived', 409)
        key, account = account_data(row)
        request_key = 'shared-transfer:' + account_id + ':' + ident
        if action == 'create' and db.execute('SELECT 1 FROM requests WHERE user_id=%s AND id=%s',
                                             (uid, request_key)).fetchone():
            return jsonify(ok=True)
        link = db.execute('SELECT * FROM shared_transfers WHERE account_id=%s AND entry_id=%s',
                          (account_id, ident)).fetchone()
        if link and link['user_id'] != uid:
            raise Problem('Seul l’auteur peut modifier ce transfert.', 'shared-forbidden', 403)
        if action == 'create' and link:
            return jsonify(ok=True)
        if action == 'create' and db.execute('SELECT 1 FROM shared_entries WHERE account_id=%s AND id=%s',
                                             (account_id, ident)).fetchone():
            raise Problem('Identifiant déjà utilisé.', status=409)
        if action != 'create' and not link:
            raise Problem('Opération introuvable.', 'not-found', 404)
        previous = None
        if link:
            e = db.execute('SELECT sealed_data FROM shared_entries WHERE account_id=%s AND id=%s',
                           (account_id, ident)).fetchone()
            previous = json.loads(unseal(key, e['sealed_data'], aad(account_id, ident)))

        changes, accounts = {}, {}

        def personal(ident):
            if (not isinstance(ident, str) or not re.fullmatch(r'[^/]{1,200}', ident)
                    or ident.startswith(('shared:', 'shared-member:'))):
                raise Problem('Compte invalide.')
            if ident not in accounts:
                value = load(db, uid, 'accounts/' + ident)
                if not value or value.get('managedByInvestments'):
                    raise Problem('Sélectionnez un compte personnel classique.')
                if value.get('archived'):
                    raise Problem('Cette opération utilise un élément archivé.', 'archived', 409)
                accounts[ident] = value
            return accounts[ident]

        old_impact = 0
        if previous:
            personal(link['personal_account_id'])
            old_impact = previous['amountCents'] * (1 if previous['kind'] == 'income' else -1)
            changes[link['personal_account_id']] = old_impact
        new_impact = 0
        if action != 'delete':
            amount, direction = data.get('amountCents'), data.get('direction')
            if type(amount) is not int or not 1 <= amount <= maximum or direction not in ('to-shared', 'to-personal'):
                raise Problem('Montant ou type d’opération invalide.')
            try:
                when = date.fromisoformat(data.get('date', ''))
                if not 1900 <= when.year <= 2200:
                    raise ValueError()
            except (TypeError, ValueError):
                raise Problem('Date invalide.') from None
            offset = data.get('utcOffsetMinutes', 0)
            if type(offset) is not int or not -840 <= offset <= 840:
                raise Problem('Date invalide.')
            private_date = (datetime.combine(when, time.min, timezone.utc) -
                            timedelta(minutes=offset)).isoformat(timespec='milliseconds').replace('+00:00', 'Z')
            description = data.get('description', '')
            if not isinstance(description, str) or len(description.strip()) > 240:
                raise Problem('Vérifiez les champs saisis.')
            personal_id = data.get('personalAccountId')
            personal(personal_id)
            profile = load(db, uid, 'user') or {}
            currency = profile.get('currencyCode', 'EUR')
            if currency != account['currencyCode']:
                raise Problem('Les comptes doivent utiliser la même devise.')
            new_impact = amount * (1 if direction == 'to-shared' else -1)
            changes[personal_id] = changes.get(personal_id, 0) - new_impact
            name = profile.get('firstName')
            entry = dict(kind='income' if new_impact > 0 else 'expense', amountCents=amount,
                         date=when.isoformat(), sharedDescription=description.strip(), linkedTransfer=True,
                         actorId=(previous or {}).get('actorId') or actor_id(key, uid),
                         actorName=(previous or {}).get('actorName') or (name[:80] if isinstance(name, str) else None))
        shared_balance = account['balanceCents'] - old_impact + new_impact
        if new_impact - old_impact < 0 and shared_balance < 0:
            raise Problem('Solde insuffisant.', 'insufficient-funds', 409)
        for personal_id, change in changes.items():
            value = accounts[personal_id]
            updated = cents(value.get('balance')) + change
            if change < 0 and updated < 0:
                raise Problem('Solde insuffisant.', 'insufficient-funds', 409)
            value['balance'] = updated / 100
            save(db, uid, 'accounts/' + personal_id, value)
        if action == 'delete':
            db.execute('DELETE FROM shared_entries WHERE account_id=%s AND id=%s', (account_id, ident))
            db.execute("DELETE FROM documents WHERE user_id=%s AND path=%s",
                       (uid, 'transactions/' + link['transaction_id']))
        else:
            shared_id = 'shared:' + account_id
            tx = dict(type='transfer', amount=amount/100, date={'_type': 'timestamp', 'value': private_date},
                      description=description.strip() or 'Transfert', fromAccountId=personal_id if new_impact > 0 else shared_id,
                      toAccountId=shared_id if new_impact > 0 else personal_id, categoryId=None, investmentId=None,
                      sharedTransferId=ident, sharedAccountId=account_id, sharedAccountName=account['name'])
            if previous:
                db.execute('UPDATE shared_entries SET sealed_data=%s,entry_date=%s WHERE account_id=%s AND id=%s',
                           (seal(key, canonical(entry), aad(account_id, ident)), when, account_id, ident))
                db.execute('UPDATE shared_transfers SET personal_account_id=%s WHERE account_id=%s AND entry_id=%s',
                           (personal_id, account_id, ident))
            else:
                db.execute('''INSERT INTO shared_entries(account_id,id,request_id,created_by,entry_date,sealed_data)
                    VALUES (%s,%s,%s,%s,%s,%s)''',
                           (account_id, ident, ident, uid, when, seal(key, canonical(entry), aad(account_id, ident))))
                db.execute('INSERT INTO shared_transfers VALUES (%s,%s,%s,%s,%s)',
                           (account_id, ident, uid, ident, personal_id))
            save(db, uid, 'transactions/' + ident, tx)
        account['balanceCents'] = shared_balance
        db.execute('UPDATE shared_accounts SET sealed_data=%s,has_history=true WHERE id=%s',
                   (seal(key, canonical(account), aad(account_id)), account_id))
        db.execute('DELETE FROM annual_analysis_cache WHERE user_id=%s', (uid,))
        if action == 'create':
            db.execute('INSERT INTO requests(user_id,id) VALUES (%s,%s)', (uid, request_key))
        return jsonify(ok=True)
