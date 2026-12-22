-- Écran Apprendre (#285), onglet APPRENDRE du menu principal, charte « Podium » (maquette J-Apprendre, docs/ui.md
-- « Infos, Apprendre, Feedback (charte Podium) ») : fond d'encre opaque ; colonne à gauche (APPRENDRE · Le bhop en 3
-- temps, les trois étapes du geste aux touches du joueur, S'ENTRAÎNER et REJOUER LE TUTORIEL en bas) ; grand bloc bleu
-- « BHOP » à droite, panneau opaque posé dessus avec la démo rejouée dans le moteur (DemoPlayer : touches, souris et
-- vitesse synchronisées). L'étape allumée suit la démo (gauche tenue = étape 2, droite = étape 3). S'ENTRAÎNER (#345)
-- téléporte vers un serveur d'entraînement. Le lecteur (copie de la map comprise) n'existe que tant que l'écran est
-- affiché.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Locale"))
local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local DemoPlayer = require(script.Parent.DemoPlayer)
local InfosContext = require(script.Parent.InfosContext)
local InfosRules = require(script.Parent.InfosRules)
local PodiumPage = require(script.Parent.PodiumPage)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local LearnScreen = {}

-- Cotes de la maquette (px à 1080p, J-Apprendre.html). Étapes : relatives au haut de la colonne
local STEP_HEIGHT = 123 -- 21 + 81 + 21
local STEP_PITCH = 135 -- 123 + 12
local STEP_NUMBER = 81
local STEP_NUMBER_X = 21
local STEP_NUMBER_CSS = 42
local STEP_TEXT_X = STEP_NUMBER_X + STEP_NUMBER + 24
local STEP_TITLE_CSS = 30
local STEP_TEXT_CSS = 21
local STEP_NUMBER_OFF = Color3.fromRGB(42, 46, 55) -- #2A2E37
local STEP_TEXT_ON = Color3.fromRGB(58, 63, 74) -- #3A3F4A
local ACTION_HEIGHT = 81
local ACTION_GAP = 21
-- Panneau : 885 x 840 en (960, 165) dans la maquette, ancré au bord droit (75 px) ; marges 39 / 45. Sa hauteur suit la
-- démo (le lecteur porte lui-même vitesse, touches et souris, que la maquette pose sous l'en-tête)
local PANEL_RIGHT = 75
local PANEL_TOP = 165
local PANEL_WIDTH = 885
local PANEL_CUT = 42
local PAD_X = 45
local PAD_Y = 39
local HEAD_HEIGHT = 33
local HEAD_GAP = 33
local HEAD_CSS = 20
local PILL_CSS = 16
local PILL_PAD = 12
local DEMO_WIDTH = PANEL_WIDTH - 2 * PAD_X -- 795
local DEMO_SCALE = DEMO_WIDTH / DemoPlayer.Size.X
local DEMO_HEIGHT = DemoPlayer.Size.Y * DEMO_SCALE
local PANEL_HEIGHT = PAD_Y + HEAD_HEIGHT + HEAD_GAP + DEMO_HEIGHT + PAD_Y
local SLAB_WORD = "BHOP"

type StepView = { box: Frame, fill: Frame, number: Frame, numberLabel: TextLabel, title: TextLabel, text: TextLabel }

local page: PodiumPage.Page
local demoHolder: Frame
local demoHeading: TextLabel
local stepViews: { StepView } = {}
local steps: { InfosRules.LearnStep } = {}
local activeStep = 1
local demo: DemoPlayer.Demo? -- lecteur, détruit dès que l'écran se ferme

-- Cette méthode permet d'allumer l'étape `index` (fond blanc, numéro jaune) et d'écrire son titre en tête de la démo
-- lorsque la démo passe d'un geste à l'autre ou que l'écran s'ouvre.
local function paintSteps(index: number)
	activeStep = index
	for i, view in stepViews do
		local on = i == index
		view.box.BackgroundColor3 = if on then PC.Text else PC.Card
		view.fill.BackgroundColor3 = if on then PC.Signal else STEP_NUMBER_OFF
		view.numberLabel.TextColor3 = if on then PC.Ink else PC.Text
		view.title.TextColor3 = if on then PC.Ink else PC.Text
		view.text.TextColor3 = if on then STEP_TEXT_ON else PC.Text2
	end
	local step = steps[index]
	if step then
		Locale.bind(demoHeading, function()
			return Locale.t("DÉMO") .. " · " .. InfosContext.text(step.title, step.args)
		end)
	end
end

-- Cette méthode permet d'écrire les trois étapes aux touches du joueur lorsque l'écran s'ouvre (disposition du
-- clavier, auto-bhop réglé).
local function writeSteps()
	steps = InfosRules.learnSteps(InfosContext.compose())
	for i, view in stepViews do
		local step = steps[i]
		InfosContext.apply(view.title, step.title, step.args)
		InfosContext.apply(view.text, step.text, step.args)
	end
end

-- Cette méthode permet d'arrêter la démo et de libérer son lecteur (copie de la map comprise) lorsque le joueur quitte
-- l'écran.
local function stopDemo()
	if demo then
		demo.destroy()
		demo = nil
	end
end

-- Cette méthode permet de lancer la démo dans le panneau lorsque l'écran s'affiche ; l'étape allumée suit les touches
-- tenues de la démo.
local function startDemo()
	stopDemo()
	local clips = InfosRules.demoClips(InfosContext.compose())
	local ids = {}
	for i, clip in clips do
		ids[i] = clip.id
	end
	local player = DemoPlayer.new(demoHolder, 0, ids, true, function(held, restarted)
		local step = InfosRules.stepFor(held("left"), held("right"), activeStep, restarted)
		if step ~= activeStep then
			paintSteps(step)
		end
	end)
	demo = player
	local clip = clips[1]
	if clip then
		player.play(clip.id, clip.title, clip.caption, clip.captionArgs)
	end
end

-- Cette méthode permet de poser une étape du geste (numéro incliné, titre, phrase) dans la colonne lorsque l'écran se
-- construit.
local function buildStep(index: number): StepView
	local box = UIKit.frame({
		Name = "Step" .. index,
		BackgroundColor3 = PC.Card,
		Position = UDim2.fromOffset(0, PodiumPage.ListTop + (index - 1) * STEP_PITCH),
		Size = UDim2.fromOffset(PodiumPage.ColumnWidth, STEP_HEIGHT),
		Parent = page.column,
	})
	local number, fill = UIKit.slant({
		Name = "Number",
		Color = STEP_NUMBER_OFF,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, STEP_NUMBER_X, 0.5, 0),
		Size = UDim2.fromOffset(STEP_NUMBER, STEP_NUMBER),
		Parent = box,
	})
	local numberLabel = UIKit.podiumText({
		Name = "Label",
		Text = tostring(index),
		css = STEP_NUMBER_CSS,
		kind = "display",
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 2,
		Parent = number,
	})
	local title = UIKit.podiumText({
		Name = "Title",
		Text = "",
		css = STEP_TITLE_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextYAlignment = Enum.TextYAlignment.Bottom,
		Position = UDim2.fromOffset(STEP_TEXT_X, 0),
		Size = UDim2.new(1, -(STEP_TEXT_X + 24), 0.5, 4),
		Parent = box,
	})
	local text = UIKit.podiumText({
		Name = "Text",
		Text = "",
		css = STEP_TEXT_CSS,
		TextColor3 = PC.Text2,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Position = UDim2.new(0, STEP_TEXT_X, 0.5, 10),
		Size = UDim2.new(1, -(STEP_TEXT_X + 24), 0, 30),
		Parent = box,
	})
	return { box = box, fill = fill, number = number, numberLabel = numberLabel, title = title, text = text }
