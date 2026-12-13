# Interface MySold

La navigation et les composants communs suivent la sobriété de MyCopro :
titres hiérarchisés, surfaces délimitées, icônes simples et actions explicites.
Les six palettes MySold sont conservées, y compris le fond noir du thème Sombre.

- Ordinateur : navigation latérale et contenu limité à 1 280 pixels.
- Mobile et tablette : navigation basse ; les pages et les formulaires défilent.
- La navigation principale affiche directement la destination choisie dans le
  menu, sans faire défiler les onglets intermédiaires. Les destinations conservées
  sont superposées uniquement pendant un fondu croisé de 200 ms : la page quittée
  disparaît pendant que la page choisie apparaît. Seule la destination reçoit
  les interactions et le focus ; les sélections rapides remplacent la transition
  en cours. Les pages ne sont pas reconstruites à chaque image. Le fondu est
  désactivé si le système demande de réduire les animations.
  Les quatre pages sont préparées sous l’écran de chargement initial, puis leur
  état et leur position de lecture sont conservés. Les animations et transitions
  Hero sont désactivées dans les pages masquées. Les modifications financières continuent à invalider les
  données affichées, même quand une page reste montée.
- Les quatre en-têtes principaux utilisent les mêmes marges (20 pixels sur les
  côtés, 24 en haut) et le même alignement du titre. Les sélecteurs de date
  n’influencent pas la position verticale du titre, y compris au chargement.
- Les types d’opérations sont des filtres du budget mensuel. Sur mobile, ils
  partagent un menu arrondi au-dessus de la navigation. Les graphiques de
  répartition sont repliables et ouverts par défaut sur mobile comme sur PC.
- Les volets deviennent des fenêtres de 600 pixels maximum sur ordinateur et
  restent des panneaux inférieurs défilants sur mobile.
- Les couleurs des surfaces, bordures, champs et fenêtres viennent du thème.
  Les catégories gardent leur couleur dans les icônes des opérations.

Les montants des opérations occupent une colonne centrée verticalement à droite,
sur mobile et ordinateur. Les quatre types d’opérations ont la même largeur sur
PC et défilent horizontalement sur petit écran. Les sélecteurs de comptes,
catégories et investissements disposent d’une recherche, d’icônes et d’un repère
de sélection, dans une fenêtre sur ordinateur ou un volet sur mobile.

Les titres des pages utilisent une taille commune de 28 pixels sur mobile et
ordinateur, avec le même alignement à gauche et les mêmes espacements.
Les titres des pages secondaires peuvent revenir à la ligne et leur barre
de navigation adapte sa hauteur au texte, y compris avec un texte agrandi.
Dans le budget mensuel, les statistiques mensuelles et la vue annuelle, le sélecteur est à droite du titre ;
le mois est abrégé sur petit écran. Si la largeur ou le texte agrandi ne permet
plus cette disposition, le sélecteur passe dessous, aligné à droite.

La navigation distingue « Stats mensuelles » et « Annuel ». La page présente
quatre résumés, une projection de fin de mois puis « Comparaison ». Un sélecteur
permet de choisir un autre mois (M−1 par défaut) ou la moyenne des mois terminés
depuis janvier, avant le mois analysé et dans la même année. Les mois vides comptent
comme zéro ; aucune moyenne n’est fabriquée en janvier. L’historique nécessaire
est chargé uniquement à la demande, mis en cache et présenté sans masquer le résumé.
Cinq cartes sélectionnent le poste : revenus, dépenses, investissements,
transferts et reste. Les transferts n'entrent pas dans le calcul du reste.
Le graphique affiche le mois choisi et sa référence en pointillés. Les modes
« Cumulé » et « Par jour » partagent les mêmes données en mémoire. Le survol,
l'appui ou le glissement sur la courbe sélectionne un jour ; les flèches du
clavier permettent aussi de le changer. Les montants, l'écart et le nombre
d'opérations de tous types pour ce jour restent dans un encadré sous le graphique,
sans curseur ni infobulle flottante. Le geste vertical continue de faire défiler
la page. Le survol ne reconstruit que le graphique et cet encadré.
Les opérations futures sont exclues des indicateurs courants. La projection
prolonge le rythme des dépenses observées, sans inventer de revenus futurs.

Les comptes et catégories se consultent dans Profil. Les références annuelles,
leur cache serveur et les comparaisons annuelles par compte/catégorie sont
retirés ; aucune capture de solde ni tâche annuelle n'est exécutée.
La page PIN suit le thème de la personne : logo centré dans un cadre noir aux
coins arrondis, titre dessous, texte d’aide puis saisie en six cases.
Les cadres d’information des graphiques en barres et de la répartition des
revenus sont affichés au-dessus de la zone visible du graphique. Ils restent
dans ses limites pendant un glissement, même lorsque les barres défilent
horizontalement, sans être découpés par le défilement ni déborder sur les panneaux voisins.
Le défilement vertical de la page reste possible depuis le graphique.

