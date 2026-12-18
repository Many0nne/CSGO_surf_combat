return function(T, Loader)
	local Rules = Loader.new():require("src/client/ui/LobbyRules")

	-- Cette méthode permet de résumer des places (m:id, p:id, libre) lorsqu'on compare une rangée du groupe.
	local function kinds(slots)
		local out = {}
		for _, slot in slots do
			if slot.kind == "free" then
				table.insert(out, "-")
			else
				table.insert(out, string.sub(slot.kind, 1, 1) .. ":" .. tostring(slot.id))
			end
		end
		return table.concat(out, " ")
	end

	local HOST = { id = 1, name = "Hote", isHost = true, isLocal = true, presence = "lobby" }
	local GUEST = { id = 2, name = "Invite", isHost = false, isLocal = false, presence = "menu" }

	T.describe("LobbyRules.slotCount", function()
		T.it("garde au moins une rangée de 6, une place libre de plus, arrondie à la rangée", function()
			T.expectEqual(Rules.slotCount(1, 60), 6)
			T.expectEqual(Rules.slotCount(5, 60), 6)
			T.expectEqual(Rules.slotCount(6, 60), 12, "groupe de 6 : une rangée de plus pour une place libre")
			T.expectEqual(Rules.slotCount(13, 60), 18)
		end)

		T.it("ne dépasse jamais la capacité du serveur ni ne cache un occupant", function()
			T.expectEqual(Rules.slotCount(1, 4), 4, "petit serveur : seulement ses places")
			T.expectEqual(Rules.slotCount(4, 4), 4)
			T.expectEqual(Rules.slotCount(7, 6), 7, "plus d'occupants que de places : tous montrés")
		end)

		T.it("montre toutes les places d'un serveur de 12 au plus (8 joueurs : 8 places)", function()
			T.expectEqual(Rules.slotCount(1, 8), 8)
			T.expectEqual(Rules.slotCount(8, 8), 8)
			T.expectEqual(Rules.slotCount(2, 12), 12)
		end)
	end)

	T.describe("LobbyRules.slotColumns", function()
		T.it("une rangée jusqu'à 6, deux rangées égales jusqu'à 12, 6 au-delà", function()
			T.expectEqual(Rules.slotColumns(4), 4)
			T.expectEqual(Rules.slotColumns(6), 6)
			T.expectEqual(Rules.slotColumns(8), 4, "8 joueurs par serveur : 2 x 4")
			T.expectEqual(Rules.slotColumns(7), 4)
			T.expectEqual(Rules.slotColumns(12), 6)
			T.expectEqual(Rules.slotColumns(60), 6, "Studio : MaxPlayers par défaut")
			T.expectEqual(Rules.slotColumns(0), 1)
		end)
	end)

	T.describe("LobbyRules.slots", function()
		T.it("seul : l'hôte puis 5 places libres", function()
			T.expectEqual(kinds(Rules.slots({ HOST }, {}, 60)), "m:1 - - - - -")
		end)

		T.it("serveur de 8 : l'hôte, un invité en attente, puis 6 places libres", function()
			local slots = Rules.slots({ HOST }, { { id = 9, name = "Ami" } }, 8)
			T.expectEqual(kinds(slots), "m:1 p:9 - - - - - -")
		end)

		T.it("membres, puis invités en attente, puis places libres", function()
			local slots = Rules.slots({ HOST, GUEST }, { { id = 9, name = "Ami" } }, 60)
			T.expectEqual(kinds(slots), "m:1 m:2 p:9 - - -")
			T.expectEqual(slots[1].isHost, true)
			T.expectEqual(slots[2].presence, "menu")
			T.expectEqual(slots[3].name, "Ami")
		end)

		T.it("un invité déjà arrivé dans le groupe n'est pas compté deux fois", function()
			T.expectEqual(kinds(Rules.slots({ HOST, GUEST }, { { id = 2, name = "Invite" } }, 60)), "m:1 m:2 - - - -")
		end)

		T.it("les invités ne dépassent pas la capacité du serveur", function()
			local slots = Rules.slots({ HOST, GUEST }, { { id = 8, name = "A" }, { id = 9, name = "B" } }, 3)
			T.expectEqual(kinds(slots), "m:1 m:2 p:8")
		end)
	end)

	T.describe("LobbyRules.pendingIds", function()
		T.it("garde les invitations récentes, plus anciennes d'abord, sans les membres du groupe", function()
			local sent = { [5] = 100, [6] = 50, [7] = 120, [8] = 10 }
			local ids = Rules.pendingIds(sent, 320, { [7] = true })
			T.expectEqual(table.concat(ids, ","), "6,5", "8 expirée (310 s), 7 arrivée dans le groupe")
		end)

		T.it("expire exactement à PENDING_TIME", function()
			T.expectEqual(#Rules.pendingIds({ [5] = 0 }, Rules.PENDING_TIME, {}), 0)
			T.expectEqual(#Rules.pendingIds({ [5] = 0 }, Rules.PENDING_TIME - 1, {}), 1)
		end)
	end)

	T.describe("LobbyRules.launchHint", function()
		T.it("seul : TU PEUX LANCER SEUL, ou l'attente des invités", function()
			T.expectEqual((Rules.launchHint(1, 0, "INVITE TES AMIS OU LANCE SEUL")), "TU PEUX LANCER SEUL")
			T.expectEqual((Rules.launchHint(1, 1, "X")), "EN ATTENTE DE 1 AMI")
			local text, args = Rules.launchHint(1, 3, "X")
			T.expectEqual(text, "EN ATTENTE DE {n} AMIS")
			T.expectEqual(args and args.n, 3)
		end)

		T.it("à plusieurs : la ligne « qui lance » de PartyRules, paramètres compris", function()
			local text, args = Rules.launchHint(2, 1, "{name} EST AU MENU · TU PEUX LANCER SEUL", { name = "BOB" })
			T.expectEqual(text, "{name} EST AU MENU · TU PEUX LANCER SEUL")
			T.expectEqual(args and args.name, "BOB")
		end)
	end)

	T.describe("LobbyRules.onlineCount", function()
		T.it("compte tout ami qui n'est pas hors ligne", function()
			local friends = { { status = "here" }, { status = "game" }, { status = "online" }, { status = "offline" } }
			T.expectEqual(Rules.onlineCount(friends), 3)
			T.expectEqual(Rules.onlineCount({}), 0)
		end)
	end)

	T.describe("LobbyRules.friendStyle", function()
		T.it("INVITER jaune en ligne, en contour hors ligne (maquette)", function()
			local online = Rules.friendStyle("online", false, "invite", true, false)
			T.expectEqual(online.tone, "success")
			T.expectEqual(online.button, "primary")
			T.expectEqual(online.buttonText, "INVITER")
			local offline = Rules.friendStyle("offline", false, "invite", true, false)
			T.expectEqual(offline.tone, "offline")
			T.expectEqual(offline.button, "ghost")
		end)

		T.it("INVITÉ ✓ une fois l'invitation envoyée, REJOINDRE pour un ami dans le jeu", function()
			T.expectEqual(Rules.friendStyle("offline", false, "invite", true, true).buttonText, "INVITÉ ✓")
			T.expectEqual(Rules.friendStyle("offline", false, "invite", true, true).button, "sent")
			local follow = Rules.friendStyle("game", false, "follow", true, true)
			T.expectEqual(follow.buttonText, "REJOINDRE", "REJOINDRE n'a pas d'état envoyé")
			T.expectEqual(follow.button, "primary")
		end)

		T.it("atténué si impossible (Studio, refus), sans bouton dans le groupe", function()
			local studio = Rules.friendStyle("online", false, "invite", false, false)
			T.expectEqual(studio.button, "disabled")
			T.expectEqual(studio.buttonText, "INVITER")
			local party = Rules.friendStyle("here", true, nil, false, false)
			T.expectEqual(party.tone, "party")
			T.expectEqual(party.button, nil)
		end)
	end)

	T.describe("LobbyRules.loadoutLine", function()
		T.it("arme et skin en capitales, rien pour un d'origine", function()
			local line = Rules.loadoutLine({ { weapon = "AWP", skin = "Irezumi" }, { weapon = "Karambit" } })
			T.expectEqual(line, "AWP IREZUMI · KARAMBIT")
			T.expectEqual(Rules.loadoutLine({ { weapon = "M9 Bayonet", skin = "" } }), "M9 BAYONET")
		end)
	end)
end
