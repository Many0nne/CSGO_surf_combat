-- Mission « Se connecter » (#731, avant : récompense du jour #616, docs/ui.md « Récompense du jour ») : bloc compact sous le solde de la barre du menu, sur
-- toutes les pages. « RÉCOMPENSE DU JOUR » en libellé ambré, puis « +250 », la liasse des dollars (#753) et RÉCUPÉRER
-- (contour os, rouge d'impact au survol, comme « + GEMMES » du shop) ; une fois récupérée, « PROCHAINE DANS 9 H 12 ». Au
-- clic, le serveur écrit la récupération (remote `ClaimMission`) ; à sa réponse, des liasses volent du bloc jusqu'à celle du solde,
-- qui compte jusqu'au nouveau montant. Masqué tant que l'attribut `Missions` n'est pas posé (solde pas chargé).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MissionRules = require(Shared:WaitForChild("MissionRules"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local WalletRules = require(Shared:WaitForChild("WalletRules"))
local MenuShot = require(script.Parent.MenuShot)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts

local DailyRewardBlock = {}

local ROW_HEIGHT = 34 -- hauteur de la ligne d'action (celle du bouton)
local BUTTON_SIZE = Vector2.new(124, ROW_HEIGHT) -- comme « + GEMMES » du shop
local ICON_SIZE = 28 -- liasse : à 22 px, le détail des billets se perdait
local AMOUNT_SIZE = 22
local TEXT_SIZE = 18
local REFRESH_PERIOD = 20 -- s entre deux repaints du temps restant (minutes affichées)
local STATUS_TIME = 3 -- s d'affichage d'un refus
-- Liasses qui volent jusqu'au solde : nombre, décalage entre deux départs, durée d'un vol, hauteur de l'arc (px)
local FLY_COUNT = 8
local FLY_STAGGER = 0.06
local FLY_TIME = 0.55
local FLY_ARC = 60
local FLY_SIZE = 28

-- Messages d'un refus (gabarit français, traduit par Locale)
local REFUSALS: { [string]: string } = {
	claimed = "DÉJÀ RÉCUPÉRÉE",
	loading = "SOLDE EN CHARGEMENT",
}
local REFUSAL_DEFAULT = "RÉESSAIE PLUS TARD"

-- Ce que le menu fournit au bloc : sa racine mise à l'échelle (pour les jetons qui volent), le jeton du solde (leur
-- arrivée), et le solde à figer pendant le vol puis à faire compter
export type Hooks = {
	root: Frame,
	target: () -> GuiObject?,
	holdBalance: () -> (),
	releaseBalance: (animate: boolean) -> (),
	pulseBalance: () -> (),
}

export type Block = {
	frame: Frame,
	setTop: (y: number) -> (),
}

-- Cette méthode permet de poser un texte à ombre dans son propre cadre (rangé dans une liste) lorsque le bloc se construit.
local function shadowedBox(
	parent: GuiObject,
	order: number,
	props: { [string]: any },
	offset: number
): (TextLabel, TextLabel)
	local box = UIKit.frame({
		Name = props.Name or "Text",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		LayoutOrder = order,
		Parent = parent,
	})
	props.AutomaticSize = Enum.AutomaticSize.X
	props.Size = UDim2.fromScale(0, 1)
	props.ZIndex = 2
	return UIKit.shadowedText(box, props, offset)
end

-- Cette méthode permet de créer une ligne horizontale alignée à droite lorsque le bloc se construit.
local function makeRow(parent: GuiObject, name: string, order: number, height: number, gap: number): Frame
	local row = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, height),
		LayoutOrder = order,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, gap),
		Parent = row,
	})
	return row
end

