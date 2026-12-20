-- WeaponBar, charte « Podium » (maquette G-HUD, docs/ui.md « HUD en partie (charte Podium) ») : barre d'armes maison en
-- bas à droite. Remplace le Backpack Roblox (désactivé dans init.client) : un bloc incliné par arme, dans l'ordre des
-- emplacements (1 en haut). Arme en main : 69 px de haut, encre à 80 %, filet jaune à gauche, touche sur fond jaune,
-- rendu de l'arme avec son skin équipé, nom Oswald 27 ; les autres : 51 px, encre à 55 %, atténuées à 85 %. Toute la
-- barre s'estompe peu après un changement d'arme et revient au suivant ; elle laisse la place à la pastille de la
-- lunette (HUDRules.weaponBarShown).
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
local InventoryRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("InventoryRules"))
local UIKit = require(script.Parent.UIKit)
local EffectClock = require(script.Parent.Parent.systems.game.EffectClock)
local LocalInventory = require(script.Parent.Parent.systems.inventory.LocalInventory)
local HUDRules = require(script.Parent.HUDRules)
local PodiumRules = require(script.Parent.PodiumRules)
local HUDState = require(script.Parent.HUDState)
local InGameMenu = require(script.Parent.InGameMenu)
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts
local Motion = UITheme.Motion

-- Cotes de la maquette (px à 1080p, G-HUD.html) : barre à 42 px du bord droit et du bas, 9 px entre deux armes
local MARGIN = Vector2.new(42, 42)
local SLOT_GAP = 9
local PAD_LEFT = 15
local PAD_RIGHT = 21
local PART_GAP = 18
local BORDER = 6 -- filet jaune de l'arme en main
-- Arme en main / au repos : hauteur, case de la touche, rendu, nom (Oswald 700 27 / 600 22), fond d'encre
local ACTIVE = { height = 69, key = 30, keyCss = 20, icon = Vector2.new(180, 48), nameCss = 27, ink = 0.2 }
local IDLE = { height = 51, key = 27, keyCss = 18, icon = Vector2.new(108, 33), nameCss = 22, ink = 0.45 }
local IDLE_FADE = 0.15 -- arme au repos à 85 %
local KEY_IDLE_TRANSPARENCY = 0.8 -- case de la touche au repos : blanc à 20 %
local NAME_WIDTH = 140 -- place du nom (AWP, KARAMBIT…), aligné à gauche après le rendu

type Slot = {
	tool: Tool,
	frame: Frame,
	fill: Frame,
	border: Frame,
	keyBox: Frame,
	icon: Frame,
	silhouette: ViewportFrame,
	name: TextLabel,
	key: TextLabel,
}

local WeaponBar = {}

local player = Players.LocalPlayer
local gui: ScreenGui?
local root: Frame
local bar: Frame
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

-- Cette méthode permet de retrouver le skin équipé d'un outil (équipement du joueur, LocalInventory) lorsqu'un
-- emplacement est dessiné ; nil : d'origine (rejeu, arme hors équipement).
local function skinOf(tool: Tool): string?
	if replay then
		return nil
	end
	for _, loadout in LocalInventory.equipped() do
		local item = InventoryRules.item(loadout.weapon)
		if item and item.tool == tool.Name then
			return loadout.skin
		end
	end
	return nil
end

-- Cette méthode permet de dessiner le rendu d'une arme (UIKit.weaponSilhouette, textures et skin équipé, canon à gauche
-- comme la maquette, couteau couché) lorsqu'un emplacement est créé.
local function buildSilhouette(tool: Tool, parent: Frame): ViewportFrame
	local viewmodel = tool:GetAttribute("ViewmodelName")
	local name = if type(viewmodel) == "string" then viewmodel else tool.Name
	return UIKit.weaponSilhouette(parent, name, ACTIVE.icon.X / ACTIVE.icon.Y, true, skinOf(tool), true, true)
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

