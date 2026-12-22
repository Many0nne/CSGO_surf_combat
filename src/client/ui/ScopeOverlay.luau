-- Lunette des armes à scope, charte « Podium » (maquette Q-Lunette, docs/ui.md « HUD en partie (charte Podium) »),
-- dessinée sans image pour rester nette à toutes les résolutions : un cercle transparent de 960 px de diamètre (cotes
-- 1080p, échelle de l'écran) dont le contour noir couvre le reste de l'écran, deux fils en croix. Fils réglés par le
-- joueur (Réglages > LUNETTE, champs `scope*` de PlayerSettings) : couleur, épaisseur, écart au centre (centre creux),
-- point central de sa propre couleur ; par défaut, fils noirs de 3 px d'un bord à l'autre, rien au centre. Redessinés dès
-- que le réglage change, lunette déjà construite comprise ; `ScopeOverlay.mount` trace aussi l'aperçu des Réglages.
-- Seule la lunette reste à l'écran (décision de l'utilisateur, #792) : HUDState.scoped efface le reste du HUD
-- (HUDRules.hudMasked, hitmarkerVisible), la pastille « AWP · LUNETTE ×2 » de la maquette n'existe pas.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerSettings = require(ReplicatedStorage.Shared.PlayerSettings)
local UITheme = require(ReplicatedStorage.Shared.UITheme)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)
local HUDState = require(script.Parent.HUDState)
local Reticle = require(script.Parent.Reticle)
local UIKit = require(script.Parent.UIKit)

-- Cotes de la maquette (px à 1080p, Q-Lunette.html)
local DIAMETER = 960
local MASK_COLOR = UITheme.Colors.Black
-- Le contour part du bord du cercle : 4096 px couvrent aussi les coins d'un écran 8K ultra-large.
local MASK_THICKNESS = 4096
local THREAD_TRANSPARENCY = 0.15 -- fils (et point) à 85 %

local ScopeOverlay = {}

local gui: ScreenGui?

-- Cette méthode permet de retrouver la couleur d'un id de la palette de la lunette lorsque ses fils ou son point sont
-- tracés (noir si l'id est inconnu).
function ScopeOverlay.color(id: string): Color3
	for _, entry in UITheme.ScopePalette do
		if entry.id == id then
			return entry.color
		end
	end
	return MASK_COLOR
end

-- Cette méthode permet de résumer le réglage des fils en une clé lorsque les réglages changent : une clé identique
-- n'oblige pas à redessiner (changement d'un autre réglage).
function ScopeOverlay.styleKey(settings: PlayerSettings.Settings): string
	return table.concat({
		settings.scopeColor,
		tostring(settings.scopeThickness),
		tostring(settings.scopeGap),
		tostring(settings.scopeDot),
		tostring(settings.scopeDotSize),
		settings.scopeDotColor,
	}, "|")
end

-- Cette méthode permet de tracer les fils et le point réglés par le joueur, d'un bord à l'autre de `parent` (cercle de
-- la lunette ou case de l'aperçu), lorsque la lunette est construite ou redessinée ; sans écart, deux fils pleins comme
-- à l'origine (quatre branches arrondies au px pourraient laisser un px de jour ou de trop au centre).
function ScopeOverlay.draw(parent: GuiObject, settings: PlayerSettings.Settings)
	local thickness, gap = settings.scopeThickness, settings.scopeGap
	local spec: Reticle.Spec = {
		length = UDim.new(0.5, -gap),
		thickness = thickness,
		gap = gap,
		color = ScopeOverlay.color(settings.scopeColor),
		transparency = THREAD_TRANSPARENCY,
		dot = settings.scopeDot,
		dotSize = settings.scopeDotSize,
		dotColor = ScopeOverlay.color(settings.scopeDotColor),
	}
	if gap > 0 then
		Reticle.drawArms(parent, spec)
		return
	end
	for _, vertical in { true, false } do
		UIKit.frame({
			Name = if vertical then "ThreadV" else "ThreadH",
			BackgroundColor3 = spec.color,
			BackgroundTransparency = THREAD_TRANSPARENCY,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = if vertical then UDim2.new(0, thickness, 1, 0) else UDim2.new(1, 0, 0, thickness),
			Parent = parent,
		})
	end
	if spec.dot then
		Reticle.drawCenterDot(parent, spec)
	end
end

-- Cette méthode permet de préparer un emplacement de fils qui couvre `parent` lorsqu'il est construit (lunette, aperçu
-- des Réglages) ; la fonction renvoyée le redessine si le réglage a changé depuis le dernier tracé (clé `styleKey`).
function ScopeOverlay.mount(parent: GuiObject): (PlayerSettings.Settings) -> ()
	local holder = UIKit.frame({
		Name = "Threads",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = parent,
	})
	local drawnKey: string?
	return function(settings: PlayerSettings.Settings)
		local key = ScopeOverlay.styleKey(settings)
		if key ~= drawnKey then
			drawnKey = key
			holder:ClearAllChildren()
			ScopeOverlay.draw(holder, settings)
		end
	end
end

-- Cette méthode permet de construire la lunette une seule fois lorsqu'elle est affichée pour la première fois ; ses
-- fils suivent ensuite le réglage du joueur.
local function build(): ScreenGui
	local screenGui = UIKit.create("ScreenGui", {
		Name = "ScopeOverlay",
		Enabled = false,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.None, -- centre exact de l'écran, celui de la caméra
		DisplayOrder = -1, -- sous le HUD et les menus
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local root = UIKit.scaledRoot(screenGui, false, true)
	local lens = UIKit.frame({
		Name = "Lens",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(DIAMETER, DIAMETER),
		BackgroundTransparency = 1,
		Parent = root,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = lens })
	UIKit.stroke(lens, MASK_COLOR, MASK_THICKNESS)
	local redrawLens = ScopeOverlay.mount(lens)
	redrawLens(LocalSettings.get())
	LocalSettings.onChanged(redrawLens)
	return screenGui
end

-- Cette méthode permet d'afficher ou de masquer la lunette lorsque le joueur change de niveau de zoom ; l'état passe par
-- HUDState (crosshair et reste du HUD effacés tant qu'elle est affichée).
function ScopeOverlay.setVisible(visible: boolean)
	HUDState.setScoped(visible)
	if not gui then
		if not visible then
			return
		end
		gui = build()
	end
	(gui :: ScreenGui).Enabled = visible
end

return ScopeOverlay
