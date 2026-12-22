-- Règles pures de l'affichage des missions du jour (#731, docs/ui.md « Missions du jour ») : cotes qui dépendent de
-- l'échelle de la racine Podium (petits écrans), ce que montrent les listes de Tab et de fin de round. Utilisées par
-- MissionsPanel, testées (tests/specs/MissionPanelRules.spec.luau). Cotes en px de la maquette 1080p.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MissionRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("MissionRules"))

local MissionPanelRules = {}

-- Tuile du lobby : 69 px comme une ligne d'ami ; sur un petit écran, assez haute pour le doigt et pour les textes au
-- plancher (TOUCH px réels), sans dépasser TILE_MAX (la liste d'amis garde sa place)
MissionPanelRules.TILE_HEIGHT = 69
MissionPanelRules.TILE_MAX = 114
MissionPanelRules.TOUCH = 40
MissionPanelRules.TILE_GAP = 6
-- Sous cette échelle, l'écran est celui d'un téléphone (plancher des textes de la charte, UITheme.Podium.FloorScale)
MissionPanelRules.SMALL_SCALE = 0.7
-- Sous cette échelle, RÉCUPÉRER et le gain, au plancher des textes, ne tiennent plus côte à côte dans une tuile
MissionPanelRules.STACK_SCALE = 0.47
-- Panneau de Tab : largeur à côté du classement en 16:9, agrandi au plus de BOARD_GROW sur un écran plus long
MissionPanelRules.BOARD_WIDTH = 339
MissionPanelRules.BOARD_GROW = 1.4

-- Cette méthode permet de donner la hauteur d'une tuile du lobby lorsque l'échelle de l'écran change.
function MissionPanelRules.tileHeight(scale: number): number
	if scale <= 0 then
		return MissionPanelRules.TILE_HEIGHT
	end
	return math.clamp(
		math.ceil(MissionPanelRules.TOUCH / scale),
		MissionPanelRules.TILE_HEIGHT,
		MissionPanelRules.TILE_MAX
	)
end

-- Cette méthode permet de savoir si une tuile à récupérer empile nom, RÉCUPÉRER et gain sur trois lignes (téléphone), au
-- lieu du nom au-dessus des deux autres.
function MissionPanelRules.stacksClaim(scale: number): boolean
	return scale > 0 and scale < MissionPanelRules.STACK_SCALE
end

-- Cette méthode permet de donner la hauteur de `count` tuiles rangées par deux lorsque la colonne du lobby se place.
function MissionPanelRules.tilesHeight(count: number, height: number): number
	local rows = math.ceil(count / 2)
	return math.max(rows * (height + MissionPanelRules.TILE_GAP) - MissionPanelRules.TILE_GAP, 0)
end

-- Cette méthode permet de donner l'agrandissement du panneau de Tab lorsqu'un téléphone, plus long que 16:9, laisse de la
-- place à gauche du classement (`free` px) ; 1 sur un grand écran.
function MissionPanelRules.boardGrow(scale: number, free: number): number
	if scale >= MissionPanelRules.SMALL_SCALE then
		return 1
	end
	return math.clamp(free / MissionPanelRules.BOARD_WIDTH, 1, MissionPanelRules.BOARD_GROW)
end

-- Cette méthode permet de choisir les missions montrées à la fin du round : les trois, ou sur un téléphone seulement
-- celles qui se jouent (« Se connecter » n'y apprend rien), en plus grand.
function MissionPanelRules.resultEntries(entries: { MissionRules.Entry }, scale: number): { MissionRules.Entry }
	if scale >= MissionPanelRules.SMALL_SCALE then
		return entries
	end
	local kept = {}
	for _, entry in entries do
		if entry.mission.kind ~= "login" then
			table.insert(kept, entry)
		end
	end
	return kept
end

-- Cette méthode permet de savoir si une récompense attend au menu lorsque Tab ou la fin de round le rappelle.
function MissionPanelRules.anyReady(entries: { MissionRules.Entry }): boolean
	for _, entry in entries do
		if entry.state == "ready" then
			return true
		end
	end
	return false
end

-- Cette méthode permet de savoir si la réponse du serveur à RÉCUPÉRER a versé quelque chose : après minuit UTC, la mission
-- de la veille est refusée mais payée avec les jours passés, et un message d'erreur serait faux.
function MissionPanelRules.gavePayout(answer: { [string]: any }): boolean
	for _, field in { "dollars", "xp", "crates" } do
		if type(answer[field]) == "number" and answer[field] > 0 then
			return true
		end
	end
	return false
end

-- Cette méthode permet d'écrire l'avancée d'une mission dans une liste : « 4 / 10 », ou une coche une fois finie.
function MissionPanelRules.countText(entry: MissionRules.Entry): string
	return if entry.state == "open" then string.format("%d / %d", entry.count, entry.mission.target) else "✓"
end

return MissionPanelRules