-- Cette méthode permet de construire un emplacement (bloc incliné, filet, case de la touche, rendu, nom, zone de toucher)
-- lorsque la liste des armes change ; tailles et couleurs sont posées par applySlots.
local function buildSlot(tool: Tool, index: number): Slot
	-- Pas de CanvasGroup : sa GroupTransparency est ignorée quand Roblox retombe sur le rendu simple (qualité, mémoire)
	local frame, fill = UIKit.slant({
		Name = "Slot" .. index,
		Color = PC.Ink,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(300, ACTIVE.height),
		Parent = bar,
	})
	local border = UIKit.slant({
		Name = "Border",
		Color = PC.Signal,
		Size = UDim2.fromOffset(BORDER, ACTIVE.height),
		ZIndex = 1,
		Parent = frame,
	})
	local keyBox = UIKit.frame({
		Name = "KeyBox",
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = PC.Signal,
		ZIndex = 2,
		Parent = frame,
	})
	local key = UIKit.podiumText({
		Name = "Key",
		Text = LocalSettings.keyText(LocalSettings.get().slotKeys[index]),
		css = ACTIVE.keyCss,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 3,
		Parent = keyBox,
	})
	local icon = UIKit.frame({
		Name = "Icon",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 0.5),
		ZIndex = 2,
		Parent = frame,
	})
	local name = UIKit.podiumText({
		Name = "Name",
		Text = HUDRules.weaponLabel(tool.Name),
		css = ACTIVE.nameCss,
		kind = "display",
		AnchorPoint = Vector2.new(0, 0.5),
		Size = UDim2.fromOffset(NAME_WIDTH, ACTIVE.height),
		ZIndex = 2,
		Parent = frame,
	})
	local slot: Slot = {
		tool = tool,
		frame = frame,
		fill = fill,
		border = border,
		keyBox = keyBox,
		icon = icon,
		silhouette = buildSilhouette(tool, icon),
		name = name,
		key = key,
	}
	local touch = UIKit.create("TextButton", {
		Name = "Touch",
		Text = "",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 4,
		Parent = frame,
	})
	touch.Activated:Connect(function()
		equipSlot(index)
	end)
	return slot
end

-- Cette méthode permet de donner la largeur d'un nom en px de maquette lorsque son bloc est dimensionné (texte mesuré à
-- l'écran, échelle de la racine retirée).
local function nameWidth(label: TextLabel): number
	local scale = root:GetAttribute("Scale")
	local s = if type(scale) == "number" and scale > 0 then scale else 1
	return math.min(label.TextBounds.X / s, NAME_WIDTH)
end

