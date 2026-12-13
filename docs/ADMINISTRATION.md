# Administrer une instance MySold

L’administration utilise une identité distincte des comptes utilisateurs. Elle
s’ouvre depuis la page de connexion habituelle : le serveur reconnaît l’adresse
définie dans `MYSOLD_ADMIN_EMAIL` et affiche le panneau d’administration.
Cette identité ne donne pas accès à un espace financier personnel.

## Activer le compte administrateur

Dans le `.env` privé de l’instance, renseigner sa propre adresse :

```dotenv
MYSOLD_ADMIN_EMAIL=admin@example.com
```

L’adresse ci-dessus est un exemple, sans mot de passe prédéfini. Une seule
identité administrateur est configurable ; son adresse est réservée et ne peut
pas servir à une nouvelle inscription utilisateur. Une valeur vide désactive
l’administration. Appliquer la configuration :

```sh
docker compose up -d --build
```

Pour une nouvelle identité, suivre cet ordre :

1. Ouvrir `/admin` sur l’instance. Cette adresse redirige vers `/`.
2. Consulter les journaux de l’API : `docker compose logs api`.
3. Récupérer le **jeton initial**, affiché une seule fois dans ces journaux.
   Il sert de mot de passe pendant **24 heures**.
4. Se connecter sur la page habituelle avec l’adresse configurée et ce jeton.
5. Choisir et confirmer un nouveau mot de passe de 12 à 256 caractères, avec
   majuscule, minuscule, chiffre et symbole.
6. Configurer l’**A2F obligatoire** : QR code ou clé manuelle avec bouton Copier,
   puis code TOTP à six chiffres. Enregistrer les dix codes de secours et
   confirmer leur sauvegarde avant d’accéder au panneau.

Le jeton n’est pas affiché au démarrage ni envoyé dans la réponse HTTP de
`/admin`. Revisiter cette adresse ne le réaffiche pas et ne le renouvelle pas,
même après expiration. Les journaux contenant ce jeton doivent rester privés.
Un administrateur déjà configuré conserve son mot de passe ; s’il n’a pas
encore d’A2F, celle-ci est imposée à sa prochaine connexion.

## Connexions suivantes et sécurité

La connexion utilise toujours la page principale, puis un champ unique acceptant
un code TOTP ou un code de secours. Le serveur essaie le TOTP puis le code de
secours, sans sélecteur de mode. Un code de secours ne sert qu’une fois.

La session administrateur est séparée de la session utilisateur : cookie
`mysold_admin_session`, HttpOnly, SameSite Strict, chemin `/api`, Secure en
HTTPS. Une session entièrement vérifiée dure au maximum **12 heures**. Une
session restreinte de changement de mot de passe ou de configuration initiale
dure au maximum **15 minutes**, sans dépasser l’expiration du mot de passe
temporaire. Elle ne permet pas de consulter les utilisateurs.

Une configuration A2F en attente reste valable dix minutes. Dans une session
encore valide, revenir de l’application d’authentification ou recharger la page
retrouve la même clé. Les codes de secours restent récupérables pendant leur
étape de confirmation ; leur copie temporaire chiffrée est effacée une fois
leur sauvegarde confirmée. Seuls leurs hachages sont ensuite conservés.

L’onglet **Sécurité** permet de changer son mot de passe en confirmant le mot
de passe actuel dans une session A2F vérifiée. Reconfigurer l’A2F exige en plus
un code TOTP ou de secours. Le facteur existant reste actif tant que le nouveau n’est pas validé.
Son remplacement renouvelle les codes de secours et ferme les autres sessions
administrateur. Conserver les nouveaux codes avant de quitter cette étape.

## Contenu du panneau

La navigation comporte quatre sections, en barre latérale sur ordinateur et
en menu inférieur sur mobile :

| Section | Informations et actions |
| --- | --- |
| Vue d’ensemble | Comptes créés, utilisateurs actifs sur 30 jours, courbes quotidiennes d’inscription et de connexion en UTC, couverture A2F, tentatives refusées, sessions, stockage et activité récente |
| Utilisateurs | Recherche par e-mail, filtres (tous, actifs, inscription en cours, sans A2F), 10 comptes par défaut et choix de 25 ou 50 ; fiche dédiée avec dates, protection, sessions, compteurs, stockage et journal du compte |
| Sécurité | Mot de passe et A2F de l’administrateur |
| Journaux | Événements utilisateurs et réinitialisations administratives, filtrés par e-mail/type et paginés à 25 événements ; auteur administrateur affiché pour ses interventions |

Les journaux utilisateurs commencent à l’activation de cette version : aucune
ancienne connexion n’est reconstituée. Ils enregistrent les inscriptions,
connexions réussies/refusées, refus A2F identifiables, déconnexions, changements
d’identifiants et d’A2F, renouvellements de codes de secours et réinitialisations.
Le graphique utilise les créations de compte connues et ces nouvelles connexions.
« Utilisateurs actifs » compte les dernières connexions connues sur 30 jours.
Les événements ne contiennent ni adresse IP, ni corps de requête, ni code ou
mot de passe. Ils sont liés au compte et supprimés avec lui. Leur consultation
exige la session administrateur complète avec A2F, comme les métriques.

