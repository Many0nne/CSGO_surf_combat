-- stylua: ignore start
-- Règles pures des fragments de caisse (#729, docs/economie.md « Fragments de caisse ») : fragments gagnés selon la place
-- parmi les vrais joueurs en fin de manche, minimum de vrais joueurs, plafond par jour UTC, conversion de PER_CRATE
-- fragments en une caisse basique en attente (`progress.crates.basic`, ouverte au shop comme une caisse de palier), format
-- enregistré (clé `progress.fragments`, schéma 7). Utilisées par le serveur (LevelService, LevelRules), testées
-- (tests/specs/FragmentRules.spec.luau), simulées (tools/economy/simulate_fragments.luau).
--
-- Comme l'XP, les fragments ne se vendent jamais (Robux, gemmes) : sinon la caisse qu'ils donnent redevient un objet
-- aléatoire payant (docs/economie.md).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EconomyRules = require(ReplicatedStorage.Shared.EconomyRules)

local FragmentRules = {}

-- Fragments enregistrés : `count` pas encore convertis, `today` gagnés pendant le jour UTC `day` (plafond)
export type Fragments = { count: number, day: number, today: number }
-- Bilan d'une manche d'un joueur, mesuré par le serveur (DollarGains) : manche jouée (#401, AFK exclu), kills, place parmi
-- les humains dont la manche est jouée (nil sans score), nombre de ces humains, lui compris
export type Summary = { played: boolean, playerKills: number, botKills: number, place: number?, players: number? }
-- Fragments à créditer avec une manche, et leur jour UTC
export type Gain = { amount: number, day: number }
-- Résultat d'un crédit : fragments ajoutés (plafond du jour déduit), caisses basiques données
export type Applied = { gained: number, crates: number }

-- Bilan de la manche publié au client : fragments ajoutés, caisses données, raison d'un gain nul (`players` : pas assez de
-- vrais joueurs, `cap` : plafond du jour)
export type Round = { gained: number, crates: number, reason: string? }

-- Barème B, validé par l'utilisateur le 22/12/2026 (simulation : docs/economie.md)
FragmentRules.BY_PLACE    = { 4, 3, 2 } -- 1er, 2e, 3e parmi les vrais joueurs
FragmentRules.OTHERS      = 1           -- places suivantes, et toute place sans kill
FragmentRules.MIN_PLAYERS = 2           -- vrais joueurs (manche jouée, soi compris) pour que la place compte
FragmentRules.DAILY_CAP   = 40          -- fragments au plus par jour UTC
FragmentRules.PER_CRATE   = 10          -- fragments pour une caisse basique
FragmentRules.MAX_COUNT   = 999_999     -- garde-fou du format enregistré

-- Attributs informatifs du Player, posés par le serveur, jamais relus par lui : fragments pas encore convertis, bilan de la
-- dernière manche (`encodeRound`, effacé à l'apparition)
FragmentRules.ATTRIBUTE       = "Fragments"
FragmentRules.ROUND_ATTRIBUTE = "RoundFragments"
-- stylua: ignore end

-- Cette méthode permet de savoir si une valeur est un entier positif ou nul borné lorsqu'un champ relu est vérifié.
local function isCount(value: any): boolean
	return type(value) == "number" and value >= 0 and value <= FragmentRules.MAX_COUNT and value == math.floor(value)
end

-- Cette méthode permet de calculer les fragments d'une manche lorsqu'elle se termine : rien si elle n'est pas jouée (AFK),
-- s'il manque de vrais joueurs ou si le shop est coupé ; sans kill, la part des dernières places (pas de podium à 0 kill).
function FragmentRules.roundGain(summary: Summary): number
	local place = summary.place
	if not (EconomyRules.SHOP_ENABLED and summary.played and place) then
		return 0
	end
	if (summary.players or 0) < FragmentRules.MIN_PLAYERS then
		return 0
	end
	if summary.playerKills + summary.botKills <= 0 then
		return FragmentRules.OTHERS
	end
	return FragmentRules.BY_PLACE[place] or FragmentRules.OTHERS
end

-- Cette méthode permet de dire pourquoi une manche jouée ne rapporte aucun fragment lorsque l'écran de fin l'explique ;
-- nil si elle en rapporte ou s'il n'y a rien à dire (AFK, sans score, shop coupé).
function FragmentRules.refusal(summary: Summary): string?
	if not (EconomyRules.SHOP_ENABLED and summary.played and summary.place) then
		return nil
	end
	return if (summary.players or 0) < FragmentRules.MIN_PLAYERS then "players" else nil
end

-- Cette méthode permet d'écrire le bilan de la manche dans l'attribut du Player lorsque sa transaction est écrite :
-- « gain|caisses|raison » ; nil s'il n'y a rien à montrer.
function FragmentRules.encodeRound(applied: Applied?, reason: string?): string?
	if reason then
		return "0|0|" .. reason
	elseif not applied then
		return nil
	end
	return applied.gained .. "|" .. applied.crates .. "|" .. (if applied.gained <= 0 then "cap" else "")
end

-- Cette méthode permet de relire le bilan de la manche lorsque l'écran de fin l'affiche ; nil s'il est absent ou illisible.
function FragmentRules.decodeRound(value: any): Round?
	if type(value) ~= "string" then
		return nil
	end
	local gained, crates, reason = string.match(value, "^(%d+)|(%d+)|(%a*)$")
	if not gained then
		return nil
	end
	return {
		gained = tonumber(gained) :: number,
		crates = tonumber(crates) :: number,
		reason = if reason ~= "" then reason else nil,
	}
end

-- Cette méthode permet de créer les fragments d'un joueur qui n'en a pas encore (enregistrement d'avant le schéma 7).
function FragmentRules.empty(): Fragments
	return { count = 0, day = 0, today = 0 }
end

-- Cette méthode permet de savoir si des fragments relus sont réécrivables lorsqu'une progression est chargée ou
-- fusionnée : absents, ou trois compteurs valides. Toute autre forme coupe la sauvegarde (jamais écrasée).
function FragmentRules.isWritable(raw: any): boolean
	if raw == nil then
		return true
	end
	return type(raw) == "table" and isCount(raw.count) and isCount(raw.day) and isCount(raw.today)
end

-- Cette méthode permet de lire des fragments (copie) lorsqu'une progression est relue : absents ou illisibles → aucun.
function FragmentRules.read(raw: any): Fragments
	if raw == nil or not FragmentRules.isWritable(raw) then
		return FragmentRules.empty()
	end
	return { count = raw.count, day = raw.day, today = raw.today }
end

-- Cette méthode permet d'ajouter les fragments d'une manche lorsque sa transaction s'applique : plafond du jour (remis à
-- zéro au jour suivant ; un serveur en retard compte sur le jour stocké), puis conversion en caisses, `room` au plus (le
-- reste est gardé et converti plus tard). Pure : copie.
function FragmentRules.add(raw: any, gain: Gain, room: number): (Fragments, Applied)
	local fragments = FragmentRules.read(raw)
	if gain.day > fragments.day then
		fragments.day = gain.day
		fragments.today = 0
	end
	local left = math.max(FragmentRules.DAILY_CAP - fragments.today, 0)
	local gained = math.clamp(math.floor(gain.amount), 0, left)
	fragments.today += gained
	fragments.count += gained
	local crates = math.min(fragments.count // FragmentRules.PER_CRATE, math.max(room, 0))
	fragments.count -= crates * FragmentRules.PER_CRATE
	return fragments, { gained = gained, crates = crates }
end

return FragmentRules