end

-- Cette méthode permet de poser le panneau de la démo (en-tête DÉMO · étape, pastille EN BOUCLE, lecteur) sur le bloc
-- lorsque l'écran se construit.
local function buildPanel()
	local panel = PodiumPage.panel(page, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PANEL_RIGHT, 0, PANEL_TOP),
		Size = UDim2.fromOffset(PANEL_WIDTH, PANEL_HEIGHT),
	}, PANEL_CUT)
	demoHeading = UIKit.podiumText({
		Name = "Heading",
		Text = "",
		css = HEAD_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		Position = UDim2.fromOffset(PAD_X, PAD_Y),
		Size = UDim2.fromOffset(DEMO_WIDTH - 200, HEAD_HEIGHT),
		Parent = panel,
	})
	local pill = UIKit.frame({
		Name = "Loop",
		BackgroundColor3 = PC.Danger,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PAD_X, 0, PAD_Y),
		Size = UDim2.fromOffset(2 * PILL_PAD, HEAD_HEIGHT),
		Parent = panel,
	})
	local pillLabel = UIKit.podiumText({
		Name = "Label",
		Text = "EN BOUCLE",
		css = PILL_CSS,
		FontFace = PF.BodyBold,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, HEAD_HEIGHT),
		Parent = pill,
	})
	UIKit.fitWidth(pill, pillLabel, 2 * PILL_PAD)
	-- Le lecteur est dessiné en cotes de 720 px de haut : agrandi pour remplir la largeur du panneau
	demoHolder = UIKit.frame({
		Name = "DemoHolder",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(PAD_X, PAD_Y + HEAD_HEIGHT + HEAD_GAP),
		Size = UDim2.fromOffset(DemoPlayer.Size.X, DemoPlayer.Size.Y),
		Parent = panel,
	})
	UIKit.create("UIScale", { Scale = DEMO_SCALE, Parent = demoHolder })
