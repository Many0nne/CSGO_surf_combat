-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- Écran Infos (Commandes, Crédits, À propos ; refonte #772 étape 4), légendes de la démo d'Apprendre et conseils de
-- l'écran de mort : les gabarits `{nom}` reçoivent les touches du joueur.
return {
	-- Onglets
	["Commandes"] = "Controls",
	["Crédits"] = "Credits",
	["À propos"] = "About",

	-- Commandes : touches à nom (casse de la refonte) et actions de la grille
	["Espace"] = "Space",
	["Maj"] = "Shift",
	["Clic gauche"] = "Left click",
	["Clic droit"] = "Right click",
	["Souris {n}"] = "Mouse {n}",
	["Molette"] = "Wheel",
	["Se déplacer"] = "Move",
	["Sauter / bhop"] = "Jump / bhop",
	["S'accroupir"] = "Crouch",
	["Marche lente"] = "Slow walk",
	["Tirer"] = "Fire",
	["Lunette, ou estoc au couteau"] = "Scope, or knife stab",
	["Inspecter l'arme"] = "Inspect weapon",
	["Changer d'arme"] = "Switch weapon",
	["Masquer ou afficher le HUD"] = "Hide or show the HUD",
	["Classement"] = "Scoreboard",
	["Menu en partie"] = "In-game menu",
	["Les touches des armes, la molette, le HUD et l'auto-bhop se changent dans"] = "Weapon keys, the wheel, the HUD and auto-bhop can be changed in",

	-- Crédits
	["Physique inspirée du Source SDK (surf de CS:GO)."] = "Physics inspired by the Source SDK (CS:GO surf).",

	-- À propos (l'adresse du Discord, dans son bloc, ne se traduit pas)
	["Envie de donner ton avis ou de filer un coup de main ? Rejoins le Discord :"] = "Want to share your thoughts or lend a hand? Join the Discord:",

	-- Démo de l'écran Apprendre
	["BHOP"] = "BHOP",
	["Garde {jump} (auto-bhop), puis en l'air {left} en tournant la souris à gauche, {right} à droite, sans {forward}."] = "Hold {jump} (auto-bhop), then in the air hold {left} while turning the mouse left, {right} to the right, without {forward}.",
	["Appuie sur {jump} à chaque atterrissage (démo en auto-bhop), puis en l'air {left} en tournant la souris à gauche, {right} à droite, sans {forward}."] = "Press {jump} on every landing (demo uses auto-bhop), then in the air hold {left} while turning the mouse left, {right} to the right, without {forward}.",

	-- Étape du tutoriel (TutorialClient)
	["AIR STRAFE"] = "AIR STRAFE",
	-- Conseils de l'écran de mort (casse de la refonte, #772 étape 5)
	["Surf"] = "Surf",
	["Bhop"] = "Bhop",
	["Air strafe"] = "Air strafe",
	["maintiens {left} ou {right} contre la rampe, ne touche jamais à {forward}."] = "hold {left} or {right} against the ramp, never touch {forward}.",
	["garde {jump} enfoncé, tu ressautes dès que tu touches le sol. Démo : Apprendre."] = "keep {jump} held and you jump again as soon as you touch the ground. Demo: Learn.",
	["appuie sur {jump} à chaque fois que tu touches le sol. Démo : Apprendre."] = "press {jump} every time you touch the ground. Demo: Learn.",
	["en l'air, tiens {left} en tournant la souris à gauche, {right} à droite. Démo : Apprendre."] = "in the air, hold {left} while turning the mouse left, {right} to the right. Demo: Learn.",
}
