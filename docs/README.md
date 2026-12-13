# Présentation de MySold

[MySold sur GitHub Pages](https://abp-display.github.io/MySold/) présente
l’application et ses fonctionnalités à partir de captures de l’interface
Flutter Web locale. Elles utilisent des comptes et opérations fictifs.

`index.html` est la version statique de la page de présentation officielle. Elle
fonctionne sans JavaScript, API, connexion ni stockage navigateur. Le bouton
« Accéder à l’application » ouvre la connexion sur l’instance officielle.
Il ne s’agit pas d’une démo interactive.

## Publier et mettre à jour

Dans GitHub : **Settings → Pages → Deploy from a branch → main → /docs**.
La page utilise des chemins relatifs pour ses ressources et reste
`noindex`, avec la [présentation officielle](https://mysold.ydoxide.fr/presentation) comme canonique.

La source commune se trouve dans `backend/templates/public/discover.html`.
Les captures compressées et la feuille de style sont dans
`backend/public_assets/`. Après modification, régénérer la copie statique
depuis la racine du dépôt, dans un environnement Python disposant des
dépendances de `backend/requirements.txt` :

```sh
python backend/generate_showcase.py
python backend/generate_showcase.py --check
```

La génération ne contacte ni la base ni l’instance de production.
Pour remplacer les captures, utiliser exclusivement un compte local de test
rempli de données fictives. Ne pas publier une capture issue d’un compte réel.
Les captures brutes de transactions et de statistiques prises au téléphone
restent ignorées par Git. L’aperçu Docker local peut les monter en lecture
seule et les afficher avec `MYSOLD_SHOWCASE_LOCAL_CAPTURES=true`, uniquement
pour une origine configurée et une requête provenant de la boucle locale.
Le Nginx interne remplace `X-Real-IP` ; un accès depuis le Wi-Fi reste refusé,
même si l’origine canonique est `localhost`. Un proxy local qui masque
l’adresse d’origine peut aussi rendre l’aperçu indisponible. Ne pas activer cette option
sur un service exposé. La version GitHub Pages conserve les données fictives.
Les écrans Paramètres et Simulation utilisés ici ne contiennent pas de données
de compte.
Le script `frontend/tool/compress_public_preview.py` (avec Pillow) produit les
versions WebP bureau et mobile ainsi que l’aperçu social à partir des PNG
`gallery-{expenses,income,investments,transfers,monthly,year}[-mobile].png`.

## Guides

- [Installation Docker](INSTALLATION.md)
- [Administration, jeton initial et A2F obligatoire](ADMINISTRATION.md)
- [Test local sur PC et téléphone en Wi-Fi](LOCAL_TEST.md)
- [Authentification, chiffrement et limites](SECURITE.md)
- [Publication et référencement](PUBLICATION.md)
- [Sauvegardes et restauration](DONNEES.md)
- [Interface et parcours d’authentification](DESIGN.md)
- [Traductions](TRADUCTIONS.md)
- [Revue de sécurité du 13 décembre 2026](reviews/2026-12-13-security.md)
