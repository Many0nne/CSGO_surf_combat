-- Écran Infos, charte « Podium » (maquette I-Infos, docs/ui.md « Infos, Apprendre, Feedback (charte Podium) ») : fond
-- d'encre opaque ; colonne à gauche (INFOS · Tout sur Surf FFA, une ligne par rubrique : COMMANDES, CRÉDITS, À PROPOS,
-- la rubrique ouverte en jaune ; carte SURF FFA · COMBAT DE SURF en bas) ; grand bloc vert « INFOS » à droite, panneau
-- opaque à coin coupé posé dessus avec la rubrique : lignes « touche en keycap → action » (COMMANDES, composées depuis
-- KeyBindings et les réglages du joueur, #290), cartes PHYSIQUE et MODÈLES 3D (CRÉDITS), Discord (À PROPOS). L'explication du bhop et
-- sa démo sont dans l'écran Apprendre (#285, LearnScreen).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("UITheme"))
local LocalSettings = require(script.Parent.Parent.systems.settings.LocalSettings)
local InfosContext = require(script.Parent.InfosContext)
local InfosRules = require(script.Parent.InfosRules)
local PodiumPage = require(script.Parent.PodiumPage)
local PodiumRules = require(script.Parent.PodiumRules)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local InfosScreen = {}

-- Cotes de la maquette (px à 1080p, I-Infos.html)
local TAB_HEIGHT = 87
local TAB_PITCH = 96 -- 87 + 9
local TAB_CSS = 32
local CARD_PAD = Vector2.new(27, 24)
local CARD_RULE = 6
local CARD_LABEL_CSS = 20
local CARD_TEXT_CSS = 22
local CARD_HEIGHT = 118
-- Panneau : ancré au bord droit (60 px), du haut (144) au bas (36), 918 de large, marges 36 / 42
local PANEL_RIGHT = 60
local PANEL_TOP = 144
local PANEL_BOTTOM = 36
local PANEL_WIDTH = 918
local PANEL_CUT = 42
local PAD_X = 42
local PAD_Y = 36
local HEAD_CSS = 42
local HEAD_HEIGHT = 62
local CONTENT_TOP = PAD_Y + HEAD_HEIGHT + 21
local CONTENT_WIDTH = PANEL_WIDTH - 2 * PAD_X
-- Place des lignes de COMMANDES à 1080p (900 - 2 x 36 - 62 - 21) : elles tiennent sans défilement
local CONTENT_HEIGHT = 900 - 2 * PAD_Y - HEAD_HEIGHT - 21
-- COMMANDES : lignes de 84 px (réduites si toutes ne tiennent pas, 56 au moins), touche dans une colonne de 210 px
local KEY_ROW = 84
local KEY_ROW_MIN = 56
local KEY_COLUMN = 210
local KEY_GAP = 27
local KEY_HEIGHT = 45
local KEY_PAD = 15
local KEY_CSS = 20
local ACTION_CSS = 24
local RULE = 1.5
local RULE_TRANSPARENCY = 0.92
-- CRÉDITS : une carte à filet vert par crédit ; À PROPOS : phrase et adresse du Discord
local CREDIT_PAD = 33
local CREDIT_LABEL_CSS = 20
local CREDIT_TEXT_CSS = 33
-- Hauteur fixe de la carte (33 + libellé 30 + 12 + texte 44 + 33) : un filet en Scale dans un cadre à taille
-- automatique le fait grandir sans fin (piège de docs/ui.md)
local CREDIT_LABEL_HEIGHT = 30
local CREDIT_TEXT_HEIGHT = 44
local CREDIT_HEIGHT = 2 * CREDIT_PAD + CREDIT_LABEL_HEIGHT + 12 + CREDIT_TEXT_HEIGHT
-- Ligne d'appoint d'un crédit (licence, adresse) sous son texte, et écart entre deux cartes
local CREDIT_DETAIL_CSS = 22
local CREDIT_DETAIL_HEIGHT = 32
local CREDIT_GAP = 24
local ABOUT_TEXT_CSS = 33
local ABOUT_ADDRESS_CSS = 26
local SLAB_WORD = "INFOS"
local DISCORD = "discord.gg/ZwWrnVG2ar"

-- Crédits affichés. Un modèle CC BY doit citer titre, auteur, licence et modifications (SOURCE.md de son asset)
type Credit = { label: string, text: string, detail: string? }
local CREDITS: { Credit } = {
	{ label = "PHYSIQUE", text = "Physique inspirée du Source SDK (surf de CS:GO)." },
	{
		label = "MODÈLES 3D",
		text = "« Karambit CS:GO » par Davidgnl7, modifié.",
		detail = "Licence CC BY 4.0 · sketchfab.com/Davidgnl7",
	},
	{
		label = "MODÈLES 3D",
		text = "« Butterfly Knife NOX Balisong »",
		detail = "Par Frobin_G, modifié · CC BY 4.0 · sketchfab.com/frobin",
	},
}

-- Rubriques de la colonne, dans l'ordre de la maquette ; `sub` : texte d'appoint à droite de la ligne
type Section = { title: string, sub: string?, kind: "keys" | "credits" | "about" }
local SECTIONS: { Section } = {
	{ title = "COMMANDES", kind = "keys" },
	{ title = "CRÉDITS", sub = "Physique, modèles 3D", kind = "credits" },
	{ title = "À PROPOS", sub = "Discord", kind = "about" },
}

local page: PodiumPage.Page
local panel: Frame
local heading: TextLabel
local content: Frame
local rows: { PodiumPage.ListRow } = {}
local selected = 1

-- Cette méthode permet de vider le contenu du panneau (mise en page comprise) lorsqu'une rubrique s'affiche à la place
-- d'une autre.
local function clearContent()
	for _, child in content:GetChildren() do
		child:Destroy()
	end
end

-- Cette méthode permet de poser un texte de la maquette dans le panneau lorsqu'une rubrique est remplie (à la ligne par
-- défaut) ; renvoie le texte.
local function addText(props: { [string]: any }): TextLabel
	props.Parent = props.Parent or content
	if props.TextWrapped == nil then
		props.TextWrapped = true
	end
	props.TextYAlignment = props.TextYAlignment or Enum.TextYAlignment.Top
	return UIKit.podiumText(props)
