-- Écran du tutoriel jouable (#702), par-dessus le HUD de mouvement (vitesse, touches). Images d'abord, texte minimal
-- (retour de l'utilisateur : « des indications visuelles plus simples que juste du texte ») :
-- - en haut au centre : l'étape (os), la consigne en pictogrammes (TutorialGlyphs : keycaps, souris et flèche),
--   deux à quatre mots au plus dessous si l'image ne suffit pas, puis le compteur (Sauts 3/5, Vitesse 38 / 100) ;
-- - en bas, au-dessus des touches du HUD : l'indice en pictogrammes, sur un fond sombre sans bord (un seul contour par
--   touche : celui de la touche elle-même, retour de l'utilisateur sur les cadres empilés) ;
-- - au centre : « RÉUSSI » à chaque étape réussie ;
-- - plein écran : un voile noir pour les changements d'étape et l'entrée dans la manche.
-- Transitions (retour de l'utilisateur : « ease in, ease out, plutôt que des choses très abruptes ») : la consigne
-- réussie sort (fondu, glissement vers le haut) puis la suivante entre (fondu, montée) ; titre et compteur entrent en
-- fondu, le compteur de sauts fait un petit pop ; l'indice entre et sort en fondu et échelle ; « RÉUSSI » entre en pop
-- amorti ; le voile noir couvre chaque téléportation. Chaque transition dure moins d'une seconde. Les keycaps sont des
-- ViewportFrames : le fondu passe propriété par propriété (fade), CanvasGroup restant sans effet ici.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local TutorialGlyphs = require(script.Parent.TutorialGlyphs)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts

-- Refonte #772 étape 6 (docs/ui/refonte/sources/Jeu-Tutoriel.dc.html) : titre « Étape 2/3 · Air strafe » en Titillium
-- gras 18 os, compteur « Vitesse 64 / 100 » en Oswald 30 os, ombre de 2 px, casse de phrase ; bloc plein cadre, donc
-- textes à la règle des menus (UITheme.css). Voile sombre derrière le haut : le fondu de bord `Top` (la maquette dessine
-- une ellipse radiale, sans composant équivalent). Indice sur un aplat Veil sans arrondi, texte os.
local TOP = 52 -- haut du bloc de consigne (px à 720 de haut)
local WIDTH = 900
local SHADOW = 2
local STEP_SIZE = UITheme.css(18)
local STEP_HEIGHT = 26
local PROGRESS_SIZE = UITheme.css(30)
local PROGRESS_HEIGHT = 38
local CAPTION_SIZE = UITheme.css(20) -- mots sous les pictogrammes (phrase courte, BodyBold)
local TOP_SCRIM_SIZE = Vector2.new(800, 300)
local TOP_SCRIM_TRANSPARENCY = 0.15
local HINT_Y = 0.73 -- bande de l'indice, en bas, juste au-dessus des touches du HUD (part de la hauteur)
local HINT_SCALE = 0.7 -- indice plus petit que la consigne : il ne doit pas cacher la piste
local HINT_BACKGROUND = UITheme.Surface.Panel -- aplat Veil de la charte (sans bord : la touche a son propre contour)
-- Mots de l'indice : 18 px CSS une fois l'indice réduit (HINT_SCALE), jamais sous le plancher de la charte
local HINT_CAPTION_SIZE = math.min(100, math.ceil(UITheme.css(18) / HINT_SCALE))
local FLASH_HOLD = 0.7 -- s de « RÉUSSI » tenu entre son entrée et sa sortie
local SLIDE = 14 -- px de glissement d'une consigne qui sort ou entre
local VEIL_ORDER = 60 -- voile noir au-dessus de tous les écrans de jeu (HUD de manche compris)

-- Durées et courbes (toutes sous la seconde, rien ne doit ralentir le joueur)
local Style, Dir = Enum.EasingStyle, Enum.EasingDirection
local T_OUT = TweenInfo.new(0.25, Style.Quad, Dir.In) -- consigne réussie qui sort
local T_IN = TweenInfo.new(0.3, Style.Quad, Dir.Out) -- consigne suivante qui entre
local T_TITLE = TweenInfo.new(0.35, Style.Sine, Dir.Out) -- titre d'étape, compteur
local T_POP = TweenInfo.new(0.25, Style.Back, Dir.Out) -- pop du compteur
local T_HINT_IN = TweenInfo.new(0.2, Style.Quad, Dir.Out)
local T_HINT_OUT = TweenInfo.new(0.15, Style.Quad, Dir.In)
local T_FLASH_IN = TweenInfo.new(0.35, Style.Back, Dir.Out)
local T_FLASH_OUT = TweenInfo.new(0.3, Style.Quad, Dir.In)

local TutorialHUD = {}

local gui: ScreenGui? = nil
local veil: Frame? = nil
local stepGroup: Frame -- titre d'étape et son ombre, fondus ensemble
local stepLabel: TextLabel
local stepShadow: TextLabel
local content: Frame -- pictogrammes et mots de la consigne, qui glissent et se fondent ensemble
local glyphSlot: Frame
local caption: TextLabel
local captionShadow: TextLabel
local progressGroup: Frame -- compteur et son ombre, fondus et poussés ensemble
local progress: TextLabel
local progressShadow: TextLabel
local progressScale: UIScale
local hintBand: Frame
local hintScale: UIScale
local hintGlyphs: Frame
local hintCaption: TextLabel
local flashGroup: Frame
local flashScale: UIScale
local flashText: TextLabel
local flashShadow: TextLabel
local flashToken = 0
local swapToken = 0 -- dernière consigne demandée : une sortie en cours n'affiche pas une consigne périmée
local hintToken = 0
local glyphHandle: TutorialGlyphs.Handle? = nil
local hintHandle: TutorialGlyphs.Handle? = nil
local hintKey: string? = nil -- clé de l'indice affiché : on ne reconstruit pas les pictogrammes à chaque image
local shownTitle = "" -- titre affiché : un autre titre (nouvelle étape) entre en fondu
local progressFrom = 0 -- os.clock à partir duquel le compteur peut entrer (après la sortie d'une consigne)

-- Cette méthode permet de lancer une interpolation lorsque l'écran anime un élément (raccourci de UIKit.tween).
local function tween(inst: Instance, info: TweenInfo, goals: { [string]: any }): Tween
	return UIKit.tween(inst, info, goals)
end

-- Propriétés de transparence fondues, par classe
local FADED: { [string]: { string } } = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "TextTransparency", "BackgroundTransparency" },
	ImageLabel = { "ImageTransparency", "BackgroundTransparency" },
	ViewportFrame = { "ImageTransparency", "BackgroundTransparency" },
	UIStroke = { "Transparency" },
}

-- Cette méthode permet de fondre un élément et son contenu (0 visible, 1 effacé) lorsqu'il entre ou sort, depuis la
-- transparence de base de chaque propriété ; rend la dernière interpolation (CanvasGroup sans effet ici).
local function fade(root: Instance, amount: number, info: TweenInfo?): Tween?
	local last: Tween? = nil
	local items = root:GetDescendants()
	table.insert(items, root)
	for _, inst in items do
		local props = FADED[inst.ClassName]
		if props then
			for _, prop in props do
				local key = "Base" .. prop
				local base = inst:GetAttribute(key)
				if type(base) ~= "number" then
					base = (inst :: any)[prop]
					inst:SetAttribute(key, base)
				end
				local goal = base + (1 - base) * amount
				if info then
					last = tween(inst, info, { [prop] = goal })
				else
					(inst :: any)[prop] = goal
				end
			end
		end
	end
	return last
end

-- Cette méthode permet de construire le voile noir plein écran lorsqu'il sert pour la première fois (ScreenGui à part :
-- il reste au-dessus de la manche quand l'écran du tutoriel est masqué).
local function buildVeil(): Frame
	if veil then
		return veil
	end
	local screen = UIKit.create("ScreenGui", {
		Name = "TutorialVeil",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = VEIL_ORDER,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	local frame = UIKit.frame({
		Name = "Veil",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = screen,
	})
	veil = frame
	return frame
end

-- Cette méthode permet de construire l'écran lorsqu'il sert pour la première fois.
local function build()
	if gui then
		return
	end
	local screen = UIKit.create("ScreenGui", {
		Name = "TutorialHUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 1,
		Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	gui = screen
	local root = UIKit.scaledRoot(screen)
	UIKit.cornerScrim(root, "Top", TOP_SCRIM_SIZE, TOP_SCRIM_TRANSPARENCY)
	local block = UIKit.frame({
		Name = "Instruction",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, TOP),
		Size = UDim2.fromOffset(WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Parent = root,
	})
	UIKit.create("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 14), -- espace régulier : titre, pictogrammes, mots, compteur
		Parent = block,
	})
	stepGroup = UIKit.frame({
		Name = "StepGroup",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, STEP_HEIGHT),
		LayoutOrder = 1,
		Parent = block,
	})
	stepLabel, stepShadow = UIKit.shadowedText(stepGroup, {
		Name = "Step",
		FontFace = F.BodyBold,
		TextSize = STEP_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	}, SHADOW)
	-- Consigne : un cadre fixe dans la liste, et dedans le groupe qui glisse et se fond (la liste ne bouge pas)
	local contentHolder = UIKit.frame({
		Name = "ContentHolder",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		LayoutOrder = 2,
		Parent = block,
	})
	content = UIKit.create("Frame", {
		Name = "Content",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		Parent = contentHolder,
	}) :: Frame
	UIKit.create("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 14),
		Parent = content,
	})
	glyphSlot = UIKit.frame({
		Name = "Glyphs",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		LayoutOrder = 1,
		Parent = content,
	})
	local captionHolder = UIKit.frame({
		Name = "CaptionHolder",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 32),
		LayoutOrder = 2,
		Parent = content,
	})
	caption, captionShadow = UIKit.shadowedText(captionHolder, {
		Name = "Caption",
		FontFace = F.BodyBold,
		TextSize = CAPTION_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	}, SHADOW)
	progressGroup = UIKit.frame({
		Name = "ProgressGroup",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, PROGRESS_HEIGHT),
		LayoutOrder = 3,
		Parent = block,
	})
	progress, progressShadow = UIKit.shadowedText(progressGroup, {
		Name = "Progress",
		FontFace = F.Display,
		TextSize = PROGRESS_SIZE,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	}, SHADOW)
	progressScale = UIKit.create("UIScale", { Parent = progressGroup }) :: UIScale

	hintBand = UIKit.create("Frame", {
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, HINT_Y),
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = HINT_BACKGROUND,
		Visible = false,
		Parent = root,
	}) :: Frame
	hintScale = UIKit.create("UIScale", { Scale = HINT_SCALE, Parent = hintBand }) :: UIScale
	UIKit.padding(hintBand, 8, 18, 8, 18)
	UIKit.create("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 4),
		Parent = hintBand,
	})
	hintGlyphs = UIKit.frame({
		Name = "Glyphs",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		LayoutOrder = 1,
		Parent = hintBand,
	})
	hintCaption = UIKit.text({
		Name = "Caption",
		FontFace = F.BodyBold,
		TextSize = HINT_CAPTION_SIZE,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.XY,
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 2,
		Parent = hintBand,
	})

	flashGroup = UIKit.create("Frame", {
		Name = "Flash",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromOffset(WIDTH, 120),
		Visible = false,
		Parent = root,
	}) :: Frame
	flashScale = UIKit.create("UIScale", { Parent = flashGroup }) :: UIScale
	flashText, flashShadow = UIKit.shadowedText(flashGroup, {
		Name = "FlashText",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.Hero,
		TextColor3 = C.Bone, -- #772 étape 6 : une réussite n'est pas une action à faire (l'ambre dit « à faire »)
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 110),
	}, SHADOW + 2)
