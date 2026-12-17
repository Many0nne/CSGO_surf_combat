-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- Tutoriel jouable (#702 : TutorialClient, TutorialHUD, action d'APPRENDRE). Consignes et indices en pictogrammes : il ne
-- reste que des mots courts. Casse de phrase depuis #772 étape 6, sauf l'annonce au centre (« RÉUSSI », nom d'état).
return {
	-- Étapes, compteurs
	["Étape {n}/3 · {name}"] = "Step {n}/3 · {name}",
	["Air strafe"] = "Air strafe",
	["Sauts {n}/{total}"] = "Jumps {n}/{total}",
	["Vitesse {v} / {target}"] = "Speed {v} / {target}",
	["Vitesse {v}"] = "Speed {v}",
	-- Mots sous les pictogrammes
	["Garde enfoncé"] = "Keep held",
	["Suis l'arête"] = "Follow the edge",
	["Lâche"] = "Release",
	["Avance"] = "Move forward",
	["Lâche en l'air"] = "Release in the air",
	-- Réussite, fin et échec
	["RÉUSSI"] = "NICE",
	["TUTORIEL TERMINÉ"] = "TUTORIAL COMPLETE",
	["Tutoriel impossible à charger, réessaie"] = "Could not load the tutorial, try again",
	-- APPRENDRE
	["REJOUER LE TUTORIEL"] = "REPLAY THE TUTORIAL",
}
