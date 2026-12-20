-- Touche du HUD : masque ou montre le HUD de partie (vitesse, barre d'armes, kill feed, affichage des touches, timer,
-- rang, série) à chaque appui sur la touche réglée (`hudKey`, H par défaut, Réglages > TOUCHES). L'état est de session
-- (HUDState.hidden, remis à affiché au retour au menu) ; ce qu'il cache et où il s'applique : HUDRules.hudHidden.
-- La touche est ignorée hors partie, menu en partie ouvert (Réglages compris), pendant une saisie de texte (chat) ou si
-- le moteur l'a déjà traitée.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local PlayerSettings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PlayerSettings"))
local HUDRules = require(script.Parent.HUDRules)
local HUDState = require(script.Parent.HUDState)
local InGameMenu = require(script.Parent.InGameMenu)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)

local HudToggle = {}

local connection: RBXScriptConnection?
-- Studio seulement : attribut joueur qui masque (true) ou montre (false) le HUD, cf. docs/ui.md « Touche du HUD »
local DEBUG_ATTRIBUTE = "DebugHudHidden"

-- Cette méthode permet de basculer le masquage du HUD lorsque le joueur appuie sur la touche du HUD en partie.
local function onInputBegan(input: InputObject, processed: boolean)
	if processed or input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	local hudKey = LocalSettings.get().hudKey or PlayerSettings.DEFAULT_HUD_KEY
	if input.KeyCode.Name ~= hudKey then
		return
	end
	local hud = HUDState.get()
	if not HUDRules.hudToggleAllowed(hud) or InGameMenu.isOpen() or UserInputService:GetFocusedTextBox() ~= nil then
		return
	end
	HUDState.setHidden(not hud.hidden)
end

-- Cette méthode permet d'écouter la touche du HUD lorsque le client démarre ; dans Studio, l'attribut joueur
-- `DebugHudHidden` (true / false) masque ou montre le HUD à sa place (la touche ne passe pas par l'input simulé du MCP).
function HudToggle.init()
	if connection then
		return
	end
	connection = UserInputService.InputBegan:Connect(onInputBegan)
	if RunService:IsStudio() then
		local player = Players.LocalPlayer
		player:GetAttributeChangedSignal(DEBUG_ATTRIBUTE):Connect(function()
			local wanted = player:GetAttribute(DEBUG_ATTRIBUTE)
			if type(wanted) == "boolean" and HUDRules.hudToggleAllowed(HUDState.get()) then
				HUDState.setHidden(wanted)
			end
		end)
	end
end

return HudToggle