-- Cette méthode permet d'appliquer l'aspect de chaque emplacement (en main, au repos, ou masqué une fois la barre
-- estompée) et de les empiler lorsque l'arme en main change ou que la barre s'estompe ; `animate` fait glisser les
-- transparences. Rien n'est créé ici.
local function applySlots(animate: boolean)
	local tool = equippedTool()
	local y = 0
	for _, slot in slots do
		local active = slot.tool == tool
		local spec = if active then ACTIVE else IDLE
		local fade = if active then 0 else IDLE_FADE
		-- Tailles et police par UIKit.setHudTextSize : plancher de lisibilité du HUD réduit (#282)
		slot.name.FontFace = if active then PF.Display else PF.DisplaySemi
		UIKit.setHudTextSize(slot.key, (PodiumRules.textSize(spec.keyCss, "display")))
		UIKit.setHudTextSize(slot.name, (PodiumRules.textSize(spec.nameCss, "display")))
		local left = PAD_LEFT + (if active then BORDER else 0)
		local iconX = left + spec.key + PART_GAP
		local nameX = iconX + spec.icon.X + PART_GAP
		slot.keyBox.Size = UDim2.fromOffset(spec.key, spec.key)
		slot.keyBox.Position = UDim2.new(0, left, 0.5, 0)
		slot.icon.Size = UDim2.fromOffset(spec.icon.X, spec.icon.Y)
		slot.icon.Position = UDim2.new(0, iconX, 0.5, 0)
		slot.name.Position = UDim2.new(0, nameX, 0.5, 0)
		slot.name.Size = UDim2.fromOffset(NAME_WIDTH, spec.height)
		slot.frame.Size = UDim2.fromOffset(nameX + nameWidth(slot.name) + PAD_RIGHT, spec.height)
		slot.frame.Position = UDim2.new(1, 0, 0, y)
		y += spec.height + SLOT_GAP
		slot.border.Visible = active
		slot.keyBox.BackgroundColor3 = if active then PC.Signal else PC.Text
		slot.key.TextColor3 = if active then PC.Ink else PC.Text
		slot.name.TextColor3 = if active then PC.Text else PC.SubText
		local info = if faded then Motion.Exit else Motion.Hover
		local goals: { [Instance]: { [string]: any } } = {
			[slot.fill] = { BackgroundTransparency = if faded then 1 else spec.ink + fade * (1 - spec.ink) },
			[slot.keyBox] = {
				BackgroundTransparency = if faded then 1 elseif active then 0 else KEY_IDLE_TRANSPARENCY,
			},
			[slot.key] = { TextTransparency = if faded then 1 else fade },
			[slot.silhouette] = { ImageTransparency = if faded then 1 else fade },
			[slot.name] = { TextTransparency = if faded then 1 else fade },
		}
		local borderFill = slot.border:FindFirstChild("Fill", true)
		if borderFill then
			goals[borderFill] = { BackgroundTransparency = if faded then 1 else 0 }
		end
		for inst, goal in goals do
			if animate then
				UIKit.tween(inst, info, goal)
			else
				for property, value in goal do
					(inst :: any)[property] = value
				end
			end
		end
	end
	bar.Size = UDim2.fromOffset(bar.Size.X.Offset, math.max(y - SLOT_GAP, 0))
end

-- Cette méthode permet de montrer toute la barre puis de la masquer entièrement après un délai sans changement
-- lorsque l'arme ou la liste des armes change.
local function wake(animate: boolean)
	fadeToken += 1
	local token = fadeToken
	faded = false
	applySlots(animate)
	EffectClock.delay(HUDRules.WEAPON_BAR_FADE_DELAY, function()
		if token ~= fadeToken then
			return
		end
		faded = true
		applySlots(true)
	end)
end

-- Cette méthode permet d'afficher ou de cacher la barre lorsque son service, le HUD masqué ou la lunette change
-- (HUDRules.weaponBarShown).
local function applyEnabled()
	if gui then
		gui.Enabled = HUDRules.weaponBarShown(inService, HUDState.get()) and not hudHidden
	end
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
	end
	inService = hudVisible and (alive or replay ~= nil) and #slots > 0
	applyEnabled()
	wake(not rebuilt)
	if rebuilt then
		-- Largeur des noms connue une fois les textes mesurés
		task.defer(function()
			if gui then
				applySlots(false)
			end
		end)
	end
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

-- Cette méthode permet de masquer la barre hors partie lorsque le HUD de jeu change de visibilité ; elle ne se masque pas
-- seule à la fin d'un round, car le serveur détruit le personnage sans déclencher CharacterRemoving.
function WeaponBar.setVisible(show: boolean)
	hudVisible = show
	refresh()
end

-- Cette méthode permet de cacher la barre, ou de la rendre, lorsque le joueur masque ou montre le HUD de partie
-- (touche `hudKey`) ; les touches et la molette continuent de changer d'arme.
function WeaponBar.setHidden(isHidden: boolean)
	hudHidden = isHidden
	applyEnabled()
end

-- Cette méthode permet de construire la barre (racine de bord du HUD à l'échelle 1080p) et de brancher les entrées
-- lorsque le client démarre.
function WeaponBar.init()
	if gui then
		return
	end
	local screenGui = UIKit.create("ScreenGui", {
		Name = "WeaponBar",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = player:WaitForChild("PlayerGui"),
	})
	gui = screenGui
	root = UIKit.scaledRoot(screenGui, true, true)
	bar = UIKit.frame({
		Name = "Bar",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -MARGIN.X, 1, -MARGIN.Y),
		Size = UDim2.fromOffset(600, ACTIVE.height),
		Parent = root,
	})

	UserInputService.InputBegan:Connect(onInputBegan)
	UserInputService.InputChanged:Connect(onInputChanged)
	LocalSettings.onChanged(refreshKeyLabels)
	HUDState.onChanged(applyEnabled)
	-- Skin changé (Inventaire) : les rendus sont refaits au prochain personnage, qui recrée les outils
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
