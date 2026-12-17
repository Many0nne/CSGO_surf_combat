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
	-- Fin de round
	["ROUND TERMINÉ"] = "ROUND OVER",
	["ÉGALITÉ"] = "TIE",
	["AUCUN VAINQUEUR"] = "NO WINNER",
	["TU REMPORTES LE ROUND"] = "YOU WIN THE ROUND",
	["REMPORTE LE ROUND"] = "WINS THE ROUND",
	-- Rotation des maps (#594) : bandeau de fin et nom de la map à l'arrivée
	["PROCHAINE MAP"] = "NEXT MAP",
	-- Vote de la map suivante (#721), sur le bandeau de fin
	["VOTE · PROCHAINE MAP"] = "VOTE · NEXT MAP",
	["Map"] = "Map",
	-- Armes et commandes
	["MEILLEURE ACTION"] = "BEST PLAY",
	["TIR"] = "FIRE",
	["SAUT"] = "JUMP",
	["ACCR."] = "CROUCH",
	["VISÉE"] = "AIM",
	["ARME"] = "WEAPON",
	["SCORES"] = "SCORES",
	-- Messages de réapparition
	["Impossible de rejoindre la partie, réessaie"] = "Can't join the match, try again",
	["Réapparition impossible"] = "Can't respawn",
	-- Entraînement
	["S'ENTRAÎNER"] = "TRAIN",
	["QUITTER L'ENTRAÎNEMENT"] = "LEAVE TRAINING",
	["MASQUER LA DÉMO"] = "HIDE DEMO",
	["AFFICHER LA DÉMO"] = "SHOW DEMO",
	-- Ratio kills/morts de la fiche de l'accueil (StatsCard) : trop court pour le scan
	["K/M"] = "K/D",
}
