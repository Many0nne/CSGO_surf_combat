-- Écran du tutoriel jouable (#702), par-dessus le HUD de mouvement (vitesse, touches). Images d'abord, texte minimal
-- (retour de l'utilisateur : « des indications visuelles plus simples que juste du texte ») :
-- - en haut au centre : l'étape (ambre), la consigne en pictogrammes (TutorialGlyphs : keycaps, souris et flèche),
--   deux à quatre mots au plus dessous si l'image ne suffit pas, puis le compteur (SAUTS 3/5, VITESSE 38 / 50) ;
-- - sous le réticule : l'indice en pictogrammes, dans une bande sombre bordée d'ambre (variante B : « FIGÉ ») ;
-- - au centre : « RÉUSSI » à chaque étape réussie.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local TutorialGlyphs = require(script.Parent.TutorialGlyphs)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

local TOP = 52 -- haut du bloc de consigne (px à 720 de haut)
local WIDTH = 900
local SHADOW = 3
local HINT_Y = 0.73 -- bande de l'indice, en bas, juste au-dessus des touches du HUD (part de la hauteur)
local HINT_SCALE = 0.7 -- indice plus petit que la consigne : il ne doit pas cacher la piste
local FLASH_TIME = 1.1 -- s

local TutorialHUD = {}

local gui: ScreenGui? = nil
local stepLabel: TextLabel
local glyphSlot: Frame
local caption: TextLabel
local captionShadow: TextLabel
local progress: TextLabel
local hintBand: Frame
local hintGlyphs: Frame
local hintCaption: TextLabel
local frozenText: TextLabel
local flashText: TextLabel
local flashShadow: TextLabel
local flashToken = 0
local glyphHandle: TutorialGlyphs.Handle? = nil
local hintHandle: TutorialGlyphs.Handle? = nil
local hintKey: string? = nil -- clé de l'indice affiché : on ne reconstruit pas les pictogrammes à chaque image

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
	stepLabel = UIKit.text({
		Name = "Step",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.Title,
		TextColor3 = C.Accent,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 26),
		LayoutOrder = 1,
		Parent = block,
	})
	glyphSlot = UIKit.frame({
		Name = "Glyphs",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.fromOffset(0, 0),
		LayoutOrder = 2,
		Parent = block,
	})
	local captionHolder = UIKit.frame({
		Name = "CaptionHolder",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 32),
		LayoutOrder = 3,
		Parent = block,
	})
	caption, captionShadow = UIKit.shadowedText(captionHolder, {
		Name = "Caption",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.H2,
		TextColor3 = C.Bone,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	}, SHADOW)
	progress = UIKit.text({
		Name = "Progress",
		FontFace = F.DisplayMedium,
		TextSize = UITheme.TextSize.Title,
		TextColor3 = C.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 28),
		LayoutOrder = 4,
		Parent = block,
	})

	hintBand = UIKit.frame({
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, HINT_Y),
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.15,
		Visible = false,
		Parent = root,
	})
	UIKit.stroke(hintBand, C.Accent, 2)
	UIKit.create("UIScale", { Scale = HINT_SCALE, Parent = hintBand })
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
		FontFace = F.Display,
		TextSize = UITheme.TextSize.Title,
		TextColor3 = C.Accent,
		AutomaticSize = Enum.AutomaticSize.XY,
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 2,
		Parent = hintBand,
	})
	frozenText = UIKit.text({
		Name = "Frozen",
		FontFace = F.DisplayMedium,
		TextSize = UITheme.TextSize.Title,
		TextColor3 = C.Bone,
		AutomaticSize = Enum.AutomaticSize.XY,
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 3,
		Visible = false,
		Parent = hintBand,
	})
	Locale.apply(frozenText, "FIGÉ")

	flashText, flashShadow = UIKit.shadowedText(root, {
		Name = "Flash",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.Hero,
		TextColor3 = C.Accent,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromOffset(WIDTH, 110),
		Visible = false,
	}, SHADOW + 2)
	flashShadow.Visible = false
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

-- Cette méthode permet d'afficher l'écran d'une étape lorsque le joueur est placé à son départ : numéro et nom de
-- l'étape, consigne en pictogrammes et deux à quatre mots au plus, compteur vide, pas d'indice.
function TutorialHUD.show(
	stepFr: string,
	stepArgs: { [string]: any },
	glyphs: { TutorialGlyphs.Item },
	captionFr: string?
)
	build()
	Locale.apply(stepLabel, stepFr, stepArgs)
	if glyphHandle then
		glyphHandle.destroy()
	end
	glyphHandle = TutorialGlyphs.render(glyphSlot, glyphs)
	setText(caption, captionFr)
	setText(captionShadow, captionFr)
	progress.Text = ""
	TutorialHUD.setHint(nil)
	if gui then
		gui.Enabled = true
	end
end

-- Cette méthode permet de réécrire la ligne de progression lorsque le compte change (sauts, vitesse, but).
function TutorialHUD.setProgress(fr: string, args: { [string]: any }?)
	if gui then
		Locale.apply(progress, fr, args)
	end
end

-- Cette méthode permet de montrer (clé, pictogrammes, deux à quatre mots) ou de retirer (nil) l'indice en direct
-- lorsque le suivi des indices change ; frozen ajoute « FIGÉ » (variante B). La même clé ne reconstruit rien.
function TutorialHUD.setHint(key: string?, glyphs: { TutorialGlyphs.Item }?, captionFr: string?, frozen: boolean?)
	if not gui then
		return
	end
	if not key or not glyphs then
		hintBand.Visible = false
		hintKey = nil
		if hintHandle then
			hintHandle.destroy()
			hintHandle = nil
		end
		return
	end
	frozenText.Visible = frozen == true
	if key == hintKey then
		return
	end
	hintKey = key
	if hintHandle then
		hintHandle.destroy()
	end
	hintHandle = TutorialGlyphs.render(hintGlyphs, glyphs)
	setText(hintCaption, captionFr)
	if not hintBand.Visible then
		hintBand.Visible = true
		hintBand.BackgroundTransparency = 1
		UIKit.tween(hintBand, Motion.Hover, { BackgroundTransparency = 0.15 })
	end
end

-- Cette méthode permet d'annoncer une étape réussie (ou la fin) au centre de l'écran lorsque la règle de réussite passe.
function TutorialHUD.flash(fr: string)
	if not gui then
		return
	end
	flashToken += 1
	local token = flashToken
	Locale.apply(flashText, fr)
	Locale.apply(flashShadow, fr)
	flashText.Visible = true
	flashShadow.Visible = true
	TutorialHUD.setHint(nil)
	task.delay(FLASH_TIME, function()
		if token == flashToken then
			flashText.Visible = false
			flashShadow.Visible = false
		end
	end)
end

-- Cette méthode permet de masquer l'écran lorsque le tutoriel se termine ou échoue.
function TutorialHUD.hide()
	if gui then
		gui.Enabled = false
	end
end

return TutorialHUD
