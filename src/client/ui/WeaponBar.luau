-- WeaponBar (direction « Ligne de mire ») : barre d'armes maison en bas à droite, en miroir du compteur de vitesse.
-- Remplace le Backpack Roblox (désactivé dans init.client) : par arme, silhouette tirée de son viewmodel et numéro en
-- boîte ; l'arme en main a son nom à gauche de sa silhouette (170 px) et sa boîte en os, une arme au repos est plus
-- petite (99 px), sans nom, à 0,6 d'opacité (#772 étape 5, sources/Jeu-Hud.dc.html). Toute la barre s'estompe peu
-- après un changement d'arme et revient au suivant.
-- Deux emplacements (#280) : le sac ne contient que l'arme équipée du SNIPER et du COUTEAU, rangées dans cet ordre
-- (HUDRules.slotOrder). Équipement : touches des emplacements et molette réglables (#100, LocalSettings), toucher d'un
-- emplacement (tactile), L1/R1 (manette). Rien ne change d'arme pendant que l'écran Réglages est ouvert.
-- Règles pures dans HUDRules et PlayerSettings.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local PlayerSettings = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PlayerSettings"))
local PerfMarkers = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PerfMarkers"))
local UIKit = require(script.Parent.UIKit)
local UIKitRules = require(script.Parent.UIKitRules)
local EffectClock = require(script.Parent.Parent.systems.game.EffectClock)
local HUDRules = require(script.Parent.HUDRules)
local InGameMenu = require(script.Parent.InGameMenu)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

-- Ligne d'une arme : 320 x 60, 4 px d'écart ; nom, silhouette et boîte du numéro alignés à droite, 14 px entre eux
local SLOT_SIZE = Vector2.new(320, 60)
local SLOT_STEP = 64
local PART_GAP = 14
local ICON_ACTIVE = Vector2.new(170, 50)
local ICON_ASPECT = ICON_ACTIVE.X / ICON_ACTIVE.Y
local ICON_IDLE = Vector2.new(99, 99 / ICON_ASPECT)
local IDLE_OPACITY = 0.6 -- arme pas en main : silhouette, boîte et numéro
local TEXT_SIZE = 18 -- nom et numéro, Titillium gras
local SHADOW = 2
-- Boîte du numéro : 28 x 28 au moins, élargie pour une touche longue (« F10 ») ; en main os à texte Ground, au repos
-- voile à 0,30 à texte os
local KEY_BOX = 28
local KEY_PAD = 6
local KEY_IDLE_TRANSPARENCY = 0.3
local SCRIM_SIZE = Vector2.new(460, 250)
local SCRIM_SHOWN = 0.15
local MARGIN = Vector2.new(44, 40)

type Slot = {
	tool: Tool,
	frame: Frame,
	icon: Frame,
	silhouette: ViewportFrame,
	nameHolder: Frame,
	name: TextLabel,
	nameShadow: TextLabel,
	key: TextLabel,
}

local WeaponBar = {}

local player = Players.LocalPlayer
local gui: ScreenGui?
local root: Frame
local bar: Frame
local scrim: ImageLabel
local slots: { Slot } = {}
local alive = false
local hudVisible = false -- règle « HUD de jeu visible » (HUDRules), posée par GameStateController
local hudHidden = false -- HUD masqué par le joueur (HUDRules.hudHidden) : barre cachée, armes toujours changeables
local inService = false -- barre en service : HUD de jeu visible, joueur vivant (ou rejeu) et au moins une arme
local faded = false -- barre masquée après le délai sans changement d'arme
local fadeToken = 0
local watchConns: { RBXScriptConnection } = {}
-- Armes montrées par le rejeu d'une partie (#586) à la place du sac : modèles d'outils (ReplicatedStorage.Tools) par
-- nom et arme en main ; nil hors rejeu
local replay: { tools: { [string]: Tool }, equipped: string? }? = nil

-- Cette méthode permet de lister les outils du joueur (sac et main) dans l'ordre des emplacements lorsque la barre se met à jour.
local function collectTools(): { Tool }
	local byName: { [string]: Tool } = {}
	local names = {}
	if replay then
		for name, tool in replay.tools do
			byName[name] = tool
			table.insert(names, name)
		end
	end
	local containers: { Instance? } = {}
	if not replay then
		containers = { player:FindFirstChildOfClass("Backpack"), player.Character }
	end
	for _, container in containers do
		if container then
			for _, child in container:GetChildren() do
				if child:IsA("Tool") and not byName[child.Name] then
					byName[child.Name] = child
					table.insert(names, child.Name)
				end
			end
		end
	end
	local tools = {}
	for _, name in HUDRules.slotOrder(names) do
		table.insert(tools, byName[name])
	end
	return tools
end

-- Cette méthode permet de renvoyer l'outil en main lorsque la barre doit savoir quel emplacement est actif.
local function equippedTool(): Tool?
	if replay then
		return if replay.equipped then replay.tools[replay.equipped] else nil
	end
	local character = player.Character
	return character and character:FindFirstChildOfClass("Tool")
end

-- Cette méthode permet de dessiner la silhouette d'une arme (UIKit.weaponSilhouette) lorsqu'un emplacement est créé.
local function buildSilhouette(tool: Tool, parent: Frame): ViewportFrame
	local viewmodel = tool:GetAttribute("ViewmodelName")
	return UIKit.weaponSilhouette(parent, if type(viewmodel) == "string" then viewmodel else tool.Name, ICON_ASPECT)
end

-- Cette méthode permet d'équiper l'arme d'un emplacement lorsque le joueur la choisit (touche, molette, toucher, manette).
local function equipSlot(index: number?)
	local slot = index and slots[index]
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (slot and humanoid and alive and humanoid.Health > 0) or slot.tool.Parent == character then
		return
	end
	humanoid:EquipTool(slot.tool)
end

-- Cette méthode permet de passer à l'arme voisine lorsque la molette ou L1/R1 est utilisée.
local function cycle(step: number)
	local current = nil
	local tool = equippedTool()
	for i, slot in slots do
		if slot.tool == tool then
			current = i
		end
	end
	equipSlot(HUDRules.cycleSlot(current, #slots, step))
end

-- Cette méthode permet de construire un emplacement (nom, silhouette, boîte du numéro, zone de toucher) lorsque la liste
-- des armes change ; les trois morceaux se suivent de droite à gauche (UIListLayout), le nom ne paraît qu'en main.
local function buildSlot(tool: Tool, index: number): Slot
	-- Pas de CanvasGroup : sa GroupTransparency est ignorée quand Roblox retombe sur le rendu simple (qualité, mémoire)
	local group = UIKit.frame({
		Name = "Slot" .. index,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, (index - 1) * SLOT_STEP),
		Size = UDim2.fromOffset(SLOT_SIZE.X, SLOT_SIZE.Y),
		Parent = bar,
	})
	local content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Parent = group,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, PART_GAP),
		Parent = content,
	})
	local nameHolder = UIKit.frame({
		Name = "Name",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TEXT_SIZE + 6),
		LayoutOrder = 1,
		Parent = content,
	})
	local name, nameShadow = UIKit.shadowedText(nameHolder, {
		Name = "Text",
		Text = HUDRules.weaponName(tool.Name),
		FontFace = F.BodyBold,
		TextSize = TEXT_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, TEXT_SIZE + 6),
		ZIndex = 2,
	}, SHADOW)
	local icon = UIKit.frame({
		Name = "Icon",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(ICON_IDLE.X, ICON_IDLE.Y),
		LayoutOrder = 2,
		Parent = content,
	})
	local key = UIKit.text({
		Name = "Key",
		Text = LocalSettings.keyText(LocalSettings.get().slotKeys[index]),
		FontFace = F.BodyBold,
		TextSize = TEXT_SIZE,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(KEY_BOX, KEY_BOX),
		LayoutOrder = 3,
		Parent = content,
	})
	UIKit.padding(key, 0, KEY_PAD, 0, KEY_PAD)
	local slot: Slot = {
		tool = tool,
		frame = group,
		icon = icon,
		silhouette = buildSilhouette(tool, icon),
		nameHolder = nameHolder,
		name = name,
		nameShadow = nameShadow,
		key = key,
	}
	local touch = UIKit.create("TextButton", {
		Name = "Touch",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = group,
	})
	touch.Activated:Connect(function()
		equipSlot(index)
	end)
	return slot
