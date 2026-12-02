-- Bascule du préréglage de mouvement en jeu (#643), pour un joueur autorisé par le serveur (attribut
-- `MovementPresetSwitchable` : Studio, ou créateur du jeu publié) : l'attribut joueur `MovementPreset` ("Actuel" ou
-- "Source") ou la touche F2 (préréglage suivant) réécrivent MovementConfig sur ce client (MovementPresets.apply), sans
-- redémarrer ni réapparaître. F2 pose l'attribut côté client (non répliqué) : le MCP le pose aussi en contexte Client,
-- sinon une valeur déjà posée côté serveur ne se répliquerait plus après un F2. Un bandeau rappelle le préréglage joué
-- tant que ce n'est pas celui par défaut. Serveur et bots restent sur Actuel ; le seau de distance du joueur autorisé
-- couvre les deux (MovementPresets.playerLimits). Pour les autres joueurs, F2 ne fait rien.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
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

-- Cette méthode permet de savoir si le serveur laisse ce joueur changer de préréglage lorsqu'il le demande.
local function allowed(): boolean
	return player:GetAttribute(MovementPresets.SWITCH_ATTRIBUTE) == true
end

-- Cette méthode permet de jouer le préréglage demandé par l'attribut joueur lorsqu'il change (nil : par défaut) ; un
-- nom inconnu est signalé et ignoré.
local function onAttribute()
	local wanted = player:GetAttribute(MovementPresets.ATTRIBUTE)
	local name = if wanted == nil then MovementPresets.DEFAULT else tostring(wanted)
	-- Limites du serveur : un autre préréglage n'est joué que s'il le couvre (sinon corrections et journal)
	if name ~= MovementPresets.DEFAULT and not allowed() then
		warn("[MovementPreset] ce joueur ne peut pas changer de préréglage : " .. name .. " ignoré")
		return
	end
	if (wanted ~= nil and type(wanted) ~= "string") or not MovementPresets.apply(name) then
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

-- Cette méthode permet de brancher la bascule lorsque le client démarre (sans effet tant que le serveur ne l'autorise pas).
function MovementPresetSwitch.init(localPlayer: Player)
	player = localPlayer
	player:GetAttributeChangedSignal(MovementPresets.ATTRIBUTE):Connect(onAttribute)
	UserInputService.InputBegan:Connect(function(input)
		-- `processed` ignoré : le moteur marque certaines touches F comme traitées sans action liée (docs/performance.md)
		if input.KeyCode ~= TOGGLE_KEY or UserInputService:GetFocusedTextBox() or not allowed() then
			return
		end
		-- Attribut posé côté client (non répliqué) : même chemin que le MCP, l'écouteur ci-dessus applique
		player:SetAttribute(MovementPresets.ATTRIBUTE, MovementPresets.nextName(MovementPresets.active()))
	end)
	onAttribute()
end

return MovementPresetSwitch
