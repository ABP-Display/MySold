# Tester MySold sur le PC et un téléphone en Wi-Fi

Cette instance de développement utilise le projet Docker `mysold-local`, le
port **28086** et des volumes nommés distincts pour PostgreSQL et la clé maître.
Elle ne remplace pas `compose.yaml` et ne lit pas le `.env` de production.
Les exemples ci-dessous n’effectuent aucune modification du pare-feu.

## Préparer la configuration

Prérequis : Docker Desktop avec Compose v2 et Flutter **3.44.0**, disponible
dans le terminal. Depuis la racine du dépôt, sous PowerShell :

```powershell
if (!(Test-Path .env.local)) {
    Copy-Item docs/examples/local.env.example .env.local
}
if (!(Test-Path compose.local.yaml)) {
    Copy-Item docs/examples/compose.lan.example.yaml compose.local.yaml
}
ipconfig
```

Les copies de travail `.env.local` et `compose.local.yaml` sont ignorées par
Git ; les modèles dans `docs/examples/` sont versionnés. Ne pas écraser une
configuration locale déjà utilisée : conserver notamment son secret PostgreSQL.

Dans `.env.local`, choisir un mot de passe technique long et unique et remplacer
`192.168.1.50` par l’**IPv4 privée du PC** affichée pour sa connexion Wi-Fi.
Laisser `MYSOLD_ADMIN_EMAIL` vide, ou renseigner son adresse de test pour
activer le [panneau administrateur](ADMINISTRATION.md).

Le PC et le téléphone doivent être sur le même réseau et pouvoir communiquer.
`localhost` sur le téléphone désigne le téléphone, pas le PC. Si l’adresse du
PC change, modifier `.env.local` puis recréer les services.

## Compiler et lancer

```powershell
Push-Location frontend
flutter pub get
dart run flutter_iconpicker:generate_packs --packs allMaterial
flutter build web --release --dart-define=MYSOLD_ALLOW_LAN_HTTP=true --no-tree-shake-icons --no-web-resources-cdn --no-wasm-dry-run
dart run tool/stamp_web_build.dart
Pop-Location
docker compose --project-name mysold-local --env-file .env.local -f compose.local.yaml up -d --build --wait
```

Ouvrir `http://localhost:28086/` sur le PC et, par exemple,
`http://192.168.1.50:28086/` sur le téléphone, en remplaçant l’adresse.
Créer un compte fictif depuis le formulaire ; aucun compte de démonstration
n’est créé automatiquement.

L’exception HTTP locale exige **deux activations** : le paramètre de compilation
Flutter ci-dessus et `MYSOLD_ALLOW_LAN_HTTP=true` dans l’environnement de l’API,
déjà prévu dans le modèle Compose. Elle accepte uniquement les IPv4 privées
`10.0.0.0/8`, `172.16.0.0/12` et `192.168.0.0/16`, avec une origine exacte
autorisée par `APP_ORIGIN`. Le modèle autorise localhost, 127.0.0.1 et l’IP
configurée sur le port 28086 ; la base et l’API ne publient aucun port.

Cette exception sert aux tests sur le réseau local. Le déploiement habituel
conserve l’exigence HTTPS hors boucle locale. Certaines fonctions nécessitant
un contexte sécurisé, dont l’installation PWA ou des capteurs, doivent être
vérifiées en HTTPS. Les champs et le bouton Copier de l’A2F ont un repli pour
les tests HTTP locaux.

## Vérifier le parcours

1. Choisir thème, langue et devise, puis saisir les informations personnelles.
2. Créer un mot de passe avec ses critères en direct, tester la confirmation
   et le copier-coller sur téléphone.
3. Configurer l’A2F par QR code ou copie de clé. Ouvrir l’authentificateur puis
   revenir dans le même onglet : étape, clé et informations doivent être conservées
   tant que la configuration est valide. Enregistrer les codes de secours.
4. Choisir le PIN à six chiffres, vérifier les valeurs initiales « Toujours » et
   cinq minutes, puis cocher l’acceptation des documents avant de créer le compte.
5. Vérifier le thème du PIN et du chargement, les préférences et la demande
   d’A2F à une nouvelle connexion. Tester les variantes « Passer » et « Jamais »
   avec leurs avertissements sur un autre compte fictif.

Les brouillons de connexion/inscription utilisent le stockage de session de
l’onglet, y compris les informations sensibles saisies. Employer des données
fictives. Revenir dans le même onglet, sans effacer son stockage ; la reprise
ne prolonge pas les délais serveur et n’est pas un transfert entre appareils.

## Mettre à jour, consulter les logs et arrêter

Après une modification Flutter, refaire la compilation et le marquage de version,
puis la commande Compose de lancement. Nginx sert `frontend/build/web` en lecture
seule. Accepter la mise à jour proposée par la PWA ou actualiser la page.
Le script `tool/start-local.ps1`, lorsqu’il existe dans un environnement de
travail, est un raccourci local ignoré par Git ; ce guide ne dépend pas de lui.

```powershell
docker compose --project-name mysold-local --env-file .env.local -f compose.local.yaml ps
docker compose --project-name mysold-local --env-file .env.local -f compose.local.yaml logs --tail=100 api web
# Seulement si un compte administrateur est configuré : renouveler son jeton
docker compose --project-name mysold-local --env-file .env.local -f compose.local.yaml exec api python manage.py admin-password
# Arrêter en conservant la base et les clés
docker compose --project-name mysold-local --env-file .env.local -f compose.local.yaml down
```

Pour la première connexion administrateur, visiter `/admin`, puis consulter les
logs API : le jeton initial y apparaît une seule fois. Ne pas partager ces logs.
La commande de renouvellement ci-dessus conserve l’A2F existante.

Ne pas ajouter `-v` à l’arrêt : les volumes nommés contiennent la base et sa clé.
Conserver `.env.local` avec ces volumes pour les redémarrages. Le
[guide des données](DONNEES.md) décrit les principes de sauvegarde ; ses chemins
`data/postgres` et `data/keys` concernent le Compose de production, pas ces
volumes nommés de développement.