end

-- Cette méthode permet de remplir COMMANDES (une ligne « touche en keycap → action » par raccourci, sur un filet) lorsque
-- la rubrique s'affiche ou que les touches changent ; écrit aussi le nombre de raccourcis dans la colonne.
local function renderKeys()
	local list = InfosRules.commandRows(InfosContext.compose())
	local height = PodiumRules.fitRows(#list, CONTENT_HEIGHT, KEY_ROW, KEY_ROW_MIN)
	for i, entry in list do
		local row = UIKit.frame({
			Name = "Key" .. i,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(0, (i - 1) * height),
			Size = UDim2.fromOffset(CONTENT_WIDTH, height),
			Parent = content,
		})
		UIKit.frame({
			Name = "Rule",
			BackgroundColor3 = PC.Text,
			BackgroundTransparency = RULE_TRANSPARENCY,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, RULE),
			Parent = row,
		})
		local holder = UIKit.frame({
			Name = "KeyColumn",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.fromScale(0, 0.5),
			Size = UDim2.fromOffset(KEY_COLUMN, KEY_HEIGHT),
			Parent = row,
		})
		local _, cap = PodiumPage.keycap(holder, { css = KEY_CSS, height = KEY_HEIGHT, pad = KEY_PAD, min = 0 })
		-- Libellé de touche français (CLIC GAUCHE, ESPACE…) ou lettre du clavier du joueur, traduit à l'affichage
		InfosContext.apply(cap, entry.key, entry.keyArgs)
		addText({
			Name = "Action",
			Text = entry.action,
			css = ACTION_CSS,
			FontFace = PF.BodyBold,
			TextWrapped = false,
			TextYAlignment = Enum.TextYAlignment.Center,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Position = UDim2.fromOffset(KEY_COLUMN + KEY_GAP, 0),
			Size = UDim2.new(1, -(KEY_COLUMN + KEY_GAP), 1, 0),
			Parent = row,
		})
	end
	InfosContext.apply(rows[1].sub, "{n} raccourcis", { n = #list })
end

-- Cette méthode permet de poser la carte d'un crédit (filet vert, libellé, texte, ligne d'appoint éventuelle) à la hauteur
-- `top` lorsque CRÉDITS s'affiche ; renvoie la hauteur de la carte.
local function addCredit(credit: Credit, top: number): number
	local height = CREDIT_HEIGHT + (if credit.detail then CREDIT_DETAIL_HEIGHT else 0)
	local card = UIKit.frame({
		Name = "Credit",
		BackgroundColor3 = PC.Card,
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.fromOffset(CONTENT_WIDTH, height),
		Parent = content,
	})
	UIKit.frame({
		Name = "Rule",
		BackgroundColor3 = P.Slab.Infos,
		Size = UDim2.new(0, CARD_RULE, 1, 0),
		Parent = card,
	})
	addText({
		Name = "Label",
		Text = credit.label,
		css = CREDIT_LABEL_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		Position = UDim2.fromOffset(CARD_RULE + CREDIT_PAD, CREDIT_PAD),
		Size = UDim2.new(1, -(CARD_RULE + 2 * CREDIT_PAD), 0, CREDIT_LABEL_HEIGHT),
		Parent = card,
	})
	addText({
		Name = "Text",
		Text = credit.text,
		css = CREDIT_TEXT_CSS,
		FontFace = PF.BodyBold,
		Position = UDim2.fromOffset(CARD_RULE + CREDIT_PAD, CREDIT_PAD + CREDIT_LABEL_HEIGHT + 12),
		Size = UDim2.new(1, -(CARD_RULE + 2 * CREDIT_PAD), 0, CREDIT_TEXT_HEIGHT),
		Parent = card,
	})
	if credit.detail then
		addText({
			Name = "Detail",
			Text = credit.detail,
			css = CREDIT_DETAIL_CSS,
			TextColor3 = PC.SubText,
			Position = UDim2.fromOffset(
				CARD_RULE + CREDIT_PAD,
				CREDIT_PAD + CREDIT_LABEL_HEIGHT + 12 + CREDIT_TEXT_HEIGHT
			),
			Size = UDim2.new(1, -(CARD_RULE + 2 * CREDIT_PAD), 0, CREDIT_DETAIL_HEIGHT),
			Parent = card,
		})
	end
	return height
end

-- Cette méthode permet de remplir CRÉDITS (une carte par crédit, de haut en bas) lorsque la rubrique s'affiche.
local function renderCredits()
	local top = 0
	for _, credit in CREDITS do
		top += addCredit(credit, top) + CREDIT_GAP
	end
end

-- Cette méthode permet de remplir À PROPOS (phrase, adresse du Discord à sélectionner) lorsque la rubrique s'affiche ;
-- Roblox n'ouvre pas de lien externe : l'adresse se lit ou se copie, il n'y a pas de bouton.
local function renderAbout()
	UIKit.create(
		"UIListLayout",
		{ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 27), Parent = content }
	)
	addText({
		Name = "Text",
		Text = "Envie de donner ton avis ou de filer un coup de main ? Rejoins le Discord.",
		css = ABOUT_TEXT_CSS,
		FontFace = PF.BodyBold,
		LineHeight = 1.2,
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromScale(1, 0),
		LayoutOrder = 1,
	})
	-- Adresse sélectionnable (TextBox non éditable) : le joueur peut la copier
	UIKit.podiumText({
		className = "TextBox",
		Name = "Address",
		Text = DISCORD,
		css = ABOUT_ADDRESS_CSS,
		kind = "display",
		ClearTextOnFocus = false,
		TextEditable = false,
		Size = UDim2.new(1, 0, 0, 44),
		LayoutOrder = 2,
		Parent = content,
	})
