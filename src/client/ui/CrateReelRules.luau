-- Règles pures de l'ouverture d'une caisse de la refonte (#772, étape 7 ; docs/ui/refonte/SPEC.md section 7.1) : bande
-- de 40 cartes dont la 35e est le skin tiré par le serveur, les 39 autres tirées selon les vraies chances de la caisse
-- (ShopCatalog.draw : pas de faux « presque gagné »), arrêt au hasard à ± 0,35 carte du centre, défilement de 5,2 s en
-- Quint Out, cartes recyclées (8 cadres pour 40 cartes). Sans Instance. Testées sous Lune
-- (tests/specs/CrateReelRules.spec.luau).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShopCatalog = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ShopCatalog"))

local CrateReelRules = {}

-- Cotes de la bande (px de maquette, sources/Ouverture.dc.html)
CrateReelRules.CARDS = 40
CrateReelRules.WINNER = 35 -- rang du gagnant (1 à 40 ; index 34 de la maquette)
CrateReelRules.START = 3 -- carte au centre au départ (index 2 de la maquette)
CrateReelRules.CARD_WIDTH = 220
CrateReelRules.STEP = 232 -- pas d'une carte : 220 + 12 d'écart
CrateReelRules.CENTER = 640 -- repère central de la bande
CrateReelRules.STOP_SPREAD = 0.35 -- arrêt à ± 0,35 carte du centre du gagnant
CrateReelRules.SLOTS = 8 -- cadres recyclés (SPEC 7.1 : huit au lieu de quarante)
CrateReelRules.SPIN_TIME = 5.2 -- s de défilement
CrateReelRules.PAUSE_TIME = 0.7 -- s d'arrêt avant le résultat

-- Cette méthode permet de composer la bande d'une ouverture lorsque le serveur a donné le skin : 40 skins, le gagnant
-- au rang WINNER, les autres tirés selon les chances de la caisse (`random` rend un nombre dans [0, 1)).
function CrateReelRules.strip(
	crate: ShopCatalog.Crate,
	items: { any },
	winner: string,
	random: () -> number
): { string }
	local cards = {}
	for index = 1, CrateReelRules.CARDS do
		if index == CrateReelRules.WINNER then
			cards[index] = winner
		else
			local _, skin = ShopCatalog.draw(crate, items, random() * 100)
			cards[index] = skin or winner
		end
	end
	return cards
end

-- Cette méthode permet de tirer la position d'arrêt de la bande (rang de carte, flottant, centré sur le repère) lorsque
-- l'ouverture commence : le gagnant à ± STOP_SPREAD carte (`roll` dans [0, 1)), jamais sur une carte voisine.
function CrateReelRules.stopAt(roll: number): number
	local clamped = math.clamp(roll, 0, 1)
	return CrateReelRules.WINNER + (clamped * 2 - 1) * CrateReelRules.STOP_SPREAD
end

-- Cette méthode permet de donner l'avancée de la bande (0 à 1) au temps `t` du défilement lorsque la bande se pose :
-- Quint Out (proche de cubic-bezier(.1, .72, .12, 1) de la maquette), 1 au-delà de SPIN_TIME.
function CrateReelRules.progress(t: number): number
	local x = math.clamp(t / CrateReelRules.SPIN_TIME, 0, 1)
	return 1 - (1 - x) ^ 5
end

-- Cette méthode permet de donner la carte au centre (rang flottant) au temps `t` lorsque la bande se pose, de START à
-- `stop`.
function CrateReelRules.position(t: number, stop: number): number
	return CrateReelRules.START + (stop - CrateReelRules.START) * CrateReelRules.progress(t)
end

-- Cette méthode permet de donner le bord gauche (px de maquette) de la carte `index` quand la carte `at` est centrée
-- sur le repère lorsque la bande se pose.
function CrateReelRules.cardX(index: number, at: number): number
	return CrateReelRules.CENTER - CrateReelRules.CARD_WIDTH / 2 + (index - at) * CrateReelRules.STEP
end

-- Cette méthode permet de donner le cadre recyclé (1 à SLOTS) qui montre la carte `index` lorsque la bande se pose :
-- huit cartes consécutives ont toujours huit cadres différents.
function CrateReelRules.slotOf(index: number): number
	return (index - 1) % CrateReelRules.SLOTS + 1
end

-- Cette méthode permet de lister les cartes à poser autour de la carte centrée `at` (huit consécutives, de 3 avant à 4
-- après, bornées à la bande) lorsque la bande se pose : la bande de 1280 px n'en montre jamais plus de sept.
function CrateReelRules.visible(at: number): { number }
	local first = math.clamp(math.floor(at) - 3, 1, CrateReelRules.CARDS - CrateReelRules.SLOTS + 1)
	local list = {}
	for index = first, first + CrateReelRules.SLOTS - 1 do
		table.insert(list, index)
	end
	return list
end

-- Cette méthode permet de choisir l'étiquette du résultat lorsque l'ouverture le montre : `new` (« Nouveau skin »),
-- `owned` (« Déjà possédé », suivi du remboursement s'il y en a un) ou `neutral` (achat rejoué au verdict inconnu,
-- #400 : ni l'un ni l'autre). `added` nil : rejoué.
function CrateReelRules.verdict(added: boolean?): "new" | "owned" | "neutral"
	if added == nil then
		return "neutral"
	end
	return if added then "new" else "owned"
end

return CrateReelRules