## Connexion, inscription et récupération

La connexion utilise le thème Sombre par défaut lorsqu’aucun compte n’est
connecté. Le formulaire d’inscription applique immédiatement le thème, la langue
et la devise choisis. Les transitions dans les deux sens conservent un fond
thématisé. Le démarrage HTML, le chargement et le PIN reprennent le thème
mémorisé ; seul le cadre du logo reste noir, avec des coins arrondis, sur tous
ces écrans.

Sur ordinateur, le séparateur entre la présentation et le formulaire couvre
toute la hauteur du cadre. L’icône du contexte (cadenas, préférences, profil…)
se trouve en haut à droite, alignée avec le logo et le nom de l’application.
Sur mobile, le contenu défile et reste utilisable lorsque le clavier apparaît.

L’inscription suit cet ordre :

| Étape | Présentation et actions |
| --- | --- |
| Préférences | Thème, langue et devise avec aperçu immédiat |
| Informations personnelles | Nom, prénom, e-mail et téléphone |
| Mot de passe | Confirmation et carte de critères validés en direct : 12 à 256 caractères, majuscule, minuscule, chiffre, symbole ; bouton œil, copier-coller accepté |
| A2F | Texte court, QR code, clé dans un champ sélectionnable avec icône Copier, puis code et sauvegarde des codes de secours ; actions Activer, Retour et Passer avec avertissement |
| PIN et sécurité | Six cases, demande « Toujours » et délai de cinq minutes par défaut ; avertissement rouge avec « Jamais » ; acceptation légale et création du compte |

Les boutons Retour et Suivant partagent une ligne dans un rapport **1/5–4/5**,
sauf la page A2F à trois actions. Revenir depuis les codes de secours affiche
un avertissement : recommencer change la configuration A2F et les codes.
La case d’acceptation réunit CGU, confidentialité et cookies dans une zone
délimitée au-dessus de la création du compte ; elle est obligatoire. Les liens
légaux ne sont pas répétés en pied des étapes intermédiaires.

Les champs web d’authentification intègrent des éléments HTML natifs pour le
clavier, la sélection et le menu Copier/Coller. Toucher hors du champ retire
le focus. Le PIN et les codes A2F ne demandent pas d’enregistrement de mot de
passe ; seuls les identifiants de connexion/inscription le proposent.
Les brouillons permettent la reprise dans le même onglet après un passage
dans l’authentificateur, sous réserve de validité serveur ; leur contenu sensible
et leurs limites sont détaillés dans le [guide de sécurité](SECURITE.md).

Le parcours **Mot de passe oublié** distingue e-mail, téléphone associé, PIN en
six cases, A2F et nouveau mot de passe. Le champ A2F accepte TOTP ou code de
secours sans changement de mode ; le serveur détermine le type de code.

## Sécurité et administration

**Sécurité et confidentialité** regroupe trois sections cohérentes :
sécurisation du compte (mot de passe, PIN/verrouillage, A2F, e-mail de connexion),
documents légaux, puis données personnelles (export, import, suppression).
Les actions sensibles demandent une confirmation adaptée côté serveur.

L’administrateur se connecte sur la même page, puis termine son changement
de mot de passe initial et son A2F obligatoire avant de voir le panneau.
Les sections Vue d’ensemble, Utilisateurs, Sécurité et Activité utilisent une
barre latérale sur PC et une navigation inférieure sur mobile. Les tableaux et
fiches exposent des métadonnées et compteurs, sans contenu financier ni secrets
existants. Voir le [guide d’administration](ADMINISTRATION.md).

## Mode discret

Le bouton œil de la navigation masque ou réaffiche les montants. Le réglage
« Secouer pour cacher », dans Profil → Paramètres → Préférences avancées → Mode discret, est facultatif
et désactivé par défaut. Il est mémorisé sur cet appareil/navigateur.

L’activation vérifie la disponibilité du capteur et demande l’autorisation quand
le navigateur l’exige. Sur le Web, HTTPS (ou localhost) et un appareil compatible
sont nécessaires. La détection s’arrête lorsque l’option est désactivée ou que
la session est fermée. Une secousse masque uniquement : seul un geste
explicite sur le bouton œil ou le réglage réaffiche les montants.

## Revue des fonctions

