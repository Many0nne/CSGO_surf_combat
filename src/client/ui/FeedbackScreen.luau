-- Écran Feedback, charte « Podium » (maquette K-Feedback, docs/ui.md « Infos, Apprendre, Feedback (charte Podium) ») :
-- fond d'encre opaque ; colonne à gauche (FEEDBACK · Signale un bug ou partage une idée, MESSAGE et son champ de 10 à
-- 500 caractères à filet jaune, ligne d'état, ENVOYER et ANNULER en bas ; envoi réussi : bandeau vert à leur place) ;
-- grand bloc rouge « FEEDBACK » à droite, carte opaque ON LIT TOUT · Discord posée dessus. Le message part au serveur
-- (FeedbackService : limites, délai, quota, réponse en gabarit français), logique inchangée ; après un envoi réussi,
-- l'écran revient seul à l'accueil.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local PodiumPage = require(script.Parent.PodiumPage)
local UIKit = require(script.Parent.UIKit)

local P = UITheme.Podium
local PC = P.Colors
local PF = P.Fonts

local FeedbackScreen = {}

local MIN_CHARS = 10
local MAX_CHARS = 500
local CLOSE_DELAY = 2 -- le message de réussite reste lisible avant le retour à l'accueil
-- Cotes de la maquette (px à 1080p, K-Feedback.html) ; colonne : relatives à son haut
local HEADER_TOP = 78 -- titre (51) + 27
local HEADER_HEIGHT = 30
local HEADER_CSS = 21
local FIELD_TOP = HEADER_TOP + HEADER_HEIGHT + 15
local FIELD_RULE = 6
local FIELD_PAD = 24
local FIELD_CSS = 26
local STATUS_CSS = 20
local STATUS_HEIGHT = 30
local ACTION_HEIGHT = 81
local ACTION_GAP = 27
local FIELD_BOTTOM = ACTION_HEIGHT + ACTION_GAP + STATUS_HEIGHT + 9
local SEND_WIDTH = 300
local CANCEL_WIDTH = 240
local BAND_CSS = 27
local BAND_PAD = 27
-- Carte Discord posée sur le bloc : 780 de large en (1050, 570), ancrée au bord droit (90 px) ; marges 36 / 42
local CARD_RIGHT = 90
local CARD_TOP = 570
local CARD_WIDTH = 780
local CARD_CUT = 36
local CARD_PAD = Vector2.new(42, 36)
local CARD_LABEL_CSS = 20
local CARD_TITLE_CSS = 45
local CARD_LINK_CSS = 24
-- Hauteur fixe (570 à 785 dans la maquette) : le coin coupé et une mise en page dans un cadre à taille automatique
-- le feraient grandir sans fin
local CARD_HEIGHT = 215
local CARD_LABEL_HEIGHT = 30
local CARD_TITLE_HEIGHT = 50
local CARD_LINK_HEIGHT = 32
local CARD_GAP = 18
local SLAB_WORD = "FEEDBACK"
local DISCORD = "discord.gg/ZwWrnVG2ar"

local page: PodiumPage.Page
local textBox: TextBox
local sendButton: PodiumPage.Button
local actions: Frame
local successBand: Frame
local successLabel: TextLabel
local statusLabel: TextLabel
local limitLabel: TextLabel
local onCloseCallback: (() -> ())?
local sending = false
local openCount = 0

-- Cette méthode permet d'afficher un message d'état sous le champ lorsque l'envoi part ou échoue ; `msg` est le
-- gabarit français (`{nom}` + `args`), traduit dans la langue du joueur.
local function setStatus(msg: string, color: Color3?, args: { [string]: any }?)
	Locale.apply(statusLabel, msg, args)
	statusLabel.TextColor3 = color or PC.Text2
end

-- Cette méthode permet de mettre à jour la limite (« 10 À 500 CARACTÈRES » champ vide, sinon « n / 500 », gris tant
-- que le message est trop court) et l'état d'ENVOYER lorsque le texte change.
local function refreshCount()
	local len = #textBox.Text
	if len == 0 then
		Locale.apply(limitLabel, "{min} À {max} CARACTÈRES", { min = MIN_CHARS, max = MAX_CHARS })
	else
		Locale.apply(limitLabel, "{n} / {max}", { n = len, max = MAX_CHARS })
	end
	local valid = len >= MIN_CHARS
	limitLabel.TextColor3 = if len > 0 and valid then PC.Text else PC.Text2
	sendButton.setEnabled(valid and not sending)
end

-- Cette méthode permet de montrer ENVOYER et ANNULER, ou le bandeau vert d'un envoi réussi à leur place, lorsque l'état
-- de l'envoi change.
local function showSuccess(message: string?, args: { [string]: any }?)
	actions.Visible = message == nil
	successBand.Visible = message ~= nil
	if message then
		Locale.apply(successLabel, message, args)
	end
