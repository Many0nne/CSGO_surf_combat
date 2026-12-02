-- Bascule du préréglage de mouvement en jeu (#643), Studio seulement : l'attribut joueur `MovementPreset` ("Actuel" ou
-- "Source", posé par le MCP en contexte serveur) ou la touche F2 (préréglage suivant) réécrivent MovementConfig sur ce
-- client (MovementPresets.apply), sans redémarrer ni réapparaître. Un bandeau rappelle le préréglage joué tant que ce
-- n'est pas celui par défaut. Serveur et bots restent sur Actuel ; l'anti-triche accepte les deux (MovementPresets.GUARD).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local MovementPresets = require(ReplicatedStorage.Shared.MovementPresets)
local UITheme = require(ReplicatedStorage.Shared.UITheme)

local TOGGLE_KEY = Enum.KeyCode.F2

local MovementPresetSwitch = {}

local player: Player
local banner: TextLabel?

-- Cette méthode permet d'afficher le préréglage joué en haut à gauche lorsqu'il n'est pas celui par défaut (rien
-- sinon), pour que la comparaison en jeu sache toujours lequel tourne.
local function showBanner(name: string)
	if not banner then
		local gui = Instance.new("ScreenGui")
		gui.Name = "MovementPresetSwitch"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 50
		gui.Parent = player:WaitForChild("PlayerGui")
		local label = Instance.new("TextLabel")
		label.Position = UDim2.fromOffset(16, 16)
		label.Size = UDim2.fromOffset(300, 26)
		label.BackgroundColor3 = UITheme.Colors.Black
		label.BackgroundTransparency = 0.3
		label.FontFace = UITheme.Fonts.Display
		label.TextSize = 16
		label.TextColor3 = UITheme.Colors.Accent
		label.Parent = gui
		banner = label
	end
	local label = banner :: TextLabel
	label.Visible = name ~= MovementPresets.DEFAULT
	label.Text = string.format("MOUVEMENT %s · F2", string.upper(name))
end

-- Cette méthode permet de jouer le préréglage demandé par l'attribut joueur lorsqu'il change (nil : par défaut) ; un
-- nom inconnu est signalé et ignoré.
local function onAttribute()
	local wanted = player:GetAttribute(MovementPresets.ATTRIBUTE)
	local name = if type(wanted) == "string" then wanted else MovementPresets.DEFAULT
	if not MovementPresets.apply(name) then
		warn(
			string.format(
				"[MovementPreset] préréglage inconnu : %s (attendus : %s)",
				name,
				table.concat(MovementPresets.NAMES, ", ")
			)
		)
		return
	end
	print("[MovementPreset] " .. name)
	showBanner(name)
end

-- Cette méthode permet de brancher la bascule lorsque le client démarre ; ne fait rien hors Studio.
function MovementPresetSwitch.init(localPlayer: Player)
	if not RunService:IsStudio() then
		return
	end
	player = localPlayer
	player:GetAttributeChangedSignal(MovementPresets.ATTRIBUTE):Connect(onAttribute)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or input.KeyCode ~= TOGGLE_KEY then
			return
		end
		-- Attribut posé côté client (non répliqué) : même chemin que le MCP, l'écouteur ci-dessus applique
		player:SetAttribute(MovementPresets.ATTRIBUTE, MovementPresets.nextName(MovementPresets.active()))
	end)
	onAttribute()
end

return MovementPresetSwitch
