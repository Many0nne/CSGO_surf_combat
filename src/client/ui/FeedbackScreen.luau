-- Feedback, refait en #772 étape 4 (docs/ui.md « Réglages, Infos, Apprendre, Feedback » ; images
-- docs/ui/refonte/ecrans/Feedback.png, Feedback-Rempli.png ; cotes sources/Feedback.dc.html). Page simple (ReadingPage,
-- bloc à x = 320) : titre, phrase, champ de 640 x 260, « Encore {n} caractères » et « n / 500 » dessous, ENVOYER en bas
-- (seul bouton ambre, indisponible tant que le message n'a pas 10 caractères hors espaces de début et de fin). Après
-- l'envoi, « Merci, ton message est envoyé. » remplace la phrase 4 s, le champ se vide et on reste sur la page ; un
-- refus du serveur (délai, limite par semaine) s'affiche au même endroit. Règles pures : FeedbackRules ; limites :
-- FeedbackService (serveur, inchangé).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Locale = require(Shared:WaitForChild("Locale"))
local NetworkProtocol = require(Shared:WaitForChild("NetworkProtocol"))
local UITheme = require(Shared:WaitForChild("UITheme"))
local FeedbackRules = require(script.Parent.FeedbackRules)
local ReadingPage = require(script.Parent.ReadingPage)
local UIKit = require(script.Parent.UIKit)

local C = UITheme.Colors
local F = UITheme.Fonts
local TS = UITheme.TextSize
local L = ReadingPage.L
local Rules = FeedbackRules

local FeedbackScreen = {}

local HINT = "Signale un bug ou partage une idée"

-- Cotes en px de maquette (sources/Feedback.dc.html)
-- stylua: ignore
local G = {
	Top          = 92,  -- titre, ligne de 76
	TitleHeight  = 76,
	HintGap      = 4,   -- phrase, ligne de 30
	HintHeight   = 30,
	FieldGap     = 20,
	Width        = 640,
	FieldHeight  = 260,
	FieldPadding = 16,
	FieldVeil    = 0.25, -- Veil à 0,75
	NoteGap      = 8,   -- note et compteur, ligne de 24
	NoteHeight   = 24,
}
local HINT_Y = G.Top + G.TitleHeight + G.HintGap
local FIELD_Y = HINT_Y + G.HintHeight + G.FieldGap
local NOTE_Y = FIELD_Y + G.FieldHeight + G.NoteGap

local page: ReadingPage.Page
local textBox: TextBox
local hint: TextLabel
local note: TextLabel
local counter: TextLabel
local sendButton: UIKit.Control
local sending = false
local noticeGeneration = 0

-- Cette méthode permet de remettre la phrase sous le titre lorsqu'un message ponctuel expire ou que l'écran s'ouvre.
local function restoreHint()
	noticeGeneration += 1
	Locale.apply(hint, HINT)
end

-- Cette méthode permet de remplacer la phrase sous le titre par un message (gabarit français `{nom}` + `args`, traduit)
-- lorsque l'envoi part ou que le serveur répond ; `timed` : la phrase revient après 4 s (SPEC section 5).
local function flash(text: string, args: { [string]: any }?, timed: boolean)
	noticeGeneration += 1
	local generation = noticeGeneration
	Locale.apply(hint, text, args)
	if timed then
		task.delay(Rules.NOTICE_TIME, function()
			if generation == noticeGeneration then
				restoreHint()
			end
		end)
	end
end

-- Cette méthode permet de mettre à jour la note, le compteur et ENVOYER lorsque le texte change ou qu'un envoi finit.
local function refresh()
	local text = textBox.Text
	local noteText, noteArgs = Rules.note(text)
	if noteText then
		Locale.apply(note, noteText, noteArgs)
	else
		Locale.apply(note, "")
	end
	counter.Text = Rules.counterText(text)
	sendButton.setEnabled(Rules.canSend(text, sending))
end

-- Cette méthode permet d'envoyer le message au serveur lorsque le joueur clique ENVOYER (rien si le message est trop
-- court ou qu'un envoi est en cours).
local function send(sendRmt: RemoteEvent)
	if not Rules.canSend(textBox.Text, sending) then
		return
	end
	sending = true
	refresh()
	flash("Envoi…", nil, false)
	sendRmt:FireServer(textBox.Text)
end

-- Cette méthode permet de construire le champ de saisie (voile à 0,75, 16 px de marge, Titillium 20) lorsque l'écran est
-- initialisé ; le texte est limité à 500 octets comme le serveur.
local function buildField(block: Frame)
	local field = UIKit.frame({
		Name = "Message",
		Position = UDim2.fromOffset(L.SimpleX, FIELD_Y),
		Size = UDim2.fromOffset(G.Width, G.FieldHeight),
		BackgroundColor3 = C.Veil,
		BackgroundTransparency = G.FieldVeil,
		Parent = block,
	})
	textBox = UIKit.create("TextBox", {
		Name = "Input",
		Position = UDim2.fromOffset(G.FieldPadding, G.FieldPadding),
		Size = UDim2.new(1, -2 * G.FieldPadding, 1, -2 * G.FieldPadding),
		BackgroundTransparency = 1,
		Text = "",
		PlaceholderColor3 = C.TextSoft,
		TextColor3 = C.Bone,
		FontFace = F.Body,
		TextSize = TS.PhraseMax,
		LineHeight = 1.06,
		TextWrapped = true,
		MultiLine = true,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = field,
	})
	Locale.apply(textBox, "Ton message (10 à 500 caractères)…", nil, "PlaceholderText")
	textBox:GetPropertyChangedSignal("Text"):Connect(function()
		if #textBox.Text > Rules.MAX_CHARS then
			textBox.Text = string.sub(textBox.Text, 1, Rules.MAX_CHARS)
			return
		end
		refresh()
	end)
end

-- Cette méthode permet de construire la note (à gauche) et le compteur (à droite) sous le champ, en TextSoft, lorsque
-- l'écran est initialisé.
local function buildNotes(block: Frame)
	local props = {
		FontFace = F.Body,
		TextSize = TS.Detail,
		TextColor3 = C.TextSoft,
		Position = UDim2.fromOffset(L.SimpleX, NOTE_Y),
		Size = UDim2.fromOffset(G.Width, G.NoteHeight),
		Parent = block,
	}
	note = UIKit.text(props)
	note.Name = "Note"
	counter = UIKit.text(props)
	counter.Name = "Counter"
	counter.TextXAlignment = Enum.TextXAlignment.Right
end

-- Cette méthode permet de construire l'écran et de le relier au serveur lorsque le client démarre.
function FeedbackScreen.init()
	local N = NetworkProtocol.Names
	local sendRmt = NetworkProtocol.getRemote(N.SEND_FEEDBACK)
	local ackRmt = NetworkProtocol.getRemote(N.FEEDBACK_ACK)

	page = ReadingPage.new("FeedbackScreen", 2)
	local block = page.block
	local _, setTitle = ReadingPage.title(block, UDim2.fromOffset(L.SimpleX, G.Top), G.Width, TS.NameMin, G.TitleHeight)
	setTitle("FEEDBACK")
	hint = UIKit.text({
		Name = "Hint",
		FontFace = F.BodySemi,
		TextSize = TS.PhraseMax,
		TextColor3 = C.Bone,
		Position = UDim2.fromOffset(L.SimpleX, HINT_Y),
		Size = UDim2.fromOffset(G.Width, G.HintHeight),
		Parent = block,
	})
	restoreHint()
	buildField(block)
	buildNotes(block)
	local row = ReadingPage.buttonRow(block, L.SimpleX)
	sendButton = UIKit.primaryButton(row, "ENVOYER", { Name = "Send", LayoutOrder = 1 })
	Locale.apply(sendButton.Instance, "ENVOYER")
	sendButton.onActivated(function()
		send(sendRmt)
	end)

	-- Le serveur envoie un gabarit français et ses arguments (FeedbackService) : un refus est traduit ici à l'affichage ;
	-- une réussite affiche le texte de la refonte à la place du sien
	ackRmt.OnClientEvent:Connect(function(success: boolean, message: string, args: { [string]: any }?)
		sending = false
		if success then
			textBox.Text = ""
			flash(Rules.SENT_TEXT, nil, true)
		else
			flash(message, args, true)
		end
		refresh()
	end)
	refresh()
end

-- Cette méthode permet d'ouvrir l'écran vierge, le curseur dans le champ, lorsque le joueur choisit Feedback.
function FeedbackScreen.show()
	if not page or page.isShown() then
		return
	end
	if not sending then
		textBox.Text = ""
		restoreHint()
	end
	refresh()
	page.show()
	task.defer(function()
		textBox:CaptureFocus()
	end)
end

-- Cette méthode permet de masquer l'écran lorsque le joueur le quitte ou que la partie démarre.
function FeedbackScreen.hide()
	if page and page.isShown() then
		page.hide()
	end
end

return FeedbackScreen
