"""Local administration, run using docker compose exec api python manage.py."""
import argparse
import getpass
import secrets
from app import connect, migrate
from account_maintenance import temporary_password
from password_policy import valid_password
from administration import bootstrap_admin, announce_admin

parser = argparse.ArgumentParser()
commands = parser.add_subparsers(dest='command', required=True)
commands.add_parser('migrate')
commands.add_parser('admin-password')
reset = commands.add_parser('reset-password')
reset.add_argument('email')
temporary = commands.add_parser('temporary-password')
temporary.add_argument('email')
args = parser.parse_args()
if args.command == 'migrate':
    migrate()
elif args.command == 'admin-password':
    result = bootstrap_admin(connect, force=True)
    if not result:
        raise SystemExit('Renseignez MYSOLD_ADMIN_EMAIL dans .env avant de relancer le service api.')
    announce_admin(result)
else:
    password = 'Ms1!'+secrets.token_urlsafe(24) if args.command == 'temporary-password' else getpass.getpass('Mot de passe temporaire (12 caractères minimum, majuscule, minuscule, chiffre et symbole) : ')
    confirmation = password if args.command == 'temporary-password' else getpass.getpass('Confirmation : ')
    if password != confirmation or not valid_password(password):
        raise SystemExit('Mot de passe invalide ou confirmation différente.')
    with connect() as db:
        try:
            temporary_password(db, args.email.strip().lower(), password)
        except LookupError as error:
            raise SystemExit(str(error))
    print('Mot de passe temporaire créé pour 24 heures. Remplacement obligatoire à la connexion. Sessions fermées.')
    if args.command == 'temporary-password':
        print('À communiquer au titulaire par un canal privé : ' + password)
