-- Pictogrammes du tutoriel (#702) : une consigne ou un indice se lit en un coup d'œil, sans phrase. Une ligne de
-- pictogrammes : touches en keycaps 3D (KeyDisplay.buildKeyboard, mêmes touches que l'affichage du HUD, libellés du
-- clavier du joueur), allumées (à tenir), pulsées (à presser maintenant) ou barrées de rouge (à lâcher) ; souris
-- (UIKit.mouseIcon) avec une flèche courbe du côté où tourner, animée, barrée si c'est le mauvais côté ; signe « + »,
-- flèche droite ; alternance de deux groupes (Q + souris à gauche, puis D + souris à droite).
-- Un seul contour par touche (retour de l'utilisateur : cadres empilés « horribles à lire ») : la keycap sans la plaque
-- sombre du clavier, et au plus le cadre ambre de son état.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local HUDRules = require(script.Parent.HUDRules)
local KeyDisplay = require(script.Parent.KeyDisplay)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts

local TutorialGlyphs = {}

export type KeyState = "hold" | "press" | "release"
export type Item = {
	kind: "key" | "mouse" | "plus" | "arrow" | "alternate" | "separator",
	action: string?, -- key : forward | left | right | jump
	state: KeyState?, -- key
	turn: ("left" | "right")?, -- mouse
	crossed: boolean?, -- mouse : mauvais côté
	dir: ("up" | "right")?, -- arrow
	a: { Item }?, -- alternate : premier groupe
	b: { Item }?, -- alternate : second groupe
	period: number?, -- alternate : durée de chaque groupe (s)
}

local KEY_SCALE = 1.7 -- keycaps du HUD agrandis
local ARROW_THICKNESS = 7 -- px : flèches de la souris (lisibles d'un coup d'œil)
local MOUSE_BODY_SHARE = 0.72 -- part de la hauteur d'un keycap couverte par le corps de la souris
local LIT_INSET = 24 -- px retirés à l'emprise d'une touche pour son cadre ambre (plus de plaque autour)
local ARROW_COLOR = C.Accent -- flèches droites (« tout droit », « puis »)
-- Flèche courbe de la souris : os (#772 étape 6, sources/Jeu-Tutoriel.dc.html) ; seul le cadre des touches à presser
-- reste ambre (« ce que tu dois faire »)
local MOUSE_ARROW_COLOR = C.Bone
local STRIKE_COLOR = C.Danger
local PULSE_PERIOD = 0.5 -- s : touche pulsée (enfoncée la moitié du temps)
local PULSE_SHRINK = 0.88 -- touche « à presser » d'un indice : taille au creux du battement (pas de cadre dans la bande)

-- Animations des pictogrammes affichés (appelées à chaque image avec le temps écoulé)
local animations: { [any]: (number) -> () } = {}
local clock = 0

RunService.Heartbeat:Connect(function(dt: number)
	clock += dt
	for _, update in animations do
		update(clock)
	end
end)

-- Cette méthode permet de retrouver l'entrée d'affichage d'une touche (KeyDisplay) lorsqu'un keycap est construit seul.
local function entryOf(action: string): HUDRules.KeyDisplayEntry?
	for _, entry in HUDRules.keyDisplayEntries("full") do
		if entry.id == action then
			local single = table.clone(entry)
			single.col, single.row = 0, 0
			return single
		end
	end
	return nil
end

-- Cette méthode permet de lire la hauteur (px) d'un keycap seul agrandi lorsque la souris doit avoir la même.
local function keyHeight(): number
	local entry = entryOf("forward")
	if not entry then
		return 100
	end
	local _, height = HUDRules.keyDisplayFootprint({ entry })
	return height * KEY_SCALE
end

-- Cette méthode permet de barrer un pictogramme d'un trait rouge en diagonale lorsqu'il montre ce qu'il ne faut pas
-- faire (touche à lâcher, souris du mauvais côté).
local function strike(holder: Frame, width: number, height: number)
	local line = UIKit.line(holder, 2, height - 2, width - 2, 2, 5, STRIKE_COLOR)
	line.ZIndex = 10
end

-- Cette méthode permet de construire un keycap seul lorsqu'une ligne de pictogrammes cite une touche ; renvoie son
-- cadre et la mise à jour de son animation (pulsée) ou nil.
local function key(
	parent: Frame,
	action: string,
	state: KeyState,
	order: number,
	bare: boolean
): (Frame, ((number) -> ())?)
	local holder =
		UIKit.frame({ Name = "Key_" .. action, BackgroundTransparency = 1, LayoutOrder = order, Parent = parent })
	local inner = UIKit.frame({ Name = "Cap", BackgroundTransparency = 1, Parent = holder })
	local scale = UIKit.create("UIScale", { Scale = KEY_SCALE, Parent = inner })
	local entry = entryOf(action)
	local caps = if entry then KeyDisplay.buildKeyboard(inner, { entry }, true) else {}
	local size = inner.Size
	holder.Size = UDim2.fromOffset(size.X.Offset * KEY_SCALE, size.Y.Offset * KEY_SCALE)
	local cap = caps[1]
	if cap then
		cap.paint(false)
	end
	if state == "release" then
		-- À lâcher : touche éteinte, barrée de rouge
		local viewport = inner:FindFirstChildOfClass("ViewportFrame")
		if viewport then
			viewport.ImageTransparency = 0.45
		end
		strike(holder, size.X.Offset * KEY_SCALE, size.Y.Offset * KEY_SCALE)
		return holder, nil
	end
	-- Dans une bande d'indice (bare) : aucun cadre, le fond de la bande suffit ; à presser, la touche bat elle-même
	-- (légère contraction en rythme)
	if bare then
		if state == "hold" then
			return holder, nil
		end
		-- Battement centré sur la touche
		inner.AnchorPoint = Vector2.new(0.5, 0.5)
		inner.Position = UDim2.fromScale(0.5, 0.5)
		return holder,
			function(t: number)
				local down = (t % PULSE_PERIOD) >= PULSE_PERIOD / 2
				scale.Scale = if down then KEY_SCALE * PULSE_SHRINK else KEY_SCALE
			end
	end
	-- À tenir : cadre ambre autour de la touche ; à presser : le cadre pulse, la touche reste claire (la couleur d'appui
	-- de KeyDisplay est rouge, comme le trait qui barre : elle se lirait comme une erreur)
	local frame = UIKit.frame({
		Name = "Lit",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -LIT_INSET, 1, -LIT_INSET), -- serré sur la touche : l'emprise garde la marge de la plaque
		Parent = holder,
	})
	UIKit.create("UICorner", { CornerRadius = UDim.new(0, 8), Parent = frame })
	local stroke = UIKit.stroke(frame, ARROW_COLOR, 3)
	if state == "hold" then
		return holder, nil
	end
	return holder,
		function(t: number)
			local lit = (t % PULSE_PERIOD) < PULSE_PERIOD / 2
			stroke.Transparency = if lit then 0 else 0.75
		end
end

-- Cette méthode permet de dessiner la souris et sa flèche courbe (au-dessus, vers le côté où tourner) lorsqu'une ligne de
-- pictogrammes montre un mouvement de souris ; la souris penche vers ce côté, en va-et-vient.
local function mouse(parent: Frame, turn: "left" | "right", crossed: boolean, order: number): (Frame, (number) -> ())
	-- Même hauteur qu'un keycap : le corps de la souris (dessiné sur MouseBodyHeight de son icône, centré) couvre les
	-- MOUSE_BODY_SHARE bas du cadre, la flèche part au-dessus et descend sur ses côtés
	local height = keyHeight()
	local width = math.floor(height * 0.95)
	local holder = UIKit.frame({
		Name = "Mouse_" .. turn,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(width, height),
		LayoutOrder = order,
		Parent = parent,
	})
	local scale = height * MOUSE_BODY_SHARE / UIKit.MouseBodyHeight
	local below = (UIKit.MouseIconSize.Y - UIKit.MouseBodyHeight) / 2 * scale -- vide sous le corps dans l'icône
	local body = UIKit.frame({
		Name = "Body",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, below),
		Size = UDim2.fromOffset(UIKit.MouseIconSize.X, UIKit.MouseIconSize.Y),
		Parent = holder,
	})
	UIKit.create("UIScale", { Scale = scale, Parent = body })
	UIKit.mouseIcon(body, "wheelClick", C.Bone)
	-- Flèche : arc de 5 segments au-dessus de la souris, du centre vers le côté, pointe en bout
	local sign = if turn == "right" then 1 else -1
	local cx, cy, radius = width / 2, height * 0.36, width * 0.36
	local color = if crossed then C.BoneMuted else MOUSE_ARROW_COLOR
	local last = Vector2.new(cx, cy - radius)
	for i = 1, 5 do
		local angle = math.rad(90 - i * 18)
		local point = Vector2.new(cx + sign * math.cos(angle) * radius, cy - math.sin(angle) * radius)
		UIKit.line(holder, last.X, last.Y, point.X, point.Y, ARROW_THICKNESS, color)
		last = point
	end
	-- Pointe : deux traits qui partent du bout de l'arc, vers l'arrière
	local head = radius * 0.45
	UIKit.line(holder, last.X, last.Y, last.X - sign * head, last.Y - head * 0.25, ARROW_THICKNESS, color)
	UIKit.line(holder, last.X, last.Y, last.X - sign * head * 0.2, last.Y - head, ARROW_THICKNESS, color)
	if crossed then
		strike(holder, width, height)
	end
	return holder,
		function(t: number)
			-- Va-et-vient : la souris penche jusqu'à 18° du côté à tourner
			body.Rotation = sign * 18 * (0.5 - 0.5 * math.cos(t * math.pi * 2 / 1.2))
		end
end

-- Cette méthode permet de poser un signe « + » entre deux pictogrammes lorsqu'une association est montrée.
local function plus(parent: Frame, order: number): TextLabel
	return UIKit.text({
		Name = "Plus",
		Text = "+",
		FontFace = F.Display,
		TextSize = 40,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromOffset(28, 60),
		LayoutOrder = order,
		Parent = parent,
	})
end

-- Cette méthode permet de dessiner une flèche droite (vers le haut : « dans l'axe, tout droit » ; vers la droite : « puis »)
-- lorsqu'une ligne de pictogrammes en a besoin.
local function arrow(parent: Frame, dir: "up" | "right", order: number): Frame
	local size = 56
	local holder = UIKit.frame({
		Name = "Arrow",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(size, size),
		LayoutOrder = order,
		Parent = parent,
	})
	local c = size / 2
	if dir == "up" then
		UIKit.line(holder, c, size - 4, c, 6, 5, ARROW_COLOR)
		UIKit.line(holder, c, 6, c - 12, 18, 5, ARROW_COLOR)
		UIKit.line(holder, c, 6, c + 12, 18, 5, ARROW_COLOR)
	else
		UIKit.line(holder, 6, c, size - 6, c, 5, ARROW_COLOR)
		UIKit.line(holder, size - 6, c, size - 18, c - 12, 5, ARROW_COLOR)
		UIKit.line(holder, size - 6, c, size - 18, c + 12, 5, ARROW_COLOR)
	end
	return holder
end

-- Cette méthode permet de créer une ligne horizontale de pictogrammes centrés lorsqu'un groupe est construit.
local function row(parent: Instance, name: string, order: number?): Frame
	local frame = UIKit.frame({
		Name = name,
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		LayoutOrder = order or 0,
		Parent = parent,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 12),
		Parent = frame,
	})
	return frame
end

-- Cette méthode permet de construire une suite de pictogrammes dans une ligne lorsqu'une consigne ou un indice
-- s'affiche ; ajoute ses animations à `owned` (clé = fonction).
local function build(parent: Frame, items: { Item }, owned: { (number) -> () }, bare: boolean)
	for i, item in items do
		if item.kind == "key" then
			local _, anim = key(parent, item.action or "jump", item.state or "hold", i, bare)
			if anim then
				table.insert(owned, anim)
			end
		elseif item.kind == "mouse" then
			local _, anim = mouse(parent, item.turn or "right", item.crossed == true, i)
			table.insert(owned, anim)
		elseif item.kind == "plus" then
			plus(parent, i)
		elseif item.kind == "arrow" then
			arrow(parent, item.dir or "up", i)
		elseif item.kind == "separator" then
			-- Trait vertical entre deux groupes (les deux côtés du strafe)
			local slot = UIKit.frame({
				Name = "Separator",
				BackgroundTransparency = 1,
				Size = UDim2.fromOffset(24, keyHeight()),
				LayoutOrder = i,
				Parent = parent,
			})
			UIKit.frame({
				Name = "Bar",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(0, 3, 0.8, 0),
				BackgroundColor3 = C.BoneMuted,
				Parent = slot,
			})
		elseif item.kind == "alternate" then
			-- Deux groupes à la même place, montrés tour à tour
			local slot = UIKit.frame({
				Name = "Alternate",
				BackgroundTransparency = 1,
				AutomaticSize = Enum.AutomaticSize.XY,
				Size = UDim2.fromOffset(0, 0),
				LayoutOrder = i,
				Parent = parent,
			})
			local first = row(slot, "A")
			local second = row(slot, "B")
			build(first, item.a or {}, owned, bare)
			build(second, item.b or {}, owned, bare)
			local period = item.period or 1
			table.insert(owned, function(t: number)
				local showFirst = (t % (2 * period)) < period
				first.Visible = showFirst
				second.Visible = not showFirst
			end)
		end
	end
end

export type Handle = { destroy: () -> () }

-- Cette méthode permet de remplacer le contenu d'un cadre par une ligne de pictogrammes lorsqu'une consigne ou un indice
-- change ; renvoie la poignée qui arrête ses animations et la détruit.
function TutorialGlyphs.render(container: Frame, items: { Item }, bare: boolean?): Handle
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local line = row(container, "Glyphs")
	local owned: { (number) -> () } = {}
	build(line, items, owned, bare == true)
	for _, anim in owned do
		animations[anim] = anim
		anim(clock)
	end
	return {
		destroy = function()
			for _, anim in owned do
				animations[anim] = nil
			end
			line:Destroy()
		end,
	}
end

return TutorialGlyphs
