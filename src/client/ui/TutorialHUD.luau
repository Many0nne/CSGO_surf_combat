-- Écran du tutoriel jouable (#702), par-dessus le HUD de mouvement (vitesse, touches) : en haut au centre l'étape
-- (ambre), la consigne (os, titrage du HUD à ombre décalée) et la progression ; sous le réticule l'indice en direct,
-- dans une bande ambrée (variante B : avec la ligne « figé ») ; au centre « RÉUSSI » à chaque étape réussie.
-- Textes en français passés à Locale (paramètres de touches entre accolades).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local Motion = UITheme.Motion

local TOP = 64 -- haut du bloc de consigne (px à 720 de haut)
local WIDTH = 900
local SHADOW = 3
local HINT_Y = 0.62 -- bande de l'indice, sous le réticule (part de la hauteur)
local FLASH_TIME = 1.1 -- s

local TutorialHUD = {}

local gui: ScreenGui? = nil
local stepLabel: TextLabel
local instruction: TextLabel
local instructionShadow: TextLabel
local progress: TextLabel
local hintBand: Frame
local hintText: TextLabel
local frozenText: TextLabel
local flashText: TextLabel
local flashShadow: TextLabel
local flashToken = 0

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
		Size = UDim2.fromOffset(WIDTH, 150),
		Parent = root,
	})
	stepLabel = UIKit.text({
		Name = "Step",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.Title,
		TextColor3 = C.Accent,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.new(1, 0, 0, 26),
		Parent = block,
	})
	instruction, instructionShadow = UIKit.shadowedText(block, {
		Name = "Text",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.H2,
		TextColor3 = C.Bone,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 76),
	}, SHADOW)
	progress = UIKit.text({
		Name = "Progress",
		FontFace = F.DisplayMedium,
		TextSize = UITheme.TextSize.Title,
		TextColor3 = C.TextSoft,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 110),
		Size = UDim2.new(1, 0, 0, 28),
		Parent = block,
	})

	hintBand = UIKit.frame({
		Name = "Hint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, HINT_Y),
		Size = UDim2.fromOffset(0, 46),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = C.Accent,
		Visible = false,
		Parent = root,
	})
	UIKit.padding(hintBand, 8, 22, 8, 22)
	UIKit.create("UIListLayout", {
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Parent = hintBand,
	})
	hintText = UIKit.text({
		Name = "Text",
		FontFace = F.Display,
		TextSize = UITheme.TextSize.H2,
		TextColor3 = C.Black,
		AutomaticSize = Enum.AutomaticSize.XY,
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 1,
		Parent = hintBand,
	})
	frozenText = UIKit.text({
		Name = "Frozen",
		FontFace = F.DisplayMedium,
		TextSize = UITheme.TextSize.Title,
		TextColor3 = C.Black,
		AutomaticSize = Enum.AutomaticSize.XY,
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 2,
		Visible = false,
		Parent = hintBand,
	})
	Locale.apply(frozenText, "FIGÉ : FAIS LE GESTE POUR REPRENDRE")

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

-- Cette méthode permet d'afficher l'écran d'une étape lorsque le joueur est placé à son départ : numéro et nom de
-- l'étape, consigne (gabarit français et ses paramètres), progression vide, pas d'indice.
function TutorialHUD.show(stepFr: string, stepArgs: { [string]: any }, instructionFr: string, args: { [string]: any })
	build()
	Locale.apply(stepLabel, stepFr, stepArgs)
	Locale.apply(instruction, instructionFr, args)
	Locale.apply(instructionShadow, instructionFr, args)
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

-- Cette méthode permet de montrer (texte français et paramètres) ou de retirer (nil) l'indice en direct lorsque le
-- suivi des indices change ; frozen ajoute la ligne de la variante figée.
function TutorialHUD.setHint(fr: string?, args: { [string]: any }?, frozen: boolean?)
	if not gui then
		return
	end
	if not fr then
		hintBand.Visible = false
		return
	end
	Locale.apply(hintText, fr, args)
	frozenText.Visible = frozen == true
	if not hintBand.Visible then
		hintBand.Visible = true
		hintBand.BackgroundTransparency = 1
		UIKit.tween(hintBand, Motion.Hover, { BackgroundTransparency = 0 })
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