end

-- Cette méthode permet de poser (ou d'effacer, nil) un court texte lorsqu'il accompagne des pictogrammes.
local function setText(label: TextLabel, fr: string?, args: { [string]: any }?)
	if fr then
		Locale.apply(label, fr, args)
		label.Visible = true
	else
		label.Text = ""
		label.Visible = false
	end
end

-- Cette méthode permet de remplir la consigne (pictogrammes et mots) lorsqu'elle change, sans l'animer.
local function fill(glyphs: { TutorialGlyphs.Item }, captionFr: string?)
	if glyphHandle then
		glyphHandle.destroy()
	end
	glyphHandle = TutorialGlyphs.render(glyphSlot, glyphs)
	setText(caption, captionFr)
	setText(captionShadow, captionFr)
end

-- Cette méthode permet de faire entrer la consigne (fondu et montée) lorsqu'elle vient d'être remplie.
local function enterContent()
	fade(content, 1)
	content.Position = UDim2.fromOffset(0, SLIDE)
	fade(content, 0, T_IN)
	tween(content, T_IN, { Position = UDim2.fromOffset(0, 0) })
end

-- Cette méthode permet de traduire les paramètres texte d'un titre (nom de l'étape, clé de Locale) lorsqu'il est
-- composé ; les nombres restent tels quels.
local function translatedArgs(args: { [string]: any }): { [string]: any }
	local result: { [string]: any } = {}
	for name, value in args do
		result[name] = if type(value) == "string" then Locale.t(value) else value
	end
	return result
