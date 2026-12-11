-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- Tutoriel jouable (#702 : TutorialClient, TutorialHUD, action d'APPRENDRE). Consignes et indices en pictogrammes : il ne
-- reste que des mots courts.
return {
	-- Étapes, compteurs
	["ÉTAPE {n}/3 · {name}"] = "STEP {n}/3 · {name}",
	["SAUTS {n}/{total}"] = "JUMPS {n}/{total}",
	["VITESSE {v} / {target}"] = "SPEED {v} / {target}",
	["VITESSE {v}"] = "SPEED {v}",
	-- Mots sous les pictogrammes
	["GARDE ENFONCÉ"] = "KEEP HELD",
	["EN L'AIR"] = "IN THE AIR",
	["SUIS L'ARÊTE"] = "FOLLOW THE EDGE",
	["LÂCHE"] = "RELEASE",
	["AVANCE"] = "MOVE FORWARD",
	["LÂCHE EN L'AIR"] = "RELEASE IN THE AIR",
	-- Réussite, fin et échec
	["RÉUSSI"] = "NICE",
	["TUTORIEL TERMINÉ"] = "TUTORIAL COMPLETE",
	["TUTORIEL IMPOSSIBLE À CHARGER, RÉESSAIE"] = "COULD NOT LOAD THE TUTORIAL, TRY AGAIN",
	-- APPRENDRE
	["REJOUER LE TUTORIEL"] = "REPLAY THE TUTORIAL",
}
