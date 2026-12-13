# Protection des échanges et des données

## HTTPS/TLS

Déployer le site derrière un reverse proxy HTTPS avec un certificat valide,
TLS 1.2/1.3 et une redirection HTTP vers HTTPS. Définir le domaine personnel
dans `APP_ORIGIN`, `COOKIE_SECURE=true` et réserver le port interne HTTP au
proxy. Le proxy remplace `X-Forwarded-Proto` par `https` pour activer HSTS.
Compose ne délivre pas de certificat. Par défaut, HTTP est réservé à la boucle
locale ; le client et la politique d’origine refusent les origines HTTP distantes.
Une exception de développement
sur IPv4 privée exige une activation à la compilation Flutter et dans l’API ;
elle est décrite dans le [guide de test Wi-Fi](LOCAL_TEST.md).

TLS chiffre et authentifie le transport public. Le trafic HTTP dans le réseau
Docker reste interne : l’API et PostgreSQL n’ont aucun port publié. Un proxy
sur un autre serveur doit utiliser un réseau privé protégé ou un tunnel TLS
jusqu’à l’hôte MySold. HSTS ne remplace pas le certificat ni la configuration
du proxy. Les cookies de session sont HttpOnly, SameSite=Strict et Secure en HTTPS.

## AES-256-GCM au repos

Chaque utilisateur possède une clé aléatoire de 256 bits, créée avec son profil.
Elle est enveloppée en AES-256-GCM par la clé maître de l’instance. Cette clé
maître est créée automatiquement dans `data/keys/master.key`, permissions 0600
sur Linux, dossier 0700. Seul le service ponctuel d’initialisation peut écrire
dans ce dossier ; l’API le monte en lecture seule et fonctionne sans root.

Les documents complets (profils, comptes, catégories, investissements,
transactions et anciennes alertes) et les secrets TOTP utilisateurs actifs/en attente sont chiffrés
avec des nonces aléatoires de 96 bits renouvelés à chaque écriture. Les données
associées authentifiées lient chaque document à son utilisateur, son chemin et
ses métadonnées : déplacer un ciphertext ou altérer ces métadonnées fait échouer
sa lecture. Aucun mécanisme de repli en clair n’est utilisé en fonctionnement.
L’implémentation utilise la bibliothèque PyCA `cryptography`, pas un algorithme
maison. Les enveloppes portent une version pour une évolution ultérieure.

Les dates, types d’opération, identifiants de liaison et marqueurs de compte
support restent indexés en clair. Cela conserve les requêtes par période et
référence avec pagination SQL. Les montants, soldes, noms et libellés restent
chiffrés. Les requêtes explicites de tri/filtrage sur les champs privés sont
traitées après déchiffrement de la collection concernée ; les vues courantes
utilisent les dates indexées. Chaque requête ne déchiffre qu’une fois la clé
utilisateur, sans cache global durable de ces clés.

L’e-mail d’authentification reste lisible pour la connexion et l’administration.
Les mots de passe utilisent scrypt ; sessions, challenges et codes de secours
sont stockés sous forme de hachages. Aucun secret 2AF n’entre dans le CSV.
Les facteurs A2F administrateur actifs/en attente et la copie temporaire de
leurs codes de secours sont chiffrés directement sous la clé maître, avec des
usages authentifiés distincts. La copie des codes est effacée après confirmation
de leur sauvegarde ; leurs hachages à usage unique sont conservés.

## Authentification et autorisations

| Élément | Comportement actuel |
| --- | --- |
| Session utilisateur | Cookie `mysold_session`, chemin `/`, durée maximale de 90 jours |
| Session après réinitialisation A2F par l’administration | Au plus 15 minutes, uniquement pour configurer et valider une nouvelle A2F ; aucun accès aux documents |
| Session administrateur complète | Cookie distinct `mysold_admin_session`, chemin `/api`, durée maximale de 12 heures |
| Session administrateur restreinte | Au plus 15 minutes pour changement initial/configuration, sans dépasser la validité du mot de passe provisoire |
| Challenge de connexion A2F | Cinq minutes, tentatives limitées ; pas d’accès aux données avant validation |
| Configuration A2F en attente | Dix minutes ; QR code local et copie de clé manuelle |
| Mot de passe provisoire | 24 heures, remplacement obligatoire et révocation des anciennes sessions |

