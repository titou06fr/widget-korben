# Politique de sécurité

Korben Veille est un projet personnel et non officiel, maintenu par un lecteur de
[korben.info](https://korben.info) sur son temps libre. Korben n'en assure pas le support :
ne le contactez pas pour un problème de sécurité qui concerne ce widget.

## Versions suivies

Seule la dernière version publiée dans les
[Releases](https://github.com/titou06fr/widget-korben/releases/latest) reçoit des correctifs.
L'app signale elle-même les nouvelles versions : pour être à jour, il suffit de remplacer
l'app dans le dossier Applications.

| Version                   | Correctifs de sécurité |
| ------------------------- | ---------------------- |
| Dernière version publiée  | ✅                     |
| Versions précédentes      | ❌                     |

## Signaler une faille

**N'ouvrez pas d'issue publique pour une faille de sécurité.**

Utilisez le signalement privé de GitHub : onglet
[Security](https://github.com/titou06fr/widget-korben/security), puis
**Report a vulnerability**. Seuls vous et le mainteneur voyez le signalement.

Pour aider à reproduire le problème, indiquez si possible :

- la version de l'app (panneau « À propos ») et celle de macOS ;
- ce qui se passe et ce qui devrait se passer ;
- les étapes pour reproduire, par exemple un flux RSS piégé ou une adresse d'image.

Ce qui se passe ensuite :

- une première réponse arrive dès que possible, sans délai garanti (projet bénévole) ;
- si la faille est confirmée, un correctif est publié dans une nouvelle version, et vous êtes
  remercié dans les notes de version si vous le souhaitez ;
- si elle est écartée, vous en recevez l'explication.

## Ce qui est déjà protégé

L'app et le widget lisent du contenu venu d'Internet et s'en méfient :

- seules les adresses **https** sont acceptées, y compris après une redirection ;
- les téléchargements sont plafonnés (8 Mo pour le flux, 10 Mo par image) et les images
  de plus de 40 mégapixels sont ignorées ;
- le XML est lu sans entités externes (pas de XXE) ;
- la session réseau n'a ni cookies ni cache disque ;
- l'app et le widget restent dans leur bac à sable macOS ;
- aucune dépendance tierce : tout le code est dans ce dépôt.

Un contournement de l'une de ces protections est exactement le genre de signalement attendu.

## Hors du périmètre

- **L'avertissement de macOS au premier lancement.** Les versions publiées sont signées en
  local (ad hoc) et ne sont pas notarisées par Apple : c'est voulu et expliqué dans le
  [README](README.md#installer-sans-compiler). Pour l'éviter, construisez l'app vous-même.
- **Le contenu des articles et le site korben.info.** Ils ne dépendent pas de ce projet.
