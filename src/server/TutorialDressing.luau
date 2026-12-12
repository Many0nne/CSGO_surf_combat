-- Habillage du tutoriel (#702, étape 2D) : de vraies pièces de map plutôt que des accessoires inventés. Le quai nord de
-- Radoub (façade du hangar en béton préfabriqué, bandeaux d'acier, bornes d'amarrage) est cloné derrière les murets des
-- pistes : le bhop ressemble à ce quai (façade à gauche, bornes à droite, même largeur), la piste du strafe est bordée
-- de la façade des deux côtés. Pièces clonées telles quelles (matière, couleur, collision), seul leur repère change.
-- Rien n'est cloné si Radoub manque (le plan seul reste jouable).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MapSelection = require(ReplicatedStorage.Shared.MapSelection)
local TutorialLayout = require(ReplicatedStorage.Shared.TutorialLayout)

local TutorialDressing = {}

-- Map source et région du quai nord (repère du monde de Radoub) : du bout de la cabine de quai (x = -2035) à la fin du
-- hangar (x = -1530), du dessus du quai (y = 84) au haut de la façade, de la façade (z ≈ 36) au bord de la forme (z ≈ 94)
TutorialDressing.MAP = "Radoub"
local REGION_MIN = Vector3.new(-2035, 80, 20)
local REGION_MAX = Vector3.new(-1530, 140, 100)
local QUAY_TOP = 84
-- Face avant de la façade (z) : collée derrière le muret de gauche
local FACADE_Z = 35.95
-- Côté façade de la région (z sous cette valeur) : seul cloné le long du strafe, sans les bornes du bord du quai
local FACADE_SIDE_Z = 50
-- Dossiers et noms écartés : sols et rampes (le plan a les siens), portique et cabine qui barreraient la piste
local SKIP_FOLDERS = { Floors = true, Ramps = true }
local SKIP_NAMES = { crane = true, clad = true }
-- Longueur du quai cloné (studs), répétée le long des pistes plus longues
local LANE = REGION_MAX.X - REGION_MIN.X

-- Repère d'axes : l'avant de la piste (-Z local) suit +X de Radoub (façade à gauche), ou -X (façade à droite)
local AXES_LEFT = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, -1), Vector3.new(0, 1, 0))
local AXES_RIGHT = CFrame.fromMatrix(Vector3.zero, Vector3.new(0, 0, 1), Vector3.new(0, 1, 0))

export type Copy = {
	frame: CFrame, -- repère appliqué au CFrame (monde) de chaque pièce source
	facadeOnly: boolean,
	stage: TutorialLayout.Stage,
	zMin: number, -- emprise gardée (z du repère de l'étape) : pièces dont le centre en sort écartées
	zMax: number,
}

-- Cette méthode permet de donner le repère qui pose le quai le long d'un bord de piste lorsque l'habillage est calculé :
-- façade contre le muret du côté side (-1 gauche, 1 droite), début du quai à z = zOffset.
local function copyFrame(stage: TutorialLayout.Stage, side: number, width: number, zOffset: number): CFrame
	local x = side * (width / 2 + 2)
	if side < 0 then
		return TutorialLayout.stageFrame(stage)
			* CFrame.new(x, 0, zOffset)
			* AXES_LEFT
			* CFrame.new(-REGION_MIN.X, -QUAY_TOP, -FACADE_Z)
	end
	return TutorialLayout.stageFrame(stage)
		* CFrame.new(x, 0, zOffset)
		* AXES_RIGHT
		* CFrame.new(-REGION_MAX.X, -QUAY_TOP, -FACADE_Z)
end

-- Cette méthode permet de lister les copies du quai lorsque l'habillage est construit ou testé : bhop = le quai entier,
-- façade à gauche ; strafe = la façade des deux côtés, répétée sur toute la longueur.
function TutorialDressing.copies(): { Copy }
	local copies: { Copy } = {}
	local bhop = TutorialLayout.BHOP
	table.insert(copies, {
		frame = copyFrame("bhop", -1, bhop.width, 0),
		facadeOnly = false,
		stage = "bhop",
		zMin = -bhop.length - 20,
		zMax = 20,
	})
	local strafe = TutorialLayout.STRAFE
	for _, side in { -1, 1 } do
		for zOffset = 0, -strafe.length, -LANE do
			table.insert(copies, {
				frame = copyFrame("strafe", side, strafe.width, zOffset),
				facadeOnly = true,
				stage = "strafe",
				zMin = -strafe.length - 20,
				zMax = 20,
			})
		end
	end
	return copies
end

-- Cette méthode permet de savoir si une pièce de Radoub fait partie du quai cloné lorsque l'habillage est construit :
-- centre dans la région, ni sol, ni rampe, ni portique, ni cabine ; facadeOnly ne garde que le côté façade.
function TutorialDressing.isSource(folder: string, name: string, center: Vector3, facadeOnly: boolean): boolean
	if SKIP_FOLDERS[folder] or SKIP_NAMES[name] then
		return false
	end
	if facadeOnly and center.Z > FACADE_SIDE_Z then
		return false
	end
	return center.X >= REGION_MIN.X
		and center.X <= REGION_MAX.X
		and center.Y >= REGION_MIN.Y
		and center.Y <= REGION_MAX.Y
		and center.Z >= REGION_MIN.Z
		and center.Z <= REGION_MAX.Z
end

-- Cette méthode permet de cloner le quai de Radoub dans la zone du tutoriel lorsque le serveur la construit ; rend le
-- nombre de pièces posées (0 si Radoub manque).
function TutorialDressing.build(parent: Instance): number
	local map = MapSelection.find(TutorialDressing.MAP)
	if not map then
		warn("[Tutorial] habillage : map " .. TutorialDressing.MAP .. " introuvable")
		return 0
	end
	local sources: { BasePart } = {}
	for _, item in map:GetDescendants() do
		if item:IsA("BasePart") and item.Parent then
			if TutorialDressing.isSource(item.Parent.Name, item.Name, item.Position, false) then
				table.insert(sources, item)
			end
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Dressing"
	local count = 0
	for _, copy in TutorialDressing.copies() do
		local stageFrame = TutorialLayout.stageFrame(copy.stage)
		for _, source in sources do
			local parentName = (source.Parent :: Instance).Name
			if copy.facadeOnly and not TutorialDressing.isSource(parentName, source.Name, source.Position, true) then
				continue
			end
			local cframe = copy.frame * source.CFrame
			local z = stageFrame:PointToObjectSpace(cframe.Position).Z
			if z < copy.zMin or z > copy.zMax then
				continue
			end
			local clone = source:Clone()
			clone.Anchored = true
			clone.CFrame = cframe
			clone.Parent = folder
			count += 1
		end
	end
	folder.Parent = parent
	return count
end

return TutorialDressing
