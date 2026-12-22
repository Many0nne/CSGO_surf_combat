-- Règles pures de la fin de round en charte Podium (#792, maquettes S-Fin-Round et T-Meilleure-Action, docs/ui.md) :
-- en-tête du vainqueur, compteurs du vote, état d'une carte de map, légende du clip de la meilleure action. Testées
-- dans tests/specs/RoundEndRules.spec.luau ; RoundHUD, MapVotePanel et HighlightPlayer les appliquent.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FragmentRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("FragmentRules"))
local ParticipantRules = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ParticipantRules"))

local RoundEndRules = {}

-- Ce que l'en-tête lit de l'écran de fin composé par HUDRules.readRoundResult (RoundResultView)
type ResultView = {
	title: string,
	subtitle: string,
	winner: { score: { name: string, isBot: boolean, kills: number } }?,
}

-- En-tête de l'écran de fin : petit libellé au-dessus du nom (« BOT » pour un bot vainqueur), titre géant (nom du
-- vainqueur, ÉGALITÉ ou AUCUN VAINQUEUR), sous-titre et kills du vainqueur (gabarit et paramètres ; nil sans
-- vainqueur). Gabarits français (Locale), le nom n'est pas traduit.
export type Headline = {
	kicker: string?,
	title: string,
	subtitle: string?,
	kills: string?,
	killsArgs: { [string]: any }?,
}

-- Cette méthode permet de composer l'en-tête de l'écran de fin lorsque RoundResult arrive : nom du vainqueur en
-- majuscules sans préfixe (« BOT » au-dessus, comme la maquette), « REMPORTE LE ROUND » (« TU REMPORTES » pour le joueur
-- local) et ses kills ; égalité ou aucun vainqueur : titre seul.
function RoundEndRules.headline(view: ResultView): Headline
	local winner = view.winner
	if not winner then
		return { kicker = nil, title = view.title, subtitle = nil, kills = nil, killsArgs = nil }
	end
	local score = winner.score
	local kills, killsArgs = RoundEndRules.killsText(score.kills)
	return {
		kicker = if score.isBot then ParticipantRules.BOT_PREFIX else nil,
		title = string.upper(score.name),
		subtitle = view.subtitle,
		kills = kills,
		killsArgs = killsArgs,
	}
end

-- Cette méthode permet d'écrire un nombre de kills (« 1 KILL », « 20 KILLS » : gabarit français et paramètre, pour
-- Locale) lorsqu'un en-tête ou une légende l'affiche.
function RoundEndRules.killsText(kills: number): (string, { [string]: any })
	return if kills == 1 then "{n} KILL" else "{n} KILLS", { n = kills }
end

-- Cette méthode permet d'écrire le compteur de votes d'une carte (« 1 vote », « 3 votes », « 0 vote ») lorsque les
-- votes comptés arrivent : gabarit français et son paramètre, pour Locale.
function RoundEndRules.votesText(count: number): (string, { [string]: any }?)
	if count <= 1 then
		return "{n} vote", { n = math.max(count, 0) }
	end
	return "{n} votes", { n = count }
end

-- Cette méthode permet d'écrire le total des votes de l'en-tête du vote (« 1 VOTE », « 6 VOTES ») lorsque les votes
-- comptés arrivent. Pas de « / 8 » de la maquette : le client ne sait pas combien de joueurs votent.
function RoundEndRules.totalText(counts: { [string]: number }): (string, { [string]: any }?)
	local total = 0
	for _, count in counts do
		total += math.max(count, 0)
	end
	if total <= 1 then
		return "{n} VOTE", { n = total }
	end
	return "{n} VOTES", { n = total }
end

-- État d'une carte de map : votable (au repos), votée par le joueur, gagnante ou perdante une fois le vote fermé
export type CardState = "open" | "mine" | "winner" | "loser"

-- Cette méthode permet de donner l'état d'une carte lorsque le vote, sa fermeture ou la map gagnante changent : avant
-- la fermeture, « mine » pour le vote du joueur ; après, « winner » ou « loser ».
function RoundEndRules.cardState(name: string, mine: string?, winner: string?): CardState
	if winner then
		return if name == winner then "winner" else "loser"
	end
	return if name == mine then "mine" else "open"
end

-- Pastille d'une carte : texte (gabarit français, nil = pas de pastille) et pastille jaune (vote du joueur) ou d'encre
export type Tag = { text: string?, signal: boolean }

-- Cette méthode permet de donner la pastille d'une carte lorsque son état change : VOTER (encre) tant que le vote est
-- ouvert, TON VOTE (jaune) sur le vote du joueur et sur la gagnante qu'il a votée ; sur une perdante qu'il a votée,
-- TON VOTE en encre (le jaune reste à la gagnante) ; plus de VOTER une fois le vote fermé.
function RoundEndRules.cardTag(state: CardState, isMine: boolean): Tag
	if state == "open" then
		return { text = "VOTER", signal = false }
	end
	if state == "mine" or (state == "winner" and isMine) then
		return { text = "TON VOTE", signal = true }
	end
	if isMine then
		return { text = "TON VOTE", signal = false }
	end
	return { text = nil, signal = false }
end

-- Cette méthode permet de savoir si un clic sur une carte envoie un vote lorsque le joueur clique : seulement vote
-- ouvert et autre map que celle déjà votée (le serveur ne sait pas retirer un vote : reclic sans effet).
function RoundEndRules.castsVote(name: string, mine: string?, winner: string?): boolean
	return winner == nil and name ~= mine
