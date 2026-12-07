# Widget Veille Korben

> [!IMPORTANT]
> **Projet personnel, non officiel.** Ce widget n'est pas un outil de korben.info : il est fait
> par Thierry, un lecteur, sur son temps libre, et Korben n'en assure ni le développement ni le support.
> Pour un bug, une question ou une idée, ouvrez une
> [issue sur GitHub](https://github.com/titou06fr/widget-korben/issues), et ne contactez pas Korben à ce sujet.
> Pour une faille de sécurité, pas d'issue publique : suivez la [politique de sécurité](SECURITY.md).

![Les quatre tailles du widget : petit, moyen, grand et très grand](Apercus/vitrine.png)

> **Fait par Thierry, lecteur et fan de [korben.info](https://korben.info) depuis plus de 20 ans**
>
> Ça fait plus de 20 ans que je suis [korben.info](https://korben.info), le blog de Korben sur la tech,
> la cybersécurité, l'IA, le libre et la bidouille, et j'en suis toujours complètement fan.
> Je voulais avoir sa veille sous les yeux en permanence, alors j'en ai fait un widget pour mon Mac.
> Si vous ne connaissez pas encore le site, allez y faire un tour : c'est une mine d'or. 👉 [korben.info](https://korben.info)

Widget macOS natif (WidgetKit) qui affiche les derniers articles de Korben.info à partir de son
flux RSS complet (`https://korben.info/feedfull`), avec l'auteur de chaque article
(Korben ou Vincent Lautier). Le design reprend celui du site :
fond bleu nuit, cartes ardoise, orange Korben, petits titres en capitales.

- **Petit** : un article sur fond de son image ; les flèches **‹ ›** font défiler les 10 derniers.
- **Moyen** : les 3 derniers articles, avec leur vignette.
- **Grand** : les 5 derniers articles, avec leur vignette.
- **Très grand** (grands écrans) : les 10 derniers articles, sur deux colonnes.

Chaque article porte une étiquette colorée de sa rubrique (IA, Cybersécurité…), et une pastille
orange **NOUVEAU** s'il est paru depuis moins de 2 heures. Le marque-page à droite le met
dans la liste **À lire plus tard** de l'app. Le bouton **↻**, en haut à droite, recharge le flux
sans ouvrir l'app.
Les images viennent du flux (`<media:content>`) ; le widget les télécharge et les réduit
lui-même, uniquement pour les articles affichés.

Le flux complet contient les articles et les brèves ; le flux `/feed` ne contient que les articles.
Le logo vient de `Resources/korben-logo.svg` ; `Tools/MakeAssets.swift` en tire
`korben-logo.png` et l'icône `AppIcon.icns`.

Quand une fenêtre passe devant, macOS estompe les widgets du bureau ; le logo et les vignettes gardent leur forme :

<img src="Apercus/widget-large-estompe.png" alt="Widget grand format estompé" width="344">

Chaque titre ouvre l'article. macOS envoie les clics du widget à l'app hôte : celle-ci
les renvoie aussitôt au navigateur et se referme si elle n'était lancée que pour ça.
Quand macOS estompe les widgets du bureau, le logo passe en version monochrome de même forme
(`korben-logo-mono.png`) pour rester lisible. Le widget se met à jour toutes les 30 minutes par défaut (réglable ; 15 minutes après une erreur réseau).
L'app « Korben Veille » affiche la même veille avec les résumés et un bouton Rafraîchir.

## Barre des menus

<img src="Apercus/barre-des-menus.png" alt="Le menu de la barre des menus, sous la tête de Korben : derniers articles, Ouvrir, Rafraîchir, ouverture de session, mises à jour et Quitter" width="548">

L'app a aussi une icône dans la barre des menus (la tête de Korben, en noir et blanc) : les 8 derniers articles (★ mot-clé
surveillé, • non lu), **Ouvrir Veille Korben**, **Rafraîchir**, **Ouvrir à l'ouverture de session**,
**Vérifier les mises à jour** et **Quitter**. Quand on ferme sa fenêtre, l'app quitte le Dock mais reste dans la barre des menus :
la veille des mots-clés continue. Avec l'ouverture de session, elle démarre directement ainsi,
sans fenêtre, à chaque démarrage du Mac.

## Mises à jour

Au lancement, puis une fois par jour, l'app demande à GitHub quelle est la dernière version publiée
(une seule requête à `api.github.com`, sans aucune donnée personnelle). Si elle est plus récente,
un bandeau apparaît dans la fenêtre, une ligne **Nouvelle version disponible…** en tête du menu de la
barre des menus, et une notification si elles sont autorisées. Le bouton **Télécharger** ouvre la
page de la version : rien n'est installé automatiquement, il suffit de remplacer l'app dans
Applications. La vérification se coupe dans le menu de la barre des menus (**Vérifier les mises à jour**).

## Trier et filtrer dans l'app

<img src="Apercus/app.png" alt="L'app Korben Veille : onglets, recherche, menus Rubrique, Auteur et Tri, cartes avec image et étiquettes" width="800">

L'app affiche tout le flux (une soixantaine d'articles). Trois menus au-dessus de la liste :

- **Rubrique** : Business, IA, Cybersécurité, Linux & open source, Vie privée, Jeux vidéo,
  Hardware & DIY, Windows… La liste se construit à partir des articles reçus.
- **Auteur** : Korben ou Vincent Lautier.
- **Tri** : les plus récents ou les plus anciens d'abord.

Le nombre d'articles affichés apparaît à droite, avec un bouton **Effacer** pour retirer les filtres.
Les choix sont gardés d'une ouverture à l'autre. Chaque carte montre aussi son image et ses
rubriques en étiquettes colorées.

Le champ **Rechercher** cherche dans les titres et les résumés (sans tenir compte des majuscules
ni des accents) ; il se combine avec les menus.

## Articles lus

Un article ouvert, depuis l'app ou depuis le widget, passe en gris aux deux endroits.
Clic droit sur une carte › **Marquer comme non lu** pour le remettre en avant.

## Mots-clés surveillés

Bouton **Mots-clés** de l'app : ajoutez « Raspberry », « Linux », « IA »… Les articles qui en
parlent (mot entier, dans le titre ou le résumé : « IA » ne trouve pas « social ») sont mis
en avant par une étiquette orange ★ et un liseré dans l'app, un titre orangé dans le widget.
L'onglet **★ Mots-clés** les regroupe.

L'option **Me prévenir par une notification** envoie une notification pour chaque nouvel article
concerné ; un clic dessus ouvre l'article. Le widget ne peut pas envoyer de notification :
c'est l'app qui vérifie le flux toutes les 15 minutes, depuis la barre des menus. Cochez
**Ouvrir à l'ouverture de session** pour que la veille reprenne après un redémarrage ; sinon le
panneau Mots-clés prévient que les alertes s'arrêtent dès que l'app est quittée.

## À lire plus tard

Le marque-page d'une carte (dans l'app) ou d'un article (dans le widget) le met de côté.
L'onglet **À lire plus tard** de l'app les regroupe, même quand ils ont quitté le flux.
Un second clic sur le marque-page retire l'article de la liste.

L'app et le widget sont isolés chacun dans leur bac à sable. Pour partager cette liste, `build.sh`
leur donne accès à un même dossier, `~/Library/Application Support/Korben Veille/`
(exception de bac à sable, possible hors App Store, là où les App Groups demandent un compte
développeur payant). Il contient aussi le dernier flux reçu et les vignettes réduites : les flèches
et les marque-pages du widget ne retéléchargent rien. Chaque fichier est écrit de façon atomique,
et les modifications passent par un verrou commun (`flock`) : si l'app et le widget écrivent au
même instant, aucune modification n'est perdue.

Les rubriques viennent des balises `<category>` du flux RSS. Le flux mélange les rubriques du
site (`cybersecurite/malwares-menaces`) et des mots-clés libres (« GTA 6 ») : seules les rubriques
principales sont gardées. Un article peut en avoir plusieurs et apparaît alors dans chacune.

## Filtrer le widget

Clic droit sur le widget › **Modifier « Veille Korben »** :

- **Rubrique** : toutes, ou l'une des rubriques du site (IA, Cybersécurité, Linux & open source…).
- **Auteur** : tous, ou l'un des auteurs du flux (Korben, Vincent Lautier…).
- **Actualisation** : toutes les 15 minutes, 30 minutes ou toutes les heures.

Le filtre actif remplace le titre de l'en-tête (« IA », « IA · Korben »…). Le flux ne couvre que
les deux derniers jours environ : si aucun article ne correspond, le widget l'indique.
Chaque widget posé sur le bureau garde ses propres réglages : on peut en mettre un par rubrique.

Les listes de rubriques et d'auteurs sont construites à partir du dernier flux reçu (`AppEntity`
et `EntityQuery`) : un nouvel auteur ou une nouvelle rubrique apparaît sans recompiler.

