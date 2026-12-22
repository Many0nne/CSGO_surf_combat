-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- HUD de partie : classement, mort et réapparition, fin de round, commandes tactiles, entraînement.
return {
	-- Haut de l'écran et classement
	["FREE FOR ALL"] = "FREE FOR ALL",
	["RANG"] = "RANK",
	["FREE FOR ALL · RANG"] = "FREE FOR ALL · RANK",
	["DERNIÈRES {n} SECONDES"] = "LAST {n} SECONDS",
	-- Classement et arrivée sur la map (charte Podium)
	["FREE FOR ALL · 1 JOUEUR"] = "FREE FOR ALL · 1 PLAYER",
	["FREE FOR ALL · {n} JOUEURS"] = "FREE FOR ALL · {n} PLAYERS",
	["FREE FOR ALL · {map} · 1 JOUEUR"] = "FREE FOR ALL · {map} · 1 PLAYER",
	["FREE FOR ALL · {map} · {n} JOUEURS"] = "FREE FOR ALL · {map} · {n} PLAYERS",
	["FREE FOR ALL · {m} MINUTES"] = "FREE FOR ALL · {m} MINUTES",
	["MAINTIENS"] = "HOLD",
	["POUR GARDER LE CLASSEMENT"] = "TO KEEP THE LEADERBOARD",
	-- Cause de la mort
	["PAR {name}"] = "BY {name}",
	["PAR {name} · {weapon}"] = "BY {name} · {weapon}",
	["JOUEUR"] = "PLAYER",
	["CLASSEMENT"] = "LEADERBOARD",
	["(toi)"] = "(you)",
	-- Mort et réapparition
	["ÉLIMINÉ"] = "ELIMINATED",
	["ÉLIMINÉ PAR"] = "ELIMINATED BY",
	["CHUTE"] = "FALL",
	["RÉAPPARITION"] = "RESPAWNING",
	["RÉAPPARITION…"] = "RESPAWNING…",
	["{topic} :"] = "{topic}:",
	-- Mise à prix (#825, BountyRules)
	["{name} EST MIS À PRIX"] = "{name} HAS A BOUNTY",
	["TU ES MIS À PRIX"] = "YOU HAVE A BOUNTY",
	["SÉRIE DE {n} BRISÉE PAR {name}"] = "STREAK OF {n} BROKEN BY {name}",
	["SÉRIE DE {n} BRISÉE"] = "STREAK OF {n} BROKEN",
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
	-- Fin de round et vote, charte Podium (#792)
	["VOTER"] = "VOTE",
	["TON VOTE"] = "YOUR VOTE",
	["{n} vote"] = "{n} vote",
	["{n} votes"] = "{n} votes",
	["{n} VOTE"] = "{n} VOTE",
	["{n} VOTES"] = "{n} VOTES",
	["REPLAY"] = "REPLAY",
	["ROUND"] = "ROUND",
	["{n} KILL"] = "{n} KILL",
	["{n} KILLS"] = "{n} KILLS",
	["{weapon} · {victim}"] = "{weapon} · {victim}",
	["{weapon} · {n} KILLS"] = "{weapon} · {n} KILLS",
	["{victim}"] = "{victim}",
	["MAP"] = "MAP",
	-- Armes et commandes
	["MEILLEURE ACTION"] = "BEST PLAY",
	["TIR"] = "FIRE",
	["SAUT"] = "JUMP",
	["ACCR."] = "CROUCH",
	["VISÉE"] = "AIM",
	["ARME"] = "WEAPON",
	["SCORES"] = "SCORES",
	-- Messages de réapparition
	["IMPOSSIBLE DE REJOINDRE LA PARTIE, RÉESSAIE"] = "CAN'T JOIN THE MATCH, TRY AGAIN",
	["RÉAPPARITION IMPOSSIBLE"] = "CAN'T RESPAWN",
	-- Entraînement
	["S'ENTRAÎNER"] = "TRAIN",
	["QUITTER L'ENTRAÎNEMENT"] = "LEAVE TRAINING",
	["MASQUER LA DÉMO"] = "HIDE DEMO",
	["AFFICHER LA DÉMO"] = "SHOW DEMO",
	-- Ratio kills/morts de la fiche de l'accueil (StatsCard) : trop court pour le scan
	["K/M"] = "K/D",
	-- Niveau de compte sur l'écran de fin de manche (#728)
	["+{n} XP"] = "+{n} XP",
	["NIVEAU {n} ATTEINT"] = "LEVEL {n} REACHED",
	["NIVEAU {n} ATTEINT · CAISSE PREMIUM À OUVRIR AU SHOP"] = "LEVEL {n} REACHED · PREMIUM CRATE TO OPEN IN THE SHOP",
	["NIVEAU {n} ATTEINT · CAISSE BASIQUE À OUVRIR AU SHOP"] = "LEVEL {n} REACHED · BASIC CRATE TO OPEN IN THE SHOP",
	["NIVEAU {n} ATTEINT · {count} CAISSES À OUVRIR AU SHOP"] = "LEVEL {n} REACHED · {count} CRATES TO OPEN IN THE SHOP",
	-- Fragments de caisse sur l'écran de fin de round (#729)
	["FRAGMENTS"] = "FRAGMENTS",
	["+{n} FRAGMENT"] = "+{n} FRAGMENT",
	["+{n} FRAGMENTS"] = "+{n} FRAGMENTS",
	["FRAGMENTS : {n} JOUEURS MINIMUM"] = "FRAGMENTS: {n} PLAYERS MINIMUM",
	["FRAGMENTS : MAXIMUM DU JOUR"] = "FRAGMENTS: DAILY LIMIT REACHED",
	["+{n} CAISSE À OUVRIR AU SHOP"] = "+{n} CRATE TO OPEN IN THE SHOP",
	["+{n} CAISSES À OUVRIR AU SHOP"] = "+{n} CRATES TO OPEN IN THE SHOP",
}
