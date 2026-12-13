# MySold

Votre budget et votre patrimoine, sur votre propre serveur.

MySold est l’édition web auto-hébergée de Sold Up. Elle reprend son interface
Flutter responsive : suivi mensuel, statistiques, vue globale, comptes,
catégories, investissements, thèmes, langues, mode discret et rapports PDF.
Elle utilise une API locale et PostgreSQL. Aucun projet Firebase, compte Google,
clé d’API bancaire ou service cloud applicatif n’est nécessaire.

[Découvrez MySold sur GitHub Pages](https://abp-display.github.io/MySold/) :
la vitrine présente les fonctionnalités et des captures de l’application avec
des données fictives. La [version statique](docs/index.html) se trouve dans
`docs/` et ne charge ni API ni données utilisateur.

## Démarrage

Prérequis : Git, Docker et Docker Compose v2. Aucun script d’installation,
Node.js, Python ou Flutter n’est nécessaire sur la machine hôte.

```sh
git clone https://github.com/ABP-Display/MySold.git
cd MySold
cp .env.example .env
# Modifier .env : choisir le mot de passe, les noms et l’adresse du site.
docker compose up -d --build
```

Ouvrir **http://localhost:28080**, puis choisir **Créer un compte**. Le mot de
passe du compte et le PIN sont choisis sur le site ; aucun compte utilisateur
par défaut n’est créé. Un compte administrateur distinct peut être activé dans
`.env`, avec un jeton initial généré à la première visite de `/admin`. Si Docker
exige les droits administrateur, préfixer les commandes Docker par `sudo`.

Le modèle `.env.example` contient des valeurs génériques et des commentaires.
Après la copie, renseigner **`POSTGRES_PASSWORD`** dans `.env` avant le lancement ;
le nom de base (`POSTGRES_DB`), l’utilisateur (`POSTGRES_USER`) et l’adresse du
site sont personnalisables. Une valeur de mot de passe vide bloque le lancement.
Compose crée `data/postgres`, `data/backups` et `data/keys`. Le service ponctuel
`keys` initialise une clé maître aléatoire privée ; le mot de passe PostgreSQL
reste celui choisi dans `.env`. Les utilisateurs choisissent leurs identifiants
sur le site. Aucun `.env` n’est modifié.

### Domaine personnel ou accès distant

Dans le `.env` copié depuis le modèle, choisir ses valeurs avant le premier
démarrage. Exemple générique à remplacer par ses propres informations :

```dotenv
POSTGRES_DB=mon_budget
POSTGRES_USER=mon_utilisateur
POSTGRES_PASSWORD='REMPLACER_PAR_UN_MOT_DE_PASSE_LONG_ET_UNIQUE'
APP_ORIGIN=https://finances.votre-domaine.fr
COOKIE_SECURE=true
```

Configurer le DNS et le reverse proxy pour son propre domaine. Le proxy peut
joindre MySold en HTTP sur `28080` s’il est sur le même serveur, ou en HTTPS sur
`28443` s’il est distant. Le [guide HTTPS Oracle](docs/HTTPS_ORACLE.md) détaille ce trajet.
L’accès distant exige HTTPS : les origines HTTP distantes sont refusées, même
si elles figurent dans `APP_ORIGIN`. HTTP reste autorisé sur la boucle locale.
Une exception explicite de développement permet les [tests Wi-Fi sur téléphone](docs/LOCAL_TEST.md).
`localhost` désigne l’ordinateur sur lequel le navigateur est ouvert.

Conserver `.env` privé et utiliser un mot de passe long et unique. Les mots de
passe des comptes MySold sont choisis séparément sur le site.
Le port HTTP `28080` est lié à la boucle locale par défaut. L’administrateur
gère le pare-feu, le DNS et le proxy. Après une modification de `.env`, relancer :

```sh
docker compose up -d --build
```

Le [guide d’installation](docs/INSTALLATION.md) détaille la configuration et le
[guide des données](docs/DONNEES.md) décrit les sauvegardes et les transferts.
Le [guide de publication](docs/PUBLICATION.md) présente les pages publiques,
les informations légales de l’instance et les réglages du référencement.
Le [guide HTTPS Oracle](docs/HTTPS_ORACLE.md) active TLS dans le Nginx existant
pour un reverse proxy distant, sans service supplémentaire ni nouveau domaine.
Le [guide d’administration](docs/ADMINISTRATION.md) décrit le compte spécial,
son A2F obligatoire et les réinitialisations utilisateur. Voir aussi les
[tests locaux et Wi-Fi](docs/LOCAL_TEST.md), les [garanties de sécurité](docs/SECURITE.md)
et l’[index des guides](docs/README.md#guides).

### Mises à jour

```sh
git pull --ff-only
docker compose up -d --build
```

Conserver `data/` et `.env`. Si l’ancienne configuration utilise plusieurs
fichiers Compose, suivre la [migration HTTPS](docs/HTTPS_ORACLE.md#migrer-une-instance-déjà-en-https)
avant de recréer les conteneurs. Les reconstructions des images ne
suppriment ni la base ni les clés de chiffrement. Sauvegarder **`data/keys` avec
la base** : perdre la clé maître rend les données chiffrées irrécupérables. La mise à jour de la PWA est ensuite proposée
aux utilisateurs quand une nouvelle version du frontend est disponible.

### Construction automatique, développement et forks

GitHub Actions compile les sources Flutter modifiées et publie leur release Web
avec un numéro de build daté. Le Dockerfile par défaut télécharge la release
correspondant exactement aux sources et vérifie son intégrité. Une petite machine
peut ainsi installer MySold sans compiler Flutter localement. Internet est
nécessaire pendant la construction ; les données restent sur l’instance.

Si la release n’est pas encore publiée, attendre la réussite du workflow
**Web release**, puis relancer la commande Docker. Aucune compilation Flutter
de secours n’est lancée automatiquement sur le serveur.

La compilation complète depuis les sources reste disponible pour le développement :

```sh
WEB_DOCKERFILE=Dockerfile.source docker compose up -d --build
```

Ce mode exige davantage de mémoire et utilise `FLUTTER_VERSION` (3.44.0 par
défaut). On peut aussi définir `WEB_DOCKERFILE=Dockerfile.source` dans `.env`.

Pour un fork public, activer GitHub Actions et définir
`MYSOLD_REPOSITORY=PROPRIETAIRE/DEPOT` dans `.env`. Les sources modifiées
nécessitent leur propre release. Un fork privé peut utiliser la compilation
locale depuis les sources.

### Vérifier le démarrage

```sh
docker compose ps
docker compose logs --tail=100 db api web
```

Les services `db`, `api` et `web` doivent être sains ; `keys` doit avoir terminé
avec le code 0. Le premier démarrage
peut demander quelques minutes, le temps de télécharger et construire les images.

### Erreurs API et petite VM

Les messages Chrome `[Violation] requestAnimationFrame` ou `setTimeout` indiquent
du travail long sur le navigateur client ; ils ne prouvent pas une panne de la VM.
Une réponse HTTP 500 sur `/api/documents/get` ou `/api/documents/query` est en
revanche une erreur côté serveur. Une saturation mémoire/CPU est une hypothèse,
pas un diagnostic sans les journaux du serveur.

En cas d’incident, relever les informations suivantes sur la VM, idéalement
juste après une erreur, sans publier les secrets ou données personnelles :

```sh
docker compose ps
docker compose logs --since=30m --tail=150 api db web
docker stats --no-stream
free -h
df -h
```

Chercher notamment une exception Python, un échec PostgreSQL, un dépassement de
délai ou un processus tué par manque de mémoire. Ne pas supprimer `data/keys/`
ou `data/postgres/` pour tenter de résoudre une erreur de connexion.

## Architecture

```text
Navigateur / PWA
       |
       v
web : Nginx + interface Flutter
       | /api/*, même origine
       v
api : Flask + Gunicorn
       |
       v
db : PostgreSQL + dossier data/postgres
```

- `frontend/` : copie indépendante de l’interface, limitée au web.
- `frontend/lib/data/` : client HTTP, session locale et accès aux documents.
- `frontend/lib/services/budget_service.dart` : logique de gestion financière.
- `backend/` : authentification, validation, accès SQL et commandes administrateur.
- `backend/administration.py` et `account_maintenance.py` : identité administrateur,
  A2F obligatoire, métriques, journal d’activité et mots de passe temporaires.
- `frontend/lib/screens/admin/` : panneau d’administration responsive.
- `backend/schema.sql` : création idempotente des tables et index.
- `compose.yaml` : services applicatifs et initialisation ponctuelle des clés.

Les échanges publics utilisent HTTPS/TLS via votre proxy. Les documents et
secrets 2AF utilisateurs sont chiffrés en AES-256-GCM avec une clé distincte
par utilisateur, protégée par la clé maître de l’instance. Les facteurs A2F
administrateur sont chiffrés directement sous cette clé maître avec des usages
authentifiés distincts. Le serveur peut les déchiffrer pour
fonctionner. Voir les [garanties et limites](docs/SECURITE.md), ainsi que les
[consignes de sauvegarde des clés](docs/DONNEES.md).

Les données financières utilisent des documents JSONB PostgreSQL rattachés à un
utilisateur, avec des collections connues (`accounts`, `categories`,
`investments`, `transactions`). L’ancienne collection `budgetAlerts` reste
compatible avec les sauvegardes CSV, mais n’est plus utilisée par l’application.
Ce choix conserve les identifiants,
les relations et le format CSV existants. Il ne s’agit ni d’un émulateur Firebase,
ni d’une connexion cachée à Firestore. Les comptes de connexion et les sessions
sont dans des tables distinctes ; ils ne sont pas importables par CSV.

Les requêtes sont filtrées sur le serveur et paginées. Le navigateur garde un
cache en mémoire, vidé après une écriture et lors d’un changement de session.
Les écrans réagissent aux écritures de l’onglet courant. Un autre navigateur doit
recharger la page pour retrouver les changements ; cette version ne comporte pas
de synchronisation temps réel entre appareils. Les données financières ne sont
pas conservées par le service worker.

## Configuration et HTTPS

| Variable | Rôle |
| --- | --- |
| `POSTGRES_PASSWORD` | Obligatoire : mot de passe technique choisi dans `.env` pour PostgreSQL et l’API |
| `POSTGRES_DB`, `POSTGRES_USER` | Nom de base et utilisateur PostgreSQL |
| `WEB_PORT`, `WEB_BIND_ADDRESS` | HTTP, `127.0.0.1:28080` par défaut |
| `WEB_HTTPS_PORT`, `WEB_HTTPS_BIND_ADDRESS` | HTTPS, `0.0.0.0:28443` par défaut |
| `TLS_ENABLED` | `true` pour servir HTTPS ; `false` par défaut |
| `TLS_CERTS_DIR`, `TLS_CERT_GID` | Dossier privé des deux PEM et groupe autorisé à les lire |
| `APP_ORIGIN` | Origines autorisées pour les écritures, séparées par des virgules ; modèle local : `http://localhost:28080` |
| `COOKIE_SECURE` | `true` lorsque l’accès au site utilise HTTPS |
| `ALLOW_REGISTRATION` | `false` pour fermer les nouvelles inscriptions |
| `MYSOLD_ADMIN_EMAIL` | Adresse du compte administrateur ; vide pour le désactiver. Jeton initial dans les logs après visite de `/admin`, puis changement de mot de passe et A2F obligatoires |
| `MYSOLD_REPOSITORY` | Dépôt GitHub public publiant les releases Web ; défaut `ABP-Display/MySold` |
| `WEB_DOCKERFILE`, `FLUTTER_VERSION` | `Dockerfile.source` pour compiler Flutter avec le SDK choisi ; défaut `Dockerfile` et `3.44.0` |

MySold sert HTTP localement par défaut. Le port `28443` est réservé par Compose,
mais Nginx n’y écoute que lorsque TLS est activé. Les écritures exigent une origine autorisée.
L’administrateur gère son pare-feu, son DNS et son reverse proxy.

**Chaque administrateur doit remplacer `APP_ORIGIN` par le domaine personnel de
son instance.** Le modèle utilise `localhost` pour les essais locaux. Exemple pour votre propre site HTTPS :

```dotenv
APP_ORIGIN=https://finances.votre-domaine.fr
COOKIE_SECURE=true
```

Renseigner l’origine exacte utilisée dans le navigateur : protocole (`http` ou
`https`), nom de domaine ou adresse IP, et port s’il est non standard. Ne pas
ajouter de chemin ni de barre oblique finale. Plusieurs accès peuvent être
autorisés en les séparant par des virgules :

```dotenv
APP_ORIGIN=http://localhost:28080,https://finances.votre-domaine.fr
```

Pour un accès direct depuis un autre appareil, utiliser une origine HTTPS valide.
Le [guide de test local](docs/LOCAL_TEST.md) décrit l’exception de développement
HTTP sur IPv4 privée, avec activation séparée dans le client et l’API.
Si `WEB_PORT` change, adapter aussi le port de l’origine HTTP correspondante.
Une valeur vide n’autorise aucune écriture. Les jokers ne sont pas pris en charge.
Une origine absente ou non autorisée entraîne une réponse `403 Origine refusée`
sur les requêtes POST, PUT, PATCH et DELETE, notamment la connexion et
l’inscription. Les scripts qui écrivent doivent aussi envoyer l’en-tête `Origin`.
Ce contrôle ne remplace pas le pare-feu et ne configure ni le DNS ni le proxy.
Docker Compose lit automatiquement le fichier `.env` du projet. Après une
modification de `APP_ORIGIN`, recréer les conteneurs avec la commande ci-dessous.

Un proxy installé directement sur le même serveur peut utiliser
`http://127.0.0.1:28080`. Définir `COOKIE_SECURE=true` dans `.env`. Dans un conteneur proxy,
`127.0.0.1` désigne ce conteneur : utiliser une adresse joignable du serveur,
ou un réseau Docker partagé avec `web` et la destination `http://web:8080`.
Le port HTTP interne reste `8080`. Pour un proxy distant, activer TLS sur MySold
et utiliser le port HTTPS `28443`, comme indiqué dans le [guide Oracle](docs/HTTPS_ORACLE.md).

La base et l’API ne publient aucun port sur l’hôte. Ne pas exposer
PostgreSQL sur Internet. Conserver le mot de passe dans `.env`. Modifier
`POSTGRES_PASSWORD`, `POSTGRES_USER` ou `POSTGRES_DB` après initialisation ne
modifie pas les identifiants ni le nom d’une base déjà créée.

Après modification de la configuration :

```sh
docker compose up -d --build
docker compose ps
docker compose logs --tail=100 api web
```

Depuis la machine du proxy, vérifier que sa destination HTTP répond, puis ouvrir
le domaine HTTPS. Une erreur `502` ou un délai d’attente nécessite de vérifier
l’adresse cible, le port, le réseau Docker et le pare-feu.

Les lignes `GET / ... 200 ... Wget` toutes les 15 secondes sont normales :
elles proviennent du contrôle de santé Docker du service `web`. Le code `200`
confirme que Nginx répond dans le conteneur ; il ne vérifie pas l’accès au domaine
depuis Internet.

## Installation mobile

MySold est une PWA : ouvrir le site HTTPS depuis le navigateur du téléphone et
utiliser « Installer l’application » ou « Ajouter à l’écran d’accueil » selon le
navigateur. Sur iOS, utiliser le menu de partage de Safari. Aucun APK n’est fourni.
`localhost` est adapté aux essais sur l’ordinateur ; un téléphone doit atteindre
un véritable nom de serveur HTTPS pour bénéficier correctement de la PWA.

La PWA conserve l’enveloppe publique du site. L’accès aux données et les
modifications nécessitent une connexion au serveur de l’instance. Le suivi du
budget s’effectue dans les statistiques mensuelles. L’application ne demande pas
d’autorisation de notification et ne programme pas d’alerte budgétaire ni de
tâche bancaire en arrière-plan après sa fermeture.

À l’ouverture de la PWA et lors de son retour au premier plan, MySold interroge
`/version.json` sans cache. Le numéro du build installé est comparé à celui
déployé sur le serveur. S’ils sont identiques, aucune fenêtre ne s’affiche.
S’ils diffèrent, une fenêtre affiche les deux versions et propose **Mettre à jour**
pour recharger l’application, ou **Plus tard** pour continuer. Un même build
refusé n’est pas proposé à nouveau pendant la session ouverte ; la recherche
manuelle reste accessible dans **Profil → Paramètres → Mettre à jour l’application**.
Enregistrer les modifications en cours avant de confirmer. La vérification
nécessite une connexion au serveur ; elle fonctionne en HTTPS ou sur localhost.
Le bouton installe la version déjà déployée par l’administrateur, sans mettre à
jour les conteneurs du serveur. Le contrôle est silencieux si le serveur est
injoignable ; le bouton des paramètres permet de réessayer.

Chaque compilation du frontend (GitHub Actions ou mode source) génère un numéro au format `AAAA.MM.JJ.HHMM`, par
exemple `2026.10.23.2145`, à partir de l’heure **Europe/Paris**, même si le serveur
utilise UTC. Ce numéro est intégré au client et publié dans `version.json`.
Un condensat du contenu versionne aussi le cache du service worker. Les scripts
de démarrage et le code Flutter portent ce numéro dans leur URL pour éviter
qu’une ancienne copie du navigateur soit réutilisée après installation. Le
client confirme le numéro et le condensat du worker actif avant de recharger ;
si l’installation échoue, il affiche une erreur au lieu de recharger en boucle.
L’activation retire les anciens caches de ressources MySold et Flutter, sans
effacer les préférences ou la session de l’utilisateur. Chaque
nouvelle version publiée doit avoir un numéro distinct ; éviter de publier deux
builds différents dans la même minute. Pour imposer un numéro en construction
manuelle ou en CI, après `flutter build web`, utiliser :

```sh
dart run tool/stamp_web_build.dart --build-version=2026.10.23.2145
```

Sans argument, le numéro est automatique. Relancer le script sur des fichiers
inchangés conserve leur numéro. Le numéro est visible dans **Paramètres → À propos**.
Après une première installation de cette fonctionnalité,
recharger une fois une ancienne PWA pour qu’elle dispose du contrôle automatique.

## Importer ses données Sold Up

1. Dans Sold Up, exporter **les données utilisateur au format CSV**, depuis
   Sécurité et confidentialité. Un rapport PDF ou CSV de transactions seul
   ne remplace pas cet export complet.
2. Créer un compte dans MySold et ouvrir Sécurité et confidentialité.
3. Importer le CSV et choisir le traitement des doublons.

Les chemins contenant l’ancien UID sont rattachés au compte actuellement connecté.
Les identifiants des comptes, catégories et investissements restent conservés
pour maintenir les liens entre documents. Le mot de passe et l’identité de
connexion ne sont jamais repris depuis le fichier. Les transactions restaurées
ne sont pas rejouées une seconde fois sur les soldes exportés. La valeur des
comptes auto-gérés est recalculée à partir des actifs importés.

Les nouveaux exports utilisent des chemins relatifs, sans UID. Les dates sont
en UTC et les champs conservent leurs accents, espaces, guillemets, retours à
la ligne et types, y compris dans les listes et objets imbriqués. Le catalogue
des catégories d’investissement est fusionné par identifiant : les catégories
propres au destinataire ne sont pas supprimées. Les archives sont conservées.
Le PIN, l’adresse de connexion et la configuration TOTP du destinataire restent
inchangés. Un CSV de rapport de transactions n’est pas un fichier de restauration.

Faire une sauvegarde avant un import : la restauration est progressive, elle ne
constitue pas une transaction unique sur l’ensemble du fichier. En cas d’arrêt,
les documents déjà enregistrés restent présents ; les options de doublons
permettent de reprendre l’import. Un export CSV n’est pas une sauvegarde des
identifiants de connexion, des sessions ou de la configuration du serveur.

## Comptes et sécurité

Les mots de passe sont hachés avec scrypt. Les sessions utilisateurs utilisent
le cookie `mysold_session`, HttpOnly, SameSite Strict et Secure en HTTPS, avec
une durée maximale de **90 jours** ; les jetons sont hachés en base. Les écritures
exigent `X-MySold-Request: 1` et une origine exacte autorisée dans `APP_ORIGIN`.
L’API contrôle les propriétaires, références, montants et lots atomiques avec
des requêtes SQL paramétrées. L’administration utilise une identité, un cookie
et des autorisations distincts ; sa session complète dure au maximum 12 heures.

### Création de compte

Les URL de pages privées ou inconnues saisies directement, ainsi que les
fragments tels que `/#/admin`, reviennent à `/`. L’écran est choisi à partir
de la session et des contrôles d’inscription, de PIN et de rôle. Les pages
publiques (`/presentation`, notices légales) restent accessibles. Les API
conservent leurs contrôles d’accès et leurs erreurs pour les appels applicatifs.

Le formulaire suit cinq étapes :

1. **Préférences** : thème, langue et devise, appliqués immédiatement.
2. **Informations personnelles** : nom, prénom, e-mail et téléphone.
3. **Mot de passe** : 12 à 256 caractères, majuscule, minuscule, chiffre et symbole,
   avec critères validés en direct, confirmation et copier-coller.
4. **A2F facultative** : QR code ou clé avec bouton Copier, validation TOTP puis
   sauvegarde des codes de secours. Passer affiche un avertissement et mène au PIN.
5. **PIN et sécurité de l’application** : PIN à six cases, fréquence et délai
   de verrouillage, puis case obligatoire d’acceptation des CGU, de la politique
   de confidentialité et de la notice cookies avant **Créer mon compte**.

Le PIN est réglé par défaut sur **Toujours**, avec un délai de **cinq minutes**.
Le choix **Jamais** affiche un avertissement rouge : le PIN reste demandé lors
d’une nouvelle connexion au compte, mais plus au simple retour dans l’application.
Les préférences sont enregistrées et appliquées dès la première connexion,
y compris sur les écrans de saisie du PIN et de chargement.

Les informations et l’étape sont conservées dans le même onglet pendant un
changement d’application ou une actualisation, dans les limites des délais
serveur. Le brouillon contient aussi les secrets saisis : voir les
[formulaires et leur stockage](#formulaires-et-extensions-du-navigateur).
Un compte provisoire peut exister pendant le parcours ; les accès financiers
restent bloqués tant que toutes les étapes ne sont pas terminées.

### Paramètres de sécurité et confidentialité

Dans **Profil → Paramètres → Sécurité et confidentialité**, trois sections
regroupent les actions :

- **Sécurisation du compte** : mot de passe, PIN et verrouillage, A2F, e-mail de connexion.
- **Documents légaux** : CGU, confidentialité, cookies et mentions légales.
- **Mes données** : export, import et suppression du compte.

Changer le mot de passe ou l’e-mail exige le mot de passe actuel et, si elle est
activée, l’A2F par TOTP ou code de secours. Les autres sessions sont fermées ;
la session courante et les protections du compte sont conservées.
Le PIN verrouille l’interface : il ne chiffre pas la base et ne remplace pas
l’authentification serveur. Supprimer le compte exige aussi le mot de passe
et supprime les données actives et les sessions dans une même transaction.

### Double authentification (A2F / MFA)

L’inscription et les paramètres proposent un QR code généré localement ou une
clé sélectionnable avec bouton de copie. Confirmer un code TOTP à six chiffres
pour activer la protection. Une configuration en attente expire après dix minutes.
Le retour depuis l’écran des codes de secours demande confirmation : refaire
la configuration change la clé et les codes.

Enregistrer les **dix codes de secours**, chacun à usage unique, dans un endroit
sûr. L’étape de sauvegarde peut être reprise pendant le parcours valide ; une
fois terminée, les codes ne sont pas consultables comme une liste permanente.
Les paramètres permettent de les renouveler ou de désactiver l’A2F après
confirmation du mot de passe et d’un code TOTP ou de secours. Les anciens codes
renouvelés sont invalidés et les autres sessions du compte sont fermées.

À la connexion, un **champ unique** accepte le TOTP ou un code de secours :
le serveur essaie le TOTP puis le code de secours. Aucune session utilisateur
n’est délivrée avant cette vérification. Le challenge dure cinq minutes et les
tentatives sont limitées. Les codes TOTP changent toutes les trente secondes ;
un code déjà accepté ne peut pas être réutilisé. Garder l’heure synchronisée.

Les secrets sont chiffrés dans les tables d’authentification et exclus des CSV ;
les codes de secours sont hachés. Réinitialiser le mot de passe ne retire ni
l’A2F ni le PIN. Sans A2F, un rappel après le PIN propose son activation à chaque
nouvelle connexion ; **Plus tard** reste possible. L’A2F est obligatoire pour
le compte administrateur.

### Mot de passe oublié

Le parcours distingue cinq étapes : **e-mail → téléphone associé → PIN à six
cases → TOTP ou code de secours dans le même champ → nouveau mot de passe et
confirmation**. Téléphone, PIN et A2F doivent déjà être configurés ; sinon,
contacter l’administrateur pour un mot de passe temporaire.

Le téléphone est une vérification d’information connue, sans SMS. Seuls ses
deux premiers et deux derniers chiffres sont indiqués. Espaces et séparateurs
sont ignorés ; les préfixes internationaux `+` et `00` sont équivalents, sans
conversion automatique d’un numéro national. Un indice fictif est également
fourni pour les adresses inconnues.

Chaque étape utilise un jeton distinct, à usage unique, valable cinq minutes,
avec limitations par adresse, utilisateur et jeton. Le serveur essaie le TOTP
puis un code de secours avant de refuser l’A2F. La récupération ferme les
anciennes sessions et vérifications en attente, sans connexion automatique ni
réinitialisation du PIN ou de l’A2F. Tout nouveau mot de passe exige 12 à 256
caractères, majuscule, minuscule, chiffre et symbole, y compris après récupération
ou depuis les commandes serveur. Voir le [guide de sécurité](docs/SECURITE.md).

### Administration et mots de passe temporaires

Définir `MYSOLD_ADMIN_EMAIL` dans `.env` pour activer le compte spécial. À la
première visite de `/admin`, l’API affiche une seule fois dans ses logs un jeton
initial valable 24 heures. Se connecter depuis la page principale, remplacer
ce mot de passe puis configurer l’A2F obligatoire et sauvegarder ses codes.
Voir le [guide d’administration](docs/ADMINISTRATION.md) pour le panneau,
les sessions, les métriques et le renouvellement du jeton.

Le panneau comprend un tableau de bord avec courbes d’activité sur 30 jours,
une page Utilisateurs (10 comptes par défaut, choix de 25 ou 50), des fiches
avec historique individuel et des journaux filtrables. Les connexions et
événements de sécurité sont journalisés à partir de cette version, sans
enregistrer les secrets ni les données financières.

L’administrateur peut générer un mot de passe temporaire utilisateur depuis
le panneau, après confirmation de son propre mot de passe, ou depuis le serveur :

```sh
docker compose exec api python manage.py temporary-password utilisateur@example.fr
```

Le secret est affiché une fois, valable **24 heures** et à transmettre par canal
privé après vérification de l’identité. Les anciennes sessions sont révoquées.
Le titulaire confirme son A2F si elle est activée, choisit un mot de passe
différent, puis se reconnecte. Le PIN et l’A2F sont conservés.

`reset-password utilisateur@example.fr` permet aussi une saisie manuelle
du mot de passe temporaire sans l’afficher. Les deux commandes partagent les
mêmes règles d’expiration et de remplacement obligatoire.

### Transferts entre compte personnel et compte partagé

Dans **Mois → Transferts**, un membre propriétaire ou éditeur peut transférer des
fonds entre un compte personnel classique et un compte partagé, dans les deux sens.
La devise doit être identique ; les comptes auto-gérés et archivés sont exclus.
Les deux soldes sont modifiés dans une même transaction PostgreSQL, avec contrôle
des fonds et protection contre les doubles envois.

Le titulaire retrouve un transfert dans son historique personnel, pas un revenu
ou une dépense. Les autres membres voient le mouvement et son auteur, sans accès
au nom ni à l’identifiant du compte personnel. L’analyse du compte partagé
comptabilise l’entrée ou la sortie de trésorerie par membre.
Seul l’auteur peut modifier ou supprimer le transfert lié, tant qu’il conserve
un droit d’écriture. L’opération ajuste les deux côtés ou n’en modifie aucun.
Les exports personnels ne constituent pas une sauvegarde restaurable du registre
partagé : les écritures liées ne peuvent pas être restaurées par import CSV pour
éviter de créer ou de rejouer un mouvement partagé sans ses contrôles d’accès.
Si le fichier en contient, une confirmation est demandée avant toute écriture :
annuler l’import ou continuer en excluant ces transferts. Les autres données
personnelles peuvent ainsi être restaurées sans modifier le registre partagé.

## Données persistantes et sauvegardes

Les volumes sont déclarés directement dans `compose.yaml` :

```text
data/
  postgres/                  base PostgreSQL complète
  backups/                   emplacement des exports de la base
  keys/master.key            clé maître indispensable à la restauration
```

Docker crée ces dossiers au démarrage. `data/` et `.env` sont exclus de Git.
Conserver l’ensemble de `data/` et le fichier `.env` pour transférer une instance.
Copier les fichiers PostgreSQL uniquement après un arrêt propre des services,
en conservant les permissions.

Pour exporter la base sans arrêter le site :

```sh
docker compose exec db sh -ec 'umask 077; pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc -f "/backups/mysold-$(date -u +%Y%m%dT%H%M%SZ).dump"'
```

Le [guide des données](docs/DONNEES.md) décrit la restauration, la copie vers un
autre serveur et les permissions. Les exports contiennent les comptes et les
secrets MFA chiffrés : conserver une copie privée hors du serveur, avec la clé
maître correspondante conservée séparément si possible.

## Vérifications

Les choix d’interface, les réglages du mode discret et les tests responsive sont
décrits dans [le guide de design](docs/DESIGN.md).

Le workflow vérifie les releases, le refus d’un mot de passe manquant et une
installation depuis le modèle `.env.example` personnalisé, avec création de
compte, conservation des données et clés après reconstruction, puis restauration
d’un dump chiffré :

```sh
python3 -m unittest discover -s frontend/tool -p 'test_web_release.py' -v
sudo env MYSOLD_INSTALLATION_TEST=1 python3 -m unittest discover -s backend -p 'test_installation.py' -v
```

Le test d’installation utilise un projet Compose temporaire, un port aléatoire
sur localhost et son propre stockage. Sur Linux, les droits root permettent de
nettoyer les fichiers PostgreSQL appartenant au conteneur après le test.
Il ne démarre pas le projet de l’utilisateur.

Les tests d’intégration exigent une base distincte dont le nom finit par `_test`
et réinitialisent son contenu. Les exécuter sur l’instance de développement
isolée du [guide local](docs/LOCAL_TEST.md), jamais sur une base réelle.
Depuis la racine du dépôt, après avoir démarré cette instance :

```sh
docker compose --project-name mysold-local --env-file .env.local -f compose.local.yaml exec db sh -ec 'createdb -U "$POSTGRES_USER" mysold_test'
docker compose --project-name mysold-local --env-file .env.local -f compose.local.yaml exec -e POSTGRES_DB=mysold_test -e MYSOLD_ADMIN_EMAIL= api python -m unittest -v test_api test_mfa test_totp test_origin_policy test_encryption test_registration test_password_recovery test_account_credentials test_administration test_admin_mfa
```

Si la base `mysold_test` existe déjà, ne répéter que la seconde commande.
Le processus de test utilise les clés de l’instance de développement ; la base
et les clés de production ne sont pas concernées. Ces tests couvrent notamment
l’isolation, les écritures atomiques, le chiffrement et les migrations, le
parcours d’inscription, la récupération par TOTP ou code de secours, les
changements d’identifiants et l’administration avec A2F obligatoire.

Pour travailler sur l’interface avec Flutter installé :

```sh
cd frontend
flutter pub get
dart run flutter_iconpicker:generate_packs --packs allMaterial
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter build web --release --no-pub --no-tree-shake-icons --no-web-resources-cdn --no-wasm-dry-run
dart run tool/stamp_web_build.dart
```

Le catalogue d’icônes utilise des codes dynamiques : conserver
`--no-tree-shake-icons`. La configuration Nginx sert `/api/` et Flutter sur la
même origine. Un simple `flutter run` sans proxy vers l’API ne suffit pas.

## Statistiques et vue annuelle

**Stats mensuelles** résume le mois sélectionné en haut de page (mois en cours
par défaut) : quatre cartes, projection de fin de mois, puis section **Comparaison**.
Elle propose un autre mois ou la **moyenne de l’année**. Le mois de référence possède un second sélecteur avec
son année ; il suit M−1 jusqu’au choix d’une référence personnalisée. Un bouton
permet ensuite de revenir à M−1.

La moyenne utilise les mois terminés de janvier au mois précédant le mois analysé,
dans la même année. Le mois analysé, les mois en cours et futurs sont exclus ; un
mois sans opération compte comme zéro. Les courbes comparent chaque jour du mois,
en cumul ou en montant quotidien. Après la fin d’un mois court, son cumul est
conservé et son mouvement quotidien vaut zéro. En janvier, aucune moyenne n’est
inventée. La période et le nombre de mois utilisés sont affichés.

Cinq postes sont disponibles : revenus, dépenses, investissements, transferts
et reste. Les cartes affichent les montants et écarts sur les journées disponibles
de chacun des deux mois ; le mois en cours reste incomplet. Le filtre « À date
égale » est retiré. **Cumulé** trace le total progressif ; **Par jour** trace le
montant réel de chaque journée. Les opérations futures sont exclues des montants
observés.

Le survol, le toucher et les flèches du clavier sélectionnent un jour. Les valeurs,
écarts et nombres d’opérations, tous types confondus, restent sous le graphique,
sans curseur séparé ni défilement horizontal. Les résumés et la projection ne
changent pas avec le mode de lecture du comparatif.

Le mode deux mois lit uniquement les périodes choisies avec les index de date.
Les mois nécessaires à la moyenne sont chargés à la demande, sans requêtes
concurrentes supplémentaires sur le petit serveur. La page conserve jusqu’à
14 sources mensuelles dans un cache borné, en plus du cache de transactions
partagé à six mois. Changer de série ou revenir à une comparaison déjà chargée
ne relit pas la base. Le résumé et la projection restent visibles durant le
chargement de la référence, qui dispose de son propre état d’erreur et de reprise.
Aucun instantané annuel ni calcul d’évolution des soldes n’est stocké.

**Stats annuelles** regroupe les synthèses et graphiques de l’année sélectionnée.
Les comptes et catégories se consultent dans **Profil**. Les références de
solde annuelles et leurs calculs par compte/catégorie restent retirés.

## Polices et performances web

Les thèmes et l’authentification utilisent des polices embarquées. Noto Sans
fournit notamment l’espace fine insécable (`U+202F`) utilisé par le formatage
français des montants. Sa licence est conservée dans `frontend/assets/fonts/`.
Ne pas retirer cette police de la liste de repli : un caractère manquant peut
déclencher des téléchargements Google Fonts bloqués par la CSP et des tentatives
répétées de rendu. La CSP conserve `connect-src 'self'` et `font-src 'self' data:`.

Le bootstrap sélectionne la variante complète de CanvasKit, qui embarque sa
segmentation de texte et évite l’API dépréciée `Intl.v8BreakIterator` utilisée
par la variante Chromium. Le moteur est légèrement plus volumineux ; Nginx
compresse les scripts et fichiers WebAssembly avec gzip lorsque le navigateur
l’accepte. Après une modification, reconstruire et numéroter la PWA avec les
commandes ci-dessus (ou reconstruire l’image Docker), puis appliquer sa mise à jour.

Le démarrage et le chargement après le PIN suivent le thème choisi, avec le logo
dans un cadre noir aux coins arrondis et un indicateur animé. Le fond HTML reprend
aussi le thème mémorisé avant la première image Flutter ; sans compte connecté,
la page de connexion utilise le thème Sombre par défaut. Le mouvement est réduit lorsque
cette préférence est activée sur l’appareil. Le chargement initial de « Mois »
porte uniquement sur le mois affiché, avec un cache borné à six mois consultés,
sans lecture systématique de l’année entière.
L’écran de chargement avec logo est réservé au démarrage et au déverrouillage. Lors de la
navigation, les données déjà chargées sont affichées immédiatement, y compris
pour un mois ou une année récupérés du cache. Une première lecture non disponible
garde le titre et le sélecteur visibles avec une progression discrète. Un retour
au premier plan ne vide pas les statistiques du mois restées valides.

Ce cache de transactions est partagé entre « Mois » et « Stats mensuelles »,
y compris pour les requêtes en cours. Les écritures et les changements de session
l’invalident ; les lectures en échec peuvent être réessayées. Le cache des réponses
API est limité à 48 requêtes et celui des agrégats annuels à trois années.

Les sections de statistiques déjà visitées conservent leur état lorsqu’elles
sortent de la zone visible ; revenir vers un graphique ne le recrée pas. Le
haut de la liste des transactions est isolé du défilement par une frontière de
rendu. Les boutons du menu mobile ont la même hauteur et leur contenu est centré,
avec la zone gestuelle système conservée sous le menu.

La liste des transactions conserve au maximum 48 lignes déjà construites, en plus
des lignes nécessaires à la zone de défilement, pour limiter les reconstructions
lors d’un retour en arrière. Les pages masquées ne sont pas remises en page avec
la destination visible. Les gestes verticaux sur les graphiques restent réservés
au défilement et ne recalculent pas les informations de survol à chaque mouvement.
Poser le doigt seul ne lance aucun calcul du graphique : un tap relâché sélectionne
une valeur et un glissement horizontal permet de la parcourir. Le geste horizontal
sur le graphique et le geste vertical sur la page sont distingués : la direction
retenue au début du glissement reste
prioritaire jusqu’au relâchement, malgré les petites dérives du doigt. Un clic
n’est exécuté qu’au relâchement lorsqu’aucun glissement n’a été reconnu.
Sur le web, si l’appareil ne fournit pas de seuil tactile, une tolérance de
8 pixels logiques remplace le seuil générique de Flutter. Les réglages fournis
par l’appareil sont conservés. Les listes gardent le déplacement accumulé depuis
le contact initial (`DragStartBehavior.down`), au lieu de l’abandonner quand le
geste est reconnu. Cela évite une zone de déplacement sans effet au départ d’un
bouton ou d’un graphique, tout en conservant une tolérance pour les appuis.
Le graphique du patrimoine annuel
conserve ses info-bulles natives. Les répartitions du mois sont ouvertes par défaut
sur téléphone comme sur ordinateur.
Les pages masquées reportent aussi leurs nouvelles lectures et agrégations à leur
réouverture. Aucune lecture des transactions n’est faite pour vérifier les alertes
budgétaires lorsqu’aucune alerte n’est active.

La navigation principale conserve le `PageView` et l’animation de 260 ms lors du
choix d’une destination par les boutons du menu. Le glissement horizontal entre
les quatre pages est désactivé, y compris au pavé tactile. Les interactions
horizontales propres aux graphiques et aux sélecteurs restent disponibles.
Après validation du PIN, l’écran de chargement initial couvre la préparation
successive de Mois, des statistiques mensuelles et annuelles, puis du profil.
Chaque page charge ses données initiales et effectue un premier rendu avant le
retour sur Mois et l’affichage de l’espace de travail. Le démarrage peut donc
prendre un peu plus longtemps, mais ces premières lectures et constructions ne
sont plus déclenchées pendant la première animation de changement d’onglet.
Les caches existants sont réutilisés : l’année courante et les mois nécessaires
à la comparaison sont préparés, pas tout l’historique. Les anciennes périodes
restent chargées à la demande. Une erreur laisse apparaître l’état d’erreur de
la page concernée sans bloquer les autres onglets.
Les pages déjà consultées conservent leur état. Sur mobile, le menu inférieur
repose sur une base arrondie, espacée des bords et de la zone gestuelle système.
Sur les largeurs inférieures à 760 pixels, le bandeau de marque supérieur est
retiré. Un bouton centré en superposition au bord supérieur permet de réafficher
les montants lorsque le mode discret est actif, sans décaler la page.
Le texte utilise un agrandissement minimal
de 15 %, sans diminuer le réglage d’accessibilité du système. Les quatre types
d’opérations du mois sont regroupés dans un second menu arrondi au-dessus de la
navigation principale. Les bandes opaques fixes sont retirées : la page défile
derrière les commandes. Les deux menus arrondis gardent un fond plein adapté
au thème ; seule la zone autour reste transparente. Les espaces hors des menus
laissent passer les clics et les gestes vers les tiles. Une marge en fin de liste
permet de dégager la dernière opération
au-dessus des menus ; le viewport de la page conserve toute sa hauteur.
Les onglets du simulateur et les filtres d’opérations changent directement de sélection. Le survol et
le focus au clavier restent visibles. Les pages déjà ouvertes conservent leur
état et leur défilement ; revenir sur « Mois » ne reconstruit pas ses graphiques
si les données sont inchangées. Les sections de « Stats mensuelles » et « Annuel » sont
construites au fur et à mesure des besoins du défilement.

Les tests vérifient le premier déplacement court sur les zones interactives,
l’absence de clic pendant un glissement, les appuis simples, la molette et la
conservation du défilement après un changement de page. Les scénarios couvrent
des largeurs téléphone/PC et des configurations de plateforme simulées ; ils ne
remplacent pas une mesure de fluidité sur un téléphone réel en PWA.

Le formulaire d’identification ne force pas l’activation globale de l’arbre
d’accessibilité. Dans le moteur Flutter Web 3.44, cette activation persiste après
la fermeture du formulaire et le `ClickDebouncer` peut retenir pendant 200 ms
les gestes démarrant sur les éléments cliquables sémantiques. Ce délai intervient
avant les listes Flutter, indépendamment des données ou des appels à l’API.
L’accessibilité demandée par un lecteur d’écran reste disponible : elle n’est
ni désactivée ni contournée. Son traitement tactile dépend toujours du moteur.

Une régression de navigateur, distincte des tests de widgets, vérifie le passage
d’un formulaire à une liste puis un glissement tactile sur un bouton. Elle
compare le fonctionnement ordinaire à un témoin avec accessibilité forcée et
vérifie aussi le formulaire natif d’autoremplissage avec des valeurs fictives.
Depuis `frontend/`, compiler avec
`flutter build web --release --no-tree-shake-icons --no-web-resources-cdn --target test/browser/scroll_fixture.dart --output build/scroll-fixture`,
puis exécuter `node test/browser/scroll_chromium.cjs http://127.0.0.1:9235`
avec un Chromium de test lancé sur ce port de diagnostic local et un profil
isolé. Ce scénario n’accède ni à l’API ni aux données utilisateur.

## Formulaires et extensions du navigateur

Les champs d’authentification web utilisent de vrais éléments HTML, intégrés
dans les composants Flutter : focus, clavier mobile, sélection, surlignage et
menu Copier/Coller restent gérés par le navigateur. Un appui hors des champs
retire le focus. Les mots de passe comportent un bouton œil ; la sélection
du texte révélé permet sa copie. La clé A2F dispose aussi d’un bouton de copie,
avec un repli pour les essais HTTP sur réseau local.

Seuls l’e-mail et le mot de passe des formulaires de connexion et d’inscription
sont proposés à l’enregistrement des identifiants. PIN, codes A2F, confirmations
et vérifications ponctuelles n’activent pas cet enregistrement. Les indications
d’autoremplissage distinguent identifiant, mot de passe et code à usage unique.
Le navigateur et le gestionnaire restent responsables des propositions affichées.

Pour reprendre après un changement d’application ou une actualisation, les
brouillons de connexion/inscription utilisent **`sessionStorage` dans l’onglet**
et un repli en mémoire si ce stockage est indisponible. Ils peuvent contenir
mot de passe, PIN, informations personnelles, préférences et état A2F en cours.
Ce stockage n’est pas chiffré par MySold et n’est pas une sauvegarde : ne pas
partager un onglet en cours de création. Les brouillons sont nettoyés à la fin
du parcours concerné ou à la déconnexion. Leur reprise n’allonge pas la validité
des jetons et ne garantit pas la conservation après fermeture de l’onglet.

La configuration A2F administrateur utilise, elle, un état serveur chiffré pour
retrouver sa clé et son étape de codes de secours dans une session encore valide.
L’accessibilité demandée par un lecteur d’écran reste disponible ; le formulaire
ne force pas son activation globale.

Les tests emploient des identifiants fictifs, sans coffre réel. Depuis
`frontend/`, les scénarios DOM utilisent Chrome :

```sh
flutter test --platform chrome test/native_auth_input_test.dart test/credential_autofill_web_test.dart
```

Une exception citant `bootstrap-autofill-overlay.js` et
`AutofillInlineMenuContentService` correspond au script d’une extension de
gestion de mots de passe. Cette erreur est notamment
[signalée dans Bitwarden](https://github.com/bitwarden/clients/issues/13940).
Mettre l’extension à jour et comparer le même parcours sans son menu de
remplissage permet d’isoler son effet sur les blocages ou ralentissements.

Les avertissements `requestAnimationFrame handler took …ms` mesurent des images
lentes côté navigateur. Pour les diagnostiquer, comparer la même action et les
mêmes données dans le panneau Performance, avec et sans extensions.

## Licence

MySold est fourni sous une [licence personnelle d’auto-hébergement](LICENSE),
restrictive et non open source. L’installation personnelle et les modifications
privées sont permises. La redistribution, la revente et l’offre de service à des
tiers nécessitent une autorisation écrite. Les composants tiers conservent leurs
licences, disponibles dans les notices générées par Flutter et dans
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

Les fonctionnalités d’affichage et de fork accordées par les
[conditions de GitHub](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service#5-license-grant-to-other-users)
restent distinctes de ces restrictions de redistribution et d’exploitation.

L’administrateur de chaque instance doit compléter ses coordonnées et sa politique
de conservation avant d’accueillir d’autres utilisateurs. La notice de
confidentialité de l’application a été adaptée à l’auto-hébergement.
