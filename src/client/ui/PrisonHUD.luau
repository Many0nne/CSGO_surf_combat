-- Décompte de la prison (#743), vu du seul prisonnier : consigne en images, sans texte (docs/ui.md « Tutoriel »,
-- consignes) : cadenas fermé, secondes restantes en chiffres os à ombre décalée et barre ambre qui se vide, au-dessus du
-- viseur. À l'ouverture, le cadenas s'ouvre et passe à l'ambre, la barre bat. Un tir ou un coup tenté en prison fait
-- apparaître un sens interdit rouge d'impact sur le viseur et secoue le cadenas. Piloté par PrisonClient.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts

-- px à la résolution de référence (720 px de haut), mis à l'échelle par UIKit.scaledRoot
local HOLDER_Y = 228 -- au-dessus du viseur (centre à 360)
local HOLDER_SIZE = Vector2.new(190, 92)
local DIGITS_SIZE = 64
local SHADOW_OFFSET = 3
local BAR_SIZE = Vector2.new(170, 6)
local LOCK_BODY = Vector2.new(30, 24)
local SHACKLE = Vector2.new(20, 22)
local SHACKLE_STROKE = 4
local SHACKLE_OPEN_LIFT = 9 -- px : l'anse sort du corps à l'ouverture
local NO_SIGN = 44
local DENY_THROTTLE = 0.35 -- s : un clic tenu ne relance pas l'avertissement à chaque frame

local FADE = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local POP = TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local DENY_FADE = TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local SHAKE = TweenInfo.new(0.05, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 3, true)

local PrisonHUD = {}

export type View = {
	visible: boolean, -- personnage local en prison
	open: boolean, -- faces escamotées
	seconds: number?, -- secondes restantes du décompte (nil hors décompte)
	fraction: number, -- part du décompte restante (1 à 0)
}

local gui: ScreenGui? = nil
local holder: Frame
local scale: UIScale
local lock: Frame
local shackle: Frame
local shackleStroke: UIStroke
local body: Frame
local digits: TextLabel
local digitsShadow: TextLabel
local barFill: Frame
local noSign: Frame
local noSignScale: UIScale
local shown = false
local wasOpen = false
local lastSeconds: number? = nil
local lastDeny = -math.huge

-- Cette méthode permet de dessiner le cadenas (anse en arc, corps plein, trou de serrure) lorsque le HUD est construit.
local function buildLock(parent: GuiObject): Frame
	local box = UIKit.frame({
		Name = "Lock",
		Size = UDim2.fromOffset(LOCK_BODY.X, LOCK_BODY.Y + SHACKLE.Y / 2 + SHACKLE_OPEN_LIFT),
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromOffset(8, 34),
		BackgroundTransparency = 1,
		Parent = parent,
	})
	shackle = UIKit.frame({
		Name = "Shackle",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, SHACKLE_OPEN_LIFT),
		Size = UDim2.fromOffset(SHACKLE.X, SHACKLE.Y),
		BackgroundTransparency = 1,
		ZIndex = 1,
		Parent = box,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = shackle })
	shackleStroke = UIKit.stroke(shackle, C.Bone, SHACKLE_STROKE)
	body = UIKit.frame({
		Name = "Body",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(LOCK_BODY.X, LOCK_BODY.Y),
		BackgroundColor3 = C.Bone,
		ZIndex = 2,
		Parent = box,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0, 4), Parent = body })
	UIKit.frame({
		Name = "Keyhole",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(5, 10),
		BackgroundColor3 = C.Black,
		ZIndex = 3,
		Parent = body,
	})
	return box
end

-- Cette méthode permet de dessiner le sens interdit (cercle et barre rouge d'impact) posé sur le viseur lorsque le HUD
-- est construit.
local function buildNoSign(root: GuiObject): Frame
	local sign = UIKit.frame({
		Name = "NoAttack",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(NO_SIGN, NO_SIGN),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = sign })
	UIKit.stroke(sign, C.HitRed, 4)
	UIKit.line(sign, 8, NO_SIGN - 8, NO_SIGN - 8, 8, 4, C.HitRed)
	noSignScale = UIKit.create("UIScale", { Parent = sign })
	return sign
end

-- Cette méthode permet de construire le HUD de la prison, caché, lorsque le client démarre.
function PrisonHUD.init()
	if gui then
		return
	end
	local screenGui = UIKit.create("ScreenGui", {
		Name = "PrisonHUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ScreenInsets = Enum.ScreenInsets.None,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	gui = screenGui
	local root = UIKit.scaledRoot(screenGui)
	holder = UIKit.frame({
		Name = "Countdown",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, HOLDER_Y),
		Size = UDim2.fromOffset(HOLDER_SIZE.X, HOLDER_SIZE.Y),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = root,
	})
	scale = UIKit.create("UIScale", { Parent = holder })
	lock = buildLock(holder)
	digits, digitsShadow = UIKit.shadowedText(holder, {
		Name = "Digits",
		Text = "",
		FontFace = F.Display,
		TextSize = DIGITS_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(46, 0),
		Size = UDim2.fromOffset(HOLDER_SIZE.X - 56, DIGITS_SIZE),
	}, SHADOW_OFFSET)
	local track = UIKit.frame({
		Name = "Bar",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 78),
		Size = UDim2.fromOffset(BAR_SIZE.X, BAR_SIZE.Y),
		BackgroundColor3 = C.Bone,
		BackgroundTransparency = 0.7,
		Parent = holder,
	})
	-- Os tant que la prison est fermée, ambre à l'ouverture (setLockOpen ; #772 étape 5 : l'ambre dit « ce que tu dois
	-- faire »)
	barFill = UIKit.frame({ Name = "Fill", Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.Bone, Parent = track })
	noSign = buildNoSign(root)