end

-- Cette méthode permet d'afficher la consigne d'une étape lorsque le joueur y est placé ou qu'un sous-geste est acquis :
-- même étape, l'ancienne sort puis la nouvelle entre ; nouvelle étape, titre et consigne en fondu.
function TutorialHUD.show(
	stepFr: string,
	stepArgs: { [string]: any },
	glyphs: { TutorialGlyphs.Item },
	captionFr: string?
)
	build()
	local screen = gui :: ScreenGui
	swapToken += 1
	local token = swapToken
	local title = Locale.t(stepFr, translatedArgs(stepArgs))
	local sameStage = screen.Enabled and title == shownTitle
	TutorialHUD.setHint(nil)
	progress.Text = ""
	progressShadow.Text = ""
	if sameStage then
		-- Le compteur attend l'entrée de la nouvelle consigne (il apparaissait sous l'ancienne pendant sa sortie)
		progressFrom = os.clock() + T_OUT.Time
		fade(content, 1, T_OUT)
		local out = tween(content, T_OUT, { Position = UDim2.fromOffset(0, -SLIDE) })
		out.Completed:Once(function()
			if token == swapToken then
				fill(glyphs, captionFr)
				enterContent()
			end
		end)
		return
	end
	shownTitle = title
	-- Nom de l'étape traduit à chaque changement de langue, avec le reste du titre
	for _, label in { stepLabel, stepShadow } do
		Locale.bind(label, function()
			return Locale.t(stepFr, translatedArgs(stepArgs))
		end)
	end
	fade(stepGroup, 1)
	fade(stepGroup, 0, T_TITLE)
	fill(glyphs, captionFr)
	enterContent()
	screen.Enabled = true
