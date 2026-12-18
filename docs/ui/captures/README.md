# Captures de référence de l'interface

Une image par écran, pour désigner ce qu'on veut changer (« dans `reglages-viseur.png`, le libellé APERÇU… ») sans
avoir à lancer le jeu. Direction artistique et construction de chaque écran : `docs/ui.md`.

- **Prises le 2026-12-16** sur `main` (`7f69857`, après #759), en playtest Studio, maps Dizzy puis Radoub, 7 bots.
  Seules exceptions, plus anciennes et périmées : `elimination.png` et `menu-message-apparition-impossible.png`
  (2026-11-12, d'avant l'harmonisation de #308).
- **Format :** viewport seul, 16:9, 1324 x 745 px (1059 x 596 px d'interface, échelle Windows 125 %).
- **Réglages du compte de test, pas les valeurs par défaut :** visée simplifiée activée avec un viseur ambre sans
  contour, affichage des touches en mode `simple`, échelle du HUD 75 %. Par défaut, la visée simplifiée est coupée
  (pas de crosshair) et les touches ne sont pas affichées.
- Compte de test riche (25 000 $, toutes les armes et beaucoup de skins) : l'écran d'équipement d'un nouveau joueur
  est bien plus vide.
- `lobby.png` montre les vrais amis Roblox du compte de test (pseudos, avatars).
- Le curseur de la souris est visible sur `fin-de-round-vote-map.png`, `fin-de-round-map-choisie.png`,
  `meilleure-action.png` et `transition-deploiement.png` (petite flèche au centre).
- La barre en haut à gauche (logo, menu, chat, micro) est celle de Roblox, pas du jeu.
- Une capture périmée se refait : procédure dans `docs/ui.md`, section « Captures de référence ».

## Menu principal

| Capture | Écran | Code | Comment y arriver |
|---|---|---|---|
| [menu-accueil.png](menu-accueil.png) | Accueil avant #772 (remplacé par l'Inventaire, captures de la refonte à refaire à son étape 8) : onglets, solde ($ et gemmes), écran d'équipement sur l'emplacement SNIPER, fiche de statistiques | `MainMenu`, `InventoryScreen`, `MenuScene` | Au lancement, ou onglet INVENTAIRE |
| [menu-equipement-couteau.png](menu-equipement-couteau.png) | Écran d'équipement sur l'emplacement COUTEAU (avant #772) | `InventoryScreen` | Clic sur l'emplacement « 2 Couteau » |
| [menu-message-apparition-impossible.png](menu-message-apparition-impossible.png) | Message ponctuel sous les onglets (« IMPOSSIBLE DE REJOINDRE LA PARTIE, RÉESSAIE »). **Périmée** (2026-11-12) | `MainMenu.showNotice` | JOUER avec `workspace:SetAttribute("DebugSpawnFail", true)`, après 30 s |
| [infos-commandes.png](infos-commandes.png) | Infos > COMMANDES | `InfosScreen` | Onglet INFOS, catégorie COMMANDES |
| [infos-credits.png](infos-credits.png) | Infos > CRÉDITS | `InfosScreen` | Onglet INFOS, catégorie CRÉDITS |
| [infos-a-propos.png](infos-a-propos.png) | Infos > À PROPOS | `InfosScreen` | Onglet INFOS, catégorie À PROPOS |
| [apprendre.png](apprendre.png) | Apprendre : démo rejouée du bhop, RETOUR / REJOUER LE TUTORIEL / S'ENTRAÎNER | `LearnScreen`, `DemoPlayer` | Onglet APPRENDRE |
| [lobby.png](lobby.png) | Lobby : groupe, liste d'amis, LANCER | `LobbyScreen` | Onglet JOUER |
| [reglages-general.png](reglages-general.png) | Réglages > GÉNÉRAL | `SettingsMenu`, `MenuPage` | Onglet RÉGLAGES |
| [reglages-souris.png](reglages-souris.png) | Réglages > SOURIS | `SettingsMenu` | Onglet RÉGLAGES, catégorie SOURIS |
| [reglages-manette.png](reglages-manette.png) | Réglages > MANETTE | `SettingsMenu` | Onglet RÉGLAGES, catégorie MANETTE |
| [reglages-mouvement.png](reglages-mouvement.png) | Réglages > MOUVEMENT | `SettingsMenu` | Onglet RÉGLAGES, catégorie MOUVEMENT |
| [reglages-son.png](reglages-son.png) | Réglages > SON | `SettingsMenu` | Onglet RÉGLAGES, catégorie SON |
| [reglages-touches.png](reglages-touches.png) | Réglages > TOUCHES | `SettingsMenu` | Onglet RÉGLAGES, catégorie TOUCHES |
| [reglages-graphismes.png](reglages-graphismes.png) | Réglages > GRAPHISMES | `SettingsMenu` | Onglet RÉGLAGES, catégorie GRAPHISMES |
| [reglages-viseur.png](reglages-viseur.png) | Réglages > VISEUR, avec l'aperçu du viseur | `SettingsMenu`, `Crosshair.draw` | Onglet RÉGLAGES, catégorie VISEUR |
| [feedback.png](feedback.png) | Feedback (champ vide) | `FeedbackScreen` | Onglet FEEDBACK |

## En partie

| Capture | Écran | Code | Comment y arriver |
|---|---|---|---|
| [transition-deploiement.png](transition-deploiement.png) | Volets blancs « DÉPLOIEMENT » | `Transition` | Juste après LANCER, ou entre deux manches |
| [arrivee-titre-map.png](arrivee-titre-map.png) | Arrivée sur la map : nom de la map au centre | `RoundHUD` | Début de manche |
| [hud-apparition.png](hud-apparition.png) | HUD sans arme en main : timer et rang, kill feed, compteur de vitesse, touches | `RoundHUD`, `KillFeed`, `Speedometer`, `KeyDisplay`, `Crosshair` | Après une réapparition |
| [hud-awp-barre-armes.png](hud-awp-barre-armes.png) | HUD avec l'AWP, barre d'armes affichée | `WeaponBar` | Dans les 2,5 s après avoir pris l'AWP |
| [hud-awp.png](hud-awp.png) | HUD avec l'AWP au repos (barre d'armes masquée) | `Crosshair` | AWP en main, plus de 2,5 s après |
| [hud-couteau-barre-armes.png](hud-couteau-barre-armes.png) | HUD avec le couteau, barre d'armes affichée | `WeaponBar` | Dans les 2,5 s après avoir pris le couteau |
| [hud-couteau.png](hud-couteau.png) | HUD avec le couteau au repos | `Crosshair` | Couteau en main, plus de 2,5 s après |
| [hud-lunette.png](hud-lunette.png) | Lunette de l'AWP, premier niveau de zoom | `ScopeOverlay`, `Reticle` | Clic droit avec l'AWP |
| [hud-timer-fin-de-manche.png](hud-timer-fin-de-manche.png) | Timer en rouge d'impact sous 30 s | `RoundHUD` | 30 dernières secondes de la manche |
| [classement.png](classement.png) | Classement | `RoundHUD` | Tab maintenu |
| [elimination-chute.png](elimination-chute.png) | Réapparition sans tueur : « ÉLIMINÉ », « CHUTE », compte à rebours, image en noir et blanc | `RoundHUD`, `DeathCamera` | Tomber (au MCP : `Humanoid.Health = 0` côté serveur) |
| [elimination.png](elimination.png) | Réapparition : « ÉLIMINÉ PAR », tueur, arme, marqueur du tueur. **Périmée** (2026-11-12) | `RoundHUD`, `DeathCamera` | Être tué par un autre joueur ou un bot |
| [fin-de-round-vote-map.png](fin-de-round-vote-map.png) | Fin de round : vainqueur, classement, vote de la prochaine map | `RoundHUD`, `MapVotePanel` | Fin du timer |
| [fin-de-round-map-choisie.png](fin-de-round-map-choisie.png) | Fin du vote : map retenue encadrée | `MapVotePanel` | 10 s après la fin du timer |
| [meilleure-action.png](meilleure-action.png) | Meilleure action de la manche rejouée (bandeaux MEILLEURE ACTION / PROCHAINE MAP) | `HighlightPlayer` | Après le vote |
| [menu-en-partie.png](menu-en-partie.png) | Menu en partie | `InGameMenu`, `MenuPage` | Touche P (au MCP : attribut `DebugInGameMenu`) |
| [reglages-en-partie.png](reglages-en-partie.png) | Réglages ouverts depuis le menu en partie | `SettingsMenu` (présentation `modal`) | Menu en partie, RÉGLAGES |
| [perf-overlay-f3.png](perf-overlay-f3.png) | Overlay de performance (outil de debug, cf. `docs/performance.md`) | `debug/PerfOverlay` | F3 |

## Ce qui manque

- **Hitmarker et effet de kill** : non capturés (trop brefs pour une rafale de captures, ~4 images/s ; deux essais le
  2026-12-16).
- **Élimination par un adversaire** à jour, fin de round gagnée par le joueur (bande rouge d'impact).
- **Écran de chargement, récompense du jour, tutoriel jouable, mode entraînement, chat ouvert, prison de Ski2,
  onglet TENUE** : non capturés.
- **Shop et caisses** : masqués depuis #744.
- **Affichage des touches en mode `full`**, viseur par défaut : il aurait fallu changer les réglages enregistrés du
  compte de test.
- Manette et tactile : jamais essayés (cf. « Reste à faire » de `docs/ui.md`).
