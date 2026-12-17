-- Règles pures de l'écran Feedback refait (#772, étape 4 ; sources/Feedback.dc.html) : compteur de caractères sans les
-- espaces de début et de fin, ENVOYER disponible à partir de 10, note « Encore {n} caractères ». Sans Instance ni
-- service. Testées sous Lune (tests/specs/FeedbackRules.spec.luau). Les limites du serveur (FeedbackService : 10 à 500
-- octets une fois rogné, délai entre deux envois, 5 par semaine) ne changent pas.
local FeedbackRules = {}

FeedbackRules.MIN_CHARS = 10
FeedbackRules.MAX_CHARS = 500
-- Durée d'un message ponctuel à la place de la phrase sous le titre (SPEC section 5)
FeedbackRules.NOTICE_TIME = 4
-- Texte affiché après un envoi réussi (le serveur répond toujours son propre gabarit, remplacé côté client)
FeedbackRules.SENT_TEXT = "Merci, ton message est envoyé."
FeedbackRules.REMAINING_TEXT = "Encore {n} caractères"

-- Cette méthode permet de retirer les espaces de début et de fin d'un message lorsqu'il est compté ou envoyé (même
-- rognage que le serveur).
function FeedbackRules.trim(text: string): string
	return (string.match(text, "^%s*(.-)%s*$")) or ""
end

-- Cette méthode permet de compter les caractères d'un message lorsqu'il change : sans les espaces de début et de fin,
-- une lettre accentuée compte pour un.
function FeedbackRules.count(text: string): number
	local trimmed = FeedbackRules.trim(text)
	return utf8.len(trimmed) or #trimmed
end

-- Cette méthode permet de savoir si ENVOYER est disponible lorsque le message change : 10 caractères au moins, hors
-- espaces de début et de fin, et aucun envoi en cours.
function FeedbackRules.canSend(text: string, sending: boolean): boolean
	return not sending and FeedbackRules.count(text) >= FeedbackRules.MIN_CHARS
end

-- Cette méthode permet de donner la note sous le champ lorsque le message change : « Encore {n} caractères » entre 1 et
-- 9 caractères, rien sinon (champ vide ou assez long) ; renvoie le gabarit français et ses arguments.
function FeedbackRules.note(text: string): (string?, { [string]: any }?)
	local count = FeedbackRules.count(text)
	if count == 0 or count >= FeedbackRules.MIN_CHARS then
		return nil, nil
	end
	return FeedbackRules.REMAINING_TEXT, { n = FeedbackRules.MIN_CHARS - count }
end

-- Cette méthode permet d'écrire le compteur « n / 500 » lorsque le message change.
function FeedbackRules.counterText(text: string): string
	return FeedbackRules.count(text) .. " / " .. FeedbackRules.MAX_CHARS
end

return FeedbackRules