Les paramètres conservent « Préférences rapides » en haut (thème, langue,
devise), puis présentent les accès dans cet ordre : Sécurité et confidentialité,
Données personnelles, Préférences avancées, Mettre à jour l’application, À propos.
La double authentification est accessible dans la section de sécurisation
de Sécurité et confidentialité, avec le mot de passe, le PIN et l’e-mail.
Les deux réglages du mode discret sont regroupés dans Préférences avancées.
L’entrée Limites, les alertes budgétaires et les réglages de notifications ont été
retirés ; le suivi budgétaire reste accessible dans les statistiques mensuelles.
Les préférences locales du mode discret et leurs clés de stockage sont
conservées. Les sous-titres reviennent à la ligne et les sélecteurs s’adaptent
à la largeur et au texte agrandi, avec les polices locales communes.

Dans le profil, « Gestion » et « Outils » partagent le même cadre à lignes :
icônes, espacements et séparateurs sont identiques, sans cartes individuelles
pour les comptes, catégories et investissements.

Les polices de secours internes du moteur Web (Noto Sans et Noto Sans Symbols)
sont aussi servies localement, via `fontFallbackBaseUrl`. Cela évite les
tentatives répétées vers Google Fonts sous la CSP stricte, notamment au PIN.
Les chemins doivent être vérifiés lors d’une mise à jour de Flutter.

Les routes Web s’ouvrent sans zoom ni fondu de la page entière. Les graphiques
mettent directement à jour leurs valeurs, sans interpolation de toutes les
courbes/barres/parts à chaque changement d’onglet ou de filtre. Leur peinture
est isolée par `RepaintBoundary`, notamment sous les infobulles déplaçables.
Les gestes et les informations affichées restent disponibles.

La simulation comporte trois onglets de largeur égale couvrant toute la barre,
avec des libellés centrés : Budget, Investissement et Prêt. Seul
un appui sur leur titre change d’onglet ; les gestes horizontaux dans le contenu
ne déclenchent plus de changement de page. Les formulaires gardent leurs valeurs
et chaque onglet affiche une projection initiale, actualisable avec le bouton
« Calculer la simulation ». Un texte indique lorsque les paramètres ont changé.

Les projections Budget et Investissement partagent des courbes avec grille,
légendes, unités monétaires et infobulles contenues dans le graphique. Le budget
utilise les mois et les flux cumulés ; l’investissement utilise les années,
avec capitalisation et versements en fin de chaque période choisie.

Le prêt est à taux fixe nominal avec mensualités constantes. Le capital emprunté
est le montant total du projet moins l’apport. Les frais saisis sont payés au
départ et ne sont pas financés. L’assurance facultative est calculée sur le capital
initial. Le graphique en anneau détaille l’apport, le capital, les intérêts,
l’assurance et les frais. Le coût du crédit exclut l’apport et le capital ;
le total versé comprend le projet et le coût du crédit. Aucun frais implicite
n’est ajouté. Les calculs utilisent leur précision complète et l’affichage
arrondit au centime (hors arrondis contractuels des échéances bancaires).

Les comptes, catégories, investissements, budgets, simulations, exports, PIN,
MFA et mises à jour PWA restent disponibles. Aucun calcul financier n’est modifié.

Les anciens réglages de rappel et d’alertes ne constituent pas une fonction
de notification active. Les entrées de notifications et d’alertes budgétaires
ont été retirées des paramètres.

## Vérifications de l’interface

Depuis `frontend/` :

```sh
flutter test test/workspace_design_test.dart test/privacy_provider_test.dart test/auth_layout_test.dart test/stamp_web_build_test.dart test/operation_controls_test.dart test/mobile_charts_test.dart test/page_headers_test.dart
flutter test test/simulation_projection_test.dart test/simulation_workspace_test.dart
flutter test test/lazy_page_stack_test.dart test/settings_overview_test.dart test/web_typography_test.dart
flutter test test/rendering_cost_test.dart
flutter test test/auth_draft_test.dart test/auth_step_actions_test.dart test/pin_lock_policy_test.dart test/startup_theme_test.dart
flutter test --platform chrome test/auth_navigation_test.dart test/enter_pin_theme_test.dart test/mfa_enrollment_test.dart test/admin_page_test.dart test/native_auth_input_test.dart test/credential_autofill_web_test.dart
node --test test/pwa_updates.test.cjs test/sw.test.cjs test/route_guard.test.cjs tool/privacy_gesture_test.cjs
```

La matrice des composants couvre les six thèmes, trois tailles d’écran et un
texte à 100 % / 200 %, ainsi que le défilement des fenêtres et le mode discret.
Les capteurs physiques doivent aussi être essayés sur les téléphones ciblés :
leur disponibilité dépend du matériel, du navigateur et des permissions.