end

-- Cette méthode permet d'appliquer l'aspect de chaque emplacement (actif, au repos, ou masqué une fois la barre estompée)
-- lorsque l'arme en main change ou que la barre s'estompe ; `animate` fait glisser tailles et transparences.
local function applySlots(animate: boolean)
	local tool = equippedTool()
	for _, slot in slots do
		local active = slot.tool == tool
		local opacity = if faded then 0 elseif active then 1 else IDLE_OPACITY
		local transparency = 1 - opacity
		local iconSize = active and ICON_ACTIVE or ICON_IDLE
		local info = faded and Motion.Exit or Motion.Hover
		local boxTransparency = if active then 0 else KEY_IDLE_TRANSPARENCY
		local goals: { [Instance]: { [string]: any } } = {
			[slot.icon] = { Size = UDim2.fromOffset(iconSize.X, iconSize.Y) },
			[slot.silhouette] = { ImageTransparency = transparency },
			[slot.name] = { TextTransparency = transparency },
			[slot.nameShadow] = { TextTransparency = UIKitRules.withOpacity(0.35, opacity) },
			[slot.key] = {
				TextTransparency = transparency,
				BackgroundTransparency = UIKitRules.withOpacity(boxTransparency, opacity),
			},
		}
		for inst, goal in goals do
			if animate then
				UIKit.tween(inst, info, goal)
			else
				for key, value in goal do
					(inst :: any)[key] = value
				end
			end
		end
		-- Nom de l'arme en main seulement (maquette : pas de nom au repos)
		slot.nameHolder.Visible = active
		slot.silhouette.ImageColor3 = C.Bone
		slot.key.BackgroundColor3 = if active then C.Bone else C.Veil
		slot.key.TextColor3 = if active then C.Ground else C.Bone
	end