end

-- Cette méthode permet d'afficher la rubrique choisie (ligne marquée, titre et contenu du panneau) lorsque le joueur
-- clique dessus, rouvre l'écran ou change ses touches.
local function selectTab(index: number)
	selected = index
	for i, row in rows do
		row.setActive(i == index)
	end
	local section = SECTIONS[index]
	InfosContext.apply(heading, section.title)
	clearContent()
	if section.kind == "keys" then
		renderKeys()
	elseif section.kind == "credits" then
		renderCredits()
	else
		renderAbout()
	end
end

-- Cette méthode permet de poser la carte SURF FFA · COMBAT DE SURF (filet jaune, mots du lobby) en bas de la colonne
-- lorsque l'écran se construit.
local function buildCard()
	local card = UIKit.frame({
		Name = "Card",
		BackgroundColor3 = PC.Card,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromOffset(PodiumPage.ColumnWidth, CARD_HEIGHT),
		Parent = page.column,
	})
	UIKit.frame({
		Name = "Rule",
		BackgroundColor3 = PC.Signal,
		Size = UDim2.new(0, CARD_RULE, 1, 0),
		Parent = card,
	})
	UIKit.podiumText({
		Name = "Label",
		Text = "SURF FFA · COMBAT DE SURF",
		css = CARD_LABEL_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Signal,
		Position = UDim2.fromOffset(CARD_RULE + CARD_PAD.X, CARD_PAD.Y),
		Size = UDim2.new(1, -(CARD_RULE + 2 * CARD_PAD.X), 0, 30),
		Parent = card,
	})
	UIKit.podiumText({
		Name = "Text",
		Text = "Chacun pour soi sur des rampes de surf, à l'AWP et au couteau.",
		css = CARD_TEXT_CSS,
		TextColor3 = PC.SubText,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(CARD_RULE + CARD_PAD.X, CARD_PAD.Y + 39),
		Size = UDim2.new(1, -(CARD_RULE + 2 * CARD_PAD.X), 0, 31),
		Parent = card,
	})