Les cookies sont HttpOnly et SameSite Strict ; les jetons ne sont pas stockés
en clair dans PostgreSQL. L’identité administrateur est séparée des utilisateurs,
avec des tables, sessions et contrôles propres. Elle n’autorise pas les routes
de documents financiers. L’e-mail configuré dans `MYSOLD_ADMIN_EMAIL` détermine
cette identité ; aucune valeur envoyée par le client ne lui attribue ce rôle.
Une connexion utilisateur révoque la session administrateur présente dans le
même navigateur. La déconnexion révoque les deux identités et efface les
anciens cookies administrateur, y compris ceux au chemin historique `/api/admin`.
L’adresse administrateur est réservée aussi lors des changements d’e-mail.

Toutes les écritures API exigent `X-MySold-Request: 1` et une origine exacte
autorisée dans `APP_ORIGIN`. Le contrôle d’origine complète les contrôles de
session, de propriétaire et de rôle. Les requêtes SQL utilisent des paramètres.

L’A2F est facultative pour les utilisateurs et **obligatoire pour l’administration**.
Un champ unique accepte TOTP ou code de secours : le serveur essaie le TOTP,
puis le code de secours avant de refuser. Les TOTP durent trente secondes, avec
protection contre la réutilisation ; les dix codes de secours sont à usage unique.
Un code de secours permet aussi l’étape A2F de récupération du mot de passe
utilisateur. Ce parcours exige au préalable téléphone connu, PIN et A2F ; le
téléphone n’est pas validé par SMS. Les jetons intermédiaires sont à usage unique
et les tentatives sont limitées côté serveur.

### Politiques de mot de passe

Les nouveaux mots de passe respectent la même politique dans les parcours
web et dans les commandes de maintenance :

| Parcours | Validation |
| --- | --- |
| Inscription, changement dans les paramètres, nouveau mot de passe administrateur | 12 à 256 caractères, majuscule, minuscule, chiffre et symbole |
| Fin de récupération utilisateur et remplacement d’un mot de passe provisoire utilisateur | 12 à 256 caractères, majuscule, minuscule, chiffre et symbole ; confirmation identique, différent du précédent |
| Commande `reset-password` | Même politique, saisie deux fois |
| Génération par le panneau ou `temporary-password` / `admin-password` | Secret aléatoire, affichage unique, expiration de 24 heures |

Réinitialiser un mot de passe conserve le PIN et l’A2F. La commande
`admin-password` conserve elle aussi l’A2F administrateur : elle ne contourne
pas un facteur perdu. Voir le [guide d’administration](ADMINISTRATION.md).
La connexion accepte encore les anciens mots de passe de huit caractères
pour conserver l’accès aux comptes existants ; tout remplacement applique la
nouvelle politique.

### Récupération d’une A2F utilisateur perdue

Une session administrateur complète peut réinitialiser l’A2F d’un utilisateur
après confirmation du mot de passe administrateur, d’un code A2F récent et de
l’e-mail du compte visé. L’ancien facteur, ses codes de secours, les sessions
et les vérifications en attente sont invalidés dans la même transaction.
L’opération est journalisée sans secret.

Le prochain accès par mot de passe délivre une session restreinte de quinze
minutes. Seules la consultation et la configuration A2F sont autorisées : les
routes financières, partagées et de modification du compte restent bloquées.
Après validation du nouveau facteur, cette session est révoquée et remplacée
par une session normale. L’utilisateur reçoit de nouveaux codes de secours.
Cette action ne s’applique pas à l’identité administrateur.

### PIN et brouillons dans le navigateur