-- Cette méthode permet de convertir le centre d'un élément en position dans la racine mise à l'échelle lorsqu'un jeton
-- part ou arrive (AbsolutePosition est en px d'écran, la racine en px de maquette).
local function centerIn(root: Frame, item: GuiObject): Vector2
	local scale = root:GetAttribute("Scale")
	local s = if type(scale) == "number" and scale > 0 then scale else 1
	return (item.AbsolutePosition + item.AbsoluteSize / 2 - root.AbsolutePosition) / s
end

-- Cette méthode permet de faire voler un jeton de `from` à `to` sur un arc lorsque la récompense est récupérée ;
-- `onArrive` est appelé à l'arrivée, le jeton disparaît.
local function flyCoin(root: Frame, from: Vector2, to: Vector2, delay: number, onArrive: () -> ())
	local coin = UIKit.dollarIcon(root, FLY_SIZE, {
		Name = "FlyingDollar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(from.X, from.Y),
		Visible = false,
		ZIndex = 10,
	})
	for _, child in coin:GetChildren() do
		if child:IsA("ImageLabel") then
			child.ZIndex += 10
		end
	end
	-- Point de contrôle de l'arc : au-dessus du milieu, un peu vers la gauche pour que les jetons s'écartent
	local spread = (math.random() - 0.5) * 40
	local control = (from + to) / 2 + Vector2.new(spread, -FLY_ARC)
	local progress = Instance.new("NumberValue")
	progress.Changed:Connect(function(t: number)
		local a = from:Lerp(control, t)
		local b = control:Lerp(to, t)
		local p = a:Lerp(b, t)
		coin.Position = UDim2.fromOffset(p.X, p.Y)
	end)
	task.delay(delay, function()
		coin.Visible = true
		local tween =
			TweenService:Create(progress, TweenInfo.new(FLY_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Value = 1,
			})
		tween.Completed:Connect(function()
			coin:Destroy()
			progress:Destroy()
			onArrive()
		end)
		tween:Play()
	end)
end

-- Cette méthode permet de construire le bloc de la récompense sous le solde lorsque le menu est initialisé ; il suit
-- l'attribut `Missions` et l'heure du serveur.
function DailyRewardBlock.build(parent: Frame, right: number, top: number, hooks: Hooks): Block
	local player = Players.LocalPlayer
	local frame = UIKit.frame({
		Name = "DailyReward",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -right, 0, top),
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.new(),
		Visible = false,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 4),
		Parent = frame,
	})

	local labelRow = makeRow(frame, "Label", 1, 20, 0)
	local labelBox = UIKit.frame({
		Name = "Text",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		Parent = labelRow,
	})
	UIKit.accentLabel(labelBox, {
		Name = "Text",
		Text = "RÉCOMPENSE DU JOUR",
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
	})

	-- Ligne d'action : « +250 », liasse (#753), RÉCUPÉRER
	local readyRow = makeRow(frame, "Ready", 2, ROW_HEIGHT, 8)
	local sourceIcon = UIKit.dollarIcon(readyRow, ICON_SIZE, { LayoutOrder = 2 })
	shadowedBox(readyRow, 1, {
		Name = "Amount",
		Text = "+{amount}",
		TextArgs = { amount = WalletRules.format(MissionRules.LOGIN_DOLLARS) },
		FontFace = F.Display,
		TextSize = AMOUNT_SIZE,
		TextColor3 = C.Bone,
	}, 2)
	UIKit.frame({
		Name = "Gap",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(4, 1),
		LayoutOrder = 3,
		Parent = readyRow,
	})
	local button = UIKit.frame({
		Name = "Claim",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(BUTTON_SIZE.X, BUTTON_SIZE.Y),
		LayoutOrder = 4,
		Parent = readyRow,
	})
	local buttonStroke = UIKit.stroke(button, C.Bone, 2)

	-- Ligne d'attente : temps jusqu'au prochain minuit UTC
	local waitRow = makeRow(frame, "Wait", 3, 24, 0)
	local waitText, waitShadow = shadowedBox(waitRow, 1, {
		Name = "Countdown",
		Text = "",
		FontFace = F.Display,
		TextSize = TEXT_SIZE,
		TextColor3 = C.Bone,
	}, 2)

	-- Ligne d'un refus (3 s, rouge d'impact)
	local statusRow = makeRow(frame, "Status", 4, 22, 0)
	statusRow.Visible = false
	local statusText, statusShadow = shadowedBox(statusRow, 1, {
		Name = "Text",
		Text = "",
		FontFace = F.Display,
		TextSize = TEXT_SIZE,
		TextColor3 = C.HitRed,
	}, 2)

	local claiming = false
	local statusGeneration = 0
	local lastCountdown: string? = nil
	local choice: MenuShot.Choice

	-- Cette méthode permet de repeindre le bloc selon l'attribut et l'heure du serveur lorsque l'attribut change, qu'une
	-- récupération se termine ou que le temps passe.
	local function paint()
		local view = MissionRules.view(player:GetAttribute(MissionRules.ATTRIBUTE), workspace:GetServerTimeNow())
		local waiting = view ~= nil and view.entries[1].state == "claimed"
		frame.Visible = view ~= nil
		readyRow.Visible = claiming or not waiting
		waitRow.Visible = waiting and not claiming
		if view and waiting then
			local text, args = MissionRules.countdown(view.secondsLeft)
			local key = text .. (args.h or "") .. ":" .. args.m
			if key ~= lastCountdown then
				lastCountdown = key
				Locale.apply(waitText, text, args)
				Locale.apply(waitShadow, text, args)
			end
		end
		if choice then
			choice.setEnabled(not claiming)
		end
		buttonStroke.Transparency = if claiming then 0.6 else 0
	end

	-- Cette méthode permet d'afficher un refus sous le bloc pendant STATUS_TIME lorsque le serveur refuse la récupération.
	local function showRefusal(reason: string?)
		statusGeneration += 1
		local generation = statusGeneration
		local text = (reason and REFUSALS[reason]) or REFUSAL_DEFAULT
		Locale.apply(statusText, text)
		Locale.apply(statusShadow, text)
		statusRow.Visible = true
		task.delay(STATUS_TIME, function()
			if generation == statusGeneration then
				statusRow.Visible = false
			end
		end)
	end

	-- Cette méthode permet de faire voler les jetons jusqu'au solde puis de le faire compter lorsque la récupération a
	-- réussi ; sans jeton du solde visible, le solde compte tout de suite.
	local function celebrate()
		local target = hooks.target()
		if not (target and target.Visible and frame.Visible) then
			hooks.releaseBalance(true)
			return
		end
		local from = centerIn(hooks.root, sourceIcon)
		local to = centerIn(hooks.root, target)
		local arrived = 0
		for i = 1, FLY_COUNT do
			flyCoin(hooks.root, from, to, (i - 1) * FLY_STAGGER, function()
				arrived += 1
				hooks.pulseBalance()
				if arrived == 1 then
					hooks.releaseBalance(true)
				end
			end)
		end
	end

	-- Cette méthode permet de demander la récupération au serveur lorsque le joueur clique sur RÉCUPÉRER : solde figé
	-- jusqu'à l'arrivée des jetons (l'attribut `Credits` arrive avant la réponse).
	local function claim()
		if claiming then
			return
		end
		local remote = ReplicatedStorage:FindFirstChild(NetworkProtocol.Names.CLAIM_MISSION)
		if not (remote and remote:IsA("RemoteFunction")) then
			showRefusal(nil)
			return
		end
		claiming = true
		paint()
		hooks.holdBalance()
		task.spawn(function()
			local ok, reply = pcall(function()
				return (remote :: RemoteFunction):InvokeServer(MissionRules.LOGIN.id)
			end)
			claiming = false
			if ok and type(reply) == "table" and reply.ok then
				if type(reply.dollars) == "number" and reply.dollars > 0 then
					celebrate()
				else
					hooks.releaseBalance(false)
				end
			else
				hooks.releaseBalance(false)
				showRefusal(if ok and type(reply) == "table" then reply.reason else nil)
			end
			paint()
		end)
	end

	choice = MenuShot.textChoice({
		text = "RÉCUPÉRER",
		font = F.Display,
		size = TEXT_SIZE,
		color = C.Bone,
		anchor = Vector2.new(0.5, 0.5),
		position = UDim2.fromScale(0.5, 0.5),
		parent = button,
		action = claim,
	})

	player:GetAttributeChangedSignal(MissionRules.ATTRIBUTE):Connect(paint)
	paint()
	task.spawn(function()
		while frame.Parent do
			task.wait(REFRESH_PERIOD)
			paint()
		end
	end)

	return {
		frame = frame,
		setTop = function(y: number)
			frame.Position = UDim2.new(1, -right, 0, y)
		end,
	}
end

return DailyRewardBlock