end

-- Cette méthode permet de remettre l'écran à zéro (texte, envoi, statut) lorsqu'il s'ouvre.
local function resetState()
	sending = false
	textBox.Text = ""
	setStatus("")
	showSuccess(nil)
	refreshCount()
end

-- Cette méthode permet de quitter l'écran et de revenir à l'accueil lorsque le joueur annule ou que l'envoi a réussi.
local function leave()
	FeedbackScreen.hide()
	if onCloseCallback then
		onCloseCallback()
	end
end

-- Cette méthode permet d'envoyer le message au serveur lorsque le joueur clique sur ENVOYER.
local function send(sendRmt: RemoteEvent)
	if sending then
		return
	end
	local text = textBox.Text:match("^%s*(.-)%s*$")
	if #text < MIN_CHARS then
		setStatus("Message trop court (min. {n} car.).", PC.Danger, { n = MIN_CHARS })
		return
	end
	sending = true
	refreshCount()
	setStatus("Envoi…")
	sendRmt:FireServer(textBox.Text)
end

-- Cette méthode permet de poser un en-tête de la colonne (libellé Oswald 600, valeur grise à droite) lorsque l'écran
-- se construit ; renvoie la valeur.
local function header(text: string, top: number): TextLabel
	local frame = UIKit.frame({
		Name = text,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, top),
		Size = UDim2.fromOffset(PodiumPage.ColumnWidth, HEADER_HEIGHT),
		Parent = page.column,
	})
	UIKit.podiumText({
		Name = "Label",
		Text = text,
		css = HEADER_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		Size = UDim2.fromScale(0.5, 1),
		Parent = frame,
	})
	return UIKit.podiumText({
		Name = "Value",
		Text = "",
		css = HEADER_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		TextXAlignment = Enum.TextXAlignment.Right,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromScale(0.5, 1),
		Parent = frame,
	})
end

-- Cette méthode permet de construire le champ de saisie (fond de carte, filet jaune à gauche) lorsque l'écran est
-- initialisé ; il va de l'en-tête MESSAGE à la ligne d'état.
local function buildField()
	local field = UIKit.frame({
		Name = "Message",
		BackgroundColor3 = PC.Card,
		Position = UDim2.fromOffset(0, FIELD_TOP),
		Size = UDim2.new(0, PodiumPage.ColumnWidth, 1, -(FIELD_TOP + FIELD_BOTTOM)),
		Parent = page.column,
	})
	UIKit.frame({
		Name = "Rule",
		BackgroundColor3 = PC.Signal,
		Size = UDim2.new(0, FIELD_RULE, 1, 0),
		Parent = field,
	})
	textBox = UIKit.podiumText({
		className = "TextBox",
		Name = "Input",
		Text = "",
		PlaceholderText = "Ton message…",
		PlaceholderColor3 = PC.Text3,
		css = FIELD_CSS,
		TextWrapped = true,
		MultiLine = true,
		ClearTextOnFocus = false,
		TextYAlignment = Enum.TextYAlignment.Top,
		Position = UDim2.fromOffset(FIELD_RULE + FIELD_PAD, FIELD_PAD),
		Size = UDim2.new(1, -(FIELD_RULE + 2 * FIELD_PAD), 1, -2 * FIELD_PAD),
		Parent = field,
	}) :: any
	textBox:GetPropertyChangedSignal("Text"):Connect(function()
		if #textBox.Text > MAX_CHARS then
			textBox.Text = textBox.Text:sub(1, MAX_CHARS)
			return
		end
		refreshCount()
	end)
	statusLabel = UIKit.podiumText({
		Name = "Status",
		Text = "",
		css = STATUS_CSS,
		FontFace = PF.BodyBold,
		TextColor3 = PC.Text2,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -(ACTION_HEIGHT + ACTION_GAP)),
		Size = UDim2.fromOffset(PodiumPage.ColumnWidth, STATUS_HEIGHT),
		Parent = page.column,
	})
end

-- Cette méthode permet de poser ENVOYER (principal) et ANNULER, puis le bandeau vert qui les remplace après un envoi
-- réussi, en bas de la colonne lorsque l'écran est initialisé.
local function buildActions(sendRmt: RemoteEvent)
	actions = UIKit.frame({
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
		Padding = UDim.new(0, 21),
		Parent = actions,
	})
	sendButton = PodiumPage.button(page, actions, "primary", "ENVOYER", {
		css = 30,
		height = ACTION_HEIGHT,
		width = SEND_WIDTH,
	})
	sendButton.frame.LayoutOrder = 1
	sendButton.hit.Activated:Connect(function()
		send(sendRmt)
	end)
	local cancel = PodiumPage.button(page, actions, "ghost", "ANNULER", {
		css = 26,
		height = ACTION_HEIGHT,
		width = CANCEL_WIDTH,
	})
	cancel.frame.LayoutOrder = 2
	cancel.hit.Activated:Connect(leave)
	successBand = UIKit.frame({
		Name = "Success",
		BackgroundColor3 = PC.Success,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromOffset(PodiumPage.ColumnWidth, ACTION_HEIGHT),
		Visible = false,
		Parent = page.column,
	})
	successLabel = UIKit.podiumText({
		Name = "Label",
		Text = "",
		css = BAND_CSS,
		kind = "display",
		TextColor3 = PC.Ink,
		Position = UDim2.fromOffset(BAND_PAD, 0),
		Size = UDim2.new(1, -2 * BAND_PAD, 1, 0),
		Parent = successBand,
	})
