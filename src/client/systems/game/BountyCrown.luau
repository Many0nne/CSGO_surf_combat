-- Couronne du joueur mis à prix (#825), en volume : ReplicatedStorage.Props.Crown (assets/rbx/Props/Crown.rbxm, fabriquée
-- par assets/effects/bounty_crown.luau, cf. docs/assets.md). Modèle à la taille 1 (son plus grand diamètre), dessous à
-- l'origine. Seule sa PrimaryPart, invisible et ancrée, se déplace : elle emporte le reste, soudé, qui ne touche à rien.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BountyCrown = {}

BountyCrown.MODEL = "Crown"
-- Pièce invisible qui remplit la couronne : les éclats naissent dans son volume
BountyCrown.VOLUME = "Volume"
-- Pièce ancrée, dessous de la couronne, à laquelle les autres sont soudées
BountyCrown.BASE = "Base"
-- Attente du modèle au plus (s), au démarrage du client
BountyCrown.WAIT = 15

-- Portée des lumières de la couronne, en part de sa largeur (plus longue, elle tache les rampes proches), et borne de
-- Roblox
local LIGHT_RANGE = 1.2
local LIGHT_MAX_RANGE = 60

-- Cette méthode permet de copier la couronne lorsque le client démarre ; peut attendre le modèle, nil s'il manque.
function BountyCrown.create(): Model?
	local props = ReplicatedStorage:WaitForChild("Props", BountyCrown.WAIT)
	local source = props and props:WaitForChild(BountyCrown.MODEL, BountyCrown.WAIT)
	if not (source and source:IsA("Model") and source:FindFirstChild(BountyCrown.BASE)) then
		warn("[BountyCrown] ReplicatedStorage.Props." .. BountyCrown.MODEL .. " introuvable : marqué sans couronne")
		return nil
	end
	local model = source:Clone()
	-- Reposée ici : Rojo la perd quand le .rbxm est réécrit pendant que Studio est connecté
	model.PrimaryPart = model:FindFirstChild(BountyCrown.BASE) :: BasePart
	return model
end

-- Cette méthode permet de mettre une couronne à `width` studs de large, lumières comprises, lorsque sa distance à
-- l'observateur change.
function BountyCrown.fit(model: Model, width: number)
	model:ScaleTo(width)
	local base = model.PrimaryPart
	for _, attachment in if base then base:GetChildren() else {} do
		local light = attachment:FindFirstChildOfClass("PointLight")
		if light then
			light.Range = math.min(width * LIGHT_RANGE, LIGHT_MAX_RANGE)
		end
	end
end

return BountyCrown