end

-- Cette méthode permet de réécrire la ligne de progression lorsque le compte change (sauts, vitesse, but) : elle entre
-- en fondu la première fois, et fait un petit pop si pop (un saut de plus).
function TutorialHUD.setProgress(fr: string, args: { [string]: any }?, pop: boolean?)
	if not gui then
		return
	end
	local first = progress.Text == ""
	Locale.apply(progress, fr, args)
	Locale.apply(progressShadow, fr, args)
	if first then
		fade(progressGroup, 1)
		local wait = math.max(0, progressFrom - os.clock())
		local info = TweenInfo.new(T_TITLE.Time, T_TITLE.EasingStyle, T_TITLE.EasingDirection, 0, false, wait)
		fade(progressGroup, 0, info)
	elseif pop then
		progressScale.Scale = 1.25
		tween(progressScale, T_POP, { Scale = 1 })
	end
end

-- Cette méthode permet de montrer (clé, pictogrammes, deux à quatre mots) ou de retirer (nil) l'indice en direct
-- lorsque le suivi des indices change : entrée et sortie en fondu et échelle. La même clé ne reconstruit rien.
function TutorialHUD.setHint(key: string?, glyphs: { TutorialGlyphs.Item }?, captionFr: string?)
	if not gui then
		return
	end
	if not key or not glyphs then
		if hintKey == nil then
			return
		end
		hintKey = nil
		hintToken += 1
		local token = hintToken
		fade(hintBand, 1, T_HINT_OUT)
		tween(hintScale, T_HINT_OUT, { Scale = HINT_SCALE * 0.9 }).Completed:Once(function()
			if token == hintToken then
				hintBand.Visible = false
				if hintHandle then
					hintHandle.destroy()
					hintHandle = nil
				end
			end
		end)
		return
	end
	if key == hintKey then
		return
	end
	local wasShown = hintKey ~= nil
	hintKey = key
	hintToken += 1
	if hintHandle then
		hintHandle.destroy()
	end
	-- Touches sans cadre dans la bande : son fond suffit (un seul contour, retour de l'utilisateur)
	hintHandle = TutorialGlyphs.render(hintGlyphs, glyphs, true)
	setText(hintCaption, captionFr)
	hintBand.Visible = true
	if wasShown then
		fade(hintBand, 0)
	else
		fade(hintBand, 1)
		hintScale.Scale = HINT_SCALE * 0.9
	end
	fade(hintBand, 0, T_HINT_IN)
	tween(hintScale, T_HINT_IN, { Scale = HINT_SCALE })
end

-- Cette méthode permet d'annoncer une étape réussie (ou la fin) au centre de l'écran lorsque la règle de réussite passe :
-- entrée en pop amorti, tenue, sortie en fondu ; la consigne et le compteur sortent en même temps.
function TutorialHUD.flash(fr: string)
	if not gui then
		return
	end
	flashToken += 1
	local token = flashToken
	Locale.apply(flashText, fr)
	Locale.apply(flashShadow, fr)
	TutorialHUD.setHint(nil)
	-- La consigne et le compteur sortent pendant l'entrée de « RÉUSSI » (même sortie que pour un sous-geste) ; seul le
	-- titre d'étape reste. Une consigne en cours d'échange ne revient pas.
	swapToken += 1
	fade(content, 1, T_OUT)
	tween(content, T_OUT, { Position = UDim2.fromOffset(0, -SLIDE) })
	fade(progressGroup, 1, T_OUT)
	flashGroup.Visible = true
	fade(flashGroup, 1)
	flashScale.Scale = 0.6
	fade(flashGroup, 0, T_FLASH_IN)
	tween(flashScale, T_FLASH_IN, { Scale = 1 })
	task.delay(T_FLASH_IN.Time + FLASH_HOLD, function()
		if token ~= flashToken then
			return
		end
		local out = fade(flashGroup, 1, T_FLASH_OUT) or tween(flashScale, T_FLASH_OUT, { Scale = 1 })
		out.Completed:Once(function()
			if token == flashToken then
				flashGroup.Visible = false
			end
		end)
	end)
end

-- Cette méthode permet de couvrir l'écran de noir lorsqu'une téléportation approche (changement d'étape, entrée dans la
-- manche) ; rend la main une fois l'écran noir.
function TutorialHUD.fadeToBlack(duration: number)
	local frame = buildVeil()
	frame.Visible = true
	local info = TweenInfo.new(duration, Style.Quad, Dir.In)
	local tw = tween(frame, info, { BackgroundTransparency = 0 })
	if frame.BackgroundTransparency > 0 then
		tw.Completed:Wait()
	end
end

-- Cette méthode permet de lever le voile noir lorsque le joueur est placé (départ d'étape, apparition dans la manche).
function TutorialHUD.fadeFromBlack(duration: number)
	local frame = buildVeil()
	if not frame.Visible then
		return
	end
	local info = TweenInfo.new(duration, Style.Quad, Dir.Out)
	tween(frame, info, { BackgroundTransparency = 1 }).Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed and frame.BackgroundTransparency >= 1 then
			frame.Visible = false
		end
	end)
end

-- Cette méthode permet de savoir si le voile noir couvre l'écran lorsqu'une téléportation imprévue (chute) arrive.
function TutorialHUD.isBlack(): boolean
	return veil ~= nil and veil.Visible and veil.BackgroundTransparency < 0.05
end

-- Cette méthode permet de masquer l'écran lorsque le tutoriel se termine ou échoue (le voile noir reste à part).
function TutorialHUD.hide()
	if gui then
		gui.Enabled = false
		shownTitle = ""
	end
end

return TutorialHUD
