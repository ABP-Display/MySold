"""Local administration, run using docker compose exec api python manage.py."""
import argparse
import getpass
import secrets
from app import connect, migrate
from werkzeug.security import generate_password_hash

parser = argparse.ArgumentParser()
commands = parser.add_subparsers(dest='command', required=True)
commands.add_parser('migrate')
reset = commands.add_parser('reset-password')
reset.add_argument('email')
temporary = commands.add_parser('temporary-password')
temporary.add_argument('email')
args = parser.parse_args()
if args.command == 'migrate':
    migrate()
else:
    password = secrets.token_urlsafe(18) if args.command == 'temporary-password' else getpass.getpass('Mot de passe temporaire (8 caractères minimum) : ')
    confirmation = password if args.command == 'temporary-password' else getpass.getpass('Confirmation : ')
    if password != confirmation or not 8 <= len(password) <= 256:
        raise SystemExit('Mot de passe invalide ou confirmation différente.')
    with connect() as db:
        user = db.execute("""UPDATE users SET password_hash=%s,temporary_password_expires_at=now()+interval '24 hours'
            WHERE email=%s RETURNING id""",
                          (generate_password_hash(password, method='scrypt'), args.email.strip().lower())).fetchone()
        if not user:
            raise SystemExit('Compte introuvable.')
        db.execute('DELETE FROM sessions WHERE user_id=%s', (user['id'],))
        db.execute('DELETE FROM mfa_challenges WHERE user_id=%s', (user['id'],))
        db.execute('DELETE FROM password_challenges WHERE user_id=%s', (user['id'],))
    print('Mot de passe temporaire créé pour 24 heures. Remplacement obligatoire à la connexion. Sessions fermées.')
    if args.command == 'temporary-password':
        print('À communiquer au titulaire par un canal privé : ' + password)
