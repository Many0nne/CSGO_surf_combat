-- Apprendre (#285), refait en #772 étape 4 (docs/ui.md « Réglages, Infos, Apprendre, Feedback » ; image
-- docs/ui/refonte/ecrans/Apprendre.png ; cotes sources/Apprendre.dc.html). Page simple (ReadingPage, bloc à x = 320) :
-- démo rejouée dans le moteur (DemoPlayer, 640 x 360 comme avant : touches, souris et vitesse synchronisées), puis
-- dessous le nom du geste en capitales et sa phrase aux touches du joueur ; en bas, S'ENTRAÎNER (#345, seul bouton ambre :
-- serveur d'entraînement partagé) et REJOUER LE TUTORIEL (#702). Pas de RETOUR : la barre du haut suffit. Une seule
-- démo (bhop) : pas de sélecteur. Le lecteur (copie de la map comprise) n'existe que tant que la page est affichée.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local DemoPlayer = require(script.Parent.DemoPlayer)
local InfosContext = require(script.Parent.InfosContext)
local InfosRules = require(script.Parent.InfosRules)
local ReadingPage = require(script.Parent.ReadingPage)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local L = ReadingPage.L

local LearnScreen = {}

-- Cotes en px de maquette (sources/Apprendre.dc.html)
-- stylua: ignore
local G = {
	PlayerY       = 92,  -- lecteur de 640 x 360
	TitleY        = 476, -- nom du geste, ligne de 76
	TitleHeight   = 76,
	CaptionGap    = 4,   -- phrase, ligne de 30
	CaptionHeight = 30,
	Width         = 920,
	ReplayWidth   = 280, -- REJOUER LE TUTORIEL, plus large que les 220 px d'un bouton
}

local page: ReadingPage.Page
local holder: Frame
local setTitle: (fr: string) -> ()
local caption: TextLabel
local demo: DemoPlayer.Demo? -- lecteur, détruit dès que la page se ferme

-- Cette méthode permet d'arrêter la démo et de libérer son lecteur (copie de la map comprise) lorsque le joueur quitte
-- la page.
local function stopDemo()
	if demo then
		demo.destroy()
		demo = nil
	end
end

-- Cette méthode permet de poser le lecteur, le nom du geste et sa phrase (touches du clavier du joueur) puis de lancer
-- la démo lorsque la page s'ouvre.
local function render()
	stopDemo()
	local clips = InfosRules.demoClips(InfosContext.compose())
	local clip = clips[1]
	if not clip then
		return
	end
	local ids = {}
	for i, other in clips do
		ids[i] = other.id
	end
	local player = DemoPlayer.new(holder, 0, ids, false, true)
	demo = player
	setTitle(clip.title)
	InfosContext.apply(caption, clip.caption, clip.captionArgs)
	player.play(clip.id, clip.title, clip.caption, clip.captionArgs)
end

-- Cette méthode permet de construire la page lorsque le client démarre ; `train` pose S'ENTRAÎNER (#345, bouton
-- principal), `replay` REJOUER LE TUTORIEL (#702, absent sur le serveur d'entraînement).
function LearnScreen.init(train: { label: string, action: () -> () }?, replay: { label: string, action: () -> () }?)
	page = ReadingPage.new("LearnScreen", 2)
	local block = page.block
	holder = UIKit.frame({
		Name = "DemoHolder",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(L.SimpleX, G.PlayerY),
		Size = UDim2.fromOffset(DemoPlayer.Size.X, DemoPlayer.Size.Y),
		Parent = block,
	})
	local _, titleSetter =
		ReadingPage.title(block, UDim2.fromOffset(L.SimpleX, G.TitleY), G.Width, TS.NameMin, G.TitleHeight)
	setTitle = titleSetter
	caption = UIKit.text({
		Name = "Caption",
		FontFace = F.BodySemi,
		TextSize = TS.PhraseMax,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(L.SimpleX, G.TitleY + G.TitleHeight + G.CaptionGap),
		Size = UDim2.fromOffset(G.Width, G.CaptionHeight),
		Parent = block,
	})
	local row = ReadingPage.buttonRow(block, L.SimpleX)
	if train then
		-- 220 px au moins ; « QUITTER L'ENTRAÎNEMENT » (serveur d'entraînement) élargit le bouton plutôt que de déborder
		local button = UIKit.primaryButton(row, train.label, {
			Name = "Train",
			LayoutOrder = 1,
			AutomaticSize = Enum.AutomaticSize.X,
		})
		UIKit.padding(button.Instance, 0, 20, 0, 20)
		Locale.apply(button.Instance, train.label)
		button.onActivated(train.action)
	end
	if replay then
		local button = UIKit.secondaryButton(row, replay.label, {
			Name = "Replay",
			LayoutOrder = 2,
			Size = UDim2.fromOffset(G.ReplayWidth, UIKit.KIT.ButtonSize.Y),
		})
		Locale.apply(button.Instance, replay.label)
		button.onActivated(replay.action)
	end
end

-- Cette méthode permet d'ouvrir la page et de lancer la démo lorsque le joueur choisit Apprendre.
function LearnScreen.show()
	if not page or page.isShown() then
		return
	end
	render()
	page.show()
end

-- Cette méthode permet de masquer la page et de libérer la démo lorsque le joueur la quitte ou que la partie démarre.
function LearnScreen.hide()
	stopDemo()
	if page and page.isShown() then
		page.hide()
	end
end

return LearnScreen
