-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- Menu principal, menu en partie, démo de l'écran Apprendre, transition, feedback et écran de chargement.
return {
	-- Menu principal
	["SURF FFA"] = "SURF FFA",
	["COMBAT DE SURF"] = "SURF COMBAT",

	-- Missions du jour (#731) : lobby, classement de Tab, fin de round
	["MISSIONS DU JOUR"] = "DAILY MISSIONS",
	["Se connecter"] = "Log in",
	["Jouer {n} rounds"] = "Play {n} rounds",
	["Faire {n} kills"] = "Get {n} kills",
	["{n} kills au couteau"] = "{n} knife kills",
	["Finir dans le top 3"] = "Finish in the top 3",
	["{n} kills en l'air"] = "{n} airborne kills",
	["{n} kill à plus de {v} U/S"] = "{n} kill above {v} U/S",
	["{n} headshots à l'AWP"] = "{n} AWP headshots",
	["{n} kills sans mourir"] = "{n} kills without dying",
	["Finir les trois"] = "Finish all three",
	["+1 caisse basique"] = "+1 basic crate",
	["À ouvrir au shop"] = "Open it in the shop",
	["Récupéré ✓"] = "Claimed ✓",
	["À RÉCUPÉRER AU MENU"] = "CLAIM IN THE MENU",
	["CAISSE BASIQUE GAGNÉE, À OUVRIR AU SHOP"] = "BASIC CRATE EARNED, OPEN IT IN THE SHOP",
	["RÉCUPÉRER"] = "CLAIM",
	["NOUVELLES DANS {m} MIN"] = "NEW ONES IN {m} MIN",
	["NOUVELLES DANS {h} H {m}"] = "NEW ONES IN {h} H {m}",
	["DÉJÀ RÉCUPÉRÉE"] = "ALREADY CLAIMED",
	["SOLDE EN CHARGEMENT"] = "BALANCE LOADING",
	["RÉESSAIE PLUS TARD"] = "TRY AGAIN LATER",

	-- Menu en partie
	["REPRENDRE"] = "RESUME",
	["LA PARTIE CONTINUE"] = "THE GAME GOES ON",
	["MENU PRINCIPAL"] = "MAIN MENU",
	["PAUSE"] = "PAUSE",
	["PAUSE · {map}"] = "PAUSE · {map}",
	["LA PARTIE CONTINUE PENDANT LES RÉGLAGES"] = "THE GAME GOES ON WHILE IN SETTINGS",

	-- Transition vers la partie
	["DÉPLOIEMENT"] = "DEPLOYING",

	-- Lecteur de démo (écran Apprendre)
	["MAP {name} ABSENTE"] = "MAP {name} MISSING",
	["DÉCOR INDISPONIBLE"] = "SCENERY UNAVAILABLE",
	["CLIP À ENREGISTRER"] = "CLIP TO BE RECORDED",

	-- Feedback (écran) ; les messages du serveur arrivent sous forme de gabarits français (FeedbackService)
	["SIGNALE UN BUG OU PARTAGE UNE IDÉE"] = "REPORT A BUG OR SHARE AN IDEA",
	["Ton message (10 à 500 caractères)…"] = "Your message (10 to 500 characters)…",
	["Message trop court (min. {n} car.)."] = "Message too short (min. {n} chars).",
	["Envoi…"] = "Sending…",
	["Trop d'envois, réessaie dans quelques secondes."] = "Too many submissions, try again in a few seconds.",
	["Message entre {min} et {max} caractères."] = "Message must be between {min} and {max} characters.",
	["Réessaie dans {n} s."] = "Try again in {n} s.",
	["Système indisponible."] = "System unavailable.",
	["Limite de {n} feedbacks par semaine atteinte."] = "Limit of {n} feedback messages per week reached.",
	["Système indisponible, réessaie plus tard."] = "System unavailable, try again later.",
	["Merci pour ton feedback !"] = "Thanks for your feedback!",
	["Erreur lors de l'envoi."] = "Error while sending.",

	-- Écran de chargement (même traduction que la table locale de first/LoadingRules, qui ne peut pas lire Locale)
	["CHARGEMENT"] = "LOADING",
	["ENTRAÎNEMENT"] = "TRAINING",
	["RETOUR EN PARTIE"] = "BACK TO GAME",
	["REJOINDRE UN AMI"] = "JOINING A FRIEND",
	["ASTUCE"] = "TIP",

	-- Page Podium Feedback (maquette K-Feedback)
	["Signale un bug ou partage une idée"] = "Report a bug or share an idea",
	["MESSAGE"] = "MESSAGE",
	["{min} À {max} CARACTÈRES"] = "{min} TO {max} CHARACTERS",
	["{n} / {max}"] = "{n} / {max}",
	["Ton message…"] = "Your message…",
	["ON LIT TOUT"] = "WE READ EVERYTHING",
	["SUIS LA SUITE SUR LE DISCORD"] = "FOLLOW UP ON THE DISCORD",
	-- Niveau de compte (#728) : niveau court (barre du menu, classement Tab, fin de manche) et titres des paliers
	["NIV. {n}"] = "LVL {n}",
	["RECRUE"] = "RECRUIT",
	["SURFEUR"] = "SURFER",
	["TIREUR"] = "SHOOTER",
	["VÉTÉRAN"] = "VETERAN",
	["ÉLITE"] = "ELITE",
	["AS"] = "ACE",
	["MAÎTRE"] = "MASTER",
	["LÉGENDE"] = "LEGEND",
}
