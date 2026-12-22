-- Copie client du niveau de compte (#728) : XP totale, XP de la dernière manche et caisses de palier à ouvrir, lues dans
-- les attributs informatifs posés par le serveur (InventoryStore, LevelService), pour la barre du menu, l'écran de fin
-- de manche et le shop. N'ouvre aucun droit : seul le serveur crédite l'XP et ouvre une caisse. Sans attribut (pas
-- encore chargé, sauvegarde coupée) : nil, rien d'affiché.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FragmentRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FragmentRules"))
local LevelRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("LevelRules"))

local LocalLevel = {}

local player = Players.LocalPlayer

-- Cette méthode permet de lire l'XP totale du joueur lorsqu'un écran affiche son niveau ; nil tant qu'elle n'est pas
-- chargée.
function LocalLevel.xp(): number?
	return LevelRules.decode(player:GetAttribute(LevelRules.XP_ATTRIBUTE))
end

-- Cette méthode permet de lire l'XP gagnée dans la dernière manche (posée après son écriture, effacée à l'apparition)
-- lorsque l'écran de fin de manche remplit la jauge ; nil sans gain écrit.
function LocalLevel.roundXp(): number?
	local gain = LevelRules.decode(player:GetAttribute(LevelRules.ROUND_ATTRIBUTE))
	return if gain and gain > 0 then gain else nil
end

-- Cette méthode permet de lire le nombre de caisses de palier d'une gamme à ouvrir lorsque le shop peint son bouton
-- d'ouverture ; 0 tant que rien n'est chargé.
function LocalLevel.crates(kind: LevelRules.CrateKind): number
	return LevelRules.decode(player:GetAttribute(LevelRules.CRATE_ATTRIBUTES[kind])) or 0
end

-- Cette méthode permet de lire les fragments de caisse pas encore convertis (#729) lorsque la fin de round ou le shop les
-- affichent ; nil tant qu'ils ne sont pas chargés.
function LocalLevel.fragments(): number?
	return LevelRules.decode(player:GetAttribute(FragmentRules.ATTRIBUTE))
end

-- Cette méthode permet de lire le bilan en fragments de la dernière manche (attribut brut et valeurs) lorsque l'écran de
-- fin l'anime ; nil sans bilan écrit.
function LocalLevel.roundFragments(): (string?, FragmentRules.Round?)
	local raw = player:GetAttribute(FragmentRules.ROUND_ATTRIBUTE)
	local round = FragmentRules.decodeRound(raw)
	return if round then raw else nil, round
end

-- Cette méthode permet d'appeler `callback` maintenant puis à chaque changement de l'XP, de l'XP de la manche ou des
-- caisses de palier lorsqu'un écran suit le niveau ; renvoie les connexions.
function LocalLevel.observe(callback: () -> ()): { RBXScriptConnection }
	callback()
	local connections = {}
	local names = { LevelRules.XP_ATTRIBUTE, LevelRules.ROUND_ATTRIBUTE }
	for _, kind in LevelRules.KINDS do
		table.insert(names, LevelRules.CRATE_ATTRIBUTES[kind])
	end
	for _, name in names do
		table.insert(connections, player:GetAttributeChangedSignal(name):Connect(callback))
	end
	return connections
end

return LocalLevel
