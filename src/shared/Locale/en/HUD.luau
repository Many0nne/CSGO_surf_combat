-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- HUD de partie : classement, mort et réapparition, fin de round, commandes tactiles, entraînement.
return {
	-- Classement (#772 étape 5 : en-têtes en casse de phrase ; Kills et Morts dans Lobby)
	["Rang"] = "Rank",
	["Joueur"] = "Player",
	["CLASSEMENT"] = "LEADERBOARD",
	["(toi)"] = "(you)",
	-- Mort et réapparition
	["Éliminé"] = "Eliminated",
	["Éliminé par"] = "Eliminated by",
	["Chute"] = "Fall",
	["Réapparition"] = "Respawning",
	["Réapparition…"] = "Respawning…",
	["{topic} :"] = "{topic}:",
	-- Fin de round (#772 étape 6 : titres en capitales, sous-titres en casse de phrase)
	["VICTOIRE"] = "VICTORY",
	["ÉGALITÉ"] = "TIE",
	["AUCUN VAINQUEUR"] = "NO WINNER",
	["Tu remportes le round"] = "You win the round",
	["remporte le round"] = "wins the round",
	["{names}, {n} kills"] = "{names}, {n} kills",
	["{names}, {n} kill"] = "{names}, {n} kill",
	["Ton round"] = "Your round",
	["sur {n}"] = "out of {n}",
	["Gagné"] = "Earned",
	-- Vote de la map suivante (#721) et map du round suivant (#594), sur l'écran de fin
	["Vote pour la prochaine map"] = "Vote for the next map",
	["Prochaine map : {name}"] = "Next map: {name}",
	["Choisie"] = "Chosen",
	["{n} s"] = "{n} s",
	["Map"] = "Map",
	-- Meilleure action (clip de la partie)
	["Meilleure action"] = "Best play",
	["Prochaine map"] = "Next map",
	-- Commandes tactiles (#772 étape 6 : casse de phrase)
	["Tir"] = "Fire",
	["Saut"] = "Jump",
	["Accr."] = "Crouch",
	["Visée"] = "Aim",
	["Arme"] = "Weapon",
	["Menu"] = "Menu",
	["Scores"] = "Scores",
	-- Messages de réapparition
	["Impossible de rejoindre la partie, réessaie"] = "Can't join the match, try again",
	["Réapparition impossible"] = "Can't respawn",
	-- Entraînement
	["S'ENTRAÎNER"] = "TRAIN",
	["QUITTER L'ENTRAÎNEMENT"] = "LEAVE TRAINING",
	["MASQUER LA DÉMO"] = "HIDE DEMO", -- bouton du menu en partie
	["AFFICHER LA DÉMO"] = "SHOW DEMO",
	["Masquer la démo"] = "Hide demo", -- aide sous la démo (#772 étape 6)
	-- Ratio kills/morts de la fiche de l'accueil (StatsCard) : trop court pour le scan
	["K/M"] = "K/D",
}
