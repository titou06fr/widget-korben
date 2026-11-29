# Korben Veille — guide pour Claude

Widget macOS natif (WidgetKit) et app hôte « Korben Veille » qui lisent le flux RSS de korben.info.
Projet personnel non officiel, maintenu à long terme (accord de Korben). Dépôt public :
https://github.com/titou06fr/widget-korben. Tout est en français : code commenté, README, notes de version, commits.

Le README décrit les fonctions et la liste des fichiers ; ce guide ne garde que ce qui n'y est pas.

## Construire et tester

- `./build.sh` compile sans projet Xcode (`swiftc`). `./build.sh --install` installe dans /Applications.
- `./test.sh` (74 tests hors ligne) ; `./test.sh --reseau` (82, avec le vrai flux et GitHub).
- Xcode est sur un SSD externe (`/Volumes/APPS/Xcode-beta.app`, choisi par xcode-select). S'il est
  débranché, la compilation échoue sur les macros SwiftUI (« StateMacro not found ») : demander de le brancher.
- CI : `.github/workflows/tests.yml` (macos-15) à chaque push sur main ; vérifier qu'elle est verte après un push
  (`gh run list --limit 1`).

## Règles du code

- Zéro dépendance tierce.
- Garder intactes les protections : https seulement (y compris redirections), téléchargements plafonnés
  (`KorbenAPI.download`, `LimitedDownload`), images limitées en taille et en pixels, XML sans entités externes,
  session sans cookies, bac à sable. Le widget dispose d'environ 30 Mo de mémoire.
- User-Agent honnête : `KorbenVeille/<version> (macOS; lecteur RSS)`.
- Accès concurrents : verrous `NSLock` pour les caches et formateurs partagés, `flock` pour le dossier commun.

## Publier une version

1. Monter `VERSION` dans `build.sh`, mettre à jour le nom du zip dans le README.
2. `./test.sh`, puis `SIGN=adhoc ./build.sh` : les builds publics sont toujours signés ad hoc
   (le certificat de développeur contient des données personnelles).
3. Zip de l'app (`ditto -c -k --keepParent`), nommé `Korben-Veille-X.Y.Z.zip`, scanné avant envoi
   (voir CLAUDE.local.md).
4. Tag `vX.Y.Z`, `gh release create` avec des notes au même format que les précédentes
   (nouveautés, installation, limite connue, licence). L'app détecte les nouvelles versions via
   `releases/latest` : ne jamais marquer une version de test comme « latest ».
5. Réinstaller ensuite le build local (`./build.sh --install`).

## Façon de travailler

- Commit et push seulement quand l'utilisateur le demande (« pousse », « publie »).
- Ne jamais envoyer de message au nom de l'utilisateur (Korben, GitHub…) : proposer des brouillons.
- Pour les articles ou logiciels de Korben, utiliser le connecteur MCP korben, donner les liens de lecture
  et dater les articles anciens.