Le panneau n’affiche ni mots de passe existants, ni PIN, ni clés A2F permanentes,
ni montants, libellés ou contenu des documents financiers. Les accès API sont
contrôlés côté serveur, indépendamment de la navigation affichée.

Le **stockage attribué** correspond à la taille logique des lignes personnelles,
de la clé utilisateur enveloppée, des caches annuels conservés, des informations
privées de mouvements partagés et des comptes partagés possédés avec leurs
écritures. Les index, sauvegardes et pages libres ne sont pas répartis par
utilisateur. La taille totale PostgreSQL est une mesure distincte : elle n’est
pas la somme des seuls volumes attribués, ni celle de tout le disque du serveur.

## Réinitialiser le mot de passe d’un utilisateur

Depuis sa fiche, confirmer le mot de passe administrateur pour générer un mot
de passe aléatoire valable **24 heures**, affiché une seule fois. Vérifier
l’identité du titulaire et le lui transmettre par un canal privé.

Les sessions et vérifications en attente du titulaire sont révoquées. Son PIN
et son A2F restent en place. Il doit valider son second facteur s’il est activé,
choisir un mot de passe différent, puis se reconnecter. L’historique conserve
l’opération et le compte concerné, jamais le mot de passe provisoire en clair.

Les commandes serveur utilisent le même mécanisme :

```sh
# Génération et affichage unique d’un mot de passe provisoire
docker compose exec api python manage.py temporary-password utilisateur@example.com
# Saisie manuelle et confirmation, sans affichage du secret saisi
docker compose exec api python manage.py reset-password utilisateur@example.com
```

## Réinitialiser une A2F utilisateur perdue

Sur la fiche utilisateur, **Réinitialiser l’A2F** permet de récupérer un compte
dont le titulaire a perdu son application et ses codes de secours. Vérifier
l’identité du titulaire par un canal indépendant avant l’opération.

La confirmation exige le mot de passe administrateur, un nouveau code TOTP
ou un code de secours administrateur non utilisé, et la saisie de l’e-mail du
compte concerné. L’ancienne A2F, ses codes de secours, toutes les sessions et
vérifications en attente sont invalidés. Le journal conserve l’intervention,
le compte concerné et son auteur, sans aucun secret.

Le mot de passe et le PIN utilisateur sont conservés. À sa prochaine connexion,
le titulaire doit configurer une nouvelle A2F avant tout accès à ses données.
Cette session de configuration expire après quinze minutes ; une nouvelle
connexion permet de reprendre. Après validation, il reçoit de nouveaux codes
de secours et retrouve le parcours normal avec son PIN.

Cette fonction concerne uniquement les utilisateurs, jamais l’A2F de
l’administrateur lui-même. Elle est indisponible si le compte n’a pas d’A2F
active ; une réinitialisation déjà effectuée est signalée sur sa fiche.

## Renouveler le mot de passe administrateur

Si le jeton initial est perdu ou expiré, ou si le mot de passe administrateur
doit être réinitialisé, exécuter sur le serveur :

```sh
docker compose exec api python manage.py admin-password
```

La commande affiche un nouveau mot de passe temporaire valable 24 heures,
ferme les sessions et vérifications administrateur, et impose son remplacement.
**L’A2F existante est conservée** : un code TOTP ou de secours reste nécessaire.
Cette commande ne permet pas de contourner un facteur perdu. Il n’existe pas
de commande dédiée de suppression ou de récupération de l’A2F administrateur.

Changer `MYSOLD_ADMIN_EMAIL` puis recréer l’API remplace l’ancienne identité,
y compris sa configuration A2F ; ce n’est pas une simple modification de
coordonnées. Le prochain accès à `/admin` émet le nouveau jeton initial.
Vider cette variable désactive l’accès et ferme les sessions et vérifications
administrateur au démarrage de l’API.

## Sauvegarde et référencement

Sauvegarder PostgreSQL **et** `data/keys`, ainsi que la configuration privée,
selon le [guide des données](DONNEES.md). Les facteurs administrateur sont
chiffrés sous la clé maître avec des usages authentifiés distincts ; les
identités, sessions, challenges, facteurs, codes hachés et événements sont
dans des tables séparées des comptes utilisateurs.

`/admin` redirige en HTTP 302 vers la connexion, avec `no-store` et
`X-Robots-Tag: noindex, nofollow, noarchive`. Cette entrée est exclue du sitemap,
signalée dans `robots.txt` et absente des liens publics. Ces directives sont
des consignes aux moteurs ; **l’authentification protège les données**.
Voir le [guide de publication](PUBLICATION.md).

Pour l’instance de développement, employer le préfixe Compose complet du
[guide de test local](LOCAL_TEST.md) pour consulter les logs et exécuter ces
commandes sur le bon projet.