end

-- Cette méthode permet de passer le cadenas fermé (os) ou ouvert (ambre, anse sortie) lorsque la prison s'ouvre ou se
-- referme.
local function setLockOpen(open: boolean)
	local color = if open then C.Accent else C.Bone
	UIKit.tween(shackle, POP, {
		Position = UDim2.new(0.5, if open then 6 else 0, 0, if open then 0 else SHACKLE_OPEN_LIFT),
		Rotation = if open then 18 else 0,
	})
	UIKit.tween(shackleStroke, FADE, { Color = color })
	UIKit.tween(body, FADE, { BackgroundColor3 = color })
	UIKit.tween(barFill, FADE, { BackgroundColor3 = color, BackgroundTransparency = 0 })
	digits.Visible = not open
	digitsShadow.Visible = not open
end

-- Cette méthode permet d'afficher l'état de la prison pour le joueur local lorsqu'il change (appelée à chaque frame par
-- PrisonClient) : apparition en pop, chiffres, barre, cadenas.
function PrisonHUD.render(view: View)
	if not gui then
		return
	end
	if view.visible ~= shown then
		shown = view.visible
		holder.Visible = shown
		if shown then
			scale.Scale = 0.85
			UIKit.tween(scale, POP, { Scale = 1 })
			wasOpen = not view.open -- force l'aspect du cadenas
			lastSeconds = nil
		end
	end
	if not shown then
		return
	end
	if view.open ~= wasOpen then
		wasOpen = view.open
		setLockOpen(view.open)
	end
	if view.open then
		-- barre pleine qui bat : on peut sortir
		local pulse = 0.5 + 0.5 * math.sin(os.clock() * 10)
		barFill.Size = UDim2.fromScale(1, 1)
		barFill.BackgroundTransparency = 0.45 * pulse
		return
	end
	barFill.Size = UDim2.fromScale(math.clamp(view.fraction, 0, 1), 1)
	if view.seconds ~= lastSeconds then
		lastSeconds = view.seconds
		local text = if view.seconds then tostring(view.seconds) else ""
		digits.Text = text
		digitsShadow.Text = text
	end
end

-- Cette méthode permet de signaler qu'un tir ou un coup est refusé en prison lorsque le joueur clique : sens interdit
-- sur le viseur, cadenas secoué (une fois par DENY_THROTTLE au plus, clic tenu compris).
function PrisonHUD.denyAttack()
	if not gui then
		return
	end
	local now = os.clock()
	if now - lastDeny < DENY_THROTTLE then
		return
	end
	lastDeny = now
	noSign.Visible = true
	noSign.BackgroundTransparency = 1
	local stroke = noSign:FindFirstChildOfClass("UIStroke")
	local bar = noSign:FindFirstChild("Line") :: Frame?
	if stroke then
		stroke.Transparency = 0
	end
	if bar then
		bar.BackgroundTransparency = 0
	end
	noSignScale.Scale = 0.7
	UIKit.tween(noSignScale, POP, { Scale = 1 })
	if stroke then
		UIKit.tween(stroke, DENY_FADE, { Transparency = 1 })
	end
	if bar then
		UIKit.tween(bar, DENY_FADE, { BackgroundTransparency = 1 })
	end
	task.delay(DENY_FADE.Time, function()
		-- un nouveau refus pendant le fondu le garde affiché
		if os.clock() - lastDeny >= DENY_FADE.Time - 0.01 then
			noSign.Visible = false
		end
	end)
	if shown then
		lock.Rotation = -10
		UIKit.tween(lock, SHAKE, { Rotation = 10 }).Completed:Once(function()
			lock.Rotation = 0
		end)
	end
end

return PrisonHUD