end

-- Cette méthode permet de construire l'écran, ses rubriques et son panneau lorsque le client démarre ; `_onClose` n'est
-- plus appelé (pas de RETOUR dans la charte : on quitte par la barre du haut).
function InfosScreen.init(_onClose: () -> ())
	page = PodiumPage.new("InfosScreen", P.Slab.Infos, SLAB_WORD, "INFOS", "Tout sur Surf FFA")
	for i, section in SECTIONS do
		local row = PodiumPage.listRow(page, {
			name = section.title,
			top = PodiumPage.ListTop + (i - 1) * TAB_PITCH,
			height = TAB_HEIGHT,
			css = TAB_CSS,
		})
		if section.sub then
			InfosContext.apply(row.sub, section.sub)
		end
		row.hit.Activated:Connect(function()
			selectTab(i)
		end)
		rows[i] = row
	end
	buildCard()
	panel = PodiumPage.panel(page, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PANEL_RIGHT, 0, PANEL_TOP),
		Size = UDim2.new(0, PANEL_WIDTH, 1, -(PANEL_TOP + PANEL_BOTTOM)),
	}, PANEL_CUT)
	heading = UIKit.podiumText({
		Name = "Heading",
		Text = "",
		css = HEAD_CSS,
		kind = "display",
		Position = UDim2.fromOffset(PAD_X, PAD_Y),
		Size = UDim2.fromOffset(CONTENT_WIDTH, HEAD_HEIGHT),
		Parent = panel,
	})
	content = UIKit.frame({
		Name = "Content",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(PAD_X, CONTENT_TOP),
		Size = UDim2.new(0, CONTENT_WIDTH, 1, -(CONTENT_TOP + PAD_Y)),
		Parent = panel,
	})

	-- Touches d'armes, molette ou touche du HUD changées dans Réglages pendant que Infos est ouvert : la rubrique se
	-- recompose ; les autres réglages ne touchent pas l'écran.
	local initial = LocalSettings.get()
	local shownSlotKeys, shownWheel, shownHudKey = table.concat(initial.slotKeys, ","), initial.wheel, initial.hudKey
	LocalSettings.onChanged(function(settings)
		local slotKeys = table.concat(settings.slotKeys, ",")
		if slotKeys == shownSlotKeys and settings.wheel == shownWheel and settings.hudKey == shownHudKey then
			return
		end
		shownSlotKeys, shownWheel, shownHudKey = slotKeys, settings.wheel, settings.hudKey
		selectTab(selected)
	end)

	selectTab(1)
end

-- Cette méthode permet d'ouvrir l'écran sur la dernière rubrique consultée lorsque le joueur clique sur INFOS.
function InfosScreen.show()
	if not page or page.gui.Enabled then
		return
	end
	page.show()
	selectTab(selected)
end

-- Cette méthode permet de masquer l'écran lorsque le joueur le quitte ou que la partie démarre.
function InfosScreen.hide()
	if page then
		page.hide()
	end
end

return InfosScreen