end

-- Cette méthode permet de montrer toute la barre puis de la masquer entièrement après un délai sans changement
-- lorsque l'arme ou la liste des armes change.
local function wake(animate: boolean)
	fadeToken += 1
	local token = fadeToken
	faded = false
	applySlots(animate)
	UIKit.tween(scrim, Motion.Hover, { ImageTransparency = SCRIM_SHOWN })
	EffectClock.delay(HUDRules.WEAPON_BAR_FADE_DELAY, function()
		if token ~= fadeToken then
			return
		end
		faded = true
		applySlots(true)
		UIKit.tween(scrim, Motion.Exit, { ImageTransparency = 1 })
	end)
end

-- Cette méthode permet de reconstruire les emplacements si les outils ont changé (autres noms, ou nouvelles instances après
-- une réapparition), puis de rafraîchir l'aspect, lorsqu'un outil entre ou sort du sac ou de la main.
local function refreshNow()
	if not gui then
		return
	end
	local tools = collectTools()
	local rebuilt = #tools ~= #slots
	for i, tool in tools do
		if not slots[i] or slots[i].tool ~= tool then
			rebuilt = true
		end
	end
	if rebuilt then
		for _, slot in slots do
			slot.frame:Destroy()
		end
		slots = {}
		for i, tool in tools do
			slots[i] = buildSlot(tool, i)
		end
		bar.Size = UDim2.fromOffset(SLOT_SIZE.X, math.max(#tools, 1) * SLOT_STEP)
	end
	inService = hudVisible and (alive or replay ~= nil) and #slots > 0
	gui.Enabled = inService and not hudHidden
	wake(not rebuilt)
end

-- Cette méthode permet de rafraîchir la barre sous un repère du MicroProfiler (« barre d'armes ») lorsque les outils
-- changent : la réapparition (#618) en reconstruit les emplacements.
local function refresh()
	PerfMarkers.run("spawn : barre d'armes", refreshNow)
end

-- Cette méthode permet de suivre les entrées et sorties d'outils du sac et du personnage lorsqu'un personnage apparaît.
local function watchCharacter(character: Model)
	for _, conn in watchConns do
		conn:Disconnect()
	end
	watchConns = {}
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	-- Un personnage mort (sac recréé avant la réapparition) ne réactive pas la barre
	alive = humanoid.Health > 0 and character.Parent ~= nil
	local function onChange(child: Instance)
		if child:IsA("Tool") then
			task.defer(refresh)
		end
	end
	for _, container in { character, player:FindFirstChildOfClass("Backpack") } do
		table.insert(watchConns, container.ChildAdded:Connect(onChange))
		table.insert(watchConns, container.ChildRemoved:Connect(onChange))
	end
	table.insert(
		watchConns,
		humanoid.Died:Connect(function()
			alive = false
			refresh()
		end)
	)
	refresh()
end

-- Cette méthode permet de savoir si les entrées doivent changer d'arme lorsqu'une touche ou la molette est utilisée :
-- barre en service (même masquée par la touche du HUD), menu en partie fermé (Réglages compris : on peut y réaffecter
-- une touche) et aucune saisie de texte en cours (chat, #541 : la molette y fait défiler le fil, et n'est pas toujours
-- marquée traitée).
local function acceptsInput(processed: boolean): boolean
	return not processed
		and gui ~= nil
		and inService
		and not InGameMenu.isOpen()
		and UserInputService:GetFocusedTextBox() == nil
end

-- Cette méthode permet de remettre à jour les libellés de touche des emplacements lorsque le joueur les réaffecte.
local function refreshKeyLabels()
	local keys = LocalSettings.get().slotKeys
	for i, slot in slots do
		slot.key.Text = LocalSettings.keyText(keys[i])
	end
	if gui then
		applySlots(false)
	end
end

-- Cette méthode permet de traduire les entrées (touches, manette) en changement d'arme lorsque la barre est affichée.
local function onInputBegan(input: InputObject, processed: boolean)
	if not acceptsInput(processed) then
		return
	end
	local index = input.UserInputType == Enum.UserInputType.Keyboard
		and PlayerSettings.slotForKey(LocalSettings.get().slotKeys, input.KeyCode.Name)
	if index then
		equipSlot(index)
	elseif input.KeyCode == Enum.KeyCode.ButtonR1 then
		cycle(1)
	elseif input.KeyCode == Enum.KeyCode.ButtonL1 then
		cycle(-1)
	end
end

-- Cette méthode permet de changer d'arme à la molette lorsque la barre est affichée, dans le sens réglé par le joueur
-- (par défaut vers le haut = arme précédente), ou pas du tout si la molette est coupée.
local function onInputChanged(input: InputObject, processed: boolean)
	if input.UserInputType ~= Enum.UserInputType.MouseWheel or not acceptsInput(processed) then
		return
	end
	local step = PlayerSettings.wheelStep(LocalSettings.get().wheel, input.Position.Z)
	if step then
		cycle(step)
	end
end

-- Cette méthode permet de passer à l'arme suivante depuis le bouton tactile ARME (#276) lorsque la barre est affichée.
function WeaponBar.cycleNext()
	if acceptsInput(false) then
		cycle(1)
	end
end

-- Cette méthode permet de masquer la barre hors partie lorsque le HUD de jeu change de visibilité ; elle ne se masque pas
-- seule à la fin d'un round, car le serveur détruit le personnage sans déclencher CharacterRemoving.
-- Cette méthode permet au rejeu d'une partie (#586) de montrer les armes du joueur enregistré (noms des outils, arme en
-- main) lorsqu'il en change ; nil rend la barre au sac du joueur (fin du rejeu).
function WeaponBar.setReplay(state: { tools: { string }, equipped: string? }?)
	if state then
		local folder = ReplicatedStorage:FindFirstChild("Tools")
		local tools: { [string]: Tool } = {}
		for _, name in state.tools do
			local tool = folder and folder:FindFirstChild(name)
			if tool and tool:IsA("Tool") then
				tools[name] = tool
			end
		end
		local same = replay ~= nil
		if replay then
			for name in tools do
				same = same and replay.tools[name] ~= nil
			end
			for name in replay.tools do
				same = same and tools[name] ~= nil
			end
		end
		if same and replay and replay.equipped == state.equipped then
			return
		end
		replay = { tools = tools, equipped = state.equipped }
	else
		replay = nil
	end
	if gui then
		refresh()
	end
end

function WeaponBar.setVisible(show: boolean)
	hudVisible = show
	refresh()
end

-- Cette méthode permet de cacher la barre, ou de la rendre, lorsque le joueur masque ou montre le HUD de partie
-- (touche `hudKey`) ; les touches et la molette continuent de changer d'arme.
function WeaponBar.setHidden(isHidden: boolean)
	hudHidden = isHidden
	if gui then
		gui.Enabled = inService and not hudHidden
	end
end

function WeaponBar.init()
	if gui then
		return
	end
	local screenGui = UIKit.create("ScreenGui", {
		Name = "WeaponBar",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		Enabled = false,
		Parent = player:WaitForChild("PlayerGui"),
	})
	gui = screenGui
	root = UIKit.scaledRoot(screenGui, true)
	scrim = UIKit.cornerScrim(root, "BottomRight", SCRIM_SIZE, SCRIM_SHOWN)
	bar = UIKit.frame({
		Name = "Bar",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -MARGIN.X, 1, -MARGIN.Y),
		Size = UDim2.fromOffset(SLOT_SIZE.X, SLOT_STEP),
		Parent = root,
	})

	UserInputService.InputBegan:Connect(onInputBegan)
	UserInputService.InputChanged:Connect(onInputChanged)
	LocalSettings.onChanged(refreshKeyLabels)
	player.CharacterAdded:Connect(watchCharacter)
	-- Le sac est recréé à chaque apparition : suivre le nouveau s'il arrive après le personnage
	player.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") and player.Character then
			watchCharacter(player.Character)
		end
	end)
	player.CharacterRemoving:Connect(function()
		alive = false
		refresh()
	end)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
end

return WeaponBar