end

-- Cette méthode permet de poser la carte ON LIT TOUT · Discord (coin coupé, opaque) sur le bloc lorsque l'écran est
-- initialisé ; Roblox n'ouvre pas de lien externe : l'adresse se lit ou se copie.
local function buildCard()
	local card = PodiumPage.panel(page, {
		Name = "Community",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -CARD_RIGHT, 0, CARD_TOP),
		Size = UDim2.fromOffset(CARD_WIDTH, CARD_HEIGHT),
	}, CARD_CUT)
	local inner = CARD_WIDTH - 2 * CARD_PAD.X
	UIKit.podiumText({
		Name = "Label",
		Text = "ON LIT TOUT",
		css = CARD_LABEL_CSS,
		kind = "display",
		FontFace = PF.DisplaySemi,
		TextColor3 = PC.Text2,
		Position = UDim2.fromOffset(CARD_PAD.X, CARD_PAD.Y),
		Size = UDim2.fromOffset(inner, CARD_LABEL_HEIGHT),
		Parent = card,
	})
	UIKit.podiumText({
		Name = "Title",
		Text = "SUIS LA SUITE SUR LE DISCORD",
		css = CARD_TITLE_CSS,
		kind = "display",
		Position = UDim2.fromOffset(CARD_PAD.X, CARD_PAD.Y + CARD_LABEL_HEIGHT + CARD_GAP),
		Size = UDim2.fromOffset(inner, CARD_TITLE_HEIGHT),
		Parent = card,
	})
	-- Adresse sélectionnable (TextBox non éditable) : le joueur peut la copier
	UIKit.podiumText({
		className = "TextBox",
		Name = "Address",
		Text = DISCORD,
		css = CARD_LINK_CSS,
		FontFace = PF.BodyBold,
		ClearTextOnFocus = false,
		TextEditable = false,
		Position = UDim2.fromOffset(CARD_PAD.X, CARD_PAD.Y + CARD_LABEL_HEIGHT + 2 * CARD_GAP + CARD_TITLE_HEIGHT),
		Size = UDim2.fromOffset(inner, CARD_LINK_HEIGHT),
		Parent = card,
	})
end

-- Cette méthode permet de construire l'écran et de le relier au serveur lorsque le client démarre ; `onClose` ramène à
-- l'accueil (ANNULER, envoi réussi).
function FeedbackScreen.init(onClose: () -> ())
	onCloseCallback = onClose
	local N = NetworkProtocol.Names
	local sendRmt = NetworkProtocol.getRemote(N.SEND_FEEDBACK)
	local ackRmt = NetworkProtocol.getRemote(N.FEEDBACK_ACK)

	page =
		PodiumPage.new("FeedbackScreen", P.Slab.Feedback, SLAB_WORD, "FEEDBACK", "Signale un bug ou partage une idée")
	limitLabel = header("MESSAGE", HEADER_TOP)
	buildField()
	buildActions(sendRmt)
	buildCard()

	-- Le serveur envoie un gabarit français et ses arguments (FeedbackService) : traduits ici à l'affichage
	ackRmt.OnClientEvent:Connect(function(success: boolean, message: string, args: { [string]: any }?)
		sending = false
		if success then
			setStatus("")
			showSuccess(message, args)
			textBox.Text = ""
			local session = openCount
			task.delay(CLOSE_DELAY, function()
				if page.gui.Enabled and session == openCount then
					leave()
				end
			end)
		else
			setStatus(message, PC.Danger, args)
		end
		refreshCount()
	end)

	resetState()
end

-- Cette méthode permet d'ouvrir l'écran vierge, le curseur dans le champ, lorsque le joueur clique sur FEEDBACK.
function FeedbackScreen.show()
	if not page then
		return
	end
	openCount += 1
	resetState()
	page.show()
	task.defer(function()
		textBox:CaptureFocus()
	end)
end

-- Cette méthode permet de masquer l'écran lorsque le joueur le quitte ou que la partie démarre.
function FeedbackScreen.hide()
	if page then
		page.hide()
	end
end

return FeedbackScreen