Ces réglages reposent sur les App Intents (`Sources/Widget/VeilleConfiguration.swift`).
macOS ne les propose que si le widget contient le fichier `Metadata.appintents`, produit par
`appintentsmetadataprocessor`, un outil fourni avec Xcode. Si vous mettez à jour depuis une version
sans réglages, supprimez le widget du bureau puis ajoutez-le à nouveau.

## Installer sans compiler

Pour un Mac Apple Silicon (M1 et suivants) sous macOS 14 ou plus récent :

1. Téléchargez `Korben-Veille-1.3.3.zip` dans les
   [Releases](https://github.com/titou06fr/widget-korben/releases/latest) et ouvrez-le.
2. Glissez **Korben Veille** dans le dossier **Applications**.
3. Ouvrez l'app. macOS refuse la première fois, parce qu'elle n'est pas notarisée par Apple.
   Allez dans **Réglages Système › Confidentialité et sécurité**, tout en bas, et cliquez sur
   **Ouvrir quand même**, puis confirmez.
4. Ajoutez le widget : clic droit sur le bureau › **Modifier les widgets**, cherchez « Korben ».

L'app de la Release est signée en local (ad hoc), sans certificat de développeur : c'est la
raison de l'avertissement. Pour l'éviter, construisez l'app vous-même (ci-dessous).

## Construire et installer

```bash
./build.sh --install
```

L'app est installée dans `/Applications/Korben Veille.app`.
Ensuite : clic droit sur le bureau › **Modifier les widgets**, cherchez « Korben ».

Le script n'utilise pas de projet Xcode, seulement `swiftc` et les outils d'Apple :

- **Avec Xcode** (gratuit, il peut être installé sur un disque externe puis choisi avec
  `sudo xcode-select -s /chemin/vers/Xcode.app`) : widget réglable et icône au format moderne.
- **Avec les seuls outils en ligne de commande** (`xcode-select --install`) : le widget
  fonctionne, mais sans réglages.

Signature : si un certificat « Apple Development » est présent (gratuit, Xcode › Réglages ›
Comptes › Gérer les certificats), le script l'utilise ; sinon il signe en local (ad hoc).
La version affichée est fixée par `VERSION` en tête de `build.sh` (`VERSION=1.0 ./build.sh`
la remplace le temps d'un essai, par exemple pour voir l'alerte de mise à jour).
`SIGN=adhoc ./build.sh` force la signature locale, par exemple pour publier l'app : le
certificat contient le nom et l'adresse e-mail de son propriétaire.
Si le certificat est marqué non valide, ajoutez le certificat intermédiaire d'Apple
« Worldwide Developer Relations - G3 » (apple.com/certificateauthority).

Limite connue : dans la galerie des widgets, Korben Veille s'affiche avec l'icône générique,
alors que l'icône est correcte dans le Dock et le Finder. Les apps tierces qui y ont leur icône
sont distribuées par l'App Store ou notarisées (compte développeur payant).

## Sécurité et budget de rafraîchissement

Le flux et les images viennent d'Internet ; l'app et le widget s'en méfient :

- seules les adresses **https** sont acceptées (liens d'articles, images), et une redirection vers
  autre chose que https est refusée ;
- les téléchargements sont plafonnés (8 Mo pour le flux, 10 Mo par image) et les images de plus de
  40 mégapixels ignorées : une réponse anormale ne peut pas saturer la mémoire du widget ;
- le XML est lu sans entités externes (pas de XXE), les entités HTML décodées en une seule passe ;
- session réseau sans cookies ni cache disque ; l'app et le widget restent dans leur bac à sable.

Une faille ou un contournement de ces protections se signale en privé, comme l'explique
[SECURITY.md](SECURITY.md), et non dans une issue publique.

macOS limite le nombre de rechargements quotidiens de chaque widget. Avec l'actualisation
« toutes les 15 minutes », il peut en sauter quelques-uns, surtout avec plusieurs widgets posés.
Pour ménager ce budget, le flux n'est téléchargé qu'une fois pour tous les widgets (cache partagé),
en requête conditionnelle (`If-Modified-Since`) : s'il n'a pas changé, le site répond 304 en quelques octets,
les flèches et marque-pages ne retéléchargent rien, et l'app ne recharge les widgets en arrière-plan
que si le flux a changé.

## Tests

```bash
./test.sh            # hors ligne : flux d'exemple, sécurité, mots-clés, recherche, stockage
./test.sh --reseau   # + vrai flux de korben.info, redirections, limites de taille
```

Les tests lisent `Tests/Fixtures/flux-exemple.xml`, un flux écrit à la main avec des cas
piégés (entité externe, liens non https, entités HTML, images http et https, nouvel auteur).
Le stockage partagé est testé dans un dossier temporaire, avec 200 écritures simultanées.
Sur GitHub, le workflow **Tests** les lance à chaque envoi, puis construit l'app ; il relit aussi
le vrai flux chaque lundi, pour repérer un changement de format du site.

## Fichiers

- `Sources/Shared/KorbenAPI.swift` : lecture du flux RSS (auteur, rubriques, image), vignettes, couleurs et logo.
- `Sources/Shared/Updates.swift` : vérification des nouvelles versions (dernière Release GitHub).
- `Sources/Shared/SharedStore.swift` : dossier commun à l'app et au widget (À lire plus tard, articles lus, mots-clés, cache).
- `Sources/Widget/KorbenWidget.swift` : widget (4 tailles).
- `Sources/Widget/VeilleConfiguration.swift` : réglages du widget et actions de ses boutons (↻, ‹ ›, marque-page).
- `Sources/App/KorbenVeilleApp.swift` : app hôte (liste, recherche, menus, À lire plus tard, mots-clés et notifications).
- `Resources/AppIcon.icon` : icône au format Icon Composer, générée par `Tools/MakeAssets.swift`.
- `Resources/Assets.xcassets` : la même icône en catalogue classique (tirée de `AppIcon.icns`).
- `Tests/RunTests.swift`, `Tests/Fixtures/`, `test.sh` : tests ; `.github/workflows/tests.yml` : CI.
- `Tools/RenderPreviews.swift` : génère les aperçus PNG dans `Apercus/`.
- `Tools/MakeShowcase.swift` : assemble ces aperçus en `Apercus/vitrine.png`.
- `Tools/MakeMenuBarIcon.swift` : génère `Resources/menubar-avatar.png`, l'icône de la barre des menus.

## Crédits

Projet personnel non officiel, fait par Thierry, lecteur et fan de [korben.info](https://korben.info) depuis plus de 20 ans.
Le logo et l'avatar (`Resources/korben-logo.svg` et les images qui en sont tirées) appartiennent à
Korben.info. Les articles affichés viennent du [flux RSS public](https://korben.info/feedfull) du site.
Si Korben le demande, le projet sera retiré.

## Licence

Le code est sous licence [MIT](LICENSE). Le logo et l'avatar de Korben, et les images qui en sont
tirées (icône comprise), en sont exclus : ils appartiennent à Korben.info.
