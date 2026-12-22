-- Annonces de mise à prix (#825), charte Podium : pastille d'encre inclinée à filet jaune sous le chrono, la série de
-- kills et la bande de fin de manche. « X EST MIS À PRIX » (pastille jaune si c'est le joueur : il ne voit pas sa propre
-- couronne), « SÉRIE DE N BRISÉE PAR Y » (texte jaune si c'est lui qui l'a abattu). Une à la fois, dans l'ordre du
-- serveur (BountyBannerRules) ; en partie seulement, effacée en lunette, menu ouvert et HUD masqué
-- (HUDRules.bountyBannerVisible), où elle attend. Aucun contrôle quand la file est vide.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BountyRules = require(Shared:WaitForChild("BountyRules"))
local Locale = require(Shared:WaitForChild("Locale"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local PodiumRules = require(script.Parent.PodiumRules)
local UITheme = require(Shared:WaitForChild("UITheme"))
local BountyBannerRules = require(script.Parent.BountyBannerRules)
local HUDRules = require(script.Parent.HUDRules)
local HUDState = require(script.Parent.HUDState)
local UIKit = require(script.Parent.UIKit)

local PC = UITheme.Podium.Colors
local Motion = UITheme.Motion

-- px à 1080p : sous la série de kills (jusqu'à 187) suivie de la bande des dernières secondes (jusqu'à 241)
local TOP = 252
local HEIGHT = 54
local PAD = 30
local BORDER = 4
local CSS = 32
local INK = 0.22 -- encre à 78 %, comme le chrono
local DROP = 14 -- px parcourus à l'arrivée
local CHECK_INTERVAL = 0.05

local BountyBanner = {}

local gui: ScreenGui
local pill: Frame
local fill: Frame
local border: Frame
local label: TextLabel
local queue = BountyBannerRules.new()
local current: BountyBannerRules.Item? = nil
local running = false
local started = false

-- Cette méthode permet de construire la pastille, cachée, lorsque le client démarre ; elle se cale sur son texte.
local function build()
	gui = UIKit.create("ScreenGui", {
		Name = "BountyBanner",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local root = UIKit.scaledRoot(gui, true, true)
	pill, fill = UIKit.slant({
		Name = "Pill",
		Color = PC.Ink,
		Transparency = INK,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, TOP),
		Size = UDim2.fromOffset(2 * PAD, HEIGHT),
		Parent = root,
	})
	-- Filet bas : le bas du parallélogramme est décalé à gauche de la moitié de son décalage
	local bottomShift = PodiumRules.skewShift(HEIGHT) / 2 - PodiumRules.skewShift(BORDER) / 2
	local _, borderFill = UIKit.slant({
		Name = "Border",
		Color = PC.Signal,
		Position = UDim2.new(0, -bottomShift, 1, -BORDER),
		Size = UDim2.new(1, 0, 0, BORDER),
		Parent = pill,
	})
	border = borderFill
	label = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = CSS,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEIGHT),
		ZIndex = 2,
		Parent = pill,
	})
	label:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		local units = pill.AbsoluteSize.Y / HEIGHT
		if units > 0 then
			pill.Size = UDim2.fromOffset(label.AbsoluteSize.X / units + 2 * PAD, HEIGHT)
		end
	end)
end

-- Cette méthode permet d'écrire une annonce et de la faire descendre en fondu lorsque son tour arrive.
local function show(message: any)
	local me = Players.LocalPlayer.UserId
	local text, args = BountyRules.describe(message, me)
	if not text then
		return
	end
	-- Nom en capitales, comme la phrase et l'écran de mort (HUDRules.deathCause)
	if args and args.name then
		args.name = string.upper(args.name)
	end
	local onMe = message.kind == "marked" and message.id == me
	local byMe = message.kind == "broken" and message.killerId == me
	Locale.apply(label, text, args)
	label.TextColor3 = if onMe then PC.Ink elseif byMe then PC.Signal else PC.Text
	fill.BackgroundColor3 = if onMe then PC.Signal else PC.Ink
	pill.Position = UDim2.new(0.5, 0, 0, TOP - DROP)
	fill.BackgroundTransparency, border.BackgroundTransparency, label.TextTransparency = 1, 1, 1
	gui.Enabled = true
	UIKit.tween(pill, Motion.Enter, { Position = UDim2.new(0.5, 0, 0, TOP) })
	UIKit.tween(fill, Motion.Enter, { BackgroundTransparency = if onMe then 0 else INK })
	UIKit.tween(border, Motion.Enter, { BackgroundTransparency = 0 })
	UIKit.tween(label, Motion.Enter, { TextTransparency = 0 })
end

-- Cette méthode permet d'effacer l'annonce en fondu lorsque son temps est passé, sauf si une autre a pris la place.
local function hide()
	for _, frame in { fill, border } do
		UIKit.tween(frame, Motion.Exit, { BackgroundTransparency = 1 })
	end
	UIKit.tween(label, Motion.Exit, { TextTransparency = 1 })
	task.delay(Motion.Exit.Time, function()
		if current == nil then
			gui.Enabled = false
		end
	end)
end

-- Cette méthode permet d'appliquer la file lorsqu'un contrôle passe ou que l'état du HUD change : nouvelle annonce
-- montrée, annonce finie ou masquée retirée.
local function refresh(dt: number)
	local visible = HUDRules.bountyBannerVisible(HUDState.get())
	local item = BountyBannerRules.step(queue, os.clock(), dt, visible)
	if item == current then
		return
	end
	current = item
	if item then
		show(item.message)
	elseif visible then
		hide()
	else
		-- Lunette, menu ou HUD masqué : effacée d'un coup, comme le reste du HUD
		gui.Enabled = false
	end
end

-- Cette méthode permet de faire défiler la file lorsqu'une annonce y entre ; s'arrête d'elle-même une fois vide.
local function run()
	if running then
		return
	end
	running = true
	task.spawn(function()
		local last = os.clock()
		while not BountyBannerRules.isEmpty(queue) do
			local now = os.clock()
			refresh(now - last)
			last = now
			task.wait(CHECK_INTERVAL)
		end
		running = false
		refresh(0)
	end)
end

-- Cette méthode permet de brancher les annonces du serveur lorsque le client démarre ; la file est oubliée hors partie
-- (menu, fin de manche). `inTutorial` vrai : le joueur n'est pas dans la manche, rien ne s'annonce (#702).
function BountyBanner.init(inTutorial: () -> boolean)
	if started then
		return
	end
	started = true
	build()
	HUDState.onChanged(function(hud)
		if not HUDRules.killFeedVisible(hud.gameState) then
			queue = BountyBannerRules.new()
		end
		refresh(0)
	end)
	NetworkProtocol.getRemote(NetworkProtocol.Names.BOUNTY).OnClientEvent:Connect(function(message: any)
		if HUDRules.killFeedVisible(HUDState.get().gameState) and not inTutorial() then
			BountyBannerRules.push(queue, message, os.clock())
			run()
		end
	end)
end

return BountyBanner
