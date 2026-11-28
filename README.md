# Widget Veille Korben

![Les trois tailles du widget : petit, moyen et grand](Apercus/vitrine.png)

Widget macOS natif (WidgetKit) qui affiche les derniers articles de Korben.info à partir de son
flux RSS complet (`https://korben.info/feedfull`), avec l'auteur de chaque article
(Korben ou Vincent Lautier). Le design reprend celui du site :
fond bleu nuit, cartes ardoise, orange Korben, petits titres en capitales.

- **Petit** : l'article à la une.
- **Moyen** : les 3 derniers articles Korben.
- **Grand** : les 5 derniers articles Korben.

Le flux complet contient les articles et les brèves ; le flux `/feed` ne contient que les articles.
Le logo vient de `Resources/korben-logo.svg` ; `Tools/MakeAssets.swift` en tire
`korben-logo.png` et l'icône `AppIcon.icns`.

Quand une fenêtre passe devant, macOS estompe les widgets du bureau ; le logo garde sa forme :

<img src="Apercus/widget-large-estompe.png" alt="Widget grand format estompé" width="344">

Chaque titre ouvre l'article. macOS envoie les clics du widget à l'app hôte : celle-ci
les renvoie aussitôt au navigateur et se referme si elle n'était lancée que pour ça.
Quand macOS estompe les widgets du bureau, le logo passe en version monochrome de même forme
(`korben-logo-mono.png`) pour rester lisible. Le widget se met à jour toutes les 30 minutes (toutes les 15 minutes après une erreur réseau).
L'app « Korben Veille » affiche la même veille avec les résumés et un bouton Rafraîchir.

## Construire et installer

Aucun Xcode n'est nécessaire, les outils en ligne de commande d'Apple suffisent :

```bash
./build.sh --install
```

L'app est installée dans `~/Applications/Korben Veille.app`, signée en local (ad hoc).
Ensuite : clic droit sur le bureau › **Modifier les widgets**, cherchez « Korben ».

## Fichiers

- `Sources/Shared/KorbenAPI.swift` : appel MCP, modèle, couleurs et badge.
- `Sources/Widget/KorbenWidget.swift` : widget (3 tailles).
- `Sources/App/KorbenVeilleApp.swift` : app hôte.
- `Tools/RenderPreviews.swift` : génère les aperçus PNG dans `Apercus/`.
- `Tools/MakeShowcase.swift` : assemble ces aperçus en `Apercus/vitrine.png`.

## Crédits

Projet personnel non officiel, fait par un lecteur de Korben.info. Le logo et l'avatar
(`Resources/korben-logo.svg` et les images qui en sont tirées) appartiennent à Korben.info.
Les articles affichés viennent du flux RSS public du site.