Le PIN à six chiffres verrouille l’interface et intervient dans la récupération
utilisateur. Son empreinte SHA-256 est stockée dans le profil chiffré. Il ne
chiffre pas les données et ne remplace pas l’authentification serveur. Le réglage
initial est « Toujours », délai de cinq minutes. « Jamais » désactive la demande
au retour d’application, avec avertissement ; une nouvelle connexion demande
toujours le PIN.

Les brouillons de connexion/inscription sont conservés dans le `sessionStorage`
du même onglet, avec repli en mémoire si indisponible. Ils peuvent contenir
mot de passe, PIN, informations personnelles et configuration A2F en cours.
Ils **ne sont pas chiffrés dans ce stockage** ; ils sont effacés à la fin du
parcours concerné ou à la déconnexion. Ils ne sont ni exportés ni transférés
entre appareils et ne prolongent aucun délai serveur. Les paramètres et thèmes
utilisent aussi le stockage local ; le service worker ne conserve pas les
documents financiers.

Les champs PIN, A2F et confirmations ne proposent pas l’enregistrement d’un
mot de passe. Les champs d’identifiants de connexion et d’inscription restent
compatibles avec les gestionnaires. Le comportement final de ces gestionnaires
dépend du navigateur et des extensions.

Le jeton initial administrateur apparaît une fois dans les logs API après
la première visite de `/admin`, pas au démarrage. Ces logs contiennent alors
un identifiant temporaire et doivent rester privés. Les réinitialisations depuis
le panneau ne consignent pas leur mot de passe provisoire dans le journal d’activité.

Le journal des comptes (`user_security_events`) conserve uniquement le type
d’événement autorisé, l’identifiant utilisateur et la date. L’administration
joint l’e-mail courant pour l’affichage. Aucun corps de requête, secret ou IP
n’est enregistré dans ce journal. Il est supprimé avec le compte ; l’historique
administratif des réinitialisations reste distinct. Les listes et journaux sont
paginés côté serveur (tailles autorisées : 10, 25 ou 50) et protégés par le même
contrôle administrateur avec A2F, sans droit de lecture utilisateur ordinaire.

## Migration et sauvegardes

La conversion est automatique au démarrage, par lots de 200 lignes, avec reprise
après interruption et verrouillage des démarrages concurrents. Les anciens
documents et secrets TOTP sont préservés. Les tables annuelles retirées, si elles
existent encore, sont conservées mais leur JSON financier est également chiffré.
Aucun suivi annuel ni recalcul de référence n’est réactivé.

L’empreinte de la clé maître et l’authentification des clés utilisateur empêchent
un démarrage avec une autre clé. En cas d’erreur, restaurer la clé originale ;
ne pas en générer une nouvelle pour tenter de réparer. Le service `keys` ne
remplace jamais un fichier existant ou invalide.

Sauvegarder **la base ET `data/keys`** selon le [guide des données](DONNEES.md).
Changer un mot de passe ne change pas les clés. Aucune rotation automatique des
clés n’est implémentée ; remplacer `master.key` manuellement casse la lecture.
Les anciennes sauvegardes, WAL et exports lisibles nécessitent leur propre
protection : la migration ne les réécrit pas.

## Limites

Il s’agit d’un chiffrement au repos côté serveur, pas de chiffrement de bout en
bout. L’API déchiffre les données autorisées pour les afficher et les calculer.
Une fuite du dump seul ne révèle pas les champs chiffrés ; la possession de la
base **et** de la clé maître permet leur lecture. Une compromission complète du
serveur ou du navigateur connecté dépasse cette protection. Sauvegarder les
clés dans un emplacement privé, séparé des dumps lorsque c’est possible.

Références : [OWASP TLS](https://cheatsheetseries.owasp.org/cheatsheets/Transport_Layer_Security_Cheat_Sheet.html),
[OWASP stockage cryptographique](https://cheatsheetseries.owasp.org/cheatsheets/Cryptographic_Storage_Cheat_Sheet.html),
[PyCA AESGCM](https://cryptography.io/en/latest/hazmat/primitives/aead/#cryptography.hazmat.primitives.ciphers.aead.AESGCM).
