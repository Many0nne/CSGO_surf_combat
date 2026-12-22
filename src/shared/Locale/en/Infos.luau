-- Traductions anglaises (#518, cf. Locale) : texte français affiché -> texte anglais.
-- Écran Infos (COMMANDES, CRÉDITS, À PROPOS), légendes de la démo d'Apprendre et conseils de l'écran de mort : les
-- gabarits `{nom}` reçoivent les touches du joueur.
return {
	-- Sections
	["COMMANDES"] = "CONTROLS",
	["À PROPOS"] = "ABOUT",

	-- COMMANDES : une ligne par action
	["SOURIS {n}"] = "MOUSE {n}",
	["Se déplacer"] = "Move",
	["Sauter / bhop (auto-bhop réglable dans Réglages)"] = "Jump / bhop (auto-bhop adjustable in Settings)",
	["S'accroupir"] = "Crouch",
	["Marche lente"] = "Slow walk",
	["Tirer"] = "Fire",
	["Viser avec la lunette / estoc au couteau"] = "Aim down the scope / knife stab",
	["Inspecter l'arme"] = "Inspect weapon",
	["Changer d'arme"] = "Switch weapon",
	["Changer d'arme (réglable dans Réglages)"] = "Switch weapon (adjustable in Settings)",
	["Masquer / afficher le HUD (réglable dans Réglages)"] = "Hide / show the HUD (adjustable in Settings)",
	["Classement"] = "Scoreboard",
	["Menu en partie (réglages, retour au menu)"] = "In-game menu (settings, back to menu)",

	-- CRÉDITS
	["Physique inspirée du Source SDK (surf de CS:GO)."] = "Physics inspired by the Source SDK (CS:GO surf).",
	["MODÈLES 3D"] = "3D MODELS",
	["« Karambit CS:GO » par Davidgnl7, modifié."] = "“Karambit CS:GO” by Davidgnl7, modified.",
	["Licence CC BY 4.0 · sketchfab.com/Davidgnl7"] = "CC BY 4.0 license · sketchfab.com/Davidgnl7",
	["« Butterfly Knife NOX Balisong »"] = "“Butterfly Knife NOX Balisong”",
	["Par Frobin_G, modifié · CC BY 4.0 · sketchfab.com/frobin"] = "By Frobin_G, modified · CC BY 4.0 · sketchfab.com/frobin",

	-- À PROPOS
	["Envie de donner ton avis ou de filer un coup de main ? Rejoins le Discord : discord.gg/ZwWrnVG2ar"] = "Want to share your thoughts or lend a hand? Join the Discord: discord.gg/ZwWrnVG2ar",

	-- Démo de l'écran Apprendre
	["BHOP"] = "BHOP",
	["Garde {jump} (auto-bhop), puis en l'air {left} en tournant la souris à gauche, {right} à droite, sans {forward}."] = "Hold {jump} (auto-bhop), then in the air hold {left} while turning the mouse left, {right} to the right, without {forward}.",
	["Appuie sur {jump} à chaque atterrissage (démo en auto-bhop), puis en l'air {left} en tournant la souris à gauche, {right} à droite, sans {forward}."] = "Press {jump} on every landing (demo uses auto-bhop), then in the air hold {left} while turning the mouse left, {right} to the right, without {forward}.",

	-- Conseils de l'écran de mort
	["AIR STRAFE"] = "AIR STRAFE",
	["maintiens {left} ou {right} contre la rampe, ne touche jamais à {forward}."] = "hold {left} or {right} against the ramp, never touch {forward}.",
	["garde {jump} enfoncé, tu ressautes dès que tu touches le sol. Démo : APPRENDRE."] = "keep {jump} held and you jump again as soon as you touch the ground. Demo: LEARN.",
	["appuie sur {jump} à chaque fois que tu touches le sol. Démo : APPRENDRE."] = "press {jump} every time you touch the ground. Demo: LEARN.",
	["en l'air, tiens {left} en tournant la souris à gauche, {right} à droite. Démo : APPRENDRE."] = "in the air, hold {left} while turning the mouse left, {right} to the right. Demo: LEARN.",

	-- Pages Podium Infos et Apprendre (maquettes I-Infos, J-Apprendre)
	["Tout sur Surf FFA"] = "All about Surf FFA",
	["{n} raccourcis"] = "{n} shortcuts",
	["Physique, modèles 3D"] = "Physics, 3D models",
	["Discord"] = "Discord",
	["PHYSIQUE"] = "PHYSICS",
	["SURF FFA · COMBAT DE SURF"] = "SURF FFA · SURF COMBAT",
	["Chacun pour soi sur des rampes de surf, à l'AWP et au couteau."] = "Every player for themselves on surf ramps, with the AWP and the knife.",
	["Envie de donner ton avis ou de filer un coup de main ? Rejoins le Discord."] = "Want to share your thoughts or lend a hand? Join the Discord.",
	["Le bhop en 3 temps"] = "Bhop in 3 steps",
	["DÉMO"] = "DEMO",
	["EN BOUCLE"] = "LOOPING",
	["GARDE {jump}"] = "HOLD {jump}",
	["L'auto-bhop enchaîne les sauts tout seul. Ne lâche pas."] = "Auto-bhop chains the jumps for you. Don't let go.",
	["APPUIE SUR {jump}"] = "PRESS {jump}",
	["À chaque atterrissage (la démo est en auto-bhop)."] = "On every landing (the demo uses auto-bhop).",
	["EN L'AIR, {left} + SOURIS À GAUCHE"] = "IN THE AIR, {left} + MOUSE LEFT",
	["Tourne la souris en même temps que tu appuies sur {left}."] = "Turn the mouse while you press {left}.",
	["PUIS {right} + SOURIS À DROITE"] = "THEN {right} + MOUSE RIGHT",
	["Alterne les côtés, sans jamais toucher {forward}."] = "Alternate sides, never touching {forward}.",
}