end

-- Légende du clip de la meilleure action : « BOT » devant le nom pour un bot, nom en majuscules, détail « ARME · VICTIME »
-- (plusieurs kills : « ARME · N KILLS ») en gabarit français et paramètres (Locale)
export type Caption = { kicker: string?, name: string, detail: string, detailArgs: { [string]: any } }

-- Cette méthode permet de composer la légende du clip lorsqu'il démarre, d'après le tireur, son arme et ses kills
-- (`victims` : nom et drapeau bot de chaque victime, dans l'ordre).
function RoundEndRules.caption(
	killerName: string,
	killerIsBot: boolean,
	weapon: string?,
	victims: { { name: string, isBot: boolean } }
): Caption
	local armed = weapon ~= nil and weapon ~= ""
	local detail: string
	local args: { [string]: any } = { weapon = if armed then string.upper(weapon :: string) else nil }
	if #victims == 1 then
		local victim = victims[1]
		detail = if armed then "{weapon} · {victim}" else "{victim}"
		args.victim = string.upper(ParticipantRules.displayName(victim.name, victim.isBot))
	else
		detail = if armed then "{weapon} · {n} KILLS" else "{n} KILLS"
		args.n = #victims
	end
	return {
		kicker = if killerIsBot then ParticipantRules.BOT_PREFIX else nil,
		name = string.upper(killerName),
		detail = detail,
		detailArgs = args,
	}
end

-- Cette méthode permet d'écrire le décompte du vote (« 0:08 ») lorsque le bandeau est affiché.
function RoundEndRules.timerText(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	return string.format("%d:%02d", total // 60, total % 60)
end

-- Note du passage de niveau sous la jauge d'XP (#728) : gabarit français (Locale) et ses paramètres
export type LevelNote = { text: string, args: { [string]: any }? }

-- Cette méthode permet de composer la note qui suit le remplissage de la jauge lorsqu'une manche fait passer un ou
-- plusieurs niveaux : niveau atteint, puis la caisse de palier gagnée (gamme, ou leur nombre) à ouvrir au shop ; nil
-- sans passage de niveau.
function RoundEndRules.levelNote(levelBefore: number, levelAfter: number, crates: { any }): LevelNote?
	if levelAfter <= levelBefore then
		return nil
	end
	if #crates == 0 then
		return { text = "NIVEAU {n} ATTEINT", args = { n = levelAfter } }
	elseif #crates == 1 then
		return {
			text = if crates[1] == "premium"
				then "NIVEAU {n} ATTEINT · CAISSE PREMIUM À OUVRIR AU SHOP"
				else "NIVEAU {n} ATTEINT · CAISSE BASIQUE À OUVRIR AU SHOP",
			args = { n = levelAfter },
		}
	end
	return {
		text = "NIVEAU {n} ATTEINT · {count} CAISSES À OUVRIR AU SHOP",
		args = { n = levelAfter, count = #crates },
	}
end

-- Texte à gauche des fragments de caisse (#729) : gabarit français (Locale), paramètres, en jaune (`signal`) ou gris
export type FragmentNote = { text: string, args: { [string]: any }?, signal: boolean }

-- Cette méthode permet de composer le texte des fragments de l'écran de fin : gain, ou raison d'un gain nul (pas assez de
-- vrais joueurs, plafond du jour) ; libellé seul sans bilan (AFK, écriture pas encore passée).
function RoundEndRules.fragmentNote(round: FragmentRules.Round?): FragmentNote
	if round and round.gained > 0 then
		local text = if round.gained == 1 then "+{n} FRAGMENT" else "+{n} FRAGMENTS"
		return { text = text, args = { n = round.gained }, signal = true }
	elseif round and round.reason == "players" then
		return { text = "FRAGMENTS : {n} JOUEURS MINIMUM", args = { n = FragmentRules.MIN_PLAYERS }, signal = false }
	elseif round and round.reason == "cap" then
		return { text = "FRAGMENTS : MAXIMUM DU JOUR", signal = false }
	end
	return { text = "FRAGMENTS", signal = false }
end

-- Cette méthode permet de composer le texte qui remplace le gain lorsque la dixième pastille s'allume.
function RoundEndRules.fragmentCrateNote(crates: number): FragmentNote
	local text = if crates == 1 then "+{n} CAISSE À OUVRIR AU SHOP" else "+{n} CAISSES À OUVRIR AU SHOP"
	return { text = text, args = { n = crates }, signal = true }
end

-- Cette méthode permet de lister les nombres de pastilles allumées, du début à la fin de l'animation, d'après les fragments
-- restants (`count`), le gain et les caisses données : une pastille par fragment, remise à zéro après la dixième.
function RoundEndRules.fragmentSteps(count: number, gained: number, crates: number): { number }
	local per = FragmentRules.PER_CRATE
	local before = math.max(count + crates * per - gained, 0)
	local steps = { math.min(before, per) }
	for value = before + 1, before + gained do
		table.insert(steps, if crates > 0 then (value - 1) % per + 1 else math.min(value, per))
	end
	if steps[#steps] ~= math.min(count, per) then
		table.insert(steps, math.min(count, per))
	end
	return steps
end

return RoundEndRules