end

-- Cette méthode permet de construire l'écran lorsque le client démarre ; `train` pose l'action d'entraînement (#345,
-- bouton principal), `replay` celle de REJOUER LE TUTORIEL (#702) ; `_onClose` n'est plus appelé (pas de RETOUR dans la
-- charte : on quitte par la barre du haut).
function LearnScreen.init(
	_onClose: () -> (),
	train: { label: string, action: () -> () }?,
	replay: { label: string, action: () -> () }?
)
	page = PodiumPage.new("LearnScreen", P.Slab.Learn, SLAB_WORD, "APPRENDRE", "Le bhop en 3 temps")
	for i = 1, 3 do
		stepViews[i] = buildStep(i)
	end
	buildPanel()
	local actions = UIKit.frame({
		Name = "Actions",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromOffset(PodiumPage.ColumnWidth, ACTION_HEIGHT),
		Parent = page.column,
	})
	UIKit.create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, ACTION_GAP),
		Parent = actions,
	})
	if train then
		local button = PodiumPage.button(page, actions, "primary", train.label, { css = 30, height = ACTION_HEIGHT })
		button.frame.LayoutOrder = 1
		button.hit.Activated:Connect(train.action)
	end
	if replay then
		local button = PodiumPage.button(page, actions, "ghost", replay.label, { css = 26, height = ACTION_HEIGHT })
		button.frame.LayoutOrder = 2
		button.hit.Activated:Connect(replay.action)
	end
end

-- Cette méthode permet d'ouvrir l'écran et de lancer la démo lorsque le joueur touche l'onglet APPRENDRE.
function LearnScreen.show()
	if not page or page.gui.Enabled then
		return
	end
	writeSteps()
	paintSteps(1)
	page.show()
	startDemo()
end

-- Cette méthode permet de masquer l'écran et de libérer la démo lorsque le joueur le quitte ou que la partie démarre.
function LearnScreen.hide()
	stopDemo()
	if page then
		page.hide()
	end
end

return LearnScreen
