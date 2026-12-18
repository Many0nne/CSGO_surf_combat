# Captures de référence de l'interface

Une image par écran, pour désigner ce qu'on veut changer (« dans `reglages-viseur.png`, le libellé Aperçu… ») sans
avoir à lancer le jeu. Direction artistique et construction de chaque écran : `docs/ui.md`.

- **Prises le 2026-12-18** à la fin de la refonte (#772, étape 8), en playtest Studio, maps Dizzy puis Radoub, 7 bots.
- **Format :** viewport de 1280 x 720 (appareil simulé « Desktop » 1280 x 720 du simulateur d'appareils de Studio),
  `screen_capture` du MCP ramené en PNG de 1280 x 720. Procédure : `docs/ui.md`, section « Captures de référence ».
- **Réglages du compte de test, pas les valeurs par défaut :** visée simplifiée activée avec un viseur ambre sans
  contour, affichage des touches en mode `simple`, échelle du HUD 75 %, molette « vers le haut ». Par défaut, la visée
  simplifiée est coupée (pas de crosshair) et les touches ne sont pas affichées.
- **Compte de test riche** (60 000 $, toutes les armes et tous les skins, AWP et Karambit d'origine équipés) :
  l'Inventaire d'un nouveau joueur est bien plus vide, et le décor du menu y est gris neutre parce que l'AWP équipée
  n'a pas de skin (avec un skin, il prend la teinte de sa rareté).
- **Shop masqué en production** (`SHOP_ENABLED`) : `shop*.png` et `ouverture-*.png` sont pris avec l'attribut Studio
  `DebugShopEnabled` ; les autres écrans sont dans l'état de production (pas d'onglet Shop, pas de récompense du jour).
- `lobby.png` montre les vrais amis Roblox du compte de test (pseudos, avatars).
- La barre en haut à gauche (logo, menu, chat, micro) est celle de Roblox, pas du jeu ; elle n'apparaît pas sur un
  appareil simulé.
- Une capture périmée se refait : procédure dans `docs/ui.md`, section « Captures de référence ».

## Menu principal

| Capture | Écran | Code | Comment y arriver |
|---|---|---|---|
| [lobby.png](lobby.png) | Jouer, page d'arrivée du menu : ton groupe, « Tes stats », personnage, LANCER, amis | `LobbyScreen`, `StatsCard`, `MenuScene` | Au lancement, ou onglet JOUER |
| [menu-message-apparition-impossible.png](menu-message-apparition-impossible.png) | Message ponctuel à la place de la phrase de Jouer (« Impossible de rejoindre la partie, réessaie ») | `MainMenu.showNotice`, `LobbyScreen` | LANCER avec `workspace:SetAttribute("DebugSpawnFail", true)` (contexte `Server`), après 30 s ; il reste 4 s |
| [inventaire.png](inventaire.png) | Inventaire, emplacement Sniper : arme regardée, ÉQUIPÉ, grille des skins et filtres | `InventoryScreen`, `MenuDecor` | Onglet Inventaire |
| [inventaire-couteau.png](inventaire-couteau.png) | Inventaire, emplacement Couteau : modèles possédés, « Pas encore d'autre skin pour ce couteau. » | `InventoryScreen` | Clic sur l'emplacement « 2 Couteau » |
| [shop.png](shop.png) | Shop : caisses en gemmes, caisse en grand, contenu et chances, ouverture de test | `ShopScreen` | `DebugShopEnabled` (mode Edit, avant Play), onglet Shop |
| [shop-skin.png](shop-skin.png) | Shop : skin regardé en grand, chance, remboursement d'un doublon | `ShopScreen` | Clic sur une carte (au MCP : attribut joueur `DebugCrateOpening = "card:1"`) |
| [shop-gemmes.png](shop-gemmes.png) | Packs de gemmes | `CreditPackWindow` | « + » du solde (au MCP : `DebugCrateOpening = "packs"`) |
| [ouverture-defilement.png](ouverture-defilement.png) | Ouverture d'une caisse : bande qui défile | `CrateReel` | OUVERTURE DE TEST (admin, Studio), ~2 s après |
| [ouverture-resultat.png](ouverture-resultat.png) | Résultat d'une ouverture : « Déjà possédé », ÉQUIPER, CONTINUER | `CrateReel` | Fin du défilement (5,9 s) |
| [infos-commandes.png](infos-commandes.png) | Infos > Commandes | `InfosScreen` | Onglet Infos |
| [infos-credits.png](infos-credits.png) | Infos > Crédits | `InfosScreen` | Onglet Infos, catégorie Crédits |
| [infos-a-propos.png](infos-a-propos.png) | Infos > À propos | `InfosScreen` | Onglet Infos, catégorie À propos |
| [apprendre.png](apprendre.png) | Apprendre : démo rejouée du bhop, S'ENTRAÎNER, REJOUER LE TUTORIEL | `LearnScreen`, `DemoPlayer` | Onglet Apprendre |
| [reglages-general.png](reglages-general.png) | Réglages > Général | `SettingsMenu`, `ReadingPage` | Onglet Réglages |
| [reglages-souris.png](reglages-souris.png) | Réglages > Souris | `SettingsMenu` | Onglet Réglages, catégorie Souris |
| [reglages-manette.png](reglages-manette.png) | Réglages > Manette | `SettingsMenu` | Onglet Réglages, catégorie Manette |
| [reglages-mouvement.png](reglages-mouvement.png) | Réglages > Mouvement | `SettingsMenu` | Onglet Réglages, catégorie Mouvement |
| [reglages-son.png](reglages-son.png) | Réglages > Son | `SettingsMenu` | Onglet Réglages, catégorie Son |
| [reglages-touches.png](reglages-touches.png) | Réglages > Touches | `SettingsMenu` | Onglet Réglages, catégorie Touches |
| [reglages-graphismes.png](reglages-graphismes.png) | Réglages > Graphismes | `SettingsMenu` | Onglet Réglages, catégorie Graphismes |
| [reglages-viseur.png](reglages-viseur.png) | Réglages > Viseur, avec l'aperçu du viseur | `SettingsMenu`, `Crosshair.draw` | Onglet Réglages, catégorie Viseur |
| [feedback.png](feedback.png) | Feedback (champ vide, ENVOYER indisponible) | `FeedbackScreen` | Onglet Feedback |

## En partie

| Capture | Écran | Code | Comment y arriver |
|---|---|---|---|
| [transition-deploiement.png](transition-deploiement.png) | Volets os « DÉPLOIEMENT » | `Transition` | Juste après LANCER, ou entre deux manches (au MCP, voir `docs/ui.md`) |
| [arrivee-titre-map.png](arrivee-titre-map.png) | Arrivée sur la map : « Map » et son nom | `RoundHUD` | Début de manche |
| [hud-apparition.png](hud-apparition.png) | HUD sans arme en main : chrono et rang, fil des kills, vitesse, touches, barre d'armes | `RoundHUD`, `KillFeed`, `Speedometer`, `KeyDisplay`, `WeaponBar`, `Crosshair` | Après une réapparition |
| [hud-awp-barre-armes.png](hud-awp-barre-armes.png) | HUD avec l'AWP, barre d'armes affichée | `WeaponBar` | Dans les 2,5 s après avoir pris l'AWP (au MCP : `Humanoid:EquipTool`, contexte `Server`) |
| [hud-awp.png](hud-awp.png) | HUD avec l'AWP au repos (barre d'armes masquée) | `Crosshair` | AWP en main, plus de 2,5 s après |
| [hud-couteau-barre-armes.png](hud-couteau-barre-armes.png) | HUD avec le couteau, barre d'armes affichée | `WeaponBar` | Dans les 2,5 s après avoir pris le couteau |
| [hud-couteau.png](hud-couteau.png) | HUD avec le couteau au repos | `Crosshair` | Couteau en main, plus de 2,5 s après |
| [hud-lunette.png](hud-lunette.png) | Lunette de l'AWP, premier niveau de zoom | `ScopeOverlay`, `Reticle` | Clic droit avec l'AWP |
| [hud-timer-fin-de-manche.png](hud-timer-fin-de-manche.png) | Chrono en rouge sous 30 s | `RoundHUD` | 30 dernières secondes de la manche |
| [classement.png](classement.png) | Classement (Tab), ta ligne en os plein | `RoundHUD` | Tab maintenu |
| [elimination.png](elimination.png) | Réapparition : « Éliminé par », tueur, arme, compte à rebours, image en noir et blanc | `RoundHUD`, `DeathCamera` | Être tué par un autre joueur ou un bot |
| [elimination-chute.png](elimination-chute.png) | Réapparition sans tueur : « Éliminé », « Chute », compte à rebours | `RoundHUD`, `DeathCamera` | Tomber (au MCP : `Humanoid.Health = 0` côté serveur) |
| [menu-en-partie.png](menu-en-partie.png) | Menu en partie : REPRENDRE, RÉGLAGES, MENU PRINCIPAL | `InGameMenu` | Touche P (au MCP : attribut `DebugInGameMenu`) |
| [reglages-en-partie.png](reglages-en-partie.png) | Réglages ouverts depuis le menu en partie (RETOUR, voile, chrono visible) | `SettingsMenu` (présentation `modal`) | Menu en partie, RÉGLAGES |
| [fin-de-round-vote-map.png](fin-de-round-vote-map.png) | Fin de round : vainqueur, ton round, classement, vote de la prochaine map | `RoundHUD`, `MapVotePanel` | Fin du chrono |
| [meilleure-action.png](meilleure-action.png) | Meilleure action de la manche rejouée (bandes « Meilleure action » / « Prochaine map ») | `HighlightPlayer` | Après le vote |
| [perf-overlay-f3.png](perf-overlay-f3.png) | Overlay de performance (outil de debug, cf. `docs/performance.md`) | `debug/PerfOverlay` | F3 |

## Ce qui manque

- **Fin du vote, map retenue** (« Choisie », les autres à 30 %) : moins de 2 s entre la fin du vote et la meilleure
  action, trop court pour un appel MCP (deux essais le 2026-12-18). L'ancienne capture, d'avant la refonte, est retirée.
- **Jouer avec un groupe** (membres du groupe en 3D derrière le personnage) : demande un second joueur, impossible
  dans un playtest Studio à un seul client.
- **Hitmarker et effet de kill** : trop brefs pour une capture.
- **Écran de chargement, récompense du jour, tutoriel jouable, mode entraînement, chat ouvert, prison de Ski2** : non
  capturés.
- **Affichage des touches en mode `full`**, viseur par défaut : il aurait fallu changer les réglages enregistrés du
  compte de test.
- Manette et tactile : jamais essayés (cf. « Reste à faire » de `docs/ui.md`).
